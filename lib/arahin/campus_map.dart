import 'dart:math' as math;

import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import 'brand.dart';
import 'campus.dart';
import 'catalog.dart';
import 'floor_view.dart';
import 'instruments.dart';
import 'location.dart';
import 'plan_geometry.dart';
import 'plan_symbols.dart';

class CampusMap extends StatefulWidget {
  const CampusMap({
    super.key,
    required this.building,
    required this.floor,
    required this.location,
    required this.sensors,
    required this.openFloor,
    required this.onPlace,
    this.catalog,
    this.manage,
    this.activeId = towerId,
    this.confirmed,
    this.browse,
    this.onFloorChanged,
    this.onOpenSearch,
    this.onOpenSensors,
  });

  final String activeId;
  final ConfirmedPlace? confirmed;
  final ValueChanged<String>? browse;
  final CampusCatalog? catalog;
  final ValueChanged<String>? manage;
  final CampusBuilding building;
  final CampusFloor floor;
  final CampusLocation location;
  final Instruments sensors;
  final VoidCallback openFloor;
  final ValueChanged<Place> onPlace;
  final ValueChanged<CampusFloor>? onFloorChanged;
  final VoidCallback? onOpenSearch;
  final VoidCallback? onOpenSensors;

  @override
  State<CampusMap> createState() => _CampusMapState();
}

class _CampusMapState extends State<CampusMap> {
  final controller = MapController();
  final radiusGate = IndoorRadiusGate();
  bool tileFailed = false, centered = false, ready = false, interacted = false;
  double currentZoom = 18.5;

  @override
  void initState() {
    super.initState();
    widget.location.addListener(centerOnce);
  }

  void centerOnce() {
    final p = widget.location.last;
    if (!ready ||
        centered ||
        interacted ||
        !widget.location.fresh ||
        p == null) {
      return;
    }
    centered = true;
    final align = widget.floor.alignment;
    final inside =
        align != null &&
        Geolocator.distanceBetween(
              p.latitude,
              p.longitude,
              align.at(0.5, 0.5).latitude,
              align.at(0.5, 0.5).longitude,
            ) <=
            align.radiusM;
    final targetZoom = inside ? 19.2 : 17.5;
    currentZoom = targetZoom;
    controller.move(LatLng(p.latitude, p.longitude), targetZoom);
  }

