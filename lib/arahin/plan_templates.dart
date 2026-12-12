import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'building_footprint.dart';
import 'campus.dart';

class FloorPlanTemplateSpec {
  const FloorPlanTemplateSpec({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.roomPrefix,
    required this.defaultRoomKind,
    this.category = 'campus',
  });

  final String id;
  final String title;
  final String subtitle;
  final IconData icon;
  final String roomPrefix;
  final String defaultRoomKind;

  /// `'house'` for residential/boarding templates, `'campus'` for academic/office.
  final String category;
}

const floorPlanTemplates = <FloorPlanTemplateSpec>[
  FloorPlanTemplateSpec(
    id: 'house_floor1',
    title: 'Rumah Tinggal (Lt. 1)',
    subtitle: 'Denah arsitektur Tipe 45/60: carport mobil, teras, tamu, kamar, dapur, KM',
    icon: Icons.home_rounded,
    roomPrefix: 'Ruang',
    defaultRoomKind: 'living',
    category: 'house',
  ),
  FloorPlanTemplateSpec(
    id: 'house_upper',
    title: 'Rumah Bertingkat (Lt. 2+)',
    subtitle: 'Denah arsitektur Lt. 2: kamar utama, kamar anak, ruang keluarga, KM, balkon',
    icon: Icons.home_work_outlined,
    roomPrefix: 'Kamar',
    defaultRoomKind: 'bedroom',
    category: 'house',
  ),
  FloorPlanTemplateSpec(
    id: 'boarding_house',
    title: 'Kost / Hunian Bertingkat',
    subtitle: 'Koridor tengah 1,5 m, 6 kamar kost rapat dinding, dapur bersama, & tangga',
    icon: Icons.bed_outlined,
    roomPrefix: 'Kamar',
    defaultRoomKind: 'bedroom',
    category: 'house',
  ),
  FloorPlanTemplateSpec(
    id: 'corridor_straight',
    title: 'Gedung Kuliah (Lorong)',
    subtitle: 'Double-loaded corridor gaya Tower 2: kelas rapat, toilet, lift, & tangga',
    icon: Icons.view_column_rounded,
    roomPrefix: 'Kelas',
    defaultRoomKind: 'classroom',
    category: 'campus',
  ),
  FloorPlanTemplateSpec(
    id: 'office_grid',
    title: 'Ruang Dosen & Kantor',
    subtitle: 'Bilik dosen rapat, koridor utama, musala, pantry, & toilet',
    icon: Icons.grid_view_rounded,
    roomPrefix: 'R. Dosen',
    defaultRoomKind: 'office',
    category: 'campus',
  ),
  FloorPlanTemplateSpec(
    id: 'wing_l',
    title: 'Sayap Bentuk L',
    subtitle: 'Dua lorong tegak lurus mengikuti gedung sudut / berbentuk L',
    icon: Icons.turn_right_rounded,
    roomPrefix: 'Ruang',
    defaultRoomKind: 'classroom',
    category: 'campus',
  ),
  FloorPlanTemplateSpec(
    id: 'atrium_u',
    title: 'Atrium / Bentuk U',
    subtitle: 'Tiga sayap koridor mengelilingi ruang terbuka tengah',
    icon: Icons.crop_free_rounded,
    roomPrefix: 'Ruang',
    defaultRoomKind: 'classroom',
    category: 'campus',
  ),
  FloorPlanTemplateSpec(
    id: 'lab_auditorium',
    title: 'Lab & Auditorium',
    subtitle: 'Ruang besar utama, ruang persiapan, pintu darurat, & fasilitas',
    icon: Icons.science_outlined,
    roomPrefix: 'Lab',
    defaultRoomKind: 'lab',
    category: 'campus',
  ),
];

class GeneratedTemplatePlan {
  const GeneratedTemplatePlan({
    required this.elements,
    required this.corridors,
    required this.suggestedName,
  });

  final List<Map<String, dynamic>> elements;
  final List<CorridorSegment> corridors;
  final String suggestedName;
}

/// Parametric floor plan generator that conforms rooms, corridor spines, doors,
/// lifts, stairs, and checkpoints strictly inside the target building's real
/// OSM [BuildingFootprint] (`widthM`, `lengthM`, and `uvPolygon`).
class PlanTemplateGenerator {
  const PlanTemplateGenerator._();

  static String recommendTemplateId(
    BuildingFootprint footprint, {
    String? category,
    int floorNumber = 1,
  }) {
    if (category == 'boarding') return 'boarding_house';
    final areaM2 = footprint.widthM * footprint.lengthM;
    if (category == 'house' || (category == null && areaM2 <= 220.0)) {
      return floorNumber >= 2 ? 'house_upper' : 'house_floor1';
    }
    if (footprint.isNonRectangular) {
      return footprint.fillRatio < 0.72 ? 'atrium_u' : 'wing_l';
    }
    final ratio =
        math.max(footprint.widthM, footprint.lengthM) /
        math.min(footprint.widthM, footprint.lengthM);
    if (ratio >= 1.45) return 'corridor_straight';
    return 'lab_auditorium';
  }

