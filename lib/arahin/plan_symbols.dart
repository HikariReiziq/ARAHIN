import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

enum SymbolCategory {
  wall('Dinding', Icons.crop_square_rounded),
  opening('Pintu & Jendela', Icons.door_front_door_outlined),
  wet('Dapur & KM', Icons.wc_rounded),
  interior('Dalam Ruang', Icons.chair_outlined),
  road('Bentuk Jalan', Icons.add_road_rounded),
  traffic('Lalu Lintas', Icons.traffic_outlined),
  safety('Logo Penting', Icons.medical_services_outlined),
  sign('Plang', Icons.signpost_outlined),
  text('Teks', Icons.title_rounded),
  pin('Pin Ruang', Icons.location_on_rounded);

  const SymbolCategory(this.label, this.icon);
  final String label;
  final IconData icon;
}

class RoomKindSpec {
  const RoomKindSpec({
    required this.id,
    required this.label,
    required this.icon,
    required this.color,
  });

  final String id;
  final String label;
  final IconData icon;
  final Color color;
}

const roomKinds = <RoomKindSpec>[
  RoomKindSpec(
    id: 'classroom',
    label: 'Kelas',
    icon: Icons.meeting_room_outlined,
    color: Color(0xff185640),
  ),
  RoomKindSpec(
    id: 'lab',
    label: 'Lab',
    icon: Icons.science_outlined,
    color: Color(0xff1E60A8),
  ),
  RoomKindSpec(
    id: 'lift',
    label: 'Lift',
    icon: Icons.elevator_outlined,
    color: Color(0xff7C4D16),
  ),
  RoomKindSpec(
    id: 'stairs',
    label: 'Tangga',
    icon: Icons.stairs_outlined,
    color: Color(0xff4E635B),
  ),
  RoomKindSpec(
    id: 'toilet',
    label: 'Toilet',
    icon: Icons.wc_rounded,
    color: Color(0xff0F766E),
  ),
  RoomKindSpec(
    id: 'exit',
    label: 'Pintu / Darurat',
    icon: Icons.exit_to_app_rounded,
    color: Color(0xffC23B26),
  ),
  RoomKindSpec(
    id: 'office',
    label: 'Kantor',
    icon: Icons.business_center_outlined,
    color: Color(0xff475569),
  ),
  RoomKindSpec(
    id: 'canteen',
    label: 'Kantin',
    icon: Icons.local_cafe_outlined,
    color: Color(0xffB45309),
  ),
  RoomKindSpec(
    id: 'prayer',
    label: 'Musala',
    icon: Icons.mosque_outlined,
    color: Color(0xff1D6F52),
  ),
  RoomKindSpec(
    id: 'medical',
    label: 'P3K / Medis',
    icon: Icons.medical_services_outlined,
    color: Color(0xffBE123C),
  ),
  RoomKindSpec(
    id: 'checkpoint',
    label: 'Checkpoint',
    icon: Icons.place_outlined,
    color: Color(0xffAE3E15),
  ),
];

final Map<String, RoomKindSpec> roomKindsById = {
  for (final k in roomKinds) k.id: k,
};

RoomKindSpec roomKindSpec(String kind) =>
    roomKindsById[kind] ?? roomKindsById['checkpoint']!;

class PlanSymbolSpec {
  const PlanSymbolSpec({
    required this.id,
    required this.label,
    required this.category,
    required this.icon,
    this.widthFactor = 1.0,
    this.heightFactor = 1.0,
    this.badgeColor,
    this.vector = false,
  });

  final String id;
  final String label;
  final SymbolCategory category;
  final IconData icon;
  final double widthFactor;
  final double heightFactor;
  final Color? badgeColor;
  final bool vector;
}

