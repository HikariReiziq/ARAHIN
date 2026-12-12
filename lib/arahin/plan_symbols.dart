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
    label: 'Dosen / Kantor',
    icon: Icons.business_center_outlined,
    color: Color(0xff475569),
  ),
  RoomKindSpec(
    id: 'canteen',
    label: 'Pantry / Kantin',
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
    id: 'bedroom',
    label: 'Kamar Tidur',
    icon: Icons.bed_outlined,
    color: Color(0xff2B5F4B),
  ),
  RoomKindSpec(
    id: 'living',
    label: 'Ruang Tamu',
    icon: Icons.weekend_outlined,
    color: Color(0xff6B4F3B),
  ),
  RoomKindSpec(
    id: 'kitchen',
    label: 'Dapur / Makan',
    icon: Icons.kitchen_outlined,
    color: Color(0xffB45309),
  ),
  RoomKindSpec(
    id: 'garage',
    label: 'Carport / Garasi',
    icon: Icons.directions_car_outlined,
    color: Color(0xff475569),
  ),
  RoomKindSpec(
    id: 'balcony',
    label: 'Balkon / Teras',
    icon: Icons.balcony_outlined,
    color: Color(0xff0E7490),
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
    this.surfaceColor,
    this.iconAsset,
    this.vector = false,
    this.resizableAxes = false,
  });

  final String id;
  final String label;
  final SymbolCategory category;
  final IconData icon;
  final double widthFactor;
  final double heightFactor;
  final Color? badgeColor;
  final Color? surfaceColor;
  final String? iconAsset;
  final bool vector;
  final bool resizableAxes;
}

