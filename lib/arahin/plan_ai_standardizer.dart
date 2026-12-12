import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'building_footprint.dart';
import 'campus.dart';
import 'gemini_key_pool.dart';
import 'plan_symbols.dart';
import 'plan_templates.dart';

class PlanCropBox {
  const PlanCropBox({
    required this.xMin,
    required this.yMin,
    required this.xMax,
    required this.yMax,
  });

  final double xMin;
  final double yMin;
  final double xMax;
  final double yMax;

  double get width => (xMax - xMin).clamp(0.1, 1.0);
  double get height => (yMax - yMin).clamp(0.1, 1.0);

  static PlanCropBox? tryParse(dynamic raw) {
    if (raw is! Map) return null;
    final x0 = raw['xMin'], y0 = raw['yMin'], x1 = raw['xMax'], y1 = raw['yMax'];
    if (x0 is! num || y0 is! num || x1 is! num || y1 is! num) return null;
    final a = x0.toDouble().clamp(0.0, 0.9);
    final b = y0.toDouble().clamp(0.0, 0.9);
    final c = x1.toDouble().clamp(a + 0.1, 1.0);
    final d = y1.toDouble().clamp(b + 0.1, 1.0);
    return PlanCropBox(xMin: a, yMin: b, xMax: c, yMax: d);
  }
}

class StandardizedPlanResult {
  const StandardizedPlanResult({
    required this.elements,
    required this.source,
    this.suggestedFloorName,
    this.detectedFloorNumber,
    this.cropBox,
    this.appliedRotationCwDeg = 0,
    this.corridors = const [],
  });

  final List<Map<String, dynamic>> elements;
  final String source;
  final String? suggestedFloorName;
  final int? detectedFloorNumber;
  final PlanCropBox? cropBox;
  final int appliedRotationCwDeg;
  final List<CorridorSegment> corridors;
}

class PlanAiException implements Exception {
  const PlanAiException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Converts an uploaded floor plan photo/sketch into standardized ARAHIN
/// vector canvas elements fitted to the building's real OSM [BuildingFootprint],
/// or generates a footprint-conforming recommended floor plan.
///
/// Primary path: Supabase Edge Function `standardize-floorplan` (server-side
/// multi-key secret pool).
/// Local R&D path: [GeminiKeyPoolRouter] fed from gitignored `.env`
/// (`--dart-define-from-file=.env`), never requiring user API key entry.
class PlanAiStandardizer {
  PlanAiStandardizer({
    this.client,
    GeminiKeyPoolRouter? keyPool,
    http.Client? httpClient,
    this.timeout = const Duration(seconds: 35),
  }) : keyPool = keyPool ?? GeminiKeyPoolRouter(httpClient: httpClient);

  final SupabaseClient? client;
  final GeminiKeyPoolRouter keyPool;
  final Duration timeout;

  static String _buildStandardizePrompt(BuildingFootprint? footprint) {
    final fpNote = footprint == null
        ? ''
        : ' Bentuk target bangunan pada peta OSM berukuran '
              '${footprint.widthM.toStringAsFixed(1)}m x ${footprint.lengthM.toStringAsFixed(1)}m '
              '(azimuth sisi atas kanvas: ${footprint.upBearingDeg.round()} derajat dari Utara, '
              'siluet poligon: ${footprint.shapeLabel}).';
    return 'Kamu adalah mesin ekstraksi denah gedung 2D presisi untuk aplikasi ARAHIN.$fpNote '
        'Analisis gambar denah lantai ini. Abaikan bingkai foto, judul, legenda, QR code, dan peta taman di luar bangunan utama. '
        'Kembalikan HANYA objek JSON valid dengan skema: '
        '{"floorName": string?, "detectedFloorNumber": integer?, '
        '"planCropBox": {"xMin": number, "yMin": number, "xMax": number, "yMax": number}, '
        '"detectedNorthInImageDeg": number?, "planAspectRatioInCrop": number?, '
        '"corridors": [[[number, number], [number, number]]], '
        '"elements": [{"tool": string, "label": string, "x": number, "y": number, "scale": number, "wScale": number, "hScale": number, "angle": number, "roomKind": string?}]}. '
        'Ketentuan penting: '
        '1) planCropBox (0..1) membungkus ketat area dinding bangunan utama di foto. '
        '2) detectedNorthInImageDeg: sudut searah jarum jam arah Utara (U/N) pada kompas gambar (0=atas, 90=kanan, 180=bawah, 270=kiri, null jika tidak ada kompas). '
        '3) Koordinat x, y elemen dan corridors ternormalisasi 0.04..0.96 relatif terhadap planCropBox (asal 0,0 kiri atas crop). '
        '4) tool hanya dari: wall, room_rect, room_l, room_t, wall_partition, pillar_square, pillar_round, '
        'stairs_straight, lift_box, door, door_double, door_sliding, window, window_wide, toilet, sink, kitchen, '
        'furniture, meeting_table, chair, sofa, cabinet, whiteboard, road, zebra_cross, traffic_arrow, medical, '
        'fire_ext, exit_sign, assembly_point, info_point, sign, text, pin. '
        '5) Untuk setiap ruang kelas, ruang dosen, kamar tidur, ruang tamu, dapur, garasi, balkon, lab, lift, tangga, toilet, musala, pantry, atau pintu utama, tambahkan elemen tool="pin" '
        'dengan label ruang yang jelas dan roomKind dari: classroom, lab, lift, stairs, toilet, exit, office, canteen, prayer, medical, bedroom, living, kitchen, garage, balcony, checkpoint. '
        'Maksimal 120 elemen paling penting agar denah bersih dan mudah diedit.';
  }