const planSymbols = <PlanSymbolSpec>[
  // 1. Dinding & Struktur
  PlanSymbolSpec(
    id: 'wall',
    label: 'Dinding',
    category: SymbolCategory.wall,
    icon: Icons.horizontal_rule_rounded,
    widthFactor: 3.0,
    heightFactor: 0.34,
    vector: true,
  ),
  PlanSymbolSpec(
    id: 'room_rect',
    label: 'Ruang kotak',
    category: SymbolCategory.wall,
    icon: Icons.crop_square_rounded,
    widthFactor: 2.8,
    heightFactor: 2.1,
    vector: true,
  ),
  PlanSymbolSpec(
    id: 'room_l',
    label: 'Ruang L',
    category: SymbolCategory.wall,
    icon: Icons.turn_right_rounded,
    widthFactor: 2.6,
    heightFactor: 2.4,
    vector: true,
  ),
  PlanSymbolSpec(
    id: 'room_t',
    label: 'Ruang T',
    category: SymbolCategory.wall,
    icon: Icons.call_split_rounded,
    widthFactor: 2.8,
    heightFactor: 2.2,
    vector: true,
  ),
  PlanSymbolSpec(
    id: 'wall_partition',
    label: 'Partisi',
    category: SymbolCategory.wall,
    icon: Icons.more_horiz_rounded,
    widthFactor: 2.8,
    heightFactor: 0.25,
    vector: true,
  ),
  PlanSymbolSpec(
    id: 'pillar_square',
    label: 'Pilar kotak',
    category: SymbolCategory.wall,
    icon: Icons.square_outlined,
    widthFactor: 0.72,
    heightFactor: 0.72,
    vector: true,
  ),
  PlanSymbolSpec(
    id: 'pillar_round',
    label: 'Pilar bulat',
    category: SymbolCategory.wall,
    icon: Icons.circle_outlined,
    widthFactor: 0.72,
    heightFactor: 0.72,
    vector: true,
  ),
  PlanSymbolSpec(
    id: 'stairs_straight',
    label: 'Tangga',
    category: SymbolCategory.wall,
    icon: Icons.stairs_outlined,
    widthFactor: 2.0,
    heightFactor: 1.1,
    vector: true,
  ),
  PlanSymbolSpec(
    id: 'lift_box',
    label: 'Lift',
    category: SymbolCategory.wall,
    icon: Icons.elevator_outlined,
    widthFactor: 1.35,
    heightFactor: 1.35,
    vector: true,
  ),

  // 2. Pintu & Jendela
  PlanSymbolSpec(
    id: 'door',
    label: 'Pintu',
    category: SymbolCategory.opening,
    icon: Icons.door_front_door_outlined,
    widthFactor: 1.25,
    heightFactor: 1.25,
    vector: true,
  ),
  PlanSymbolSpec(
    id: 'door_double',
    label: 'Pintu ganda',
    category: SymbolCategory.opening,
    icon: Icons.meeting_room_outlined,
    widthFactor: 1.9,
    heightFactor: 1.15,
    vector: true,
  ),
  PlanSymbolSpec(
    id: 'door_sliding',
    label: 'Pintu geser',
    category: SymbolCategory.opening,
    icon: Icons.door_sliding_outlined,
    widthFactor: 1.9,
    heightFactor: 0.45,
    vector: true,
  ),
  PlanSymbolSpec(
    id: 'door_revolving',
    label: 'Pintu putar',
    category: SymbolCategory.opening,
    icon: Icons.motion_photos_on_outlined,
    widthFactor: 1.35,
    heightFactor: 1.35,
    vector: true,
  ),
  PlanSymbolSpec(
    id: 'window',
    label: 'Jendela',
    category: SymbolCategory.opening,
    icon: Icons.window_outlined,
    widthFactor: 2.0,
    heightFactor: 0.36,
    vector: true,
  ),
  PlanSymbolSpec(
    id: 'window_wide',
    label: 'Jendela lebar',
    category: SymbolCategory.opening,
    icon: Icons.view_column_outlined,
    widthFactor: 2.8,
    heightFactor: 0.36,
    vector: true,
  ),

  // 3. Dapur & Kamar Mandi
  PlanSymbolSpec(
    id: 'toilet',
    label: 'Toilet',
    category: SymbolCategory.wet,
    icon: Icons.wc_rounded,
    widthFactor: 1.0,
    heightFactor: 1.2,
    vector: true,
  ),
  PlanSymbolSpec(
    id: 'sink',
    label: 'Wastafel',
    category: SymbolCategory.wet,
    icon: Icons.wash_outlined,
    widthFactor: 1.1,
    heightFactor: 0.9,
    vector: true,
  ),
  PlanSymbolSpec(
    id: 'shower',
    label: 'Kamar mandi',
    category: SymbolCategory.wet,
    icon: Icons.shower_outlined,
    widthFactor: 1.3,
    heightFactor: 1.3,
    vector: true,
  ),
  PlanSymbolSpec(
    id: 'kitchen',
    label: 'Kompor / Dapur',
    category: SymbolCategory.wet,
    icon: Icons.kitchen_outlined,
    widthFactor: 1.4,
    heightFactor: 1.0,
    vector: true,
  ),
  PlanSymbolSpec(
    id: 'fridge',
    label: 'Kulkas',
    category: SymbolCategory.wet,
    icon: Icons.kitchen_rounded,
    widthFactor: 1.0,
    heightFactor: 1.0,
    vector: true,
  ),
  PlanSymbolSpec(
    id: 'trash',
    label: 'Tempat sampah',
    category: SymbolCategory.wet,
    icon: Icons.delete_outline_rounded,
    widthFactor: 0.85,
    heightFactor: 0.85,
    badgeColor: Color(0xff52665E),
  ),

  // 4. Dalam Ruangan & Furnitur
  PlanSymbolSpec(
    id: 'furniture',
    label: 'Meja',
    category: SymbolCategory.interior,
    icon: Icons.table_restaurant_outlined,
    widthFactor: 1.6,
    heightFactor: 1.05,
    vector: true,
  ),
  PlanSymbolSpec(
    id: 'meeting_table',
    label: 'Meja rapat',
    category: SymbolCategory.interior,
    icon: Icons.workspaces_outline,
    widthFactor: 2.2,
    heightFactor: 1.3,
    vector: true,
  ),
  PlanSymbolSpec(
    id: 'chair',
    label: 'Kursi',
    category: SymbolCategory.interior,
    icon: Icons.chair_alt_outlined,
    widthFactor: 0.85,
    heightFactor: 0.85,
    vector: true,
  ),
  PlanSymbolSpec(
    id: 'sofa',
    label: 'Sofa',
    category: SymbolCategory.interior,
    icon: Icons.weekend_outlined,
    widthFactor: 1.9,
    heightFactor: 0.95,
    vector: true,
  ),
  PlanSymbolSpec(
    id: 'cabinet',
    label: 'Lemari / Rak',
    category: SymbolCategory.interior,
    icon: Icons.shelves,
    widthFactor: 1.7,
    heightFactor: 0.65,
    vector: true,
  ),
  PlanSymbolSpec(
    id: 'whiteboard',
    label: 'Papan tulis',
    category: SymbolCategory.interior,
    icon: Icons.art_track_outlined,
    widthFactor: 2.1,
    heightFactor: 0.35,
    vector: true,
  ),
  PlanSymbolSpec(
    id: 'ac_unit',
    label: 'AC',
    category: SymbolCategory.interior,
    icon: Icons.ac_unit_rounded,
    widthFactor: 1.2,
    heightFactor: 0.5,
    badgeColor: Color(0xff1E60A8),
  ),
  PlanSymbolSpec(
    id: 'plant',
    label: 'Tanaman',
    category: SymbolCategory.interior,
    icon: Icons.park_outlined,
    widthFactor: 0.95,
    heightFactor: 0.95,
    badgeColor: Color(0xff2E7D4F),
  ),

  // 5. Bentuk Jalan
  PlanSymbolSpec(
    id: 'road',
    label: 'Jalan lurus',
    category: SymbolCategory.road,
    icon: Icons.add_road_rounded,
    widthFactor: 3.0,
    heightFactor: 0.72,
    vector: true,
  ),
  PlanSymbolSpec(
    id: 'road_turn',
    label: 'Tikungan L',
    category: SymbolCategory.road,
    icon: Icons.turn_left_rounded,
    widthFactor: 2.1,
    heightFactor: 2.1,
    vector: true,
  ),
  PlanSymbolSpec(
    id: 'road_t',
    label: 'Pertigaan T',
    category: SymbolCategory.road,
    icon: Icons.fork_right_rounded,
    widthFactor: 2.4,
    heightFactor: 2.0,
    vector: true,
  ),
  PlanSymbolSpec(
    id: 'road_cross',
    label: 'Perempatan',
    category: SymbolCategory.road,
    icon: Icons.add_rounded,
    widthFactor: 2.2,
    heightFactor: 2.2,
    vector: true,
  ),
  PlanSymbolSpec(
    id: 'zebra_cross',
    label: 'Penyeberangan',
    category: SymbolCategory.road,
    icon: Icons.dehaze_rounded,
    widthFactor: 1.6,
    heightFactor: 1.0,
    vector: true,
  ),

  // 6. Bentuk Lalu Lintas
  PlanSymbolSpec(
    id: 'traffic',
    label: 'Lampu lalu lintas',
    category: SymbolCategory.traffic,
    icon: Icons.traffic_outlined,
    badgeColor: Color(0xffB45309),
  ),
  PlanSymbolSpec(
    id: 'traffic_stop',
    label: 'Berhenti (STOP)',
    category: SymbolCategory.traffic,
    icon: Icons.pan_tool_outlined,
    badgeColor: Color(0xffC23B26),
  ),
  PlanSymbolSpec(
    id: 'traffic_parking',
    label: 'Parkir (P)',
    category: SymbolCategory.traffic,
    icon: Icons.local_parking_rounded,
    badgeColor: Color(0xff1E60A8),
  ),
  PlanSymbolSpec(
    id: 'traffic_arrow',
    label: 'Panah arah',
    category: SymbolCategory.traffic,
    icon: Icons.arrow_forward_rounded,
    widthFactor: 1.5,
    heightFactor: 0.75,
    vector: true,
  ),
  PlanSymbolSpec(
    id: 'traffic_no_entry',
    label: 'Dilarang masuk',
    category: SymbolCategory.traffic,
    icon: Icons.do_not_disturb_on_outlined,
    badgeColor: Color(0xffC23B26),
  ),
  PlanSymbolSpec(
    id: 'traffic_bike',
    label: 'Jalur sepeda',
    category: SymbolCategory.traffic,
    icon: Icons.directions_bike_rounded,
    badgeColor: Color(0xff185640),
  ),

  // 7. Logo Penting & Keselamatan
  PlanSymbolSpec(
    id: 'medical',
    label: 'P3K / Medis',
    category: SymbolCategory.safety,
    icon: Icons.medical_services_outlined,
    badgeColor: Color(0xffBE123C),
  ),
  PlanSymbolSpec(
    id: 'fire_ext',
    label: 'APAR / Pemadam',
    category: SymbolCategory.safety,
    icon: Icons.fire_extinguisher_outlined,
    badgeColor: Color(0xffC23B26),
  ),
  PlanSymbolSpec(
    id: 'exit_sign',
    label: 'Keluar darurat',
    category: SymbolCategory.safety,
    icon: Icons.exit_to_app_rounded,
    badgeColor: Color(0xff185640),
  ),
  PlanSymbolSpec(
    id: 'assembly_point',
    label: 'Titik kumpul',
    category: SymbolCategory.safety,
    icon: Icons.groups_outlined,
    badgeColor: Color(0xff15803D),
  ),
  PlanSymbolSpec(
    id: 'info_point',
    label: 'Informasi',
    category: SymbolCategory.safety,
    icon: Icons.info_outline_rounded,
    badgeColor: Color(0xff1E60A8),
  ),
  PlanSymbolSpec(
    id: 'accessible',
    label: 'Disabilitas',
    category: SymbolCategory.safety,
    icon: Icons.accessible_rounded,
    badgeColor: Color(0xff1E60A8),
  ),
  PlanSymbolSpec(
    id: 'wifi_zone',
    label: 'Wi-Fi',
    category: SymbolCategory.safety,
    icon: Icons.wifi_rounded,
    badgeColor: Color(0xff0F766E),
  ),

  // 8. Plang & Penanda Kampus
  PlanSymbolSpec(
    id: 'sign',
    label: 'Plang arah',
    category: SymbolCategory.sign,
    icon: Icons.signpost_outlined,
    badgeColor: Color(0xff185640),
  ),
  PlanSymbolSpec(
    id: 'plang_building',
    label: 'Gedung',
    category: SymbolCategory.sign,
    icon: Icons.apartment_rounded,
    badgeColor: Color(0xff334155),
  ),
  PlanSymbolSpec(
    id: 'plang_park',
    label: 'Taman',
    category: SymbolCategory.sign,
    icon: Icons.nature_people_outlined,
    badgeColor: Color(0xff2E7D4F),
  ),
  PlanSymbolSpec(
    id: 'plang_library',
    label: 'Perpustakaan',
    category: SymbolCategory.sign,
    icon: Icons.local_library_outlined,
    badgeColor: Color(0xff7C4D16),
  ),
  PlanSymbolSpec(
    id: 'plang_mosque',
    label: 'Musala / Masjid',
    category: SymbolCategory.sign,
    icon: Icons.mosque_outlined,
    badgeColor: Color(0xff1D6F52),
  ),
  PlanSymbolSpec(
    id: 'plang_canteen',
    label: 'Kantin / Kafe',
    category: SymbolCategory.sign,
    icon: Icons.local_cafe_outlined,
    badgeColor: Color(0xffB45309),
  ),
  PlanSymbolSpec(
    id: 'plang_north',
    label: 'Arah Utara',
    category: SymbolCategory.sign,
    icon: Icons.explore_outlined,
    badgeColor: Color(0xff132A22),
  ),

  // 9. Teks
  PlanSymbolSpec(
    id: 'text',
    label: 'Teks label',
    category: SymbolCategory.text,
    icon: Icons.title_rounded,
  ),

  // 10. Pin Ruangan / Checkpoint
  PlanSymbolSpec(
    id: 'pin',
    label: 'Pin ruangan',
    category: SymbolCategory.pin,
    icon: Icons.location_on_rounded,
    badgeColor: Color(0xffAE3E15),
  ),
];

