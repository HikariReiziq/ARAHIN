import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'brand.dart';
import 'campus.dart';
import 'floor_view.dart';
import 'gemini_key_pool.dart';
import 'indoor_routing.dart';
import 'plan_symbols.dart';

/// Indexed searchable room entry across every loaded building & floor
/// (including user-edited room descriptions from `PlaceMetadataOverrideStore`).
class VoiceRoomEntry {
  const VoiceRoomEntry({
    required this.buildingId,
    required this.building,
    required this.floor,
    required this.place,
  });

  final String buildingId;
  final CampusBuilding building;
  final CampusFloor floor;
  final Place place;

  IndoorStop toStop() => IndoorStop.fromPlace(floor, place);

  Map<String, dynamic> toCompactJson() => {
    'b': buildingId,
    'bn': building.name,
    'f': floor.number,
    'id': place.id,
    'n': place.name,
    'k': place.kind,
    if (place.description != null && place.description!.trim().isNotEmpty)
      'd': place.description!.trim(),
  };
}

class VoiceSearchResolution {
  const VoiceSearchResolution({
    required this.query,
    required this.source,
    required this.answerText,
    this.destination,
    this.origin,
    this.alternatives = const [],
  });

  final String query;
  final String source;
  final String answerText;
  final VoiceRoomEntry? destination;
  final VoiceRoomEntry? origin;
  final List<VoiceRoomEntry> alternatives;

  bool get matched => destination != null;
}

/// Platform channel client talking to `SpeechChannelManager.kt`
/// (hardened `csdcorp/speech_to_text`-style `androidIntentLookup` + OS dialog fallback).
class ArahinSpeechClient {
  static const _method = MethodChannel('id.arahin.campus/speech');
  static const _events = EventChannel('id.arahin.campus/speech_events');

  Stream<Map<String, dynamic>> get events => _events
      .receiveBroadcastStream()
      .where((e) => e is Map)
      .map((e) => Map<String, dynamic>.from(e as Map));

  Future<({bool available, bool hasSystemDialog, String? serviceComponent})>
  checkAvailability() async {
    try {
      final raw = await _method.invokeMethod<Map<Object?, Object?>>(
        'isAvailable',
      );
      return (
        available: raw?['available'] == true,
        hasSystemDialog: raw?['hasSystemDialog'] == true,
        serviceComponent: raw?['serviceComponent'] as String?,
      );
    } catch (_) {
      return (available: false, hasSystemDialog: false, serviceComponent: null);
    }
  }

