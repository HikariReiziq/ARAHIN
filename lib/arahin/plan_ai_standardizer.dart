import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../ai/gemini_key_storage.dart';
import 'plan_symbols.dart';

class StandardizedPlanResult {
  const StandardizedPlanResult({
    required this.elements,
    required this.source,
    this.suggestedFloorName,
  });

  final List<Map<String, dynamic>> elements;
  final String source;
  final String? suggestedFloorName;
}

class PlanAiException implements Exception {
  const PlanAiException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Converts an uploaded floor plan photo/sketch into standardized ARAHIN
/// vector canvas elements via Gemini Vision, then applies deterministic
/// angle snapping and bounds clamping in Dart.
///
/// Primary path: Supabase Edge Function `standardize-floorplan` (keeps the
/// Gemini API key strictly on the server).
/// Backup local path: user-configured key in `GeminiKeyStorage` (Android Keystore).
class PlanAiStandardizer {
  PlanAiStandardizer({
    this.client,
    this.keyStorage = const FlutterSecureGeminiKeyStorage(),
    http.Client? httpClient,
    this.modelName = 'gemini-2.5-flash',
    this.timeout = const Duration(seconds: 30),
  }) : _http = httpClient ?? http.Client();

  final SupabaseClient? client;
  final GeminiKeyStorage keyStorage;
  final http.Client _http;
  final String modelName;
  final Duration timeout;

  static const _prompt =
      'Kamu adalah mesin ekstraksi denah gedung 2D untuk aplikasi ARAHIN. '
      'Analisis gambar denah lantai ini dan ubah menjadi daftar elemen vektor standar '
      'dengan koordinat ternormalisasi x dan y antara 0.04 dan 0.96 (asal 0,0 di kiri atas). '
      'Kembalikan HANYA JSON objek valid dengan skema: '
      '{"floorName": string?, "elements": [{"tool": string, "label": string, "x": number, "y": number, "scale": number, "wScale": number, "hScale": number, "angle": number, "roomKind": string?}]}. '
      'Gunakan tool hanya dari daftar: wall, room_rect, room_l, room_t, wall_partition, pillar_square, pillar_round, '
      'stairs_straight, lift_box, door, door_double, door_sliding, window, window_wide, toilet, sink, kitchen, '
      'furniture, meeting_table, chair, sofa, cabinet, whiteboard, road, zebra_cross, traffic_arrow, medical, '
      'fire_ext, exit_sign, assembly_point, info_point, sign, text, pin. '
      'Untuk setiap ruangan, kelas, lab, lift, tangga, toilet, atau pintu utama yang terlihat, tambahkan elemen tool="pin" '
      'dengan label nama ruang yang jelas dan roomKind dari: classroom, lab, lift, stairs, toilet, exit, office, canteen, prayer, medical, checkpoint. '
      'Maksimal 120 elemen paling penting agar denah rapi dan bersih.';

  Future<StandardizedPlanResult> standardize({
    required Uint8List imageBytes,
    String mimeType = 'image/jpeg',
  }) async {
    final encoded = base64Encode(imageBytes);

    // 1. Primary secure path: Supabase Edge Function (server-side secret).
    if (client != null) {
      try {
        final response = await client!.functions
            .invoke(
              'standardize-floorplan',
              body: {'imageBase64': encoded, 'mimeType': mimeType},
            )
            .timeout(timeout);
        if (response.status >= 200 && response.status < 300) {
          final parsed = _parseStandardizedPayload(response.data);
          if (parsed.elements.isNotEmpty) {
            return StandardizedPlanResult(
              elements: parsed.elements,
              source: 'edge',
              suggestedFloorName: parsed.floorName,
            );
          }
        }
      } catch (_) {
        // Fall through to encrypted device key backup if configured.
      }
    }

    // 2. Backup R&D path: encrypted user-supplied Gemini API key on device.
    final apiKey = await keyStorage.readKey();
    if (apiKey == null || apiKey.trim().isEmpty) {
      throw const PlanAiException(
        'Layanan AI perapi belum aktif. Deploy Edge Function Supabase atau atur API key cadangan di Pengaturan. Gambar tetap bisa dipakai sebagai latar trace.',
      );
    }

    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/$modelName:generateContent',
    );
    final body = {
      'contents': [
        {
          'role': 'user',
          'parts': [
            {'text': _prompt},
            {
              'inlineData': {'mimeType': mimeType, 'data': encoded},
            },
          ],
        },
      ],
      'generationConfig': {
        'temperature': 0.1,
        'responseMimeType': 'application/json',
      },
    };

