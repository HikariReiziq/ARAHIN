import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'brand.dart';
import 'building_footprint.dart';
import 'campus.dart';
import 'catalog.dart';
import 'superadmin_review.dart';

/// Builds a right-handed oriented rectangular [BuildingFootprint] centered at
/// [center] with metric dimensions [widthM] x [lengthM] and clockwise rotation
/// [rotationDeg] (0° = top of floor faces North).
BuildingFootprint footprintFromCenterBox({
  required LatLng center,
  required double widthM,
  required double lengthM,
  double rotationDeg = 0.0,
  double? radiusM,
  String? buildingName,
  String source = 'manual_box',
}) {
  const earthR = 6378137.0;
  final cosLat = math.cos(center.latitude * math.pi / 180.0);
  LatLng fromEnu(double e, double n) => LatLng(
    center.latitude + (n / earthR) * 180.0 / math.pi,
    center.longitude + (e / (earthR * cosLat)) * 180.0 / math.pi,
  );

  // Local axes: +u is right along top edge, +v is down from top edge.
  // When rotationDeg = 0: up (-v) is North (0, +1), right (+u) is East (+1, 0).
  final rad = rotationDeg * math.pi / 180.0;
  final upE = math.sin(rad);
  final upN = math.cos(rad);
  final rightE = math.cos(rad);
  final rightN = -math.sin(rad);

  final hw = widthM.clamp(4.0, 120.0) / 2.0;
  final hl = lengthM.clamp(4.0, 120.0) / 2.0;

  final tl = fromEnu(-hw * rightE + hl * upE, -hw * rightN + hl * upN);
  final tr = fromEnu(hw * rightE + hl * upE, hw * rightN + hl * upN);
  final bl = fromEnu(-hw * rightE - hl * upE, -hw * rightN - hl * upN);

  final autoRadius =
      radiusM ?? (math.max(widthM, lengthM) * 0.9 + 12.0).clamp(15.0, 90.0);
  return BuildingFootprint.fromAlignment(
    FloorAlignment(tl, tr, bl, radiusM: autoRadius),
    source: source,
    buildingName: buildingName,
  );
}

class CustomBuildingRecord {
  const CustomBuildingRecord({
    required this.id,
    required this.name,
    required this.category,
    required this.address,
    required this.center,
    required this.alignmentJson,
  });

  factory CustomBuildingRecord.fromJson(Map<String, dynamic> data) =>
      CustomBuildingRecord(
        id: data['id'] as String,
        name: data['name'] as String,
        category: (data['category'] as String?) ?? 'house',
        address: (data['address'] as String?) ?? '',
        center: LatLng(
          (data['latitude'] as num).toDouble(),
          (data['longitude'] as num).toDouble(),
        ),
        alignmentJson: data['alignment'] is Map
            ? Map<String, dynamic>.from(data['alignment'] as Map)
            : const {},
      );

  final String id;
  final String name;
  final String category;
  final String address;
  final LatLng center;
  final Json alignmentJson;

  BuildingPin toPin() => BuildingPin(
    id: id,
    name: name,
    center: center,
    category: category,
    address: address,
    footprintJson: alignmentJson.isEmpty ? null : alignmentJson,
  );

  BuildingFootprint? toFootprint() => alignmentJson.isEmpty
      ? null
      : BuildingFootprint.fromDocumentMeta({'alignment': alignmentJson});

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'category': category,
    'address': address,
    'latitude': center.latitude,
    'longitude': center.longitude,
    'alignment': alignmentJson,
  };
}

/// Persists user-created manual buildings (such as personal multi-story houses)
/// locally on the device so they appear immediately on the map and in Kelola
/// Gedung even offline or before cloud approval.
class CustomBuildingStore {
  const CustomBuildingStore._();

  static const _storageKey = 'arahin.custom_buildings.v1';