  Future<bool> startListening({String locale = 'id-ID'}) async {
    try {
      return await _method.invokeMethod<bool>('startListening', {
            'locale': locale,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<void> stopListening() async {
    try {
      await _method.invokeMethod<void>('stopListening');
    } catch (_) {}
  }

  Future<void> cancel() async {
    try {
      await _method.invokeMethod<void>('cancel');
    } catch (_) {}
  }

  Future<String?> launchSystemDialog({
    String locale = 'id-ID',
    String prompt = 'Ucapkan nama ruangan atau dosen yang dicari',
  }) async {
    try {
      return await _method.invokeMethod<String>('launchSystemDialog', {
        'locale': locale,
        'prompt': prompt,
      });
    } catch (_) {
      return null;
    }
  }
}

/// 3-tier strictly grounded natural-language room & route resolver:
///   1. Supabase Edge Function (`mode: "voice_search"`)
///   2. Local `.env` [GeminiKeyPoolRouter] (multi-key RPM/TPM/RPD failover)
///   3. Guaranteed offline Indonesian semantic/keyword/description scorer
///
/// Anti-hallucination guarantee: EVERY returned `(buildingId, floorNumber, placeId)`
/// is verified against [catalog] before returning.
class ArahinVoiceSearchService {
  ArahinVoiceSearchService({
    this.client,
    GeminiKeyPoolRouter? keyPool,
    this.timeout = const Duration(seconds: 18),
  }) : keyPool = keyPool ?? GeminiKeyPoolRouter();

  final SupabaseClient? client;
  final GeminiKeyPoolRouter keyPool;
  final Duration timeout;

  static const _stopWords = <String>{
    'saya', 'aku', 'mau', 'ingin', 'cari', 'carikan', 'mencari', 'dimana',
    'di', 'mana', 'ada', 'ke', 'dari', 'tolong', 'arahkan', 'arah', 'tunjuk',
    'tunjukkan', 'letak', 'lokasi', 'posisi', 'yang', 'ini', 'itu', 'ya',
    'dong', 'nih', 'kak', 'min', 'yaa', 'ruangan', 'ruang', 'tempat',
    'menuju', 'pergi', 'jalan', 'sekarang', 'sedang', 'berada',
  };

  static const _kindSynonyms = <String, List<String>>{
    'toilet': ['toilet', 'wc', 'kamar mandi', 'km', 'pipis', 'kecil', 'restroom'],
    'prayer': ['musala', 'mushola', 'musholla', 'masjid', 'solat', 'shalat', 'sholat', 'ibadah'],
    'lift': ['lift', 'elevator'],
    'stairs': ['tangga', 'stair', 'naik', 'turun'],
    'kitchen': ['dapur', 'makan', 'masak', 'kitchen'],
    'canteen': ['pantry', 'kantin', 'kopi', 'minum', 'kafe'],
    'living': ['tamu', 'keluarga', 'sofa', 'santai', 'living'],
    'bedroom': ['kamar tidur', 'tidur', 'kasur', 'bedroom'],
    'garage': ['garasi', 'carport', 'parkir', 'mobil', 'motor'],
    'balcony': ['teras', 'balkon', 'depan'],
    'office': ['dosen', 'pak', 'bu', 'ibu', 'bapak', 'kantor', 'staf', 'tu', 'prodi', 'kaprodi'],
    'classroom': ['kelas', 'kuliah'],
    'lab': ['lab', 'laboratorium', 'studio', 'praktikum'],
    'medical': ['p3k', 'medis', 'uks', 'kesehatan', 'klinik'],
    'exit': ['pintu', 'keluar', 'masuk', 'lobi', 'lobby', 'exit', 'darurat'],
  };

  static List<VoiceRoomEntry> buildCatalog(
    Map<String, CampusBuilding> buildings,
  ) {
    final entries = <VoiceRoomEntry>[];
    for (final entry in buildings.entries) {
      for (final f in entry.value.floors) {
        for (final p in f.places) {
          entries.add(
            VoiceRoomEntry(
              buildingId: entry.key,
              building: entry.value,
              floor: f,
              place: p,
            ),
          );
        }
      }
    }
    return entries;
  }

  /// Finds the user's best known starting room inside [targetBuildingId]
  /// from: (1) confirmed indoor checkpoint, or (2) fresh GPS fix within radius.
  static VoiceRoomEntry? detectCurrentOrigin({
    required List<VoiceRoomEntry> catalog,
    required String targetBuildingId,
    ConfirmedPlace? confirmed,
    String? confirmedBuildingId,
    Position? gpsFix,
  }) {
    final sameBuilding = catalog
        .where((e) => e.buildingId == targetBuildingId)
        .toList(growable: false);
    if (sameBuilding.isEmpty) return null;

    if (confirmed != null &&
        (confirmedBuildingId == null ||
            confirmedBuildingId == targetBuildingId)) {
      final hit = sameBuilding
          .where(
            (e) =>
                e.floor.number == confirmed.floor &&
                e.place.id == confirmed.id,
          )
          .firstOrNull;
      if (hit != null) return hit;
    }

    if (gpsFix != null) {
      VoiceRoomEntry? nearest;
      var bestDist = double.infinity;
      for (final e in sameBuilding) {
        final align = e.floor.alignment;
        if (align == null) continue;
        final center = align.at(0.5, 0.5);
        final distToBldg = Geolocator.distanceBetween(
          gpsFix.latitude,
          gpsFix.longitude,
          center.latitude,
          center.longitude,
        );
        if (distToBldg > align.radiusM + 15.0) continue;
        final roomLatLng = align.at(
          e.place.x / e.floor.width,
          e.place.y / e.floor.length,
        );
        final d = Geolocator.distanceBetween(
          gpsFix.latitude,
          gpsFix.longitude,
          roomLatLng.latitude,
          roomLatLng.longitude,
        );
        if (d < bestDist) {
          bestDist = d;
          nearest = e;
        }
      }
      if (nearest != null) return nearest;
    }
    return null;
  }

  Future<VoiceSearchResolution> resolve({
    required String query,
    required List<VoiceRoomEntry> catalog,
    String? activeBuildingId,
    ConfirmedPlace? confirmed,
    Position? gpsFix,
  }) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty || catalog.isEmpty) {
      return VoiceSearchResolution(
        query: cleanQuery,
        source: 'empty',
        answerText:
            'Ucapkan atau ketik ruang yang dicari, misalnya "cari ruang dosen 1019" atau "co-working space dosen".',
      );
    }

    final compactCatalog = [
      for (final e in catalog.take(160)) e.toCompactJson(),
    ];
    final contextNote = {
      'activeBuildingId': activeBuildingId,
      if (confirmed != null)
        'confirmedRoom': {
          'floor': confirmed.floor,
          'id': confirmed.id,
          'name': confirmed.name,
        },
    };

    // Tier 1: Supabase Edge Function `standardize-floorplan` (mode="voice_search")
    if (client != null) {
      try {
        final res = await client!.functions
            .invoke(
              'standardize-floorplan',
              body: {
                'mode': 'voice_search',
                'query': cleanQuery,
                'context': contextNote,
                'catalog': compactCatalog,
              },
            )
            .timeout(timeout);
        if (res.status >= 200 && res.status < 300 && res.data is Map) {
          final parsed = _validateAndGroundAiPayload(
            Map<String, dynamic>.from(res.data as Map),
            query: cleanQuery,
            catalog: catalog,
            source: 'edge_ai',
            activeBuildingId: activeBuildingId,
            confirmed: confirmed,
            gpsFix: gpsFix,
          );
          if (parsed != null) return parsed;
        }
      } catch (_) {
        // Fall through cleanly to local key pool or offline semantic scorer.
      }
    }

    // Tier 2: Local `.env` GeminiKeyPoolRouter (multi-key RPM/TPM/RPD failover)
    if (keyPool.hasKeys) {
      try {
        final result = await keyPool.generateContent(
          requestBody: {
            'contents': [
              {
                'role': 'user',
                'parts': [
                  {
                    'text': _buildPrompt(
                      query: cleanQuery,
                      contextNote: contextNote,
                      compactCatalog: compactCatalog,
                    ),
                  },
                ],
              },
            ],
            'generationConfig': {
              'temperature': 0.1,
              'responseMimeType': 'application/json',
            },
          },
          estimatedTokens: 1200,
        );
        final rawText = _extractText(result.body);
        if (rawText != null) {
          final decoded = jsonDecode(_stripFence(rawText));
          if (decoded is Map) {
            final parsed = _validateAndGroundAiPayload(
              Map<String, dynamic>.from(decoded),
              query: cleanQuery,
              catalog: catalog,
              source: 'gemini_pool_${result.keyIndex + 1}',
              activeBuildingId: activeBuildingId,
              confirmed: confirmed,
              gpsFix: gpsFix,
            );
            if (parsed != null) return parsed;
          }
        }
      } catch (_) {
        // Fall through cleanly to deterministic offline matcher.
      }
    }

    // Tier 3: Guaranteed offline Indonesian semantic/keyword/description matcher
    return resolveOffline(
      query: cleanQuery,
      catalog: catalog,
      activeBuildingId: activeBuildingId,
      confirmed: confirmed,
      gpsFix: gpsFix,
    );
  }

  static String _buildPrompt({
    required String query,
    required Map<String, dynamic> contextNote,
    required List<Map<String, dynamic>> compactCatalog,
  }) =>
      'Kamu adalah asisten pencarian ruangan dalam gedung aplikasi ARAHIN. '
      'Tugasmu mencocokkan permintaan suara pengguna dengan data ruangan NYATA yang tersedia pada katalog JSON di bawah (perhatikan nama ruang `n`, nomor/id `id`, kategori `k`, nama bangunan `bn`, dan deskripsi ruang `d`). '
      'JANGAN pernah mengarang ID ruang atau gedung yang tidak ada di katalog. Jika tidak ada kecocokan yang meyakinkan, kembalikan matched=false. '
      'Konteks pengguna: ${jsonEncode(contextNote)}. '
      'Permintaan pengguna: "$query". '
      'Katalog ruang nyata: ${jsonEncode(compactCatalog)}. '
      'Kembalikan HANYA JSON valid dengan skema: '
      '{"matched": boolean, "destinationBuildingId": string?, "destinationFloorNumber": integer?, "destinationPlaceId": string?, '
      '"originBuildingId": string?, "originFloorNumber": integer?, "originPlaceId": string?, '
      '"answerText": string, "alternatives": [{"buildingId": string, "floorNumber": integer, "placeId": string}]} '
      '(jawab answerText singkat 1-2 kalimat dalam Bahasa Indonesia natural tanpa tanda em dash).';

  static String? _extractText(Map<String, dynamic> body) {
    final candidates = body['candidates'] as List?;
    final parts =
        (candidates?.firstOrNull as Map?)?['content']?['parts'] as List?;
    final text = parts
        ?.whereType<Map>()
        .map((p) => p['text'])
        .whereType<String>()
        .join('\n')
        .trim();
    return text == null || text.isEmpty ? null : text;
  }

  static String _stripFence(String text) {
    final t = text.trim();
    if (!t.startsWith('```')) return t;
    final lines = t.split('\n');
    if (lines.length <= 2) return t;
    return lines.sublist(1, lines.length - 1).join('\n').trim();
  }

  static VoiceRoomEntry? _lookup(
    List<VoiceRoomEntry> catalog, {
    required dynamic buildingId,
    required dynamic floorNumber,
    required dynamic placeId,
  }) {
    if (buildingId is! String || placeId is! String) return null;
    final fn = floorNumber is num ? floorNumber.round() : null;
    for (final e in catalog) {
      if (e.buildingId == buildingId &&
          e.place.id == placeId &&
          (fn == null || e.floor.number == fn)) {
        return e;
      }
    }
    return null;
  }

  static VoiceSearchResolution? _validateAndGroundAiPayload(
    Map<String, dynamic> map, {
    required String query,
    required List<VoiceRoomEntry> catalog,
    required String source,
    String? activeBuildingId,
    ConfirmedPlace? confirmed,
    Position? gpsFix,
  }) {
    if (map['matched'] != true) {
      // Let offline scorer double-check before giving up (protects against false negatives).
      return null;
    }
    final dest = _lookup(
      catalog,
      buildingId: map['destinationBuildingId'],
      floorNumber: map['destinationFloorNumber'],
      placeId: map['destinationPlaceId'],
    );
    // Anti-hallucination guard: reject ungrounded AI room IDs!
    if (dest == null) return null;

    var origin = _lookup(
      catalog,
      buildingId: map['originBuildingId'],
      floorNumber: map['originFloorNumber'],
      placeId: map['originPlaceId'],
    );
    if (origin != null &&
        (origin.buildingId != dest.buildingId ||
            (origin.floor.number == dest.floor.number &&
                origin.place.id == dest.place.id))) {
      origin = null;
    }
    origin ??= detectCurrentOrigin(
      catalog: catalog,
      targetBuildingId: dest.buildingId,
      confirmed: confirmed,
      confirmedBuildingId: activeBuildingId,
      gpsFix: gpsFix,
    );

    final alts = <VoiceRoomEntry>[];
    final rawAlts = map['alternatives'];
    if (rawAlts is List) {
      for (final a in rawAlts.take(3)) {
        if (a is! Map) continue;
        final found = _lookup(
          catalog,
          buildingId: a['buildingId'],
          floorNumber: a['floorNumber'],
          placeId: a['placeId'],
        );
        if (found != null &&
            !(found.buildingId == dest.buildingId &&
                found.floor.number == dest.floor.number &&
                found.place.id == dest.place.id)) {
          alts.add(found);
        }
      }
    }

    final rawAnswer = (map['answerText'] as String?)?.trim() ?? '';
    final answer = rawAnswer.isNotEmpty
        ? rawAnswer.replaceAll('—', ',')
        : '${dest.place.name} berada di Lantai ${dest.floor.number}, ${dest.building.name}.';

    return VoiceSearchResolution(
      query: query,
      source: source,
      answerText: answer,
      destination: dest,
      origin: origin,
      alternatives: alts,
    );
  }

  /// Deterministic Indonesian natural-language room matcher covering room names,
  /// numbers, descriptions, synonyms, and `"dari X ke Y"` multi-stop phrases.
  static VoiceSearchResolution resolveOffline({
    required String query,
    required List<VoiceRoomEntry> catalog,
    String? activeBuildingId,
    ConfirmedPlace? confirmed,
    Position? gpsFix,
  }) {
    final lower = query.toLowerCase().trim();
    String? originPhrase;
    String destPhrase = lower;

    // Detect explicit "dari <origin> ke <destination>" phrasing
    final routeMatch = RegExp(
      r'dari\s+(.+?)\s+(?:ke|menuju)\s+(.+)',
    ).firstMatch(lower);
    if (routeMatch != null) {
      originPhrase = routeMatch.group(1)?.trim();
      destPhrase = routeMatch.group(2)?.trim() ?? lower;
    }

    final scoredDest = _rankEntries(
      destPhrase,
      catalog,
      preferredBuildingId: activeBuildingId,
    );

    if (scoredDest.isEmpty || scoredDest.first.score < 2.0) {
      return VoiceSearchResolution(
        query: query,
        source: 'offline_no_match',
        answerText:
            'Belum menemukan ruang yang cocok untuk "$query". Pastikan nama atau deskripsi ruang sudah diisi, lalu coba lagi.',
      );
    }

    final best = scoredDest.first.entry;
    final alts = [
      for (final item in scoredDest.skip(1).take(3))
        if (item.score >= scoredDest.first.score * 0.55) item.entry,
    ];

    VoiceRoomEntry? origin;
    if (originPhrase != null && originPhrase.isNotEmpty) {
      final sameBldg = catalog
          .where((e) => e.buildingId == best.buildingId)
          .toList(growable: false);
      final scoredOrigin = _rankEntries(originPhrase, sameBldg);
      if (scoredOrigin.isNotEmpty && scoredOrigin.first.score >= 2.0) {
        final cand = scoredOrigin.first.entry;
        if (cand.floor.number != best.floor.number ||
            cand.place.id != best.place.id) {
          origin = cand;
        }
      }
    }
    origin ??= detectCurrentOrigin(
      catalog: catalog,
      targetBuildingId: best.buildingId,
      confirmed: confirmed,
      confirmedBuildingId: activeBuildingId,
      gpsFix: gpsFix,
    );

    final descNote = best.place.description != null &&
            best.place.description!.trim().isNotEmpty
        ? ' (${best.place.description!.trim()})'
        : '';
    return VoiceSearchResolution(
      query: query,
      source: 'offline_semantic',
      answerText:
          '${best.place.name}$descNote berada di Lantai ${best.floor.number}, ${best.building.name}.',
      destination: best,
      origin: origin,
      alternatives: alts,
    );
  }

  static List<({VoiceRoomEntry entry, double score})> _rankEntries(
    String rawPhrase,
    List<VoiceRoomEntry> catalog, {
    String? preferredBuildingId,
  }) {
    final cleaned = rawPhrase
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s-]'), ' ')
        .trim();
    final rawTokens = cleaned
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();
    final tokens = rawTokens
        .where((t) => !_stopWords.contains(t) && (t.length >= 2 || RegExp(r'^\d+$').hasMatch(t)))
        .toList();
    final effectiveTokens = tokens.isEmpty ? rawTokens : tokens;
    if (effectiveTokens.isEmpty) return const [];

    // Detect requested floor number ("lantai 10", "lt 7")
    final floorMatch = RegExp(r'(?:lantai|lt\.?)\s*(-?\d+)').firstMatch(cleaned);
    final wantedFloor = floorMatch == null
        ? null
        : int.tryParse(floorMatch.group(1)!);

    // Detect matched kind synonyms in query
    final matchedKinds = <String>{};
    for (final entry in _kindSynonyms.entries) {
      for (final syn in entry.value) {
        if (cleaned.contains(syn)) {
          matchedKinds.add(entry.key);
          break;
        }
      }
    }

    final scored = <({VoiceRoomEntry entry, double score})>[];
    for (final e in catalog) {
      final nameL = e.place.name.toLowerCase();
      final number = roomNumber(e.place.id, e.place.name)?.toLowerCase();
      final descL = (e.place.description ?? '').toLowerCase();
      final bldgL = e.building.name.toLowerCase();
      var score = 0.0;

      // Exact room number/id hit (e.g. "1019", "704")
      for (final tok in effectiveTokens) {
        if (number == tok) {
          score += 12.0;
        } else if (RegExp(r'\b' + RegExp.escape(tok) + r'\b').hasMatch(descL)) {
          score += 7.5;
        } else if (descL.contains(tok) && tok.length >= 3) {
          score += 5.0;
        } else if (RegExp(r'\b' + RegExp.escape(tok) + r'\b').hasMatch(nameL)) {
          score += 6.0;
        } else if (nameL.contains(tok) && tok.length >= 3) {
          score += 3.5;
        } else if (bldgL.contains(tok) && tok.length >= 3) {
          score += 1.5;
        }
      }

      // Bonus for full multi-word phrase appearing inside description or name
      final meaningfulPhrase = effectiveTokens.join(' ');
      if (meaningfulPhrase.length >= 4) {
        if (descL.contains(meaningfulPhrase)) score += 8.0;
        if (nameL.contains(meaningfulPhrase)) score += 6.0;
      }

      if (matchedKinds.contains(e.place.kind)) {
        score += 2.6;
      }
      if (wantedFloor != null && e.floor.number == wantedFloor) {
        score += 2.5;
      }
      if (preferredBuildingId != null && e.buildingId == preferredBuildingId) {
        score += 0.4;
      }

      if (score > 0) {
        scored.add((entry: e, score: score));
      }
    }

    scored.sort((a, b) => b.score.compareTo(a.score));
    return scored;
  }
}

/// Interactive AI Voice Search modal sheet (GSM 2.0 Warm Paper, WCAG AA,
/// >= 48dp buttons, native Samsung-hardened SpeechRecognizer + OS dialog fallback).
class VoiceSearchSheet extends StatefulWidget {
  const VoiceSearchSheet({
    super.key,
    required this.service,
    required this.catalog,
    required this.onNavigate,
    required this.onInspectRoom,
    this.activeBuildingId,
    this.confirmed,
    this.gpsFix,
    this.speechClient,
  });