  @override
  void didUpdateWidget(CampusMap old) {
    super.didUpdateWidget(old);
    if (old.activeId != widget.activeId) {
      radiusGate.reset();
    }
    if (old.floor != widget.floor && widget.floor.alignment != null && ready) {
      final distance = _distanceToOverlay(widget.floor.alignment!);
      if (distance != null && distance <= widget.floor.alignment!.radiusM) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) controller.move(widget.floor.alignment!.at(.5, .5), 19);
        });
      }
    }
  }

  @override
  void dispose() {
    widget.location.removeListener(centerOnce);
    controller.dispose();
    super.dispose();
  }

  double? _distanceToOverlay(FloorAlignment alignment) {
    final pos = widget.location.last;
    if (pos == null || !widget.location.fresh) return null;
    final target = alignment.at(0.5, 0.5);
    return Geolocator.distanceBetween(
      pos.latitude,
      pos.longitude,
      target.latitude,
      target.longitude,
    );
  }

  @override
  Widget build(BuildContext context) {
    final pal = ArahinPalette.of(context);
    final loc = widget.location;
    final floor = widget.floor;
    final alignment = floor.alignment;
    final catalog = widget.catalog;
    final isManager = widget.manage != null;

    return ListenableBuilder(
      listenable: Listenable.merge([loc, widget.sensors]),
      builder: (context, _) {
        final distanceToActive = alignment == null
            ? null
            : _distanceToOverlay(alignment);
        final showMergedIndoor =
            alignment != null &&
            radiusGate.evaluate(
              distanceM: distanceToActive,
              radiusM: alignment.radiusM,
            );

        final pos = loc.last;
        final bearing = widget.sensors.trueBearing(loc);

        return Stack(
          children: [
            Positioned.fill(
              child: FlutterMap(
                mapController: controller,
                options: MapOptions(
                  onMapReady: () {
                    ready = true;
                    centerOnce();
                  },
                  onPositionChanged: (camera, gesture) {
                    if (gesture) interacted = true;
                    if ((camera.zoom - currentZoom).abs() >= 0.25 && mounted) {
                      setState(() => currentZoom = camera.zoom);
                    }
                  },
                  initialCenter:
                      floor.alignment?.at(.5, .5) ?? widget.building.center,
                  initialZoom: 18.5,
                  maxZoom: 22,
                  interactionOptions: const InteractionOptions(
                    flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                  ),
                ),
                children: [
                  TileLayer(
                    urlTemplate:
                        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'id.arahin.campus',
                    maxNativeZoom: 19,
                    errorTileCallback: (_, _, _) {
                      if (!tileFailed && mounted) {
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted && !tileFailed) {
                            setState(() => tileFailed = true);
                          }
                        });
                      }
                    },
                  ),
                  if (alignment != null && showMergedIndoor)
                    CircleLayer(
                      circles: [
                        CircleMarker(
                          point: alignment.at(0.5, 0.5),
                          radius: alignment.radiusM,
                          useRadiusInMeter: true,
                          color: const Color(0x10185640),
                          borderColor: const Color(0x55185640),
                          borderStrokeWidth: 1.5,
                        ),
                      ],
                    ),
                  if (alignment != null && showMergedIndoor)
                    OverlayImageLayer(
                      overlayImages: [
                        RotatedOverlayImage(
                          topLeftCorner: alignment.topLeft,
                          bottomLeftCorner: alignment.bottomLeft,
                          bottomRightCorner: alignment.at(1, 1),
                          imageProvider: planImage(floor.image),
                          opacity: 0.94,
                        ),
                      ],
                    ),
                  if (alignment != null && showMergedIndoor)
                    PolygonLayer(
                      polygons: [
                        Polygon(
                          points: [
                            alignment.topLeft,
                            alignment.topRight,
                            alignment.at(1, 1),
                            alignment.bottomLeft,
                          ],
                          color: Colors.transparent,
                          borderColor: pal.forest,
                          borderStrokeWidth: 2,
                        ),
                      ],
                    ),
                  MarkerLayer(
                    markers: [
                      for (final pin in catalog?.pins ?? <BuildingPin>[])
                        if (!showMergedIndoor || pin.id != widget.activeId)
                          Marker(
                            point: pin.center,
                            width: 60,
                            height: 60,
                            child: _BuildingPinButton(
                              pin: pin,
                              managed: catalog?.managed?.contains(pin.id),
                              isManager: isManager,
                              onPressed: () {
                                if (widget.manage != null) {
                                  widget.manage!(pin.id);
                                } else if (widget.browse != null) {
                                  widget.browse!(pin.id);
                                } else if (pin.id == towerId) {
                                  widget.openFloor();
                                } else {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        '${pin.name} · denah belum tersedia',
                                      ),
                                    ),
                                  );
                                }
                              },
                            ),
                          ),
                      if (!showMergedIndoor &&
                          (catalog == null || !catalog.hasCatalog))
                        Marker(
                          point: widget.building.center,
                          width: 60,
                          height: 60,
                          child: _BuildingPinButton(
                            pin: BuildingPin.fromJson({
                              'id': towerId,
                              'name': widget.building.name,
                              'latitude': widget.building.center.latitude,
                              'longitude': widget.building.center.longitude,
                            }),
                            managed: true,
                            isManager: isManager,
                            onPressed: widget.manage == null
                                ? (widget.browse == null
                                      ? widget.openFloor
                                      : () => widget.browse!(towerId))
                                : () => widget.manage!(towerId),
                          ),
                        ),
                      if (alignment != null && showMergedIndoor)
                        for (final p in floor.places)
                          Marker(
                            point: alignment.at(
                              p.x / floor.width,
                              p.y / floor.length,
                            ),
                            width: currentZoom >= 20.0
                                ? 84
                                : (p.kind == 'classroom' ? 42 : 28),
                            height: currentZoom >= 20.0 ? 28 : 24,
                            child: _MergedRoomPin(
                              place: p,
                              compact: currentZoom < 20.0,
                              confirmed:
                                  widget.confirmed?.floor == floor.number &&
                                  widget.confirmed?.id == p.id,
                              onTap: () => widget.onPlace(p),
                            ),
                          ),
                    ],
                  ),
                  if (pos != null && loc.fresh)
                    CircleLayer(
                      circles: [
                        CircleMarker(
                          point: LatLng(pos.latitude, pos.longitude),
                          radius: pos.accuracy,
                          useRadiusInMeter: true,
                          color: const Color(0x241E60A8),
                          borderColor: const Color(0xff1E60A8),
                          borderStrokeWidth: 1.2,
                        ),
                      ],
                    ),
                  if (pos != null && loc.fresh)
                    MarkerLayer(
                      markers: [
                        Marker(
                          point: LatLng(pos.latitude, pos.longitude),
                          width: 40,
                          height: 40,
                          child: Semantics(
                            label: 'Posisi perangkat',
                            child: bearing == null
                                ? Icon(
                                    Icons.my_location_rounded,
                                    color: pal.gpsBlue,
                                  )
                                : Transform.rotate(
                                    angle: bearing * math.pi / 180,
                                    child: Icon(
                                      Icons.navigation_rounded,
                                      color: pal.gpsBlue,
                                    ),
                                  ),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),

            // Top floating search bar + status chips
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Material(
                              color: pal.cardSurface,
                              elevation: 2,
                              shadowColor: const Color(0x1E000000),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(999),
                                side: BorderSide(color: pal.border),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: widget.onOpenSearch,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 12,
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.search_rounded,
                                        color: pal.forest,
                                        size: 21,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          isManager
                                              ? 'Cari atau ketuk pin gedung'
                                              : 'Cari gedung atau ruang kampus',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: pal.mutedInk,
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ),
                                      ArahinStatusPill(
                                        label: isManager ? 'Pengelola' : 'ARAHIN',
                                        background: isManager
                                            ? pal.terracottaSoft
                                            : pal.forestSoft,
                                        foreground: isManager
                                            ? pal.terracotta
                                            : pal.forest,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (widget.onOpenSensors != null) ...[
                            const SizedBox(width: 8),
                            Material(
                              color: pal.cardSurface,
                              elevation: 2,
                              shadowColor: const Color(0x1E000000),
                              shape: CircleBorder(
                                side: BorderSide(color: pal.border),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: IconButton(
                                tooltip: 'Cek sensor',
                                icon: Icon(
                                  Icons.sensors_rounded,
                                  color: pal.forest,
                                ),
                                onPressed: widget.onOpenSensors,
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          if (catalog != null)
                            Material(
                              color: pal.cardSurface.withValues(alpha: 0.94),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(999),
                                side: BorderSide(color: pal.border),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: catalog.loading ? null : catalog.refresh,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 11,
                                    vertical: 6,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.refresh_rounded,
                                        size: 14,
                                        color: pal.forest,
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        catalog.status,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: pal.ink,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          if (alignment != null)
                            ArahinStatusPill(
                              label: showMergedIndoor
                                  ? 'Denah menyatu · dalam radius ${alignment.radiusM.round()} m'
                                  : distanceToActive != null
                                  ? '${distanceToActive.round()} m · ketuk pin untuk denah'
                                  : 'Di luar radius · ketuk pin gedung',
                              background: showMergedIndoor
                                  ? pal.forest
                                  : pal.cardSurface.withValues(alpha: 0.94),
                              foreground: showMergedIndoor
                                  ? Colors.white
                                  : pal.ink,
                              icon: showMergedIndoor
                                  ? Icons.layers_rounded
                                  : Icons.radar_rounded,
                            ),
                        ],
                      ),
                      if (tileFailed) ...[
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: pal.terracottaSoft,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            'Sebagian peta kampus belum termuat. Denah tetap tersedia.',
                            style: TextStyle(
                              fontSize: 12,
                              color: pal.ink,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),

            // Right floating controls: floor switcher (when merged) + GPS button
            Positioned(
              right: 14,
              bottom: 206,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (showMergedIndoor &&
                      widget.building.floors.length > 1 &&
                      widget.onFloorChanged != null) ...[
                    Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: pal.cardSurface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: pal.border),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x1E000000),
                            blurRadius: 8,
                            offset: Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final f in widget.building.floors.reversed)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: () => widget.onFloorChanged!(f),
                                child: Container(
                                  width: 40,
                                  height: 36,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: f.number == floor.number
                                        ? pal.forest
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    'L${f.number}',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: f.number == floor.number
                                          ? Colors.white
                                          : pal.ink,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  Material(
                    color: pal.cardSurface,
                    elevation: 2,
                    shadowColor: const Color(0x1E000000),
                    shape: CircleBorder(side: BorderSide(color: pal.border)),
                    clipBehavior: Clip.antiAlias,
                    child: IconButton(
                      tooltip: loc.fresh
                          ? 'Pusatkan ke perangkat'
                          : 'Aktifkan lokasi',
                      icon: Icon(
                        Icons.my_location_rounded,
                        color: loc.fresh ? pal.gpsBlue : pal.forest,
                      ),
                      onPressed: loc.requesting
                          ? null
                          : () {
                              if (loc.fresh) {
                                controller.move(
                                  LatLng(
                                    loc.last!.latitude,
                                    loc.last!.longitude,
                                  ),
                                  18,
                                );
                              } else {
                                loc.enableFromUser();
                              }
                            },
                    ),
                  ),
                ],
              ),
            ),

            // Bottom floating building action card + OSM attribution
            Positioned(
              left: 14,
              right: 14,
              bottom: 10,
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    GestureDetector(
                      onTap: () => showDialog<void>(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: const Text('Lisensi peta kampus'),
                          content: const SelectableText(
                            '© OpenStreetMap contributors · ODbL 1.0\nwww.openstreetmap.org/copyright',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: const Text('Tutup'),
                            ),
                          ],
                        ),
                      ),
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: pal.cardSurface.withValues(alpha: 0.9),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '© OpenStreetMap contributors',
                          style: TextStyle(fontSize: 10.5, color: pal.mutedInk),
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                      decoration: BoxDecoration(
                        color: pal.cardSurface,
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: pal.border),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x1A000000),
                            blurRadius: 14,
                            offset: Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              ArahinIconBadge(
                                icon: isManager
                                    ? Icons.apartment_rounded
                                    : Icons.layers_outlined,
                                background: isManager
                                    ? pal.terracottaSoft
                                    : pal.forestSoft,
                                foreground: isManager
                                    ? pal.terracotta
                                    : pal.forest,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      widget.building.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(
                                        context,
                                      ).textTheme.titleMedium,
                                    ),
                                    Text(
                                      loc.enabled && !loc.precise
                                          ? '${loc.summary} · Izin lokasi perkiraan'
                                          : loc.summary,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(
                                        context,
                                      ).textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          if (widget.confirmed case final c?) ...[
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: pal.terracottaSoft,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '${c.name} · Lantai ${c.floor}',
                                style: TextStyle(
                                  color: pal.ink,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),
                          FilledButton.icon(
                            style: isManager
                                ? FilledButton.styleFrom(
                                    backgroundColor: pal.terracotta,
                                  )
                                : null,
                            onPressed: isManager
                                ? () => widget.manage!(widget.activeId)
                                : widget.browse == null
                                ? widget.openFloor
                                : () => widget.browse!(widget.activeId),
                            icon: Icon(
                              isManager
                                  ? Icons.architecture_rounded
                                  : Icons.layers_outlined,
                            ),
                            label: Text(
                              isManager ? 'Kelola gedung ini' : 'Buka denah',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _BuildingPinButton extends StatelessWidget {
  const _BuildingPinButton({
    required this.pin,
    required this.managed,
    required this.isManager,
    required this.onPressed,
  });

  final BuildingPin pin;
  final bool? managed;
  final bool isManager;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final pal = ArahinPalette.of(context);
    final tooltip =
        '${pin.name} · ${managed == null
            ? "Status klaim belum tersedia"
            : managed!
            ? "Sudah dikelola"
            : "Belum diklaim"}';
    final bg = managed == true
        ? pal.forest
        : isManager
        ? pal.terracotta
        : pal.ink;

    return Tooltip(
      message: tooltip,
      child: Material(
        color: bg,
        shape: const CircleBorder(
          side: BorderSide(color: Colors.white, width: 2.5),
        ),
        elevation: 3,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: Center(
            child: Icon(
              managed == true
                  ? Icons.verified_rounded
                  : Icons.apartment_rounded,
              color: Colors.white,
              size: 24,
            ),
          ),
        ),
      ),
    );
  }
}

class _MergedRoomPin extends StatelessWidget {
  const _MergedRoomPin({
    required this.place,
    required this.confirmed,
    required this.onTap,
    this.compact = false,
  });

  final Place place;
  final bool confirmed;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pal = ArahinPalette.of(context);
    final spec = roomKindSpec(place.kind);
    final shortLabel = place.kind == 'classroom'
        ? place.id
        : place.name
            .replaceFirst('Toilet perempuan', 'WC P')
            .replaceFirst('Toilet laki-laki', 'WC L')
            .replaceFirst('Toilet ', 'WC ')
            .replaceFirst('Tangga ', 'Tg. ');

    // Compact mode (zoom < 20): classrooms show crisp room number pill;
    // facilities show 24x24 color-coded icon badges to prevent label collisions.
    if (compact && place.kind != 'classroom') {
      return Center(
        child: Tooltip(
          message: place.name,
          child: Material(
            color: confirmed ? pal.terracotta : spec.color,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: const BorderSide(color: Colors.white, width: 1.5),
            ),
            elevation: 2,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: SizedBox(
                width: 24,
                height: 24,
                child: Icon(spec.icon, size: 13.5, color: Colors.white),
              ),
            ),
          ),
        ),
      );
    }

    return Center(
      child: Tooltip(
        message: place.name,
        child: Material(
          color: confirmed ? pal.terracotta : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(999),
            side: BorderSide(
              color: confirmed ? Colors.white : spec.color,
              width: 1.4,
            ),
          ),
          elevation: 2,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 5 : 6,
                vertical: compact ? 2 : 3,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!compact) ...[
                    Icon(
                      spec.icon,
                      size: 12,
                      color: confirmed ? Colors.white : spec.color,
                    ),
                    const SizedBox(width: 3),
                  ],
                  Flexible(
                    child: Text(
                      shortLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: compact ? 10 : 10.5,
                        fontWeight: FontWeight.w800,
                        color: confirmed ? Colors.white : pal.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