  static Future<List<CustomBuildingRecord>> list() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      if (raw == null) return const [];
      final decoded = jsonDecode(raw) as List;
      return [
        for (final item in decoded)
          if (item is Map)
            CustomBuildingRecord.fromJson(Map<String, dynamic>.from(item)),
      ];
    } catch (_) {
      return const [];
    }
  }

  static Future<void> save(CustomBuildingRecord record) async {
    final all = (await list()).where((r) => r.id != record.id).toList()
      ..insert(0, record);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _storageKey,
      jsonEncode([for (final r in all) r.toJson()]),
    );
  }

  static Future<void> delete(String id) async {
    final all = (await list()).where((r) => r.id != id).toList();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _storageKey,
      jsonEncode([for (final r in all) r.toJson()]),
    );
  }

  static String generateSlug(String name) {
    final base = name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    final prefix = base.isEmpty ? 'bangunan' : base;
    final clipped = prefix.length > 42 ? prefix.substring(0, 42) : prefix;
    final suffix = (DateTime.now().millisecondsSinceEpoch % 10000)
        .toString()
        .padLeft(4, '0');
    return 'custom-$clipped-$suffix';
  }
}

/// Interactive map screen allowing managers to manually drop a pin on ANY house
/// or building outside campus, shape/rotate its rectangular box over OSM tiles
/// (or snap 3 corners manually), and enter building name & category.
class ManualBuildingPickerPage extends StatefulWidget {
  const ManualBuildingPickerPage({
    super.key,
    required this.initialCenter,
    this.existing,
  });

  final LatLng initialCenter;
  final CustomBuildingRecord? existing;

  @override
  State<ManualBuildingPickerPage> createState() =>
      _ManualBuildingPickerPageState();
}

class _ManualBuildingPickerPageState extends State<ManualBuildingPickerPage> {
  static const _categories = <(String, String, IconData)>[
    ('house', 'Rumah Tinggal', Icons.home_rounded),
    ('boarding', 'Kost / Hunian', Icons.bed_outlined),
    ('campus', 'Gedung Kampus', Icons.school_outlined),
    ('office', 'Kantor / Ruko', Icons.business_outlined),
    ('public', 'Fasilitas Umum', Icons.domain_rounded),
  ];

  static const _sizePresets = <(String, double, double)>[
    ('Rumah 6x10', 6.0, 10.0),
    ('Rumah 9x14', 9.0, 14.0),
    ('Ruko 12x18', 12.0, 18.0),
    ('Gedung 25x18', 25.0, 18.0),
  ];

  final MapController _mapController = MapController();
  late final TextEditingController nameCtrl = TextEditingController(
    text: widget.existing?.name ?? '',
  );
  late final TextEditingController addressCtrl = TextEditingController(
    text: widget.existing?.address ?? '',
  );

  late String category = widget.existing?.category ?? 'house';
  late LatLng center = widget.existing?.center ?? widget.initialCenter;
  late double widthM = 8.0;
  late double lengthM = 12.0;
  late double rotationDeg = 0.0;
  bool cornerMode = false;
  int selectedCorner = 0;
  List<LatLng>? manualCorners;
  bool detectingOsm = false;
  String? statusHint;

  @override
  void initState() {
    super.initState();
    final fp = widget.existing?.toFootprint();
    if (fp != null) {
      widthM = fp.widthM.clamp(4.0, 60.0);
      lengthM = fp.lengthM.clamp(4.0, 60.0);
      rotationDeg = fp.upBearingDeg % 360.0;
    }
  }

  @override
  void dispose() {
    _mapController.dispose();
    nameCtrl.dispose();
    addressCtrl.dispose();
    super.dispose();
  }

  BuildingFootprint get activeFootprint {
    if (cornerMode && manualCorners != null && manualCorners!.length == 3) {
      final align = FloorAlignment(
        manualCorners![0],
        manualCorners![1],
        manualCorners![2],
        radiusM: (math.max(widthM, lengthM) * 0.9 + 12.0).clamp(15.0, 90.0),
      );
      return BuildingFootprint.fromAlignment(
        align,
        source: 'manual_corners',
        buildingName: nameCtrl.text.trim(),
      );
    }
    return footprintFromCenterBox(
      center: center,
      widthM: widthM,
      lengthM: lengthM,
      rotationDeg: rotationDeg,
      buildingName: nameCtrl.text.trim(),
    );
  }

  Future<void> _detectOsmAtPin() async {
    if (detectingOsm) return;
    setState(() {
      detectingOsm = true;
      statusHint = null;
    });
    try {
      final fp = await BuildingFootprintService().resolve(center: center);
      if (!mounted) return;
      if (fp.source == 'fallback') {
        setState(
          () => statusHint =
              'Bentuk bangunan belum ada di peta dasar. Atur ukuran kotak secara manual di bawah.',
        );
      } else {
        setState(() {
          widthM = fp.widthM.clamp(4.0, 60.0);
          lengthM = fp.lengthM.clamp(4.0, 60.0);
          rotationDeg = fp.upBearingDeg % 360.0;
          center = fp.toFloorAlignment().at(0.5, 0.5);
          manualCorners = [fp.topLeft, fp.topRight, fp.bottomLeft];
          statusHint =
              'Kotak peta ditemukan (${fp.widthM.round()} m x ${fp.lengthM.round()} m). Anda tetap bisa menyesuaikannya.';
        });
      }
    } finally {
      if (mounted) setState(() => detectingOsm = false);
    }
  }