  final ArahinVoiceSearchService service;
  final List<VoiceRoomEntry> catalog;
  final String? activeBuildingId;
  final ConfirmedPlace? confirmed;
  final Position? gpsFix;
  final ArahinSpeechClient? speechClient;
  final void Function(VoiceRoomEntry destination, VoiceRoomEntry? origin)
  onNavigate;
  final void Function(VoiceRoomEntry destination) onInspectRoom;

  static Future<void> show(
    BuildContext context, {
    required ArahinVoiceSearchService service,
    required List<VoiceRoomEntry> catalog,
    required void Function(VoiceRoomEntry destination, VoiceRoomEntry? origin)
    onNavigate,
    required void Function(VoiceRoomEntry destination) onInspectRoom,
    String? activeBuildingId,
    ConfirmedPlace? confirmed,
    Position? gpsFix,
    ArahinSpeechClient? speechClient,
  }) {
    final pal = ArahinPalette.of(context);
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: pal.cardSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (_) => VoiceSearchSheet(
        service: service,
        catalog: catalog,
        activeBuildingId: activeBuildingId,
        confirmed: confirmed,
        gpsFix: gpsFix,
        speechClient: speechClient,
        onNavigate: onNavigate,
        onInspectRoom: onInspectRoom,
      ),
    );
  }