    http.Response res;
    try {
      res = await _http
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'x-goog-api-key': apiKey.trim(),
            },
            body: jsonEncode(body),
          )
          .timeout(timeout);
    } on TimeoutException {
      throw const PlanAiException(
        'Proses perapian AI melebihi batas waktu. Gambar dipasang sebagai latar trace.',
      );
    } catch (_) {
      throw const PlanAiException(
        'Gagal menghubungi Gemini. Periksa internet lalu ulangi atau pakai sebagai latar trace.',
      );
    }

    if (res.statusCode == 401 || res.statusCode == 403) {
      throw const PlanAiException(
        'API key Gemini ditolak (HTTP 401/403). Periksa key di Pengaturan.',
      );
    }
    if (res.statusCode == 429) {
      throw const PlanAiException(
        'Kuota Gemini sedang penuh. Coba lagi nanti atau gunakan latar trace.',
      );
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw PlanAiException(
        'Layanan Gemini mengembalikan status HTTP ${res.statusCode}.',
      );
    }

    try {
      final decoded = jsonDecode(res.body) as Map<String, dynamic>;
      final candidates = decoded['candidates'] as List?;
      final parts =
          (candidates?.firstOrNull as Map?)?['content']?['parts'] as List?;
      final rawText = parts
          ?.whereType<Map>()
          .map((p) => p['text'])
          .whereType<String>()
          .join('\n')
          .trim();
      if (rawText == null || rawText.isEmpty) {
        throw const PlanAiException('Respons AI tidak berisi struktur denah.');
      }
      final cleaned = _stripCodeFence(rawText);
      final parsed = _parseStandardizedPayload(jsonDecode(cleaned));
      if (parsed.elements.isEmpty) {
        throw const PlanAiException(
          'AI belum mengenali elemen denah pada gambar ini. Gunakan gambar sebagai latar trace.',
        );
      }
      return StandardizedPlanResult(
        elements: parsed.elements,
        source: 'device_key',
        suggestedFloorName: parsed.floorName,
      );
    } on PlanAiException {
      rethrow;
    } catch (_) {
      throw const PlanAiException(
        'Format hasil AI tidak dapat dibaca. Gambar tetap dapat dipakai sebagai latar trace.',
      );
    }
  }

  static String _stripCodeFence(String text) {
    final trimmed = text.trim();
    if (!trimmed.startsWith('```')) return trimmed;
    final lines = trimmed.split('\n');
    if (lines.length <= 2) return trimmed;
    return lines.sublist(1, lines.length - 1).join('\n').trim();
  }

  static ({String? floorName, List<Map<String, dynamic>> elements})
  _parseStandardizedPayload(dynamic payload) {
    final map = payload is String
        ? jsonDecode(_stripCodeFence(payload)) as Map<String, dynamic>
        : payload as Map<String, dynamic>;
    final floorName = (map['floorName'] as String?)?.trim();
    final rawList = map['elements'] as List? ?? const [];
    return (
      floorName: floorName == null || floorName.isEmpty ? null : floorName,
      elements: normalizeFloorElements(rawList),
    );
  }

  /// Deterministic cleanup pass: canonicalizes tool aliases, snaps nearly
  /// orthogonal angles to 0/90/180/270 deg (others to 15 deg steps), clamps
  /// coordinates within the canvas, and enforces the 200-element safety cap.
  static List<Map<String, dynamic>> normalizeFloorElements(List<dynamic> raw) {
    const aliases = <String, String>{
      'room': 'room_rect',
      'corridor': 'road',
      'stairs': 'stairs_straight',
      'stair': 'stairs_straight',
      'elevator': 'lift_box',
      'lift': 'lift_box',
      'wc': 'toilet',
      'restroom': 'toilet',
      'bathroom': 'shower',
      'table': 'furniture',
      'desk': 'furniture',
      'exit': 'exit_sign',
      'checkpoint': 'pin',
      'label': 'text',
    };

    final out = <Map<String, dynamic>>[];
    var seq = 0;
    for (final item in raw) {
      if (out.length >= 200) break;
      if (item is! Map) continue;
      final rawTool = (item['tool'] as String?)?.trim().toLowerCase() ?? '';
      final canonicalTool = planSymbolsById.containsKey(rawTool)
          ? rawTool
          : aliases[rawTool];
      if (canonicalTool == null) continue;

      final rx = item['x'];
      final ry = item['y'];
      if (rx is! num || ry is! num || !rx.isFinite || !ry.isFinite) continue;

      final x = rx.toDouble().clamp(0.04, 0.96);
      final y = ry.toDouble().clamp(0.04, 0.96);
      final rawScale = item['scale'];
      final scale = rawScale is num && rawScale.isFinite
          ? rawScale.toDouble().clamp(0.4, 4.0)
          : 1.0;
      final rawW = item['wScale'];
      final wScale = rawW is num && rawW.isFinite
          ? rawW.toDouble().clamp(0.4, 4.0)
          : 1.0;
      final rawH = item['hScale'];
      final hScale = rawH is num && rawH.isFinite
          ? rawH.toDouble().clamp(0.4, 4.0)
          : 1.0;
      final rawAngle = item['angle'];
      final angle = snapAngle(
        rawAngle is num && rawAngle.isFinite ? rawAngle.toDouble() : 0.0,
      );

      final spec = planSymbolsById[canonicalTool]!;
      var label = ((item['label'] as String?) ?? spec.label).trim();
      if (label.isEmpty) label = spec.label;
      if (label.length > 60) label = label.substring(0, 60);

      final rawKind = (item['roomKind'] as String?)?.trim().toLowerCase();
      final roomKind = canonicalTool == 'pin'
          ? (roomKindsById.containsKey(rawKind)
                ? rawKind!
                : inferRoomKind(label))
          : null;

      seq++;
      out.add({
        'id': 'ai_${DateTime.now().microsecondsSinceEpoch}_$seq',
        'tool': canonicalTool,
        'label': label,
        'x': double.parse(x.toStringAsFixed(4)),
        'y': double.parse(y.toStringAsFixed(4)),
        'scale': double.parse(scale.toStringAsFixed(2)),
        'wScale': double.parse(wScale.toStringAsFixed(2)),
        'hScale': double.parse(hScale.toStringAsFixed(2)),
        'angle': angle,
        'roomKind': ?roomKind,
      });
    }
    return out;
  }

  static double snapAngle(double deg) {
    final norm = ((deg % 360) + 360) % 360;
    for (final ortho in const [0.0, 90.0, 180.0, 270.0, 360.0]) {
      if ((norm - ortho).abs() <= 8.0) return ortho % 360;
    }
    return ((norm / 15.0).round() * 15.0) % 360;
  }

  static String inferRoomKind(String label) {
    final l = label.toLowerCase();
    if (l.contains('kelas') || l.contains('ruang') || RegExp(r'\b\d{3}\b').hasMatch(l)) {
      return 'classroom';
    }
    if (l.contains('lab') || l.contains('studio')) return 'lab';
    if (l.contains('lift') || l.contains('elevator')) return 'lift';
    if (l.contains('tangga') || l.contains('stair')) return 'stairs';
    if (l.contains('toilet') || l.contains('wc') || l.contains('km')) {
      return 'toilet';
    }
    if (l.contains('exit') || l.contains('darurat') || l.contains('pintu')) {
      return 'exit';
    }
    if (l.contains('musala') || l.contains('mushola') || l.contains('masjid')) {
      return 'prayer';
    }
    if (l.contains('kantin') || l.contains('kafe')) return 'canteen';
    if (l.contains('p3k') || l.contains('medis') || l.contains('uks')) {
      return 'medical';
    }
    if (l.contains('kantor') || l.contains('dosen') || l.contains('tu')) {
      return 'office';
    }
    return 'checkpoint';
  }
}