const planSymbols = <PlanSymbolSpec>[
  // 1. Dinding & Struktur
  PlanSymbolSpec(
    id: 'wall',
    label: 'Dinding',
    category: SymbolCategory.wall,
    icon: Icons.horizontal_rule_rounded,
    widthFactor: 3.2,
    heightFactor: 0.34,
    vector: true,
    resizableAxes: true,
  ),
  PlanSymbolSpec(
    id: 'room_rect',
    label: 'Ruang kotak',
    category: SymbolCategory.wall,
    icon: Icons.crop_square_rounded,
    widthFactor: 2.8,
    heightFactor: 2.1,
    vector: true,
    resizableAxes: true,
  ),
  PlanSymbolSpec(
    id: 'room_l',
    label: 'Ruang L',
    category: SymbolCategory.wall,
    icon: Icons.turn_right_rounded,
    widthFactor: 2.6,
    heightFactor: 2.4,
    vector: true,
    resizableAxes: true,
  ),
  PlanSymbolSpec(
    id: 'room_t',
    label: 'Ruang T',
    category: SymbolCategory.wall,
    icon: Icons.call_split_rounded,
    widthFactor: 2.8,
    heightFactor: 2.2,
    vector: true,
    resizableAxes: true,
  ),
  PlanSymbolSpec(
    id: 'wall_partition',
    label: 'Partisi',
    category: SymbolCategory.wall,
    icon: Icons.more_horiz_rounded,
    widthFactor: 3.0,
    heightFactor: 0.25,
    vector: true,
    resizableAxes: true,
  ),
  PlanSymbolSpec(
    id: 'pillar_square',
    label: 'Pilar kotak',
    category: SymbolCategory.wall,
    icon: Icons.square_outlined,
    widthFactor: 0.72,
    heightFactor: 0.72,
    vector: true,
    resizableAxes: true,
  ),
  PlanSymbolSpec(
    id: 'pillar_round',
    label: 'Pilar bulat',
    category: SymbolCategory.wall,
    icon: Icons.circle_outlined,
    widthFactor: 0.72,
    heightFactor: 0.72,
    vector: true,
    resizableAxes: true,
  ),
  PlanSymbolSpec(
    id: 'stairs_straight',
    label: 'Tangga',
    category: SymbolCategory.wall,
    icon: Icons.stairs_outlined,
    widthFactor: 2.0,
    heightFactor: 1.25,
    surfaceColor: Color(0xffEEE8D7),
    iconAsset: 'assets/arahin/symbols/stairs_straight.png',
    resizableAxes: true,
  ),
  PlanSymbolSpec(
    id: 'lift_box',
    label: 'Lift',
    category: SymbolCategory.wall,
    icon: Icons.elevator_outlined,
    widthFactor: 1.45,
    heightFactor: 1.45,
    surfaceColor: Color(0xffF1E4BF),
    iconAsset: 'assets/arahin/symbols/lift_box.png',
    resizableAxes: true,
  ),

  // 2. Pintu & Jendela (eksternal SVG)
  PlanSymbolSpec(
    id: 'door',
    label: 'Pintu',
    category: SymbolCategory.opening,
    icon: Icons.door_front_door_outlined,
    widthFactor: 1.2,
    heightFactor: 1.2,
    surfaceColor: Color(0xffF7F6EE),
    iconAsset: 'assets/arahin/symbols/door.png',
    resizableAxes: true,
  ),
  PlanSymbolSpec(
    id: 'door_double',
    label: 'Pintu ganda',
    category: SymbolCategory.opening,
    icon: Icons.meeting_room_outlined,
    widthFactor: 1.55,
    heightFactor: 1.15,
    surfaceColor: Color(0xffF7F6EE),
    iconAsset: 'assets/arahin/symbols/door_double.png',
    resizableAxes: true,
  ),
  PlanSymbolSpec(
    id: 'door_sliding',
    label: 'Pintu geser',
    category: SymbolCategory.opening,
    icon: Icons.door_sliding_outlined,
    widthFactor: 1.6,
    heightFactor: 1.0,
    surfaceColor: Color(0xffF7F6EE),
    iconAsset: 'assets/arahin/symbols/door_sliding.png',
    resizableAxes: true,
  ),
  PlanSymbolSpec(
    id: 'door_revolving',
    label: 'Pintu putar',
    category: SymbolCategory.opening,
    icon: Icons.motion_photos_on_outlined,
    widthFactor: 1.3,
    heightFactor: 1.3,
    surfaceColor: Color(0xffF7F6EE),
    iconAsset: 'assets/arahin/symbols/door_revolving.png',
  ),
  PlanSymbolSpec(
    id: 'window',
    label: 'Jendela',
    category: SymbolCategory.opening,
    icon: Icons.window_outlined,
    widthFactor: 1.45,
    heightFactor: 0.9,
    surfaceColor: Color(0xffE8F1FA),
    iconAsset: 'assets/arahin/symbols/window.png',
    resizableAxes: true,
  ),
  PlanSymbolSpec(
    id: 'window_wide',
    label: 'Jendela lebar',
    category: SymbolCategory.opening,
    icon: Icons.view_column_outlined,
    widthFactor: 1.9,
    heightFactor: 0.9,
    surfaceColor: Color(0xffE8F1FA),
    iconAsset: 'assets/arahin/symbols/window_wide.png',
    resizableAxes: true,
  ),

  // 3. Dapur & Kamar Mandi (eksternal SVG)
  PlanSymbolSpec(
    id: 'toilet',
    label: 'Toilet',
    category: SymbolCategory.wet,
    icon: Icons.wc_rounded,
    widthFactor: 1.2,
    heightFactor: 1.2,
    surfaceColor: Color(0xffE0E9EC),
    iconAsset: 'assets/arahin/symbols/toilet.png',
  ),
  PlanSymbolSpec(
    id: 'sink',
    label: 'Wastafel',
    category: SymbolCategory.wet,
    icon: Icons.wash_outlined,
    widthFactor: 1.15,
    heightFactor: 1.15,
    surfaceColor: Color(0xffE0E9EC),
    iconAsset: 'assets/arahin/symbols/sink.png',
  ),
  PlanSymbolSpec(
    id: 'shower',
    label: 'Kamar mandi',
    category: SymbolCategory.wet,
    icon: Icons.shower_outlined,
    widthFactor: 1.25,
    heightFactor: 1.25,
    surfaceColor: Color(0xffE0E9EC),
    iconAsset: 'assets/arahin/symbols/shower.png',
  ),
  PlanSymbolSpec(
    id: 'kitchen',
    label: 'Kompor / Dapur',
    category: SymbolCategory.wet,
    icon: Icons.kitchen_outlined,
    widthFactor: 1.35,
    heightFactor: 1.15,
    surfaceColor: Color(0xffF2E9D2),
    iconAsset: 'assets/arahin/symbols/kitchen.png',
  ),
  PlanSymbolSpec(
    id: 'fridge',
    label: 'Kulkas',
    category: SymbolCategory.wet,
    icon: Icons.kitchen_rounded,
    widthFactor: 1.1,
    heightFactor: 1.1,
    surfaceColor: Color(0xffF2E9D2),
    iconAsset: 'assets/arahin/symbols/fridge.png',
  ),
  PlanSymbolSpec(
    id: 'trash',
    label: 'Tempat sampah',
    category: SymbolCategory.wet,
    icon: Icons.delete_outline_rounded,
    widthFactor: 1.0,
    heightFactor: 1.0,
    badgeColor: Color(0xff52665E),
    iconAsset: 'assets/arahin/symbols/trash.png',
  ),

  // 4. Dalam Ruangan & Furnitur (eksternal SVG)
  PlanSymbolSpec(
    id: 'furniture',
    label: 'Meja',
    category: SymbolCategory.interior,
    icon: Icons.table_restaurant_outlined,
    widthFactor: 1.45,
    heightFactor: 1.1,
    surfaceColor: Color(0xffF7F6EE),
    iconAsset: 'assets/arahin/symbols/furniture.png',
    resizableAxes: true,
  ),
  PlanSymbolSpec(
    id: 'meeting_table',
    label: 'Meja rapat',
    category: SymbolCategory.interior,
    icon: Icons.workspaces_outline,
    widthFactor: 1.85,
    heightFactor: 1.25,
    surfaceColor: Color(0xffF7F6EE),
    iconAsset: 'assets/arahin/symbols/meeting_table.png',
    resizableAxes: true,
  ),
  PlanSymbolSpec(
    id: 'chair',
    label: 'Kursi',
    category: SymbolCategory.interior,
    icon: Icons.chair_alt_outlined,
    widthFactor: 1.0,
    heightFactor: 1.0,
    surfaceColor: Color(0xffF7F6EE),
    iconAsset: 'assets/arahin/symbols/chair.png',
  ),
  PlanSymbolSpec(
    id: 'bed',
    label: 'Tempat tidur',
    category: SymbolCategory.interior,
    icon: Icons.bed_outlined,
    widthFactor: 1.85,
    heightFactor: 2.15,
    vector: true,
    resizableAxes: true,
  ),
  PlanSymbolSpec(
    id: 'car',
    label: 'Mobil carport',
    category: SymbolCategory.traffic,
    icon: Icons.directions_car_outlined,
    widthFactor: 1.55,
    heightFactor: 2.7,
    vector: true,
    resizableAxes: true,
  ),
  PlanSymbolSpec(
    id: 'sofa',
    label: 'Sofa',
    category: SymbolCategory.interior,
    icon: Icons.weekend_outlined,
    widthFactor: 1.7,
    heightFactor: 1.05,
    surfaceColor: Color(0xffF7F6EE),
    iconAsset: 'assets/arahin/symbols/sofa.png',
    resizableAxes: true,
  ),
  PlanSymbolSpec(
    id: 'cabinet',
    label: 'Lemari / Rak',
    category: SymbolCategory.interior,
    icon: Icons.shelves,
    widthFactor: 1.4,
    heightFactor: 1.0,
    surfaceColor: Color(0xffF7F6EE),
    iconAsset: 'assets/arahin/symbols/cabinet.png',
    resizableAxes: true,
  ),
  PlanSymbolSpec(
    id: 'whiteboard',
    label: 'Papan tulis',
    category: SymbolCategory.interior,
    icon: Icons.art_track_outlined,
    widthFactor: 1.7,
    heightFactor: 0.9,
    surfaceColor: Color(0xffE4F2EB),
    iconAsset: 'assets/arahin/symbols/whiteboard.png',
    resizableAxes: true,
  ),
  PlanSymbolSpec(
    id: 'ac_unit',
    label: 'AC',
    category: SymbolCategory.interior,
    icon: Icons.ac_unit_rounded,
    widthFactor: 1.3,
    heightFactor: 0.95,
    badgeColor: Color(0xff1E60A8),
    iconAsset: 'assets/arahin/symbols/ac_unit.png',
  ),
  PlanSymbolSpec(
    id: 'plant',
    label: 'Tanaman',
    category: SymbolCategory.interior,
    icon: Icons.park_outlined,
    widthFactor: 1.05,
    heightFactor: 1.05,
    badgeColor: Color(0xff2E7D4F),
    iconAsset: 'assets/arahin/symbols/plant.png',
  ),

  // 5. Bentuk Jalan & Koridor (vektor parametrik melar)
  PlanSymbolSpec(
    id: 'road',
    label: 'Koridor / Jalan',
    category: SymbolCategory.road,
    icon: Icons.add_road_rounded,
    widthFactor: 3.0,
    heightFactor: 0.85,
    vector: true,
    resizableAxes: true,
  ),
  PlanSymbolSpec(
    id: 'road_turn',
    label: 'Tikungan L',
    category: SymbolCategory.road,
    icon: Icons.turn_left_rounded,
    widthFactor: 2.1,
    heightFactor: 2.1,
    vector: true,
    resizableAxes: true,
  ),
  PlanSymbolSpec(
    id: 'road_t',
    label: 'Pertigaan T',
    category: SymbolCategory.road,
    icon: Icons.fork_right_rounded,
    widthFactor: 2.4,
    heightFactor: 2.0,
    vector: true,
    resizableAxes: true,
  ),
  PlanSymbolSpec(
    id: 'road_cross',
    label: 'Perempatan',
    category: SymbolCategory.road,
    icon: Icons.add_rounded,
    widthFactor: 2.2,
    heightFactor: 2.2,
    vector: true,
    resizableAxes: true,
  ),
  PlanSymbolSpec(
    id: 'zebra_cross',
    label: 'Penyeberangan',
    category: SymbolCategory.road,
    icon: Icons.dehaze_rounded,
    widthFactor: 1.7,
    heightFactor: 1.0,
    vector: true,
    resizableAxes: true,
  ),

  // 6. Bentuk Lalu Lintas (eksternal SVG)
  PlanSymbolSpec(
    id: 'traffic',
    label: 'Lampu lalu lintas',
    category: SymbolCategory.traffic,
    icon: Icons.traffic_outlined,
    badgeColor: Color(0xffB45309),
    iconAsset: 'assets/arahin/symbols/traffic.png',
  ),
  PlanSymbolSpec(
    id: 'traffic_stop',
    label: 'Berhenti (STOP)',
    category: SymbolCategory.traffic,
    icon: Icons.pan_tool_outlined,
    badgeColor: Color(0xffC23B26),
    iconAsset: 'assets/arahin/symbols/traffic_stop.png',
  ),
  PlanSymbolSpec(
    id: 'traffic_parking',
    label: 'Parkir (P)',
    category: SymbolCategory.traffic,
    icon: Icons.local_parking_rounded,
    badgeColor: Color(0xff1E60A8),
    iconAsset: 'assets/arahin/symbols/traffic_parking.png',
  ),
  PlanSymbolSpec(
    id: 'traffic_arrow',
    label: 'Panah arah',
    category: SymbolCategory.traffic,
    icon: Icons.arrow_forward_rounded,
    widthFactor: 1.6,
    heightFactor: 0.78,
    vector: true,
    resizableAxes: true,
  ),
  PlanSymbolSpec(
    id: 'traffic_no_entry',
    label: 'Dilarang masuk',
    category: SymbolCategory.traffic,
    icon: Icons.do_not_disturb_on_outlined,
    badgeColor: Color(0xffC23B26),
    iconAsset: 'assets/arahin/symbols/traffic_no_entry.png',
  ),
  PlanSymbolSpec(
    id: 'traffic_bike',
    label: 'Jalur sepeda',
    category: SymbolCategory.traffic,
    icon: Icons.directions_bike_rounded,
    badgeColor: Color(0xff185640),
    iconAsset: 'assets/arahin/symbols/traffic_bike.png',
  ),

  // 7. Logo Penting & Keselamatan (eksternal SVG)
  PlanSymbolSpec(
    id: 'medical',
    label: 'P3K / Medis',
    category: SymbolCategory.safety,
    icon: Icons.medical_services_outlined,
    badgeColor: Color(0xffBE123C),
    iconAsset: 'assets/arahin/symbols/medical.png',
  ),
  PlanSymbolSpec(
    id: 'fire_ext',
    label: 'APAR / Pemadam',
    category: SymbolCategory.safety,
    icon: Icons.fire_extinguisher_outlined,
    badgeColor: Color(0xffC23B26),
    iconAsset: 'assets/arahin/symbols/fire_ext.png',
  ),
  PlanSymbolSpec(
    id: 'exit_sign',
    label: 'Keluar darurat',
    category: SymbolCategory.safety,
    icon: Icons.exit_to_app_rounded,
    badgeColor: Color(0xff185640),
    iconAsset: 'assets/arahin/symbols/exit_sign.png',
  ),
  PlanSymbolSpec(
    id: 'assembly_point',
    label: 'Titik kumpul',
    category: SymbolCategory.safety,
    icon: Icons.groups_outlined,
    badgeColor: Color(0xff15803D),
    iconAsset: 'assets/arahin/symbols/assembly_point.png',
  ),
  PlanSymbolSpec(
    id: 'info_point',
    label: 'Informasi',
    category: SymbolCategory.safety,
    icon: Icons.info_outline_rounded,
    badgeColor: Color(0xff1E60A8),
    iconAsset: 'assets/arahin/symbols/info_point.png',
  ),
  PlanSymbolSpec(
    id: 'accessible',
    label: 'Disabilitas',
    category: SymbolCategory.safety,
    icon: Icons.accessible_rounded,
    badgeColor: Color(0xff1E60A8),
    iconAsset: 'assets/arahin/symbols/accessible.png',
  ),
  PlanSymbolSpec(
    id: 'wifi_zone',
    label: 'Wi-Fi',
    category: SymbolCategory.safety,
    icon: Icons.wifi_rounded,
    badgeColor: Color(0xff0F766E),
    iconAsset: 'assets/arahin/symbols/wifi_zone.png',
  ),

  // 8. Plang & Penanda Kampus (eksternal SVG)
  PlanSymbolSpec(
    id: 'sign',
    label: 'Plang arah',
    category: SymbolCategory.sign,
    icon: Icons.signpost_outlined,
    badgeColor: Color(0xff185640),
    iconAsset: 'assets/arahin/symbols/sign.png',
  ),
  PlanSymbolSpec(
    id: 'plang_building',
    label: 'Gedung',
    category: SymbolCategory.sign,
    icon: Icons.apartment_rounded,
    badgeColor: Color(0xff334155),
    iconAsset: 'assets/arahin/symbols/plang_building.png',
  ),
  PlanSymbolSpec(
    id: 'plang_park',
    label: 'Taman',
    category: SymbolCategory.sign,
    icon: Icons.nature_people_outlined,
    badgeColor: Color(0xff2E7D4F),
    iconAsset: 'assets/arahin/symbols/plang_park.png',
  ),
  PlanSymbolSpec(
    id: 'plang_library',
    label: 'Perpustakaan',
    category: SymbolCategory.sign,
    icon: Icons.local_library_outlined,
    badgeColor: Color(0xff7C4D16),
    iconAsset: 'assets/arahin/symbols/plang_library.png',
  ),
  PlanSymbolSpec(
    id: 'plang_mosque',
    label: 'Musala / Masjid',
    category: SymbolCategory.sign,
    icon: Icons.mosque_outlined,
    badgeColor: Color(0xff1D6F52),
    iconAsset: 'assets/arahin/symbols/plang_mosque.png',
  ),
  PlanSymbolSpec(
    id: 'plang_canteen',
    label: 'Kantin / Kafe',
    category: SymbolCategory.sign,
    icon: Icons.local_cafe_outlined,
    badgeColor: Color(0xffB45309),
    iconAsset: 'assets/arahin/symbols/plang_canteen.png',
  ),
  PlanSymbolSpec(
    id: 'plang_north',
    label: 'Arah Utara',
    category: SymbolCategory.sign,
    icon: Icons.explore_outlined,
    badgeColor: Color(0xff132A22),
    iconAsset: 'assets/arahin/symbols/plang_north.png',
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

Size symbolDisplaySize(
  String tool,
  double baseSize, {
  double wScale = 1.0,
  double hScale = 1.0,
}) {
  final spec = planSymbolsById[tool];
  if (spec == null) return Size(baseSize, baseSize);
  final w = (baseSize * spec.widthFactor * wScale).clamp(16.0, 860.0);
  final h = (baseSize * spec.heightFactor * hScale).clamp(10.0, 700.0);
  return Size(w, h);
}

/// Renders any floor plan symbol on the editor canvas or preview thumbnail.
/// Uses external open-source SVG assets (`flutter_svg`) for architectural
/// fixtures, furniture, safety signs, and campus landmarks, and refined Warm
/// Paper architectural CustomPainter for stretchable structural elements.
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
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: const Color(0xF0FFFFFF),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0xffD8D1C4)),
        ),
        child: Text(
          label.isEmpty ? 'Teks' : label,
          style: TextStyle(
            fontSize: (baseSize * 0.54).clamp(9.5, 42.0),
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
    final dims = symbolDisplaySize(
      tool,
      baseSize,
      wScale: wScale,
      hScale: hScale,
    );

    if (spec != null && spec.vector) {
      return SizedBox(
        width: dims.width,
        height: dims.height,
        child: CustomPaint(painter: _FloorVectorPainter(tool: spec.id)),
      );
    }

    if (spec != null && spec.iconAsset != null) {
      final isBadge = spec.badgeColor != null;
      final bg = isBadge
          ? spec.badgeColor!
          : (spec.surfaceColor ?? const Color(0xffF7F6EE));
      final fg = isBadge ? Colors.white : const Color(0xff1E3C32);
      final borderColor = isBadge ? Colors.white : const Color(0xff84978C);
      return Container(
        width: dims.width,
        height: dims.height,
        padding: EdgeInsets.all(
          (math.min(dims.width, dims.height) * 0.14).clamp(2.5, 10.0),
        ),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(
            (math.min(dims.width, dims.height) * 0.22).clamp(4.0, 14.0),
          ),
          border: Border.all(color: borderColor, width: isBadge ? 1.5 : 1.4),
        ),
        alignment: Alignment.center,
        child: Image.asset(
          spec.iconAsset!,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.medium,
          color: fg,
          colorBlendMode: BlendMode.srcIn,
          errorBuilder: (_, _, _) => Icon(
            spec.icon,
            size: math.min(dims.width, dims.height) * 0.62,
            color: fg,
          ),
        ),
      );
    }

    final color = spec?.badgeColor ?? const Color(0xff185640);
    final box = (baseSize * 1.05).clamp(18.0, 120.0);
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
    final wallStroke = (math.min(w, h) * 0.08).clamp(2.2, 5.2);
    final linePaint = Paint()
      ..color = const Color(0xff536D60)
      ..style = PaintingStyle.stroke
      ..strokeWidth = wallStroke
      ..strokeCap = StrokeCap.square
      ..strokeJoin = StrokeJoin.miter;
    final innerWall = Paint()
      ..color = const Color(0xff84978C)
      ..style = PaintingStyle.stroke
      ..strokeWidth = (wallStroke * 0.85).clamp(1.8, 4.0)
      ..strokeCap = StrokeCap.square;
    final fillWall = Paint()
      ..color = const Color(0xff536D60)
      ..style = PaintingStyle.fill;
    final roomFill = Paint()
      ..color = const Color(0xffE2EDE5)
      ..style = PaintingStyle.fill;
    final corridorFill = Paint()
      ..color = const Color(0xffF7F6EE)
      ..style = PaintingStyle.fill;

    switch (tool) {
      case 'wall':
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(0, h * 0.18, w, h * 0.64),
            const Radius.circular(2),
          ),
          fillWall,
        );
      case 'wall_partition':
        final y = h * 0.5;
        final dash = (w / 12).clamp(4.0, 12.0);
        for (double x = 0; x < w; x += dash * 1.55) {
          canvas.drawLine(
            Offset(x, y),
            Offset(math.min(x + dash, w), y),
            innerWall..strokeWidth = (h * 0.42).clamp(2.0, 4.5),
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
        canvas.drawRect(r, innerWall..strokeWidth = wallStroke);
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
        canvas.drawPath(path, innerWall..strokeWidth = wallStroke);
      case 'room_t':
        final path = Path()
          ..moveTo(wallStroke / 2, wallStroke / 2)
          ..lineTo(w - wallStroke / 2, wallStroke / 2)
          ..lineTo(w - wallStroke / 2, h * 0.45)
          ..lineTo(w * 0.68, h * 0.45)
          ..lineTo(w * 0.68, h - wallStroke / 2)
          ..lineTo(w * 0.32, h - wallStroke / 2)
          ..lineTo(w * 0.32, h * 0.45)
          ..lineTo(wallStroke / 2, h * 0.45)
          ..close();
        canvas.drawPath(path, roomFill);
        canvas.drawPath(path, innerWall..strokeWidth = wallStroke);
      case 'pillar_square':
        final r = Rect.fromLTWH(2, 2, w - 4, h - 4);
        canvas.drawRect(r, fillWall);
      case 'pillar_round':
        canvas.drawCircle(
          Offset(w / 2, h / 2),
          math.min(w, h) * 0.44,
          fillWall,
        );
      case 'road':
        final r = Rect.fromLTWH(0, 0, w, h);
        canvas.drawRect(r, corridorFill);
        canvas.drawLine(Offset(0, 1.2), Offset(w, 1.2), innerWall..strokeWidth = 1.6);
        canvas.drawLine(
          Offset(0, h - 1.2),
          Offset(w, h - 1.2),
          innerWall..strokeWidth = 1.6,
        );
        final dash = (w / 10).clamp(6.0, 14.0);
        final guide = Paint()
          ..color = const Color(0xffC3BCAB)
          ..strokeWidth = 1.4;
        for (double x = 4; x < w - 4; x += dash * 1.8) {
          canvas.drawLine(
            Offset(x, h * 0.5),
            Offset(math.min(x + dash, w - 4), h * 0.5),
            guide,
          );
        }
      case 'road_turn':
        final path = Path()
          ..moveTo(0, h * 0.32)
          ..lineTo(w * 0.68, h * 0.32)
          ..lineTo(w * 0.68, h)
          ..lineTo(w * 0.32, h)
          ..lineTo(w * 0.32, h * 0.68)
          ..lineTo(0, h * 0.68)
          ..close();
        canvas.drawPath(path, corridorFill);
        canvas.drawPath(path, innerWall..strokeWidth = 1.8);
      case 'road_t':
        final path = Path()
          ..moveTo(0, h * 0.25)
          ..lineTo(w, h * 0.25)
          ..lineTo(w, h * 0.58)
          ..lineTo(w * 0.66, h * 0.58)
          ..lineTo(w * 0.66, h)
          ..lineTo(w * 0.34, h)
          ..lineTo(w * 0.34, h * 0.58)
          ..lineTo(0, h * 0.58)
          ..close();
        canvas.drawPath(path, corridorFill);
        canvas.drawPath(path, innerWall..strokeWidth = 1.8);
      case 'road_cross':
        final path = Path()
          ..moveTo(w * 0.34, 0)
          ..lineTo(w * 0.66, 0)
          ..lineTo(w * 0.66, h * 0.34)
          ..lineTo(w, h * 0.34)
          ..lineTo(w, h * 0.66)
          ..lineTo(w * 0.66, h * 0.66)
          ..lineTo(w * 0.66, h)
          ..lineTo(w * 0.34, h)
          ..lineTo(w * 0.34, h * 0.66)
          ..lineTo(0, h * 0.66)
          ..lineTo(0, h * 0.34)
          ..lineTo(w * 0.34, h * 0.34)
          ..close();
        canvas.drawPath(path, corridorFill);
        canvas.drawPath(path, innerWall..strokeWidth = 1.8);
      case 'zebra_cross':
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h), corridorFill);
        final stripe = Paint()..color = const Color(0xff536D60);
        const stripes = 5;
        final sh = h / (stripes * 2 - 1);
        for (var i = 0; i < stripes; i++) {
          canvas.drawRect(Rect.fromLTWH(w * 0.1, i * sh * 2, w * 0.8, sh), stripe);
        }
      case 'bed':
        final bedFrame = Paint()
          ..color = const Color(0xffFFFFFF)
          ..style = PaintingStyle.fill;
        final bedStroke = Paint()
          ..color = const Color(0xff2C3E37)
          ..style = PaintingStyle.stroke
          ..strokeWidth = (math.min(w, h) * 0.045).clamp(1.2, 2.4);
        final blanket = Paint()
          ..color = const Color(0xffDCE9E2)
          ..style = PaintingStyle.fill;
        final r = RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.06, h * 0.04, w * 0.88, h * 0.92),
          const Radius.circular(4),
        );
        canvas.drawRRect(r, bedFrame);
        canvas.drawRect(
          Rect.fromLTWH(w * 0.06, h * 0.36, w * 0.88, h * 0.60),
          blanket,
        );
        canvas.drawLine(
          Offset(w * 0.06, h * 0.36),
          Offset(w * 0.94, h * 0.36),
          bedStroke,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(w * 0.13, h * 0.10, w * 0.33, h * 0.19),
            const Radius.circular(3),
          ),
          bedStroke,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(w * 0.54, h * 0.10, w * 0.33, h * 0.19),
            const Radius.circular(3),
          ),
          bedStroke,
        );
        canvas.drawRRect(r, bedStroke);
      case 'car':
        final carFill = Paint()
          ..color = const Color(0xffFFFFFF)
          ..style = PaintingStyle.fill;
        final carGlass = Paint()
          ..color = const Color(0xffDDE7EC)
          ..style = PaintingStyle.fill;
        final carStroke = Paint()
          ..color = const Color(0xff1E2D28)
          ..style = PaintingStyle.stroke
          ..strokeWidth = (math.min(w, h) * 0.06).clamp(1.4, 2.6);
        final body = RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.12, h * 0.04, w * 0.76, h * 0.92),
          Radius.circular(w * 0.26),
        );
        canvas.drawRRect(body, carFill);
        // Windshield & rear glass
        final frontGlass = RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.20, h * 0.23, w * 0.60, h * 0.18),
          Radius.circular(w * 0.08),
        );
        final rearGlass = RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.22, h * 0.66, w * 0.56, h * 0.13),
          Radius.circular(w * 0.07),
        );
        canvas.drawRRect(frontGlass, carGlass);
        canvas.drawRRect(frontGlass, carStroke);
        canvas.drawRRect(rearGlass, carGlass);
        canvas.drawRRect(rearGlass, carStroke);
        // Mirrors
        canvas.drawOval(
          Rect.fromLTWH(w * 0.02, h * 0.30, w * 0.11, h * 0.07),
          carStroke,
        );
        canvas.drawOval(
          Rect.fromLTWH(w * 0.87, h * 0.30, w * 0.11, h * 0.07),
          carStroke,
        );
        canvas.drawRRect(body, carStroke);
      case 'traffic_arrow':
        final arrow = Paint()
          ..color = const Color(0xff185640)
          ..style = PaintingStyle.stroke
          ..strokeWidth = (h * 0.22).clamp(2.2, 5.0)
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
        canvas.drawLine(Offset(w * 0.08, h * 0.5), Offset(w * 0.88, h * 0.5), arrow);
        final head = Path()
          ..moveTo(w * 0.62, h * 0.18)
          ..lineTo(w * 0.9, h * 0.5)
          ..lineTo(w * 0.62, h * 0.82);
        canvas.drawPath(head, arrow);
      default:
        canvas.drawRect(Rect.fromLTWH(2, 2, w - 4, h - 4), linePaint);
    }
  }

  @override
  bool shouldRepaint(_FloorVectorPainter oldDelegate) =>
      oldDelegate.tool != tool;
}