  @override
  State<VoiceSearchSheet> createState() => _VoiceSearchSheetState();
}

class _VoiceSearchSheetState extends State<VoiceSearchSheet> {
  late final ArahinSpeechClient _speech =
      widget.speechClient ?? ArahinSpeechClient();
  final TextEditingController _queryCtrl = TextEditingController();
  StreamSubscription<Map<String, dynamic>>? _sub;

  bool _listening = false;
  bool _searching = false;
  bool _hasSystemDialog = false;
  bool _suggestSystemDialog = false;
  double _rms = 0.0;
  String? _statusText;
  VoiceSearchResolution? _resolution;

  static const _examplePrompts = <String>[
    'Cari co-working space dosen',
    'Cari ruang dosen 1019',
    'Saya mau cari toilet terdekat',
  ];

  @override
  void initState() {
    super.initState();
    _initSpeech();
  }

  Future<void> _initSpeech() async {
    final info = await _speech.checkAvailability();
    if (!mounted) return;
    setState(() => _hasSystemDialog = info.hasSystemDialog);
    if (!info.available) return;
    _sub = _speech.events.listen(
      _handleSpeechEvent,
      onError: (_) {},
    );
  }

  void _handleSpeechEvent(Map<String, dynamic> event) {
    if (!mounted) return;
    final type = event['type'] as String?;
    switch (type) {
      case 'listening':
      case 'ready':
      case 'speech_start':
        setState(() {
          _listening = true;
          _suggestSystemDialog = false;
          _statusText = 'Mendengarkan... silakan berbicara dalam Bahasa Indonesia.';
        });
      case 'rms':
        final v = (event['rms'] as num?)?.toDouble() ?? 0.0;
        setState(() => _rms = ((v + 2) / 12).clamp(0.0, 1.0));
      case 'partial':
        final txt = (event['text'] as String?) ?? '';
        if (txt.isNotEmpty) {
          setState(() {
            _queryCtrl.text = txt;
            _queryCtrl.selection = TextSelection.collapsed(offset: txt.length);
          });
        }
      case 'final':
        final txt = ((event['text'] as String?) ?? '').trim();
        setState(() {
          _listening = false;
          _rms = 0.0;
          if (txt.isNotEmpty) {
            _queryCtrl.text = txt;
            _queryCtrl.selection = TextSelection.collapsed(offset: txt.length);
            _statusText = null;
          }
        });
        if (txt.isNotEmpty) {
          unawaited(_runAiSearch(txt));
        }
      case 'error':
        final msg = (event['message'] as String?) ?? 'Suara belum terdeteksi.';
        final suggest = event['suggestSystemDialog'] == true;
        setState(() {
          _listening = false;
          _rms = 0.0;
          _statusText = msg;
          _suggestSystemDialog = suggest;
        });
      case 'ended':
      case 'speech_end':
        setState(() {
          _listening = false;
          _rms = 0.0;
        });
    }
  }

