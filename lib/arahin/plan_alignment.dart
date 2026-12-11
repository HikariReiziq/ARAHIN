import 'dart:typed_data';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import 'brand.dart';
import 'building_footprint.dart';
import 'campus.dart';

class PlanAlignmentPage extends StatefulWidget {
  const PlanAlignmentPage({
    super.key,
    required this.center,
    required this.preview,
    this.initial,
    this.footprint,
    this.buildingId,
    this.buildingName,
  });

  final LatLng center;
  final Uint8List preview;
  final Json? initial;
  final BuildingFootprint? footprint;
  final String? buildingId;
  final String? buildingName;

  @override
  State<PlanAlignmentPage> createState() => _PlanAlignmentPageState();
}

class _PlanAlignmentPageState extends State<PlanAlignmentPage> {
  static const keys = ['topLeft', 'topRight', 'bottomLeft'];
  static const labels = ['Kiri atas', 'Kanan atas', 'Kiri bawah'];
  static const presets = [15.0, 25.0, 45.0, 80.0];

  int selected = 0;
  bool snappingOsm = false;
  late BuildingFootprint? activeFootprint = widget.footprint;

  late double radiusM = (() {
    final raw = widget.initial?['radiusM'];
    if (raw is num && raw.isFinite) {
      return raw.toDouble().clamp(10.0, 150.0);
    }
    return widget.footprint?.radiusM.clamp(10.0, 150.0) ??
        FloorAlignment.defaultRadiusM;
  })();

  late final List<LatLng> points = List.generate(3, (i) {
    final pair = widget.initial?[keys[i]];
    if (pair is List && pair.length >= 2) {
      return LatLng((pair[0] as num).toDouble(), (pair[1] as num).toDouble());
    }
    final fp = widget.footprint;
    if (fp != null) {
      return [fp.topLeft, fp.topRight, fp.bottomLeft][i];
    }
    const meters = Distance();
    final edge = meters.offset(widget.center, 15, i == 2 ? 180 : 0);
    return meters.offset(edge, 20, i == 1 ? 90 : 270);
  });

  late final image = MemoryImage(widget.preview);

  /// Rotates the 3 alignment corners 90° clockwise around the overlay's own
  /// footprint without inverting winding order.
  void _rotateCorners90Cw() {
    final align = FloorAlignment(points[0], points[1], points[2]);
    final tl = points[0];
    final tr = points[1];
    final bl = points[2];
    final br = align.at(1, 1);
    setState(() {
      // Old BL -> new TL, old TL -> new TR, old BR -> new BL
      points[0] = bl;
      points[1] = tl;
      points[2] = br;
      // Suppress unused warning: tr becomes new BR implicitly via affine at(1,1)
      assert(tr.latitude.isFinite);
    });
  }

  void _flip180() {
    _rotateCorners90Cw();
    _rotateCorners90Cw();
  }

  void _mirrorFix() {
    setState(() {
      final tmp = points[1];
      points[1] = points[2];
      points[2] = tmp;
    });
  }