  static GeneratedTemplatePlan generate({
    required String templateId,
    required BuildingFootprint footprint,
    required int floorNumber,
    required String buildingName,
  }) {
    final spec = floorPlanTemplates
        .where((t) => t.id == templateId)
        .firstOrNull ??
        floorPlanTemplates.first;
    final elements = <Map<String, dynamic>>[];
    final corridors = <CorridorSegment>[];
    var seq = 0;

    void addEl({
      required String tool,
      required String label,
      required double u,
      required double v,
      double scale = 1.0,
      double wScale = 1.0,
      double hScale = 1.0,
      double angle = 0.0,
      String? roomKind,
      bool enforceInside = true,
    }) {
      if (enforceInside &&
          footprint.isNonRectangular &&
          !footprint.containsUv(u, v)) {
        return;
      }
      final clamped = enforceInside
          ? footprint.clampToFootprint(u, v, inset: 0.045)
          : (u: u.clamp(0.03, 0.97), v: v.clamp(0.03, 0.97));
      seq++;
      elements.add({
        'id': 'tpl_${templateId}_$seq',
        'tool': tool,
        'label': label,
        'x': double.parse(clamped.u.toStringAsFixed(4)),
        'y': double.parse(clamped.v.toStringAsFixed(4)),
        'scale': double.parse(scale.toStringAsFixed(2)),
        'wScale': double.parse(wScale.toStringAsFixed(2)),
        'hScale': double.parse(hScale.toStringAsFixed(2)),
        'angle': angle,
        'roomKind': ?roomKind,
      });
    }

    final verticalMajor = footprint.lengthM >= footprint.widthM;
    final floorBaseNum = floorNumber > 0 ? floorNumber * 100 : 100;

    if (templateId == 'house_floor1') {
      // Residential 1st floor aligned 1:1 with ArchitecturalFloorplateRenderer
      // (matching Rumah Hikari Tipe 45/60 room zoning & corridor graph).
      corridors.addAll([
        CorridorSegment(
          x1: footprint.widthM * 0.24,
          y1: footprint.lengthM * 0.78,
          x2: footprint.widthM * 0.72,
          y2: footprint.lengthM * 0.72,
        ),
        CorridorSegment(
          x1: footprint.widthM * 0.72,
          y1: footprint.lengthM * 0.72,
          x2: footprint.widthM * 0.68,
          y2: footprint.lengthM * 0.44,
        ),
        CorridorSegment(
          x1: footprint.widthM * 0.68,
          y1: footprint.lengthM * 0.44,
          x2: footprint.widthM * 0.46,
          y2: footprint.lengthM * 0.30,
        ),
        CorridorSegment(
          x1: footprint.widthM * 0.46,
          y1: footprint.lengthM * 0.30,
          x2: footprint.widthM * 0.28,
          y2: footprint.lengthM * 0.17,
        ),
        CorridorSegment(
          x1: footprint.widthM * 0.46,
          y1: footprint.lengthM * 0.30,
          x2: footprint.widthM * 0.76,
          y2: footprint.lengthM * 0.15,
        ),
      ]);
      addEl(
        tool: 'pin',
        label: 'Dapur & Ruang Makan',
        u: 0.28,
        v: 0.17,
        roomKind: 'kitchen',
      );
      addEl(
        tool: 'pin',
        label: 'Kamar Mandi',
        u: 0.76,
        v: 0.15,
        roomKind: 'toilet',
      );
      addEl(
        tool: 'pin',
        label: 'Kamar Tidur 1',
        u: 0.22,
        v: 0.45,
        roomKind: 'bedroom',
      );
      addEl(
        tool: 'pin',
        label: 'Ruang Tamu',
        u: 0.66,
        v: 0.44,
        roomKind: 'living',
      );
      addEl(
        tool: 'pin',
        label: 'Tangga ke Lantai 2',
        u: 0.87,
        v: 0.36,
        roomKind: 'stairs',
      );
      addEl(
        tool: 'pin',
        label: 'Carport / Garasi',
        u: 0.23,
        v: 0.78,
        roomKind: 'garage',
      );
      addEl(
        tool: 'pin',
        label: 'Teras Depan',
        u: 0.72,
        v: 0.74,
        roomKind: 'balcony',
      );
    } else if (templateId == 'house_upper') {
      // Residential upper floor (Lantai 2+) aligned with ArchitecturalFloorplateRenderer.
      corridors.addAll([
        CorridorSegment(
          x1: footprint.widthM * 0.56,
          y1: footprint.lengthM * 0.20,
          x2: footprint.widthM * 0.56,
          y2: footprint.lengthM * 0.84,
        ),
        CorridorSegment(
          x1: footprint.widthM * 0.24,
          y1: footprint.lengthM * 0.56,
          x2: footprint.widthM * 0.86,
          y2: footprint.lengthM * 0.56,
        ),
      ]);
      addEl(
        tool: 'pin',
        label: 'Kamar Tidur Utama',
        u: 0.28,
        v: 0.20,
        roomKind: 'bedroom',
      );
      addEl(
        tool: 'pin',
        label: 'Kamar Mandi Atas',
        u: 0.76,
        v: 0.15,
        roomKind: 'toilet',
      );
      addEl(
        tool: 'pin',
        label: 'Kamar Tidur 2',
        u: 0.24,
        v: 0.58,
        roomKind: 'bedroom',
      );
      addEl(
        tool: 'pin',
        label: 'Ruang Keluarga Atas',
        u: 0.64,
        v: 0.55,
        roomKind: 'living',
      );
      addEl(
        tool: 'pin',
        label: 'Tangga',
        u: 0.87,
        v: 0.42,
        roomKind: 'stairs',
      );
      addEl(
        tool: 'pin',
        label: 'Balkon Depan',
        u: 0.50,
        v: 0.88,
        roomKind: 'balcony',
      );
    } else if (templateId == 'boarding_house') {
      // Multi-room boarding house (kost) aligned 1:1 with ArchitecturalFloorplateRenderer.
      corridors.add(
        CorridorSegment(
          x1: footprint.widthM * 0.5,
          y1: footprint.lengthM * 0.12,
          x2: footprint.widthM * 0.5,
          y2: footprint.lengthM * 0.88,
        ),
      );
      addEl(tool: 'pin', label: 'Tangga Kost', u: 0.80, v: 0.12, roomKind: 'stairs');
      addEl(
        tool: 'pin',
        label: 'Dapur Bersama',
        u: 0.22,
        v: 0.12,
        roomKind: 'kitchen',
      );
      var kNum = 1;
      for (final v in const [0.35, 0.60, 0.85]) {
        for (final side in const [0.22, 0.78]) {
          final label = 'Kamar ${floorBaseNum + kNum}';
          addEl(
            tool: 'pin',
            label: label,
            u: side,
            v: v,
            roomKind: 'bedroom',
          );
          kNum++;
        }
      }
    } else if (templateId == 'lab_auditorium') {
      // Large main auditorium / laboratory aligned 1:1 with ArchitecturalFloorplateRenderer.
      corridors.add(
        CorridorSegment(
          x1: footprint.widthM * 0.45,
          y1: footprint.lengthM * 0.18,
          x2: footprint.widthM * 0.45,
          y2: footprint.lengthM * 0.88,
        ),
      );
      addEl(
        tool: 'pin',
        label: '${spec.roomPrefix} ${floorBaseNum + 1}',
        u: 0.34,
        v: 0.40,
        roomKind: 'lab',
      );
      addEl(
        tool: 'pin',
        label: 'Ruang Persiapan',
        u: 0.82,
        v: 0.36,
        roomKind: 'office',
      );
      addEl(
        tool: 'pin',
        label: 'Tangga Utama',
        u: 0.85,
        v: 0.86,
        roomKind: 'stairs',
      );
      addEl(tool: 'pin', label: 'Lift', u: 0.63, v: 0.86, roomKind: 'lift');
      addEl(tool: 'pin', label: 'Toilet', u: 0.18, v: 0.86, roomKind: 'toilet');
    } else if (templateId == 'wing_l' || templateId == 'atrium_u') {
      // Multi-wing subdivision along outer edges aligned with ArchitecturalFloorplateRenderer.
      corridors.addAll([
        CorridorSegment(
          x1: footprint.widthM * 0.34,
          y1: footprint.lengthM * 0.14,
          x2: footprint.widthM * 0.34,
          y2: footprint.lengthM * 0.68,
        ),
        CorridorSegment(
          x1: footprint.widthM * 0.34,
          y1: footprint.lengthM * 0.68,
          x2: footprint.widthM * 0.86,
          y2: footprint.lengthM * 0.68,
        ),
        if (templateId == 'atrium_u')
          CorridorSegment(
            x1: footprint.widthM * 0.66,
            y1: footprint.lengthM * 0.14,
            x2: footprint.widthM * 0.66,
            y2: footprint.lengthM * 0.68,
          ),
      ]);

      var roomIdx = 1;
      for (final v in const [0.14, 0.38, 0.62]) {
        if (!footprint.isNonRectangular || footprint.containsUv(0.15, v)) {
          addEl(
            tool: 'pin',
            label: '${spec.roomPrefix} ${floorBaseNum + roomIdx}',
            u: 0.15,
            v: v,
            roomKind: spec.defaultRoomKind,
          );
          roomIdx++;
        }
      }
      for (final u in const [0.54, 0.82]) {
        if (!footprint.isNonRectangular || footprint.containsUv(u, 0.86)) {
          addEl(
            tool: 'pin',
            label: '${spec.roomPrefix} ${floorBaseNum + roomIdx}',
            u: u,
            v: 0.86,
            roomKind: spec.defaultRoomKind,
          );
          roomIdx++;
        }
      }
      if (templateId == 'atrium_u') {
        for (final v in const [0.17, 0.47]) {
          if (!footprint.isNonRectangular || footprint.containsUv(0.85, v)) {
            addEl(
              tool: 'pin',
              label: '${spec.roomPrefix} ${floorBaseNum + roomIdx}',
              u: 0.85,
              v: v,
              roomKind: spec.defaultRoomKind,
            );
            roomIdx++;
          }
        }
      }
      addEl(
        tool: 'pin',
        label: 'Tangga Sudut',
        u: 0.12,
        v: 0.86,
        roomKind: 'stairs',
        enforceInside: false,
      );
      addEl(
        tool: 'pin',
        label: 'Toilet',
        u: 0.35,
        v: 0.65,
        roomKind: 'toilet',
        enforceInside: false,
      );
      addEl(
        tool: 'pin',
        label: 'Lift Utama',
        u: 0.31,
        v: 0.89,
        roomKind: 'lift',
        enforceInside: false,
      );
    } else {
      // Double-loaded corridor (Tower 2 style) aligned 1:1 with ArchitecturalFloorplateRenderer.
      final isOffice = templateId == 'office_grid';
      final bays = isOffice ? 5 : 3;

      if (verticalMajor) {
        corridors.add(
          CorridorSegment(
            x1: footprint.widthM * 0.5,
            y1: footprint.lengthM * 0.08,
            x2: footprint.widthM * 0.5,
            y2: footprint.lengthM * 0.92,
          ),
        );
      } else {
        corridors.add(
          CorridorSegment(
            x1: footprint.widthM * 0.08,
            y1: footprint.lengthM * 0.5,
            x2: footprint.widthM * 0.92,
            y2: footprint.lengthM * 0.5,
          ),
        );
      }

      final coreTopLeft = verticalMajor ? (0.20, 0.10) : (0.10, 0.20);
      final coreTopRight = verticalMajor ? (0.80, 0.06) : (0.10, 0.80);
      final coreBotLeft = verticalMajor ? (0.20, 0.86) : (0.90, 0.20);
      final coreBotRight = verticalMajor ? (0.80, 0.90) : (0.90, 0.80);

      addEl(
        tool: 'pin',
        label: 'Toilet',
        u: coreTopLeft.$1,
        v: coreTopLeft.$2,
        roomKind: 'toilet',
      );
      addEl(
        tool: 'pin',
        label: 'Tangga 1',
        u: coreTopRight.$1,
        v: coreTopRight.$2,
        roomKind: 'stairs',
      );
      addEl(
        tool: 'pin',
        label: 'Lift Utama',
        u: coreBotLeft.$1,
        v: coreBotLeft.$2,
        roomKind: 'lift',
      );
      if (isOffice) {
        addEl(
          tool: 'pin',
          label: 'Pantry',
          u: coreBotRight.$1,
          v: coreBotRight.$2,
          roomKind: 'canteen',
        );
      } else {
        addEl(
          tool: 'pin',
          label: 'Tangga 2',
          u: coreBotRight.$1,
          v: coreBotRight.$2,
          roomKind: 'stairs',
        );
      }

      var roomNum = 1;
      for (var i = 0; i < bays; i++) {
        final t = 0.17 + ((i + 0.5) / bays) * 0.66;
        final leftPt = verticalMajor ? (0.20, t) : (t, 0.20);
        final rightPt = verticalMajor ? (0.80, t) : (t, 0.80);

        for (final pt in [leftPt, rightPt]) {
          final label = '${spec.roomPrefix} ${floorBaseNum + roomNum}';
          addEl(
            tool: 'pin',
            label: label,
            u: pt.$1,
            v: pt.$2,
            roomKind: spec.defaultRoomKind,
          );
          roomNum++;
        }
      }
    }

    return GeneratedTemplatePlan(
      elements: elements,
      corridors: corridors,
      suggestedName: '$buildingName · Lantai $floorNumber',
    );
  }
}