  Future<void> _toggleMic() async {
    if (_listening) {
      await _speech.stopListening();
      if (mounted) setState(() => _listening = false);
      return;
    }

    PermissionStatus status;
    try {
      status = await Permission.microphone.request();
    } catch (_) {
      status = PermissionStatus.granted;
    }
    if (!mounted) return;
    if (!status.isGranted) {
      setState(() {
        _statusText =
            'Izin mikrofon belum diberikan. Anda tetap dapat mengetik pencarian di bawah atau memakai dialog suara sistem.';
        _suggestSystemDialog = _hasSystemDialog;
      });
      return;
    }

    setState(() {
      _resolution = null;
      _statusText = 'Menyiapkan mikrofon...';
      _suggestSystemDialog = false;
    });

    final started = await _speech.startListening(locale: 'id-ID');
    if (!mounted) return;
    if (!started) {
      if (_hasSystemDialog) {
        await _openSystemVoiceDialog();
      } else {
        setState(() {
          _statusText =
              'Pengenal suara langsung tidak tersedia. Ketik pertanyaan Anda di kotak di bawah.';
        });
      }
    }
  }

  Future<void> _openSystemVoiceDialog() async {
    setState(() {
      _listening = false;
      _statusText = 'Membuka dialog suara sistem Android...';
    });
    final text = await _speech.launchSystemDialog(
      locale: 'id-ID',
      prompt: 'Contoh: Saya mau cari ruang dosen Pak Irzal',
    );
    if (!mounted) return;
    if (text != null && text.trim().isNotEmpty) {
      _queryCtrl.text = text.trim();
      setState(() => _statusText = null);
      await _runAiSearch(text.trim());
    } else {
      setState(() => _statusText = 'Pencarian suara dibatalkan.');
    }
  }