final Map<String, PlanSymbolSpec> planSymbolsById = {
  for (final s in planSymbols) s.id: s,
};

List<PlanSymbolSpec> symbolsForCategory(SymbolCategory category) =>
    planSymbols.where((s) => s.category == category).toList(growable: false);

/// Renders any floor plan symbol on the editor canvas or preview thumbnail.
class FloorSymbolWidget extends StatelessWidget {
  const FloorSymbolWidget({
    super.key,
    required this.tool,
    required this.baseSize,
    this.label = '',
    this.roomKind = 'checkpoint',
    this.wScale = 1.0,
    this.hScale = 1.0,
  });

  final String tool;
  final double baseSize;
  final String label;
  final String roomKind;
  final double wScale;
  final double hScale;

  @override
  Widget build(BuildContext context) {
    if (tool == 'text') {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        decoration: BoxDecoration(
          color: const Color(0xEBFFFFFF),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label.isEmpty ? 'Teks' : label,
          style: TextStyle(
            fontSize: (baseSize * 0.56).clamp(9.0, 42.0),
            fontWeight: FontWeight.w700,
            color: const Color(0xff132A22),
          ),
        ),
      );
    }
    if (tool == 'pin') {
      final spec = roomKindSpec(roomKind);
      final fontSize = (baseSize * 0.44).clamp(9.0, 22.0);
      return Container(
        padding: EdgeInsets.symmetric(
          horizontal: (baseSize * 0.24).clamp(6.0, 14.0),
          vertical: (baseSize * 0.14).clamp(3.0, 8.0),
        ),
        decoration: BoxDecoration(
          color: spec.color,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: Colors.white, width: 1.6),
          boxShadow: const [
            BoxShadow(
              color: Color(0x2E000000),
              blurRadius: 4,
              offset: Offset(0, 1.5),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              spec.icon,
              size: (baseSize * 0.52).clamp(11.0, 24.0),
              color: Colors.white,
            ),
            if (label.isNotEmpty) ...[
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: fontSize,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ],
        ),
      );
    }