  void _onMapTap(LatLng point) {
    if (cornerMode) {
      final fp = activeFootprint;
      final list = manualCorners ?? [fp.topLeft, fp.topRight, fp.bottomLeft];
      setState(() {
        list[selectedCorner] = point;
        manualCorners = list;
        final align = FloorAlignment(list[0], list[1], list[2]);
        center = align.at(0.5, 0.5);
      });
    } else {
      setState(() {
        center = point;
        manualCorners = null;
      });
    }
  }

  void _submit() {
    final cleanName = nameCtrl.text.trim();
    if (cleanName.length < 2) {
      setState(() => statusHint = 'Isi nama bangunan terlebih dahulu (min. 2 huruf).');
      return;
    }
    final fp = activeFootprint;
    final alignJson = fp.toAlignmentJson();
    final record = CustomBuildingRecord(
      id: widget.existing?.id ?? CustomBuildingStore.generateSlug(cleanName),
      name: cleanName,
      category: category,
      address: addressCtrl.text.trim(),
      center: fp.toFloorAlignment().at(0.5, 0.5),
      alignmentJson: alignJson,
    );
    Navigator.pop(context, record);
  }

  @override
  Widget build(BuildContext context) {
    final p = ArahinPalette.of(context);
    final fp = activeFootprint;
    final corners = [fp.topLeft, fp.topRight, fp.bottomRight, fp.bottomLeft];

    return Scaffold(
      backgroundColor: p.warmPaper,
      appBar: AppBar(
        title: Text(
          widget.existing == null
              ? 'Pilih pin & kotak bangunan'
              : 'Edit info & kotak bangunan',
        ),
        actions: [
          TextButton.icon(
            onPressed: detectingOsm ? null : _detectOsmAtPin,
            icon: const Icon(Icons.my_location_rounded, size: 18),
            label: const Text('Cek kotak OSM'),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            flex: 5,
            child: Stack(
              children: [
                FlutterMap(
                  key: const ValueKey('manual-picker-map'),
                  mapController: _mapController,
                  options: MapOptions(
                    initialCenter: center,
                    initialZoom: 19.5,
                    maxZoom: 22,
                    onTap: (_, pt) => _onMapTap(pt),
                  ),
                  children: [
                    TileLayer(
                      key: const ValueKey('manual-picker-tiles'),
                      urlTemplate:
                          'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName: 'id.arahin.campus',
                      maxNativeZoom: 19,
                    ),
                    PolygonLayer(
                      key: const ValueKey('manual-picker-polygon'),
                      polygons: [
                        Polygon(
                          points: corners,
                          color: const Color(0x36AE3E15),
                          borderColor: p.terracotta,
                          borderStrokeWidth: 2.2,
                        ),
                      ],
                    ),
                    MarkerLayer(
                      key: const ValueKey('manual-picker-markers'),
                      markers: [
                        Marker(
                          key: const ValueKey('manual-picker-center'),
                          point: center,
                          width: 40,
                          height: 40,
                          child: Icon(
                            Icons.location_on_rounded,
                            color: p.terracotta,
                            size: 36,
                          ),
                        ),
                        if (cornerMode)
                          for (var i = 0; i < 3; i++)
                            Marker(
                              key: ValueKey('manual-picker-corner-$i'),
                              point: [fp.topLeft, fp.topRight, fp.bottomLeft][i],
                              width: 40,
                              height: 40,
                              child: GestureDetector(
                                onTap: () => setState(() => selectedCorner = i),
                                child: Center(
                                  child: Container(
                                    width: 28,
                                    height: 28,
                                    decoration: BoxDecoration(
                                      color: i == selectedCorner
                                          ? p.terracotta
                                          : p.forest,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: Colors.white,
                                        width: 2,
                                      ),
                                    ),
                                    alignment: Alignment.center,
                                    child: Text(
                                      '${i + 1}',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                      ],
                    ),
                  ],
                ),
                Positioned(
                  top: 10,
                  left: 12,
                  right: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: p.cardSurface.withValues(alpha: 0.95),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: p.border),
                    ),
                    child: Text(
                      cornerMode
                          ? 'Ketuk peta untuk memindahkan sudut ${const ["1 (Kiri atas)", "2 (Kanan atas)", "3 (Kiri bawah)"][selectedCorner]}.'
                          : 'Ketuk rumah atau bangunan pada peta untuk menaruh pin (${fp.widthM.round()} m x ${fp.lengthM.round()} m · putar ${rotationDeg.round()}°).',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: p.ink,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            flex: 6,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
              children: [
                if (statusHint != null) ...[
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: p.terracottaSoft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      statusHint!,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: p.ink,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                Row(
                  children: [
                    ChoiceChip(
                      label: const Text('Kotak cepat'),
                      selected: !cornerMode,
                      onSelected: (_) => setState(() => cornerMode = false),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('Atur 3 sudut'),
                      selected: cornerMode,
                      onSelected: (_) => setState(() {
                        cornerMode = true;
                        manualCorners ??= [
                          fp.topLeft,
                          fp.topRight,
                          fp.bottomLeft,
                        ];
                      }),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (cornerMode)
                  Wrap(
                    spacing: 6,
                    children: [
                      for (var i = 0; i < 3; i++)
                        ChoiceChip(
                          label: Text(
                            const ['1. Kiri atas', '2. Kanan atas', '3. Kiri bawah'][i],
                          ),
                          selected: selectedCorner == i,
                          onSelected: (_) => setState(() => selectedCorner = i),
                        ),
                    ],
                  )
                else ...[
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final preset in _sizePresets) ...[
                          ActionChip(
                            label: Text(preset.$1),
                            onPressed: () => setState(() {
                              widthM = preset.$2;
                              lengthM = preset.$3;
                            }),
                          ),
                          const SizedBox(width: 6),
                        ],
                      ],
                    ),
                  ),
                  _CompactSlider(
                    label: 'Lebar kotak',
                    valueText: '${widthM.round()} m',
                    min: 4,
                    max: 60,
                    value: widthM,
                    onChanged: (v) => setState(() => widthM = v),
                  ),
                  _CompactSlider(
                    label: 'Panjang kotak',
                    valueText: '${lengthM.round()} m',
                    min: 4,
                    max: 60,
                    value: lengthM,
                    onChanged: (v) => setState(() => lengthM = v),
                  ),
                  _CompactSlider(
                    label: 'Putar kotak',
                    valueText: '${rotationDeg.round()}°',
                    min: 0,
                    max: 355,
                    value: rotationDeg.clamp(0, 355),
                    onChanged: (v) => setState(() => rotationDeg = v),
                  ),
                ],
                const SizedBox(height: 10),
                TextField(
                  controller: nameCtrl,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Nama bangunan / rumah',
                    hintText: 'Contoh: Rumah Jalan Ubud III',
                    prefixIcon: Icon(Icons.home_work_outlined),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Kategori bangunan (${buildingCategoryLabel(category)})',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final c in _categories)
                      ChoiceChip(
                        avatar: Icon(c.$3, size: 16),
                        label: Text(c.$2),
                        selected: category == c.$1,
                        onSelected: (_) => setState(() => category = c.$1),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: addressCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Alamat singkat (opsional)',
                    hintText: 'Nama jalan, blok, atau kota',
                    prefixIcon: Icon(Icons.place_outlined),
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: _submit,
                  icon: const Icon(Icons.check_rounded),
                  label: Text(
                    widget.existing == null
                        ? 'Lanjut ke klaim & denah'
                        : 'Simpan perubahan bangunan',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CompactSlider extends StatelessWidget {
  const _CompactSlider({
    required this.label,
    required this.valueText,
    required this.min,
    required this.max,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final String valueText;
  final double min;
  final double max;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      SizedBox(
        width: 96,
        child: Text(label, style: Theme.of(context).textTheme.bodySmall),
      ),
      Expanded(
        child: Slider(
          min: min,
          max: max,
          value: value.clamp(min, max),
          onChanged: onChanged,
        ),
      ),
      SizedBox(
        width: 44,
        child: Text(
          valueText,
          textAlign: TextAlign.right,
          style: Theme.of(context).textTheme.labelMedium,
        ),
      ),
    ],
  );
}