  Future<void> _runAiSearch([String? overrideQuery]) async {
    final q = (overrideQuery ?? _queryCtrl.text).trim();
    if (q.isEmpty || _searching) return;
    setState(() {
      _searching = true;
      _statusText = 'AI mencocokkan nama bangunan, ruang, dan deskripsi...';
    });
    try {
      final res = await widget.service.resolve(
        query: q,
        catalog: widget.catalog,
        activeBuildingId: widget.activeBuildingId,
        confirmed: widget.confirmed,
        gpsFix: widget.gpsFix,
      );
      if (!mounted) return;
      setState(() {
        _resolution = res;
        _statusText = null;
      });
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    unawaited(_speech.cancel());
    _queryCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = ArahinPalette.of(context);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final res = _resolution;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 2, 20, 20 + bottomInset),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  ArahinIconBadge(
                    icon: Icons.mic_rounded,
                    background: p.forestSoft,
                    foreground: p.forest,
                    size: 44,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Pencarian Suara AI',
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                        Text(
                          'Sebutkan ruang, fasilitas, atau nama dosen',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Big tactile voice button
              Center(
                child: Column(
                  children: [
                    GestureDetector(
                      onTap: _searching ? null : _toggleMic,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        width: 76 + (_listening ? _rms * 14 : 0),
                        height: 76 + (_listening ? _rms * 14 : 0),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _listening ? p.terracotta : p.forest,
                          boxShadow: [
                            BoxShadow(
                              color: (_listening ? p.terracotta : p.forest)
                                  .withValues(alpha: _listening ? 0.34 : 0.20),
                              blurRadius: _listening ? 18 : 10,
                              spreadRadius: _listening ? 4 : 1,
                            ),
                          ],
                        ),
                        child: Icon(
                          _listening ? Icons.stop_rounded : Icons.mic_rounded,
                          color: Colors.white,
                          size: 34,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _listening
                          ? 'Ketuk untuk selesai berbicara'
                          : 'Ketuk mikrofon lalu berbicara',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: _listening ? p.terracotta : p.mutedInk,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Editable transcript / natural language input
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _queryCtrl,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => _runAiSearch(),
                      decoration: const InputDecoration(
                        hintText: 'Contoh: saya mau cari ruang dosen pak Irzal',
                        prefixIcon: Icon(Icons.graphic_eq_rounded),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(52, 52),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                    ),
                    onPressed: _searching ? null : () => _runAiSearch(),
                    child: const Text('Cari'),
                  ),
                ],
              ),

              if (_statusText != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: p.softSurface,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        _statusText!,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: p.ink,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (_suggestSystemDialog && _hasSystemDialog) ...[
                        const SizedBox(height: 6),
                        OutlinedButton.icon(
                          onPressed: _openSystemVoiceDialog,
                          icon: const Icon(Icons.record_voice_over_outlined, size: 18),
                          label: const Text('Buka dialog suara sistem Android'),
                        ),
                      ],
                    ],
                  ),
                ),
              ],

              if (_searching) ...[
                const SizedBox(height: 10),
                const LinearProgressIndicator(),
              ],

              if (res == null && !_searching) ...[
                const SizedBox(height: 12),
                Text(
                  'Contoh pertanyaan:',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final sample in _examplePrompts)
                      ActionChip(
                        label: Text(sample),
                        onPressed: () {
                          _queryCtrl.text = sample;
                          unawaited(_runAiSearch(sample));
                        },
                      ),
                  ],
                ),
              ],

              if (res != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: res.matched ? p.warmPaper : p.terracottaSoft,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: res.matched ? p.forest : p.terracotta,
                      width: 1.3,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        res.answerText,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: p.ink,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (res.destination case final dest?) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: p.cardSurface,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: p.border),
                          ),
                          child: Row(
                            children: [
                              ArahinIconBadge(
                                icon: roomKindSpec(dest.place.kind).icon,
                                background: roomKindSpec(
                                  dest.place.kind,
                                ).color.withValues(alpha: 0.14),
                                foreground: roomKindSpec(dest.place.kind).color,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      dest.place.name,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium,
                                    ),
                                    Text(
                                      '${dest.building.name} · Lantai ${dest.floor.number}',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall,
                                    ),
                                    if (dest.place.description != null &&
                                        dest.place.description!.isNotEmpty)
                                      Text(
                                        dest.place.description!,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(color: p.forest),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Icon(
                              Icons.my_location_rounded,
                              size: 15,
                              color: p.forest,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                res.origin != null
                                    ? 'Titik awal: ${res.origin!.place.name} (Lantai ${res.origin!.floor.number})'
                                    : 'Titik awal: akan dipilih di denah ${dest.building.name}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: p.terracotta,
                          ),
                          onPressed: () {
                            Navigator.pop(context);
                            widget.onNavigate(dest, res.origin);
                          },
                          icon: const Icon(Icons.directions_rounded),
                          label: const Text('Arahkan ke ruang ini'),
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: () {
                            Navigator.pop(context);
                            widget.onInspectRoom(dest);
                          },
                          icon: const Icon(Icons.map_outlined, size: 18),
                          label: const Text('Lihat posisi di denah'),
                        ),
                        if (res.alternatives.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Text(
                            'Pilihan ruang lain yang mirip:',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final alt in res.alternatives)
                                ActionChip(
                                  label: Text(
                                    '${alt.place.name} (Lt. ${alt.floor.number})',
                                  ),
                                  onPressed: () {
                                    Navigator.pop(context);
                                    widget.onNavigate(alt, res.origin);
                                  },
                                ),
                            ],
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