  static String _buildRecommendPrompt({
    required BuildingFootprint footprint,
    required String buildingName,
    required int floorNumber,
    String? templateId,
  }) {
    final uvList = [
      for (final p in footprint.uvPolygon)
        '[${p.u.toStringAsFixed(3)},${p.v.toStringAsFixed(3)}]',
    ].join(',');
    final isResidential =
        (templateId ?? '').startsWith('house') ||
        templateId == 'boarding_house';
    final domainNote = isResidential
        ? 'Gunakan tata letak rumah tinggal atau hunian (Kamar Tidur, Ruang Tamu, Ruang Keluarga, Dapur, Kamar Mandi, Carport, Teras, Tangga, Balkon) dengan roomKind: bedroom, living, kitchen, toilet, stairs, garage, balcony, exit.'
        : 'Sertakan ruang-ruang kontekstual untuk $buildingName, koridor utama, tangga, lift, toilet, dan pin ruangan (roomKind valid).';
    return 'Kamu adalah arsitek denah 2D untuk aplikasi ARAHIN. '
        'Buat denah lantai $floorNumber untuk bangunan "$buildingName" dengan ukuran nyata '
        '${footprint.widthM.toStringAsFixed(1)}m x ${footprint.lengthM.toStringAsFixed(1)}m '
        '(bentuk: ${footprint.shapeLabel}, batas poligon UV ternormalisasi: [$uvList], '
        'gaya template acuan: ${templateId ?? "otomatis"}). '
        'Semua ruangan, koridor, tangga, dan pin WAJIB berada di dalam batas poligon UV tersebut '
        '(koordinat x dan y antara 0.06 dan 0.94) agar rapi saat disesuaikan di atas kotak peta. '
        'Kembalikan HANYA objek JSON valid: '
        '{"floorName": string, "corridors": [[[number, number], [number, number]]], '
        '"elements": [{"tool": string, "label": string, "x": number, "y": number, "scale": number, "wScale": number, "hScale": number, "angle": number, "roomKind": string?}]}. '
        '$domainNote '
        'Maksimal 90 elemen rapi dan seimbang.';
  }

