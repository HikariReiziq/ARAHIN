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
    subtitle: 'Carport, teras, ruang tamu, kamar tidur, dapur, KM, & tangga',
    icon: Icons.home_rounded,
    roomPrefix: 'Ruang',
    defaultRoomKind: 'living',
    category: 'house',
  ),
  FloorPlanTemplateSpec(
    id: 'house_upper',
    title: 'Rumah Bertingkat (Lt. 2+)',
    subtitle: 'Tangga naik, ruang santai, 2-3 kamar tidur, kamar mandi, & balkon',
    icon: Icons.home_work_outlined,
    roomPrefix: 'Kamar',
    defaultRoomKind: 'bedroom',
    category: 'house',
  ),
  FloorPlanTemplateSpec(
    id: 'boarding_house',
    title: 'Kost / Hunian Bertingkat',
    subtitle: 'Lorong tengah, deretan kamar kost, tangga, dapur & KM bersama',
    icon: Icons.bed_outlined,
    roomPrefix: 'Kamar',
    defaultRoomKind: 'bedroom',
    category: 'house',
  ),
  FloorPlanTemplateSpec(
    id: 'corridor_straight',
    title: 'Koridor Lurus Kuliah',
    subtitle: 'Lorong tengah, kelas kiri-kanan, lift, tangga, & toilet ujung',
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
      // Residential 1st floor: carport, front porch, living room, bedroom, kitchen, bathroom, stairs.
      corridors.addAll([
        CorridorSegment(
          x1: footprint.widthM * 0.25,
          y1: footprint.lengthM * 0.80,
          x2: footprint.widthM * 0.68,
          y2: footprint.lengthM * 0.70,
        ),
        CorridorSegment(
          x1: footprint.widthM * 0.68,
          y1: footprint.lengthM * 0.70,
          x2: footprint.widthM * 0.62,
          y2: footprint.lengthM * 0.48,
        ),
        CorridorSegment(
          x1: footprint.widthM * 0.62,
          y1: footprint.lengthM * 0.48,
          x2: footprint.widthM * 0.46,
          y2: footprint.lengthM * 0.30,
        ),
        CorridorSegment(
          x1: footprint.widthM * 0.46,
          y1: footprint.lengthM * 0.30,
          x2: footprint.widthM * 0.25,
          y2: footprint.lengthM * 0.18,
        ),
        CorridorSegment(
          x1: footprint.widthM * 0.46,
          y1: footprint.lengthM * 0.30,
          x2: footprint.widthM * 0.75,
          y2: footprint.lengthM * 0.16,
        ),
      ]);
      addEl(
        tool: 'room_rect',
        label: 'Dapur & Makan',
        u: 0.28,
        v: 0.18,
        scale: 1.15,
        wScale: 1.7,
        hScale: 1.35,
      );
      addEl(tool: 'kitchen', label: 'Dapur', u: 0.22, v: 0.15, scale: 0.9);
      addEl(
        tool: 'pin',
        label: 'Dapur & Ruang Makan',
        u: 0.28,
        v: 0.18,
        roomKind: 'kitchen',
      );
      addEl(
        tool: 'room_rect',
        label: 'Kamar Mandi',
        u: 0.76,
        v: 0.16,
        scale: 1.0,
        wScale: 1.4,
        hScale: 1.1,
      );
      addEl(tool: 'toilet', label: 'KM', u: 0.76, v: 0.14, scale: 0.85);
      addEl(
        tool: 'pin',
        label: 'Kamar Mandi',
        u: 0.76,
        v: 0.16,
        roomKind: 'toilet',
      );
      addEl(
        tool: 'room_rect',
        label: 'Kamar Tidur 1',
        u: 0.22,
        v: 0.46,
        scale: 1.05,
        wScale: 1.4,
        hScale: 1.35,
      );
      addEl(
        tool: 'pin',
        label: 'Kamar Tidur 1',
        u: 0.22,
        v: 0.46,
        roomKind: 'bedroom',
      );
      addEl(
        tool: 'room_rect',
        label: 'Ruang Tamu',
        u: 0.66,
        v: 0.48,
        scale: 1.2,
        wScale: 1.8,
        hScale: 1.5,
      );
      addEl(tool: 'sofa', label: 'Sofa', u: 0.62, v: 0.50, scale: 0.9);
      addEl(
        tool: 'pin',
        label: 'Ruang Tamu',
        u: 0.66,
        v: 0.48,
        roomKind: 'living',
      );
      addEl(tool: 'stairs_straight', label: 'Tangga', u: 0.84, v: 0.34, scale: 0.9);
      addEl(
        tool: 'pin',
        label: 'Tangga ke Lantai 2',
        u: 0.84,
        v: 0.34,
        roomKind: 'stairs',
      );
      addEl(tool: 'door_double', label: 'Pintu Utama', u: 0.72, v: 0.62, scale: 0.9);
      addEl(
        tool: 'room_rect',
        label: 'Carport',
        u: 0.24,
        v: 0.80,
        scale: 1.15,
        wScale: 1.5,
        hScale: 1.8,
      );
      addEl(
        tool: 'pin',
        label: 'Carport / Garasi',
        u: 0.24,
        v: 0.80,
        roomKind: 'garage',
      );
      addEl(
        tool: 'pin',
        label: 'Teras Depan',
        u: 0.70,
        v: 0.74,
        roomKind: 'balcony',
      );
    } else if (templateId == 'house_upper') {
      // Residential upper floor (Lantai 2+): stairs, family lounge, 3 bedrooms, bathroom, balcony.
      corridors.addAll([
        CorridorSegment(
          x1: footprint.widthM * 0.52,
          y1: footprint.lengthM * 0.20,
          x2: footprint.widthM * 0.52,
          y2: footprint.lengthM * 0.80,
        ),
        CorridorSegment(
          x1: footprint.widthM * 0.24,
          y1: footprint.lengthM * 0.48,
          x2: footprint.widthM * 0.82,
          y2: footprint.lengthM * 0.48,
        ),
      ]);
      addEl(
        tool: 'room_rect',
        label: 'Kamar Utama',
        u: 0.26,
        v: 0.22,
        scale: 1.15,
        wScale: 1.6,
        hScale: 1.4,
      );
      addEl(
        tool: 'pin',
        label: 'Kamar Tidur Utama',
        u: 0.26,
        v: 0.22,
        roomKind: 'bedroom',
      );
      addEl(
        tool: 'room_rect',
        label: 'Kamar Mandi Atas',
        u: 0.76,
        v: 0.18,
        scale: 1.0,
        wScale: 1.35,
        hScale: 1.1,
      );
      addEl(tool: 'toilet', label: 'KM', u: 0.76, v: 0.18, scale: 0.85);
      addEl(
        tool: 'pin',
        label: 'Kamar Mandi Atas',
        u: 0.76,
        v: 0.18,
        roomKind: 'toilet',
      );
      addEl(
        tool: 'room_rect',
        label: 'Kamar Tidur 2',
        u: 0.24,
        v: 0.58,
        scale: 1.1,
        wScale: 1.5,
        hScale: 1.35,
      );
      addEl(
        tool: 'pin',
        label: 'Kamar Tidur 2',
        u: 0.24,
        v: 0.58,
        roomKind: 'bedroom',
      );
      addEl(
        tool: 'room_rect',
        label: 'Ruang Keluarga',
        u: 0.62,
        v: 0.54,
        scale: 1.15,
        wScale: 1.5,
        hScale: 1.4,
      );
      addEl(tool: 'sofa', label: 'Sofa', u: 0.62, v: 0.56, scale: 0.9);
      addEl(
        tool: 'pin',
        label: 'Ruang Keluarga Atas',
        u: 0.62,
        v: 0.54,
        roomKind: 'living',
      );
      addEl(tool: 'stairs_straight', label: 'Tangga', u: 0.84, v: 0.40, scale: 0.9);
      addEl(
        tool: 'pin',
        label: 'Tangga',
        u: 0.84,
        v: 0.40,
        roomKind: 'stairs',
      );
      addEl(
        tool: 'room_rect',
        label: 'Balkon',
        u: 0.50,
        v: 0.86,
        scale: 1.1,
        wScale: 2.6,
        hScale: 0.9,
      );
      addEl(
        tool: 'pin',
        label: 'Balkon Depan',
        u: 0.50,
        v: 0.86,
        roomKind: 'balcony',
      );
    } else if (templateId == 'boarding_house') {
      // Multi-room boarding house (kost) with central hallway, stairs, and shared pantry/bathroom.
      corridors.add(
        CorridorSegment(
          x1: footprint.widthM * 0.5,
          y1: footprint.lengthM * 0.12,
          x2: footprint.widthM * 0.5,
          y2: footprint.lengthM * 0.88,
        ),
      );
      addEl(tool: 'stairs_straight', label: 'Tangga', u: 0.80, v: 0.14);
      addEl(tool: 'pin', label: 'Tangga Kost', u: 0.80, v: 0.14, roomKind: 'stairs');
      addEl(tool: 'kitchen', label: 'Dapur Bersama', u: 0.22, v: 0.14);
      addEl(
        tool: 'pin',
        label: 'Dapur Bersama',
        u: 0.22,
        v: 0.14,
        roomKind: 'kitchen',
      );
      var kNum = 1;
      for (final v in const [0.34, 0.58, 0.82]) {
        for (final side in const [0.22, 0.78]) {
          final label = 'Kamar ${floorBaseNum + kNum}';
          addEl(
            tool: 'room_rect',
            label: label,
            u: side,
            v: v,
            scale: 1.0,
            wScale: 1.35,
            hScale: 1.1,
          );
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
      // Large main auditorium / laboratory + prep wing + service core.
      corridors.add(
        CorridorSegment(
          x1: footprint.widthM * 0.5,
          y1: footprint.lengthM * 0.12,
          x2: footprint.widthM * 0.5,
          y2: footprint.lengthM * 0.88,
        ),
      );
      addEl(
        tool: 'room_rect',
        label: 'Ruang Utama',
        u: 0.36,
        v: 0.42,
        scale: 1.5,
        wScale: 2.2,
        hScale: 2.4,
      );
      addEl(
        tool: 'pin',
        label: '${spec.roomPrefix} ${floorBaseNum + 1}',
        u: 0.36,
        v: 0.42,
        roomKind: 'lab',
      );
      addEl(
        tool: 'whiteboard',
        label: 'Layar / Papan',
        u: 0.36,
        v: 0.16,
        scale: 1.2,
      );
      addEl(
        tool: 'room_rect',
        label: 'Ruang Persiapan',
        u: 0.78,
        v: 0.36,
        scale: 1.2,
        wScale: 1.4,
        hScale: 1.6,
      );
      addEl(
        tool: 'pin',
        label: 'Ruang Persiapan',
        u: 0.78,
        v: 0.36,
        roomKind: 'office',
      );
      addEl(tool: 'stairs_straight', label: 'Tangga', u: 0.80, v: 0.82);
      addEl(
        tool: 'pin',
        label: 'Tangga Utama',
        u: 0.80,
        v: 0.82,
        roomKind: 'stairs',
      );
      addEl(tool: 'lift_box', label: 'Lift', u: 0.58, v: 0.82);
      addEl(tool: 'pin', label: 'Lift', u: 0.58, v: 0.82, roomKind: 'lift');
      addEl(tool: 'toilet', label: 'Toilet', u: 0.22, v: 0.84);
      addEl(tool: 'pin', label: 'Toilet', u: 0.22, v: 0.84, roomKind: 'toilet');
      addEl(tool: 'exit_sign', label: 'Keluar darurat', u: 0.50, v: 0.92);
      addEl(tool: 'door_double', label: 'Pintu Utama', u: 0.50, v: 0.74);
    } else if (templateId == 'wing_l' || templateId == 'atrium_u') {
      // Multi-wing subdivision along outer edges that naturally conforms to L/U polygons.
      corridors.addAll([
        CorridorSegment(
          x1: footprint.widthM * 0.24,
          y1: footprint.lengthM * 0.14,
          x2: footprint.widthM * 0.24,
          y2: footprint.lengthM * 0.82,
        ),
        CorridorSegment(
          x1: footprint.widthM * 0.24,
          y1: footprint.lengthM * 0.82,
          x2: footprint.widthM * 0.86,
          y2: footprint.lengthM * 0.82,
        ),
        if (templateId == 'atrium_u')
          CorridorSegment(
            x1: footprint.widthM * 0.78,
            y1: footprint.lengthM * 0.14,
            x2: footprint.widthM * 0.78,
            y2: footprint.lengthM * 0.82,
          ),
      ]);

      var roomIdx = 1;
      // Left vertical wing
      for (final v in const [0.18, 0.42, 0.66]) {
        if (!footprint.isNonRectangular || footprint.containsUv(0.18, v)) {
          addEl(
            tool: 'room_rect',
            label: '${spec.roomPrefix} ${floorBaseNum + roomIdx}',
            u: 0.18,
            v: v,
            scale: 1.05,
            wScale: 1.25,
            hScale: 1.1,
          );
          addEl(
            tool: 'pin',
            label: '${spec.roomPrefix} ${floorBaseNum + roomIdx}',
            u: 0.18,
            v: v,
            roomKind: spec.defaultRoomKind,
          );
          roomIdx++;
        }
      }
      // Bottom horizontal wing
      for (final u in const [0.46, 0.76]) {
        if (!footprint.isNonRectangular || footprint.containsUv(u, 0.82)) {
          addEl(
            tool: 'room_rect',
            label: '${spec.roomPrefix} ${floorBaseNum + roomIdx}',
            u: u,
            v: 0.82,
            scale: 1.05,
            wScale: 1.3,
            hScale: 1.1,
          );
          addEl(
            tool: 'pin',
            label: '${spec.roomPrefix} ${floorBaseNum + roomIdx}',
            u: u,
            v: 0.82,
            roomKind: spec.defaultRoomKind,
          );
          roomIdx++;
        }
      }
      // Right vertical wing for U-shape
      if (templateId == 'atrium_u') {
        for (final v in const [0.18, 0.44]) {
          if (!footprint.isNonRectangular || footprint.containsUv(0.82, v)) {
            addEl(
              tool: 'room_rect',
              label: '${spec.roomPrefix} ${floorBaseNum + roomIdx}',
              u: 0.82,
              v: v,
              scale: 1.05,
              wScale: 1.25,
              hScale: 1.1,
            );
            addEl(
              tool: 'pin',
              label: '${spec.roomPrefix} ${floorBaseNum + roomIdx}',
              u: 0.82,
              v: v,
              roomKind: spec.defaultRoomKind,
            );
            roomIdx++;
          }
        }
      }
      // Corner vertical core (stairs + lift + toilet)
      addEl(
        tool: 'stairs_straight',
        label: 'Tangga',
        u: 0.22,
        v: 0.88,
        enforceInside: false,
      );
      addEl(
        tool: 'pin',
        label: 'Tangga Sudut',
        u: 0.22,
        v: 0.88,
        roomKind: 'stairs',
        enforceInside: false,
      );
      addEl(
        tool: 'toilet',
        label: 'Toilet',
        u: 0.34,
        v: 0.66,
        enforceInside: false,
      );
      addEl(
        tool: 'pin',
        label: 'Toilet',
        u: 0.34,
        v: 0.66,
        roomKind: 'toilet',
        enforceInside: false,
      );
      addEl(
        tool: 'lift_box',
        label: 'Lift',
        u: 0.34,
        v: 0.88,
        enforceInside: false,
      );
      addEl(
        tool: 'pin',
        label: 'Lift Utama',
        u: 0.34,
        v: 0.88,
        roomKind: 'lift',
        enforceInside: false,
      );
    } else {
      // Corridor straight (academic classrooms or lecturer office grid)
      // automatically oriented along the longer real-world axis of the building!
      final isOffice = templateId == 'office_grid';
      final bays = isOffice
          ? ((math.max(footprint.widthM, footprint.lengthM) / 6.5).round())
                .clamp(4, 6)
          : ((math.max(footprint.widthM, footprint.lengthM) / 10.0).round())
                .clamp(3, 5);

      if (verticalMajor) {
        corridors.add(
          CorridorSegment(
            x1: footprint.widthM * 0.5,
            y1: footprint.lengthM * 0.08,
            x2: footprint.widthM * 0.5,
            y2: footprint.lengthM * 0.92,
          ),
        );
        // Corridor visual spine
        addEl(
          tool: 'road',
          label: 'Koridor Utama',
          u: 0.5,
          v: 0.5,
          scale: 1.2,
          wScale: 4.5,
          hScale: 0.9,
          angle: 90,
          enforceInside: false,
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
        addEl(
          tool: 'road',
          label: 'Koridor Utama',
          u: 0.5,
          v: 0.5,
          scale: 1.2,
          wScale: 4.5,
          hScale: 0.9,
          angle: 0,
          enforceInside: false,
        );
      }

      // Service cores at both ends
      final coreTopLeft = verticalMajor ? (0.20, 0.10) : (0.10, 0.20);
      final coreTopRight = verticalMajor ? (0.80, 0.10) : (0.10, 0.80);
      final coreBotLeft = verticalMajor ? (0.20, 0.90) : (0.90, 0.20);
      final coreBotRight = verticalMajor ? (0.80, 0.90) : (0.90, 0.80);

      addEl(
        tool: 'toilet',
        label: 'Toilet',
        u: coreTopLeft.$1,
        v: coreTopLeft.$2,
      );
      addEl(
        tool: 'pin',
        label: 'Toilet',
        u: coreTopLeft.$1,
        v: coreTopLeft.$2,
        roomKind: 'toilet',
      );
      addEl(
        tool: 'stairs_straight',
        label: 'Tangga 1',
        u: coreTopRight.$1,
        v: coreTopRight.$2,
      );
      addEl(
        tool: 'pin',
        label: 'Tangga 1',
        u: coreTopRight.$1,
        v: coreTopRight.$2,
        roomKind: 'stairs',
      );
      addEl(
        tool: 'lift_box',
        label: 'Lift',
        u: coreBotLeft.$1,
        v: coreBotLeft.$2,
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
          tool: 'kitchen',
          label: 'Pantry',
          u: coreBotRight.$1,
          v: coreBotRight.$2,
        );
        addEl(
          tool: 'pin',
          label: 'Pantry',
          u: coreBotRight.$1,
          v: coreBotRight.$2,
          roomKind: 'canteen',
        );
      } else {
        addEl(
          tool: 'stairs_straight',
          label: 'Tangga 2',
          u: coreBotRight.$1,
          v: coreBotRight.$2,
        );
        addEl(
          tool: 'pin',
          label: 'Tangga 2',
          u: coreBotRight.$1,
          v: coreBotRight.$2,
          roomKind: 'stairs',
        );
      }

      // Rooms along left and right sides of the corridor spine
      var roomNum = 1;
      for (var i = 0; i < bays; i++) {
        final t = 0.22 + (0.56 * i / math.max(1, bays - 1));
        for (final side in const [0.22, 0.78]) {
          final u = verticalMajor ? side : t;
          final v = verticalMajor ? t : side;
          if (footprint.isNonRectangular && !footprint.containsUv(u, v)) {
            continue;
          }
          final label = '${spec.roomPrefix} ${floorBaseNum + roomNum}';
          addEl(
            tool: 'room_rect',
            label: label,
            u: u,
            v: v,
            scale: isOffice ? 0.88 : 1.05,
            wScale: verticalMajor ? 1.35 : 1.15,
            hScale: verticalMajor ? 1.05 : 1.35,
          );
          addEl(
            tool: 'door',
            label: 'Pintu',
            u: verticalMajor ? (side < 0.5 ? 0.39 : 0.61) : u,
            v: verticalMajor ? v : (side < 0.5 ? 0.39 : 0.61),
            scale: 0.75,
          );
          addEl(
            tool: 'pin',
            label: label,
            u: u,
            v: v,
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
