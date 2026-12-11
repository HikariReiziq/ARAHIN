import 'dart:typed_data';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import 'brand.dart';
import 'campus.dart';

class PlanAlignmentPage extends StatefulWidget {
  const PlanAlignmentPage({
    super.key,
    required this.center,
    required this.preview,
    this.initial,
  });
  final LatLng center;
  final Uint8List preview;
  final Json? initial;
  @override
  State<PlanAlignmentPage> createState() => _PlanAlignmentPageState();
}

class _PlanAlignmentPageState extends State<PlanAlignmentPage> {
  static const keys = ['topLeft', 'topRight', 'bottomLeft'];
  static const labels = ['Kiri atas', 'Kanan atas', 'Kiri bawah'];
  static const presets = [15.0, 25.0, 50.0, 100.0];

  int selected = 0;
  late double radiusM = (() {
    final raw = widget.initial?['radiusM'];
    if (raw is num && raw.isFinite) {
      return raw.toDouble().clamp(10.0, 150.0);
    }
    return FloorAlignment.defaultRadiusM;
  })();

  late final points = List.generate(3, (i) {
    final pair = widget.initial?[keys[i]];
    if (pair != null) return LatLng(pair[0], pair[1]);
    const meters = Distance();
    final edge = meters.offset(widget.center, 15, i == 2 ? 180 : 0);
    return meters.offset(edge, 20, i == 1 ? 90 : 270);
  });

  late final image = MemoryImage(widget.preview);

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

    return Scaffold(
      backgroundColor: p.warmPaper,
      appBar: AppBar(title: const Text('Pasang pada peta')),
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
                    'Pilih sudut denah lalu ketuk titiknya pada gedung. Atur juga radius jangkauan agar denah otomatis menyatu saat pengunjung berada di dalam radius.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (var i = 0; i < 3; i++)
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
                    ],
                  ),
                ],
              ),
            ),
            Expanded(
              child: FlutterMap(
                options: MapOptions(
                  initialCenter: widget.center,
                  initialZoom: 18.5,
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
                  CircleLayer(
                    circles: [
                      CircleMarker(
                        point: overlayCenter,
                        radius: radiusM,
                        useRadiusInMeter: true,
                        color: const Color(0x1C185640),
                        borderColor: p.forest,
                        borderStrokeWidth: 2,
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
                        opacity: .62,
                      ),
                    ],
                  ),
                  MarkerLayer(
                    markers: [
                      for (var i = 0; i < 3; i++)
                        Marker(
                          point: points[i],
                          width: 32,
                          height: 32,
                          child: IgnorePointer(
                            child: CircleAvatar(
                              backgroundColor: i == selected
                                  ? p.terracotta
                                  : p.forest,
                              child: Text(
                                '${i + 1}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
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
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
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
                          'Radius denah menyatu di peta: ${radiusM.round()} meter',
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
                    onPressed: area >= -1e-12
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