    final spec = planSymbolsById[tool];
    if (spec != null && spec.vector) {
      final w = (baseSize * spec.widthFactor * wScale).clamp(14.0, 320.0);
      final h = (baseSize * spec.heightFactor * hScale).clamp(8.0, 260.0);
      return SizedBox(
        width: w,
        height: h,
        child: CustomPaint(painter: _FloorVectorPainter(tool: spec.id)),
      );
    }

    final color = spec?.badgeColor ?? const Color(0xff185640);
    final box = (baseSize * 1.05).clamp(18.0, 96.0);
    return Container(
      width: box,
      height: box,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular((box * 0.26).clamp(5.0, 16.0)),
        border: Border.all(color: Colors.white, width: 1.4),
      ),
      alignment: Alignment.center,
      child: Icon(
        spec?.icon ?? Icons.category_outlined,
        size: box * 0.62,
        color: Colors.white,
      ),
    );
  }
}

class _FloorVectorPainter extends CustomPainter {
  const _FloorVectorPainter({required this.tool});

  final String tool;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final wallStroke = (math.min(w, h) * 0.12).clamp(2.2, 6.0);
    final linePaint = Paint()
      ..color = const Color(0xff1B342E)
      ..style = PaintingStyle.stroke
      ..strokeWidth = (math.min(w, h) * 0.08).clamp(1.5, 3.4)
      ..strokeCap = StrokeCap.square
      ..strokeJoin = StrokeJoin.miter;
    final fillWall = Paint()
      ..color = const Color(0xff223D36)
      ..style = PaintingStyle.fill;
    final roomFill = Paint()
      ..color = const Color(0xffF6F3EC)
      ..style = PaintingStyle.fill;
    final accentFill = Paint()
      ..color = const Color(0xffCFE5D9)
      ..style = PaintingStyle.fill;

