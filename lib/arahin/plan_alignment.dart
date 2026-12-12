import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import 'brand.dart';
import 'building_footprint.dart';
import 'campus.dart';
import 'manual_building_picker.dart';

/// Mandatory pre-save orientation & manual map alignment page.
/// Managers explicitly set the North direction of the floor plan and manually
/// overlay/fit the floor onto the real building box on OSM tiles (via quick
/// Move/Resize/Rotate sliders OR exact 3-corner placement) before saving.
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
  bool boxAdjustMode = true;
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
    final edge = meters.offset(widget.center, 12, i == 2 ? 180 : 0);
    return meters.offset(edge, 14, i == 1 ? 90 : 270);
  });

  late final image = MemoryImage(widget.preview);

  BuildingFootprint get _currentBox {
    final align = FloorAlignment(
      points[0],
      points[1],
      points[2],
      radiusM: radiusM,
    );
    return BuildingFootprint.fromAlignment(align, source: 'manual');
  }

  void _applyCenterBox({
    LatLng? newCenter,
    double? newWidthM,
    double? newLengthM,
    double? newRotationDeg,
  }) {
    final box = _currentBox;
    final align = FloorAlignment(points[0], points[1], points[2]);
    final c = newCenter ?? align.at(0.5, 0.5);
    final fp = footprintFromCenterBox(
      center: c,
      widthM: newWidthM ?? box.widthM,
      lengthM: newLengthM ?? box.lengthM,
      rotationDeg: newRotationDeg ?? box.upBearingDeg,
      radiusM: radiusM,
    );
    setState(() {
      points[0] = fp.topLeft;
      points[1] = fp.topRight;
      points[2] = fp.bottomLeft;
    });
  }

  /// Sets which side of the floor plan faces North:
  /// 0° = Top of plan is North, 90° = Top faces East (Left is North),
  /// 180° = Top faces South (Bottom is North), 270° = Top faces West (Right is North).
  void _setNorthHeading(double topBearingDeg) {
    _applyCenterBox(newRotationDeg: topBearingDeg);
  }

  void _rotateCorners90Cw() {
    final align = FloorAlignment(points[0], points[1], points[2]);
    final tl = points[0];
    final bl = points[2];
    final br = align.at(1, 1);
    setState(() {
      points[0] = bl;
      points[1] = tl;
      points[2] = br;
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
      final align = FloorAlignment(points[0], points[1], points[2]);
      final fp = await BuildingFootprintService().resolve(
        buildingId: widget.buildingId,
        center: align.at(0.5, 0.5),
        buildingName: widget.buildingName,
      );
      if (!mounted) return;
      if (fp.source == 'fallback') {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Bentuk bangunan tidak ditemukan di peta dasar. Sesuaikan kotak secara manual.',
            ),
          ),
        );
        return;
      }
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
            'Ditempelkan ke kotak OSM (${fp.widthM.round()} m x ${fp.lengthM.round()} m). Periksa arah Utara sebelum konfirmasi.',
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
    final box = _currentBox;
    final upBearing = ((align.upBearing % 360) + 360) % 360;
    final area =
        (points[1].longitude - points[0].longitude) *
            (points[2].latitude - points[0].latitude) -
        (points[1].latitude - points[0].latitude) *
            (points[2].longitude - points[0].longitude);
    final inverted = area >= -1e-12;

    return Scaffold(
      backgroundColor: p.warmPaper,
      appBar: AppBar(
        title: const Text('Tentukan arah & pasang di peta'),
        actions: [
          TextButton.icon(
            onPressed: snappingOsm ? null : _autoSnapToOsm,
            icon: const Icon(Icons.my_location_rounded, size: 17),
            label: const Text('Bantu OSM'),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Container(
              margin: const EdgeInsets.fromLTRB(12, 4, 12, 6),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: p.cardSurface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: p.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(Icons.explore_outlined, size: 18, color: p.terracotta),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '1. Arah sisi atas denah: ${cardinal(upBearing)} (${upBearing.round()}°) · ${box.widthM.round()}x${box.lengthM.round()} m',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: p.ink,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final preset in const [
                          ('Atas = Utara', 0.0),
                          ('Atas = Timur', 90.0),
                          ('Atas = Selatan', 180.0),
                          ('Atas = Barat', 270.0),
                        ]) ...[
                          ChoiceChip(
                            label: Text(preset.$1),
                            selected:
                                ((upBearing - preset.$2 + 180) % 360 - 180)
                                    .abs() <=
                                15,
                            onSelected: (_) => _setNorthHeading(preset.$2),
                          ),
                          const SizedBox(width: 6),
                        ],
                        ActionChip(
                          avatar: const Icon(Icons.rotate_right_rounded, size: 15),
                          label: const Text('Putar 90°'),
                          onPressed: _rotateCorners90Cw,
                        ),
                        const SizedBox(width: 6),
                        ActionChip(
                          avatar: const Icon(Icons.flip_rounded, size: 15),
                          label: const Text('Balik 180°'),
                          onPressed: _flip180,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        ChoiceChip(
                          label: const Text('Geser & skala manual'),
                          selected: boxAdjustMode,
                          onSelected: (_) => setState(() => boxAdjustMode = true),
                        ),
                        const SizedBox(width: 6),
                        ChoiceChip(
                          label: const Text('Atur 3 sudut'),
                          selected: !boxAdjustMode,
                          onSelected: (_) =>
                              setState(() => boxAdjustMode = false),
                        ),
                        if (!boxAdjustMode) ...[
                          const SizedBox(width: 8),
                          for (var i = 0; i < 3; i++) ...[
                            ChoiceChip(
                              label: Text('${i + 1}. ${labels[i]}'),
                              selected: i == selected,
                              onSelected: (_) => setState(() => selected = i),
                            ),
                            const SizedBox(width: 6),
                          ],
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (inverted)
              Container(
                margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: p.terracottaSoft,
                  borderRadius: BorderRadius.circular(12),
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
              child: Stack(
                children: [
                  FlutterMap(
                    options: MapOptions(
                      initialCenter: overlayCenter,
                      initialZoom: 19.3,
                      maxZoom: 22,
                      onTap: (_, point) {
                        if (boxAdjustMode) {
                          _applyCenterBox(newCenter: point);
                        } else {
                          setState(() => points[selected] = point);
                        }
                      },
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
                            color: const Color(0x14185640),
                            borderColor: p.forest,
                            borderStrokeWidth: 1.5,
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
                            opacity: .76,
                          ),
                        ],
                      ),
                      MarkerLayer(
                        markers: [
                          // Top-edge indicator showing where top of floor plan points
                          Marker(
                            point: align.at(0.5, 0.0),
                            width: 56,
                            height: 24,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: p.terracotta,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: Colors.white, width: 1.4),
                              ),
                              alignment: Alignment.center,
                              child: const Text(
                                'ATAS',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                          if (!boxAdjustMode)
                            for (var i = 0; i < 3; i++)
                              Marker(
                                point: points[i],
                                width: 44,
                                height: 44,
                                child: GestureDetector(
                                  onTap: () => setState(() => selected = i),
                                  child: Center(
                                    child: Container(
                                      width: 30,
                                      height: 30,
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
                    ],
                  ),
                  // Fixed map North compass indicator (North is always straight up on OSM)
                  Positioned(
                    top: 10,
                    right: 10,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: p.cardSurface.withValues(alpha: 0.94),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: p.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.north_rounded,
                            size: 16,
                            color: p.terracotta,
                          ),
                          const SizedBox(width: 2),
                          Text(
                            'Utara peta',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: p.ink,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
              decoration: BoxDecoration(
                color: p.cardSurface,
                border: Border(top: BorderSide(color: p.border)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (boxAdjustMode) ...[
                    _InlineSlider(
                      label: 'Lebar',
                      text: '${box.widthM.round()} m',
                      min: 4,
                      max: 80,
                      value: box.widthM.clamp(4, 80),
                      onChanged: (v) => _applyCenterBox(newWidthM: v),
                    ),
                    _InlineSlider(
                      label: 'Panjang',
                      text: '${box.lengthM.round()} m',
                      min: 4,
                      max: 80,
                      value: box.lengthM.clamp(4, 80),
                      onChanged: (v) => _applyCenterBox(newLengthM: v),
                    ),
                    _InlineSlider(
                      label: 'Putar',
                      text: '${upBearing.round()}°',
                      min: 0,
                      max: 359,
                      value: upBearing.clamp(0, 359),
                      onChanged: (v) => _applyCenterBox(newRotationDeg: v),
                    ),
                  ],
                  Row(
                    children: [
                      Icon(Icons.radar_rounded, size: 17, color: p.forest),
                      const SizedBox(width: 6),
                      Text(
                        'Radius menyatu: ${radiusM.round()} m',
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                      const Spacer(),
                      for (final preset in presets)
                        Padding(
                          padding: const EdgeInsets.only(left: 4),
                          child: ChoiceChip(
                            label: Text('${preset.round()}m'),
                            visualDensity: VisualDensity.compact,
                            selected: (radiusM - preset).abs() < 1,
                            onSelected: (_) => setState(() => radiusM = preset),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    icon: const Icon(Icons.layers_rounded),
                    label: const Text('Gunakan posisi ini'),
                    onPressed: inverted
                        ? null
                        : () => Navigator.pop(context, {
                            'verified': true,
                            'orientationConfirmed': true,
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

class _InlineSlider extends StatelessWidget {
  const _InlineSlider({
    required this.label,
    required this.text,
    required this.min,
    required this.max,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final String text;
  final double min;
  final double max;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 30,
    child: Row(
      children: [
        SizedBox(
          width: 58,
          child: Text(label, style: Theme.of(context).textTheme.bodySmall),
        ),
        Expanded(
          child: Slider(
            min: min,
            max: max,
            value: math.min(max, math.max(min, value)),
            onChanged: onChanged,
          ),
        ),
        SizedBox(
          width: 44,
          child: Text(
            text,
            textAlign: TextAlign.right,
            style: Theme.of(context).textTheme.labelMedium,
          ),
        ),
      ],
    ),
  );
}