  Future<void> _autoSnapToOsm() async {
    if (snappingOsm) return;
    setState(() => snappingOsm = true);
    try {
      final fp = await BuildingFootprintService().resolve(
        buildingId: widget.buildingId,
        center: widget.center,
        buildingName: widget.buildingName,
      );
      if (!mounted) return;
      setState(() {
        activeFootprint = fp;
        points[0] = fp.topLeft;
        points[1] = fp.topRight;
        points[2] = fp.bottomLeft;
        radiusM = fp.radiusM.clamp(10.0, 150.0);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Ditempelkan ke bentuk gedung (${fp.widthM.round()}m x ${fp.lengthM.round()}m).',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => snappingOsm = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ArahinPalette.of(context);
    final align = FloorAlignment(
      points[0],
      points[1],
      points[2],
      radiusM: radiusM,
    );
    final overlayCenter = align.at(0.5, 0.5);
    final area =
        (points[1].longitude - points[0].longitude) *
            (points[2].latitude - points[0].latitude) -
        (points[1].latitude - points[0].latitude) *
            (points[2].longitude - points[0].longitude);
    final inverted = area >= -1e-12;

    return Scaffold(
      backgroundColor: p.warmPaper,
      appBar: AppBar(
        title: const Text('Pasang pada peta'),
        actions: [
          TextButton.icon(
            onPressed: snappingOsm ? null : _autoSnapToOsm,
            icon: const Icon(Icons.auto_fix_high_rounded, size: 18),
            label: const Text('Auto OSM'),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Container(
              margin: const EdgeInsets.fromLTRB(14, 4, 14, 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: p.cardSurface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: p.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    activeFootprint != null &&
                            activeFootprint!.source != 'fallback'
                        ? 'Sudut otomatis disesuaikan dengan bentuk gedung OSM (${activeFootprint!.widthM.round()}m x ${activeFootprint!.lengthM.round()}m). Geser sudut atau putar bila perlu.'
                        : 'Pilih sudut denah lalu ketuk titiknya pada gedung, atau tekan Auto OSM untuk menempelkan otomatis.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (var i = 0; i < 3; i++) ...[
                          ChoiceChip(
                            avatar: CircleAvatar(
                              radius: 10,
                              backgroundColor: i == selected
                                  ? p.terracotta
                                  : p.forest,
                              child: Text(
                                '${i + 1}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            label: Text(labels[i]),
                            selected: i == selected,
                            onSelected: (_) => setState(() => selected = i),
                          ),
                          const SizedBox(width: 6),
                        ],
                        ActionChip(
                          avatar: const Icon(Icons.rotate_right_rounded, size: 16),
                          label: const Text('Putar 90°'),
                          onPressed: _rotateCorners90Cw,
                        ),
                        const SizedBox(width: 6),
                        ActionChip(
                          avatar: const Icon(Icons.flip_rounded, size: 16),
                          label: const Text('Balik 180°'),
                          onPressed: _flip180,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (inverted)
              Container(
                margin: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: p.terracottaSoft,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    Icon(Icons.warning_amber_rounded, color: p.terracotta),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Urutan sudut terbalik (cermin).',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: p.ink,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _mirrorFix,
                      child: const Text('Perbaiki'),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: FlutterMap(
                options: MapOptions(
                  initialCenter: overlayCenter,
                  initialZoom: 19.0,
                  maxZoom: 22,
                  onTap: (_, point) => setState(() => points[selected] = point),
                ),
                children: [
                  TileLayer(
                    urlTemplate:
                        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'id.arahin.campus',
                    maxNativeZoom: 19,
                  ),
                  if (activeFootprint != null &&
                      activeFootprint!.polygonLatLng.length >= 3)
                    PolygonLayer(
                      polygons: [
                        Polygon(
                          points: activeFootprint!.polygonLatLng,
                          color: const Color(0x14AE3E15),
                          borderColor: p.terracotta,
                          borderStrokeWidth: 2,
                        ),
                      ],
                    ),
                  CircleLayer(
                    circles: [
                      CircleMarker(
                        point: overlayCenter,
                        radius: radiusM,
                        useRadiusInMeter: true,
                        color: const Color(0x16185640),
                        borderColor: p.forest,
                        borderStrokeWidth: 1.8,
                      ),
                    ],
                  ),
                  OverlayImageLayer(
                    overlayImages: [
                      RotatedOverlayImage(
                        topLeftCorner: points[0],
                        bottomLeftCorner: points[2],
                        bottomRightCorner: align.at(1, 1),
                        imageProvider: image,
                        opacity: .72,
                      ),
                    ],
                  ),
                  MarkerLayer(
                    markers: [
                      for (var i = 0; i < 3; i++)
                        Marker(
                          point: points[i],
                          width: 44,
                          height: 44,
                          child: GestureDetector(
                            onTap: () => setState(() => selected = i),
                            child: Center(
                              child: Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  color: i == selected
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
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const Align(
                    alignment: Alignment.bottomRight,
                    child: ColoredBox(
                      color: Color(0xE6FFFFFF),
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        child: Text(
                          '© OpenStreetMap contributors',
                          style: TextStyle(fontSize: 11),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              decoration: BoxDecoration(
                color: p.cardSurface,
                border: Border(top: BorderSide(color: p.border)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Icon(Icons.radar_rounded, size: 18, color: p.forest),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Radius denah menyatu: ${radiusM.round()} meter',
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(
                                color: p.ink,
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    min: 10,
                    max: 150,
                    divisions: 28,
                    value: radiusM,
                    label: '${radiusM.round()} m',
                    onChanged: (v) => setState(() => radiusM = v),
                  ),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final preset in presets)
                        ChoiceChip(
                          label: Text('${preset.round()} m'),
                          selected: (radiusM - preset).abs() < 1,
                          onSelected: (_) => setState(() => radiusM = preset),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    icon: const Icon(Icons.layers_rounded),
                    label: const Text('Gunakan posisi ini'),
                    onPressed: inverted
                        ? null
                        : () => Navigator.pop(context, {
                            'verified': true,
                            'radiusM': radiusM.roundToDouble(),
                            for (var i = 0; i < 3; i++)
                              keys[i]: [
                                points[i].latitude,
                                points[i].longitude,
                              ],
                          }),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