  Future<StandardizedPlanResult> standardize({
    required Uint8List imageBytes,
    String mimeType = 'image/jpeg',
    BuildingFootprint? footprint,
  }) async {
    final encoded = base64Encode(imageBytes);

    // 1. Primary secure path: Supabase Edge Function (server-side multi-key secrets).
    if (client != null) {
      try {
        final response = await client!.functions
            .invoke(
              'standardize-floorplan',
              body: {
                'mode': 'standardize',
                'imageBase64': encoded,
                'mimeType': mimeType,
                if (footprint != null) 'footprint': footprint.toDocumentMeta(),
              },
            )
            .timeout(timeout);
        if (response.status >= 200 && response.status < 300) {
          final parsed = _finalizeStandardized(
            response.data,
            source: 'edge',
            footprint: footprint,
          );
          if (parsed.elements.isNotEmpty) return parsed;
        }
      } catch (_) {
        // Fall through to local .env key pool router if available.
      }
    }

    // 2. Local R&D path: GeminiKeyPoolRouter fed by gitignored .env (no user input).
    if (!keyPool.hasKeys) {
      throw const PlanAiException(
        'Layanan AI belum aktif di server atau .env lokal. Gambar dipasang sebagai latar trace manual.',
      );
    }

    final body = {
      'contents': [
        {
          'role': 'user',
          'parts': [
            {'text': _buildStandardizePrompt(footprint)},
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

    try {
      final result = await keyPool.generateContent(
        requestBody: body,
        estimatedTokens: 2400,
      );
      final rawText = _extractResponseText(result.body);
      final parsed = _finalizeStandardized(
        jsonDecode(_stripCodeFence(rawText)),
        source: 'pool_key_${result.keyIndex + 1}_${result.model}',
        footprint: footprint,
      );
      if (parsed.elements.isEmpty) {
        throw const PlanAiException(
          'AI belum mengenali elemen denah pada gambar ini. Gambar tetap terpasang sebagai latar trace.',
        );
      }
      return parsed;
    } on GeminiPoolException catch (e) {
      throw PlanAiException(e.message);
    } on PlanAiException {
      rethrow;
    } catch (_) {
      throw const PlanAiException(
        'Format hasil AI tidak dapat dibaca. Gambar tetap dapat dipakai sebagai latar trace.',
      );
    }
  }

  /// Generates a recommended floor plan tailored to the building's real OSM
  /// [footprint]. Uses AI (Edge Function -> Multi-Key Pool) and transparently
  /// falls back to the offline geometric [PlanTemplateGenerator] if unavailable.
  Future<StandardizedPlanResult> recommendForFootprint({
    required BuildingFootprint footprint,
    required String buildingName,
    required int floorNumber,
    String? templateId,
  }) async {
    final chosenTemplate =
        templateId ?? PlanTemplateGenerator.recommendTemplateId(footprint);

    // 1. Primary path: Supabase Edge Function
    if (client != null) {
      try {
        final response = await client!.functions
            .invoke(
              'standardize-floorplan',
              body: {
                'mode': 'recommend',
                'buildingName': buildingName,
                'floorNumber': floorNumber,
                'templateId': chosenTemplate,
                'footprint': footprint.toDocumentMeta(),
              },
            )
            .timeout(timeout);
        if (response.status >= 200 && response.status < 300) {
          final parsed = _finalizeStandardized(
            response.data,
            source: 'edge_recommend',
            footprint: footprint,
            applyPhotoRotation: false,
          );
          if (parsed.elements.isNotEmpty) return parsed;
        }
      } catch (_) {}
    }

    // 2. Local R&D path: GeminiKeyPoolRouter
    if (keyPool.hasKeys) {
      try {
        final result = await keyPool.generateContent(
          requestBody: {
            'contents': [
              {
                'role': 'user',
                'parts': [
                  {
                    'text': _buildRecommendPrompt(
                      footprint: footprint,
                      buildingName: buildingName,
                      floorNumber: floorNumber,
                      templateId: chosenTemplate,
                    ),
                  },
                ],
              },
            ],
            'generationConfig': {
              'temperature': 0.2,
              'responseMimeType': 'application/json',
            },
          },
          estimatedTokens: 1600,
        );
        final rawText = _extractResponseText(result.body);
        final parsed = _finalizeStandardized(
          jsonDecode(_stripCodeFence(rawText)),
          source: 'ai_recommend_key_${result.keyIndex + 1}',
          footprint: footprint,
          applyPhotoRotation: false,
        );
        if (parsed.elements.isNotEmpty) return parsed;
      } catch (_) {
        // Fall through cleanly to deterministic polygon-fitting template.
      }
    }

    // 3. Guaranteed offline geometric template fitted to footprint polygon.
    final fallback = PlanTemplateGenerator.generate(
      templateId: chosenTemplate,
      footprint: footprint,
      floorNumber: floorNumber,
      buildingName: buildingName,
    );
    return StandardizedPlanResult(
      elements: fallback.elements,
      source: 'template_offline',
      suggestedFloorName: fallback.suggestedName,
      detectedFloorNumber: floorNumber,
      corridors: fallback.corridors,
    );
  }

  static String _extractResponseText(Map<String, dynamic> decoded) {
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
    return rawText;
  }

  static String _stripCodeFence(String text) {
    final trimmed = text.trim();
    if (!trimmed.startsWith('```')) return trimmed;
    final lines = trimmed.split('\n');
    if (lines.length <= 2) return trimmed;
    return lines.sublist(1, lines.length - 1).join('\n').trim();
  }

  static StandardizedPlanResult _finalizeStandardized(
    dynamic payload, {
    required String source,
    BuildingFootprint? footprint,
    bool applyPhotoRotation = true,
  }) {
    final map = payload is String
        ? jsonDecode(_stripCodeFence(payload)) as Map<String, dynamic>
        : payload as Map<String, dynamic>;
    final floorName = (map['floorName'] as String?)?.trim();
    final detectedFloor = map['detectedFloorNumber'] is num
        ? (map['detectedFloorNumber'] as num).round()
        : null;
    final cropBox = PlanCropBox.tryParse(map['planCropBox']);
    final northDeg = map['detectedNorthInImageDeg'] is num
        ? (map['detectedNorthInImageDeg'] as num).toDouble()
        : null;
    final cropAspect = map['planAspectRatioInCrop'] is num
        ? (map['planAspectRatioInCrop'] as num).toDouble()
        : null;

    final rotCw = (applyPhotoRotation && footprint != null)
        ? footprint.solvePhotoRotationCwDeg(
            detectedNorthInImageDeg: northDeg,
            cropAspectRatio: cropAspect,
          )
        : 0;

    final rawList = map['elements'] as List? ?? const [];
    final normalized = normalizeFloorElements(
      rawList,
      rotationCwDeg: rotCw,
      footprint: footprint,
    );

    final rawCorridors = CorridorSegment.parseList(map['corridors']);
    final corridors = <CorridorSegment>[];
    if (footprint != null) {
      for (final c in rawCorridors) {
        final a = BuildingFootprint.rotateUvCw(
          c.x1.clamp(0.0, 1.0),
          c.y1.clamp(0.0, 1.0),
          rotCw,
        );
        final b = BuildingFootprint.rotateUvCw(
          c.x2.clamp(0.0, 1.0),
          c.y2.clamp(0.0, 1.0),
          rotCw,
        );
        corridors.add(
          CorridorSegment(
            x1: a.u * footprint.widthM,
            y1: a.v * footprint.lengthM,
            x2: b.u * footprint.widthM,
            y2: b.v * footprint.lengthM,
          ),
        );
      }
    }

    return StandardizedPlanResult(
      elements: normalized,
      source: source,
      suggestedFloorName: floorName == null || floorName.isEmpty
          ? null
          : floorName,
      detectedFloorNumber: detectedFloor,
      cropBox: cropBox,
      appliedRotationCwDeg: rotCw,
      corridors: corridors,
    );
  }

  /// Deterministic cleanup pass: canonicalizes tool aliases, applies optional
  /// compass rotation to align with the OSM building OBB, clamps coordinates
  /// inside the building polygon silhouette, and snaps orthogonal angles.
  static List<Map<String, dynamic>> normalizeFloorElements(
    List<dynamic> raw, {
    int rotationCwDeg = 0,
    BuildingFootprint? footprint,
  }) {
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

      final rotated = BuildingFootprint.rotateUvCw(
        rx.toDouble().clamp(0.03, 0.97),
        ry.toDouble().clamp(0.03, 0.97),
        rotationCwDeg,
      );
      final pt = footprint != null
          ? footprint.clampToFootprint(rotated.u, rotated.v, inset: 0.04)
          : (u: rotated.u.clamp(0.04, 0.96), v: rotated.v.clamp(0.04, 0.96));

      final rawScale = item['scale'];
      final scale = rawScale is num && rawScale.isFinite
          ? rawScale.toDouble().clamp(0.4, 4.0)
          : 1.0;
      final rawW = item['wScale'];
      final wScale = rawW is num && rawW.isFinite
          ? rawW.toDouble().clamp(0.3, 8.0)
          : 1.0;
      final rawH = item['hScale'];
      final hScale = rawH is num && rawH.isFinite
          ? rawH.toDouble().clamp(0.3, 8.0)
          : 1.0;
      final rawAngle = item['angle'];
      final angle = snapAngle(
        (rawAngle is num && rawAngle.isFinite ? rawAngle.toDouble() : 0.0) +
            rotationCwDeg,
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
        'x': double.parse(pt.u.toStringAsFixed(4)),
        'y': double.parse(pt.v.toStringAsFixed(4)),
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
    if (l.contains('dosen') || l.contains('kantor') || l.contains('tu')) {
      return 'office';
    }
    if (l.contains('kelas') ||
        l.contains('ruang') ||
        RegExp(r'\b\d{3,4}\b').hasMatch(l)) {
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
    if (l.contains('kantin') || l.contains('kafe') || l.contains('pantry')) {
      return 'canteen';
    }
    if (l.contains('p3k') || l.contains('medis') || l.contains('uks')) {
      return 'medical';
    }
    return 'checkpoint';
  }
}