    switch (tool) {
      case 'wall':
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(0, h * 0.2, w, h * 0.6),
            const Radius.circular(1.5),
          ),
          fillWall,
        );
      case 'wall_partition':
        final y = h * 0.5;
        final dash = (w / 10).clamp(4.0, 10.0);
        for (double x = 0; x < w; x += dash * 1.6) {
          canvas.drawLine(
            Offset(x, y),
            Offset(math.min(x + dash, w), y),
            linePaint..strokeWidth = 2.4,
          );
        }
      case 'room_rect':
        final r = Rect.fromLTWH(
          wallStroke / 2,
          wallStroke / 2,
          w - wallStroke,
          h - wallStroke,
        );
        canvas.drawRect(r, roomFill);
        canvas.drawRect(r, linePaint..strokeWidth = wallStroke);
      case 'room_l':
        final path = Path()
          ..moveTo(wallStroke / 2, wallStroke / 2)
          ..lineTo(w * 0.52, wallStroke / 2)
          ..lineTo(w * 0.52, h * 0.52)
          ..lineTo(w - wallStroke / 2, h * 0.52)
          ..lineTo(w - wallStroke / 2, h - wallStroke / 2)
          ..lineTo(wallStroke / 2, h - wallStroke / 2)
          ..close();
        canvas.drawPath(path, roomFill);
        canvas.drawPath(path, linePaint..strokeWidth = wallStroke);
      case 'room_t':
        final path = Path()
          ..moveTo(wallStroke / 2, wallStroke / 2)
          ..lineTo(w - wallStroke / 2, wallStroke / 2)
          ..lineTo(w - wallStroke / 2, h * 0.48)
          ..lineTo(w * 0.7, h * 0.48)
          ..lineTo(w * 0.7, h - wallStroke / 2)
          ..lineTo(w * 0.3, h - wallStroke / 2)
          ..lineTo(w * 0.3, h * 0.48)
          ..lineTo(wallStroke / 2, h * 0.48)
          ..close();
        canvas.drawPath(path, roomFill);
        canvas.drawPath(path, linePaint..strokeWidth = wallStroke);
      case 'pillar_square':
        canvas.drawRect(Rect.fromLTWH(1, 1, w - 2, h - 2), fillWall);
      case 'pillar_round':
        canvas.drawCircle(Offset(w / 2, h / 2), math.min(w, h) * 0.44, fillWall);
      case 'stairs_straight':
        final rect = Rect.fromLTWH(1, 1, w - 2, h - 2);
        canvas.drawRect(rect, roomFill);
        canvas.drawRect(rect, linePaint);
        const steps = 6;
        for (var i = 1; i < steps; i++) {
          final x = w * i / steps;
          canvas.drawLine(Offset(x, 1), Offset(x, h - 1), linePaint);
        }
        canvas.drawLine(
          Offset(w * 0.16, h * 0.5),
          Offset(w * 0.84, h * 0.5),
          linePaint..color = const Color(0xff185640),
        );
        canvas.drawLine(
          Offset(w * 0.72, h * 0.3),
          Offset(w * 0.84, h * 0.5),
          linePaint,
        );
        canvas.drawLine(
          Offset(w * 0.72, h * 0.7),
          Offset(w * 0.84, h * 0.5),
          linePaint,
        );
      case 'lift_box':
        final rect = Rect.fromLTWH(1.5, 1.5, w - 3, h - 3);
        canvas.drawRect(rect, accentFill);
        canvas.drawRect(rect, linePaint..strokeWidth = 2.2);
        canvas.drawLine(Offset(2, 2), Offset(w - 2, h - 2), linePaint);
        canvas.drawLine(Offset(w - 2, 2), Offset(2, h - 2), linePaint);
      case 'door':
        final radius = math.min(w, h) * 0.85;
        canvas.drawLine(
          Offset(2, h - 2),
          Offset(2, h - 2 - radius),
          linePaint..strokeWidth = 2.6,
        );
        canvas.drawArc(
          Rect.fromCircle(center: Offset(2, h - 2), radius: radius),
          -math.pi / 2,
          math.pi / 2,
          false,
          linePaint
            ..strokeWidth = 1.6
            ..color = const Color(0xff185640),
        );
      case 'door_double':
        final r = math.min(w * 0.45, h * 0.82);
        canvas.drawLine(
          Offset(2, h - 2),
          Offset(2, h - 2 - r),
          linePaint..strokeWidth = 2.2,
        );
        canvas.drawLine(
          Offset(w - 2, h - 2),
          Offset(w - 2, h - 2 - r),
          linePaint,
        );
        final arcPaint = linePaint
          ..strokeWidth = 1.5
          ..color = const Color(0xff185640);
        canvas.drawArc(
          Rect.fromCircle(center: Offset(2, h - 2), radius: r),
          -math.pi / 2,
          math.pi / 2,
          false,
          arcPaint,
        );
        canvas.drawArc(
          Rect.fromCircle(center: Offset(w - 2, h - 2), radius: r),
          -math.pi,
          math.pi / 2,
          false,
          arcPaint,
        );
      case 'door_sliding':
        canvas.drawLine(
          Offset(2, h * 0.32),
          Offset(w * 0.62, h * 0.32),
          linePaint..strokeWidth = 2.4,
        );
        canvas.drawLine(
          Offset(w * 0.38, h * 0.68),
          Offset(w - 2, h * 0.68),
          linePaint,
        );
      case 'door_revolving':
        final c = Offset(w / 2, h / 2);
        final r = math.min(w, h) * 0.44;
        canvas.drawCircle(c, r, roomFill);
        canvas.drawCircle(c, r, linePaint);
        canvas.drawLine(Offset(c.dx - r * 0.7, c.dy - r * 0.7), Offset(c.dx + r * 0.7, c.dy + r * 0.7), linePaint);
        canvas.drawLine(Offset(c.dx + r * 0.7, c.dy - r * 0.7), Offset(c.dx - r * 0.7, c.dy + r * 0.7), linePaint);
      case 'window':
      case 'window_wide':
        final rect = Rect.fromLTWH(1, h * 0.18, w - 2, h * 0.64);
        canvas.drawRect(rect, Paint()..color = const Color(0xffCFE8F8));
        canvas.drawRect(rect, linePaint..strokeWidth = 1.6);
        canvas.drawLine(Offset(1, h * 0.5), Offset(w - 1, h * 0.5), linePaint);
      case 'toilet':
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(w * 0.16, 1, w * 0.68, h * 0.3),
            const Radius.circular(3),
          ),
          roomFill,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(w * 0.16, 1, w * 0.68, h * 0.3),
            const Radius.circular(3),
          ),
          linePaint,
        );
        canvas.drawOval(
          Rect.fromLTWH(w * 0.2, h * 0.32, w * 0.6, h * 0.64),
          roomFill,
        );
        canvas.drawOval(
          Rect.fromLTWH(w * 0.2, h * 0.32, w * 0.6, h * 0.64),
          linePaint,
        );
      case 'sink':
        final outer = RRect.fromRectAndRadius(
          Rect.fromLTWH(1, 1, w - 2, h - 2),
          const Radius.circular(5),
        );
        canvas.drawRRect(outer, roomFill);
        canvas.drawRRect(outer, linePaint);
        canvas.drawOval(
          Rect.fromLTWH(w * 0.18, h * 0.2, w * 0.64, h * 0.6),
          linePaint,
        );
      case 'shower':
        final rect = Rect.fromLTWH(1, 1, w - 2, h - 2);
        canvas.drawRect(rect, roomFill);
        canvas.drawRect(rect, linePaint);
        canvas.drawCircle(Offset(w * 0.28, h * 0.28), math.min(w, h) * 0.12, linePaint);
        canvas.drawLine(Offset(w * 0.38, h * 0.38), Offset(w * 0.78, h * 0.78), linePaint);
      case 'kitchen':
        final rect = Rect.fromLTWH(1, 1, w - 2, h - 2);
        canvas.drawRect(rect, roomFill);
        canvas.drawRect(rect, linePaint);
        final r = math.min(w, h) * 0.17;
        for (final pos in [
          Offset(w * 0.3, h * 0.34),
          Offset(w * 0.7, h * 0.34),
          Offset(w * 0.3, h * 0.68),
          Offset(w * 0.7, h * 0.68),
        ]) {
          canvas.drawCircle(pos, r, linePaint);
        }
      case 'fridge':
        final rect = Rect.fromLTWH(1, 1, w - 2, h - 2);
        canvas.drawRect(rect, roomFill);
        canvas.drawRect(rect, linePaint);
        canvas.drawLine(Offset(1, h * 0.38), Offset(w - 1, h * 0.38), linePaint);
      case 'furniture':
        final rect = RRect.fromRectAndRadius(
          Rect.fromLTWH(1, 1, w - 2, h - 2),
          const Radius.circular(4),
        );
        canvas.drawRRect(rect, Paint()..color = const Color(0xffEFE5D5));
        canvas.drawRRect(rect, linePaint);
      case 'meeting_table':
        final r = RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.14, h * 0.16, w * 0.72, h * 0.68),
          Radius.circular(h * 0.34),
        );
        canvas.drawRRect(r, Paint()..color = const Color(0xffEFE5D5));
        canvas.drawRRect(r, linePaint);
        for (final x in [0.28, 0.5, 0.72]) {
          canvas.drawCircle(Offset(w * x, h * 0.08), 3, fillWall);
          canvas.drawCircle(Offset(w * x, h * 0.92), 3, fillWall);
        }
      case 'chair':
        final r = RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.15, h * 0.2, w * 0.7, h * 0.65),
          const Radius.circular(4),
        );
        canvas.drawRRect(r, Paint()..color = const Color(0xffEFE5D5));
        canvas.drawRRect(r, linePaint);
        canvas.drawLine(
          Offset(w * 0.18, h * 0.15),
          Offset(w * 0.82, h * 0.15),
          linePaint..strokeWidth = 3,
        );
      case 'sofa':
        final base = RRect.fromRectAndRadius(
          Rect.fromLTWH(1, h * 0.15, w - 2, h * 0.8),
          const Radius.circular(6),
        );
        canvas.drawRRect(base, Paint()..color = const Color(0xffE5EADF));
        canvas.drawRRect(base, linePaint);
        canvas.drawLine(Offset(w * 0.35, h * 0.35), Offset(w * 0.35, h * 0.95), linePaint);
        canvas.drawLine(Offset(w * 0.65, h * 0.35), Offset(w * 0.65, h * 0.95), linePaint);
        canvas.drawRect(Rect.fromLTWH(1, h * 0.15, w - 2, h * 0.22), linePaint);
      case 'cabinet':
        final rect = Rect.fromLTWH(1, 1, w - 2, h - 2);
        canvas.drawRect(rect, Paint()..color = const Color(0xffEFE5D5));
        canvas.drawRect(rect, linePaint);
        canvas.drawLine(Offset(1, 1), Offset(w - 1, h - 1), linePaint);
      case 'whiteboard':
        final rect = Rect.fromLTWH(1, h * 0.2, w - 2, h * 0.6);
        canvas.drawRect(rect, Paint()..color = Colors.white);
        canvas.drawRect(rect, linePaint..strokeWidth = 2.2);
      case 'road':
        canvas.drawRect(
          Rect.fromLTWH(0, h * 0.08, w, h * 0.84),
          Paint()..color = const Color(0xffCBD5E1),
        );
        final dashPaint = Paint()
          ..color = Colors.white
          ..strokeWidth = 2;
        for (double x = 4; x < w - 4; x += 14) {
          canvas.drawLine(Offset(x, h * 0.5), Offset(math.min(x + 7, w - 4), h * 0.5), dashPaint);
        }
      case 'road_turn':
        final roadPaint = Paint()..color = const Color(0xffCBD5E1);
        canvas.drawRect(Rect.fromLTWH(0, h * 0.25, w * 0.75, h * 0.5), roadPaint);
        canvas.drawRect(Rect.fromLTWH(w * 0.25, h * 0.25, w * 0.5, h * 0.75), roadPaint);
      case 'road_t':
        final roadPaint = Paint()..color = const Color(0xffCBD5E1);
        canvas.drawRect(Rect.fromLTWH(0, h * 0.15, w, h * 0.45), roadPaint);
        canvas.drawRect(Rect.fromLTWH(w * 0.28, h * 0.15, w * 0.44, h * 0.85), roadPaint);
      case 'road_cross':
        final roadPaint = Paint()..color = const Color(0xffCBD5E1);
        canvas.drawRect(Rect.fromLTWH(0, h * 0.28, w, h * 0.44), roadPaint);
        canvas.drawRect(Rect.fromLTWH(w * 0.28, 0, w * 0.44, h), roadPaint);
      case 'zebra_cross':
        canvas.drawRect(
          Rect.fromLTWH(0, 0, w, h),
          Paint()..color = const Color(0xff94A3B8),
        );
        final stripe = Paint()..color = Colors.white;
        const stripes = 5;
        for (var i = 0; i < stripes; i++) {
          final y = h * (i + 0.18) / stripes;
          canvas.drawRect(Rect.fromLTWH(3, y, w - 6, h * 0.11), stripe);
        }
      case 'traffic_arrow':
        final p = Paint()
          ..color = const Color(0xff185640)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
        canvas.drawLine(Offset(4, h * 0.5), Offset(w - 6, h * 0.5), p);
        canvas.drawLine(Offset(w * 0.65, h * 0.2), Offset(w - 6, h * 0.5), p);
        canvas.drawLine(Offset(w * 0.65, h * 0.8), Offset(w - 6, h * 0.5), p);
      default:
        canvas.drawRect(Rect.fromLTWH(1, 1, w - 2, h - 2), linePaint);
    }
  }

  @override
  bool shouldRepaint(_FloorVectorPainter oldDelegate) =>
      oldDelegate.tool != tool;
}
