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

class MergedFloorOverlay {
  const MergedFloorOverlay({
    required this.buildingId,
    required this.building,
    required this.floor,
  });

  final String buildingId;
  final CampusBuilding building;
  final CampusFloor floor;
}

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
    this.presetPins = const [],
    this.localBuildingIds = const {},
    this.extraOverlays = const [],
    this.manage,
    this.onClaimManualBuilding,
    this.onFocusBuilding,
    this.activeId = towerId,
    this.confirmed,
    this.browse,
    this.onFloorChanged,
    this.onEditMergedFloor,
    this.onOpenDirection,
    this.onOpenSearch,
    this.onOpenVoiceSearch,
    this.onOpenSensors,
  });

  final String activeId;
  final ConfirmedPlace? confirmed;
  final ValueChanged<String>? browse;
  final CampusCatalog? catalog;
  final List<BuildingPin> presetPins;
  final Set<String> localBuildingIds;
  final List<MergedFloorOverlay> extraOverlays;
  final ValueChanged<String>? manage;
  final ValueChanged<LatLng>? onClaimManualBuilding;
  final ValueChanged<String>? onFocusBuilding;
  final CampusBuilding building;
  final CampusFloor floor;
  final CampusLocation location;
  final Instruments sensors;
  final VoidCallback openFloor;
  final ValueChanged<Place> onPlace;
  final ValueChanged<CampusFloor>? onFloorChanged;
  final VoidCallback? onEditMergedFloor;
  final VoidCallback? onOpenDirection;
  final VoidCallback? onOpenSearch;
  final VoidCallback? onOpenVoiceSearch;
  final VoidCallback? onOpenSensors;

  @override
  State<CampusMap> createState() => _CampusMapState();
}

class _CampusMapState extends State<CampusMap> {
  final controller = MapController();
  final radiusGate = IndoorRadiusGate();
  bool tileFailed = false, centered = false, ready = false, interacted = false;
  double currentZoom = 18.5;
  LatLng? viewportCenter;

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
    final targetZoom = inside
        ? (align.radiusM <= 25.0 ? 20.8 : 19.2)
        : 17.5;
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

  List<BuildingPin> _allPins() {
    final map = <String, BuildingPin>{
      for (final p in widget.presetPins) p.id: p,
      for (final p in widget.catalog?.pins ?? <BuildingPin>[]) p.id: p,
    };
    map.putIfAbsent(
      towerId,
      () => BuildingPin(
        id: towerId,
        name: widget.building.name,
        center: widget.building.center,
      ),
    );
    return map.values.toList(growable: false);
  }

  void _onPinTapped(BuildingPin pin, bool? managed) {
    final isManaged =
        managed == true ||
        pin.id == towerId ||
        widget.localBuildingIds.contains(pin.id);
    if (widget.manage != null) {
      if (isManaged) {
        widget.manage!(pin.id);
        return;
      }
      _showClaimBuildingSheet(pin);
      return;
    }
    if (isManaged) {
      if (widget.browse != null) {
        widget.browse!(pin.id);
      } else if (pin.id == towerId) {
        widget.openFloor();
      }
      return;
    }
    _showVisitorUnclaimedSheet(pin);
  }

  void _showClaimBuildingSheet(BuildingPin pin) {
    final pal = ArahinPalette.of(context);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: pal.cardSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  ArahinIconBadge(
                    icon: Icons.apartment_rounded,
                    background: pal.terracottaSoft,
                    foreground: pal.terracotta,
                    size: 46,
                    iconSize: 24,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          pin.name,
                          style: Theme.of(ctx).textTheme.headlineSmall,
                        ),
                        Text(
                          'Belum diklaim · Tersedia untuk dikelola',
                          style: Theme.of(ctx).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'Anda dapat mengajukan klaim gedung ini dengan melampirkan minimal 1 lantai denah indoor (bentuk gedung peta akan disesuaikan otomatis di Studio Denah).',
                style: Theme.of(ctx).textTheme.bodyMedium,
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: pal.terracotta),
                onPressed: () {
                  Navigator.pop(ctx);
                  widget.manage!(pin.id);
                },
                icon: const Icon(Icons.architecture_rounded),
                label: const Text('Ajukan klaim dan buat denah'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showVisitorUnclaimedSheet(BuildingPin pin) {
    final pal = ArahinPalette.of(context);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: pal.cardSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  ArahinIconBadge(
                    icon: Icons.apartment_rounded,
                    background: pal.softSurface,
                    foreground: pal.ink,
                    size: 46,
                    iconSize: 24,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          pin.name,
                          style: Theme.of(ctx).textTheme.headlineSmall,
                        ),
                        Text(
                          'Denah indoor belum tersedia',
                          style: Theme.of(ctx).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'Pengelola gedung ini belum menerbitkan denah lantai. Jika Anda pengurus gedung, beralih ke Mode Pengelola di Pengaturan untuk mengklaim gedung ini.',
                style: Theme.of(ctx).textTheme.bodyMedium,
              ),
              const SizedBox(height: 16),
              OutlinedButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Tutup'),
              ),
            ],
          ),
        ),
      ),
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
    final allPins = _allPins();
    final floorNumbers = [for (final f in widget.building.floors) f.number];

    return ListenableBuilder(
      listenable: loc,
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
        final visibleExtraOverlays = <MergedFloorOverlay>[
          for (final extra in widget.extraOverlays)
            if (extra.buildingId != widget.activeId &&
                extra.floor.alignment != null)
              if (() {
                final d = _distanceToOverlay(extra.floor.alignment!);
                return d != null && d <= extra.floor.alignment!.radiusM;
              }())
                extra,
        ];
        final mergedBuildingIds = <String>{
          if (showMergedIndoor) widget.activeId,
          for (final o in visibleExtraOverlays) o.buildingId,
        };
        final isSmallHouse = floor.width <= 12.0 || floor.length <= 16.0;

        final pos = loc.last;
        final isFarFromActive =
            pos != null &&
            loc.fresh &&
            mergedBuildingIds.isEmpty &&
            distanceToActive != null &&
            distanceToActive > 250.0;
        final manualTargetCenter =
            viewportCenter ??
            (pos != null && loc.fresh
                ? LatLng(pos.latitude, pos.longitude)
                : widget.building.center);

        return Stack(
          children: [
            Positioned.fill(
              child: FlutterMap(
                key: const ValueKey('campus-flutter-map'),
                mapController: controller,
                options: MapOptions(
                  onMapReady: () {
                    ready = true;
                    centerOnce();
                  },
                  onPositionChanged: (camera, gesture) {
                    viewportCenter = camera.center;
                    if (gesture) interacted = true;
                    final nextZoom = camera.zoom;
                    if ((nextZoom - currentZoom).abs() >= 0.25 && mounted) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted && (nextZoom - currentZoom).abs() >= 0.25) {
                          setState(() => currentZoom = nextZoom);
                        }
                      });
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
                    key: const ValueKey('campus-osm-tiles'),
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
                  CircleLayer(
                    key: const ValueKey('campus-radius-circle'),
                    circles: [
                      if (alignment != null && showMergedIndoor)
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
                  if (visibleExtraOverlays.isNotEmpty ||
                      (alignment != null && showMergedIndoor))
                    OverlayImageLayer(
                      key: const ValueKey('campus-indoor-overlays'),
                      overlayImages: [
                        for (final extra in visibleExtraOverlays)
                          RotatedOverlayImage(
                            topLeftCorner: extra.floor.alignment!.topLeft,
                            bottomLeftCorner: extra.floor.alignment!.bottomLeft,
                            bottomRightCorner: extra.floor.alignment!.at(1, 1),
                            imageProvider: planImage(extra.floor.image),
                            opacity: 0.90,
                          ),
                        if (alignment != null && showMergedIndoor)
                          RotatedOverlayImage(
                            topLeftCorner: alignment.topLeft,
                            bottomLeftCorner: alignment.bottomLeft,
                            bottomRightCorner: alignment.at(1, 1),
                            imageProvider: planImage(floor.image),
                            opacity: 0.94,
                          ),
                      ],
                    ),
                  PolygonLayer(
                    key: const ValueKey('campus-overlay-borders'),
                    polygons: [
                      for (final extra in visibleExtraOverlays)
                        Polygon(
                          points: [
                            extra.floor.alignment!.topLeft,
                            extra.floor.alignment!.topRight,
                            extra.floor.alignment!.at(1, 1),
                            extra.floor.alignment!.bottomLeft,
                          ],
                          color: Colors.transparent,
                          borderColor: pal.forest.withValues(alpha: 0.65),
                          borderStrokeWidth: 1.5,
                        ),
                      if (alignment != null && showMergedIndoor)
                        Polygon(
                          points: [
                            alignment.topLeft,
                            alignment.topRight,
                            alignment.at(1, 1),
                            alignment.bottomLeft,
                          ],
                          color: Colors.transparent,
                          borderColor: pal.forest,
                          borderStrokeWidth: 2.2,
                        ),
                    ],
                  ),
                  MarkerLayer(
                    key: const ValueKey('campus-pins-layer'),
                    markers: [
                      for (final pin in allPins)
                        if (!mergedBuildingIds.contains(pin.id))
                          Marker(
                            key: ValueKey('bpin-${pin.id}'),
                            point: pin.center,
                            width: currentZoom >= 17.2 ? 128 : 54,
                            height: currentZoom >= 17.2 ? 68 : 54,
                            child: _BuildingPinButton(
                              pin: pin,
                              managed:
                                  (catalog?.managed?.contains(pin.id) ??
                                      false) ||
                                  pin.id == towerId ||
                                  widget.localBuildingIds.contains(pin.id),
                              isManager: isManager,
                              showLabel: currentZoom >= 17.2,
                              onPressed: () => _onPinTapped(
                                pin,
                                catalog?.managed?.contains(pin.id),
                              ),
                            ),
                          ),
                      // Compact focus-switch badge on adjacent overlaid buildings
                      for (final extra in visibleExtraOverlays)
                        Marker(
                          key: ValueKey('extra-${extra.buildingId}'),
                          point: extra.floor.alignment!.at(0.5, -0.08),
                          width: 136,
                          height: 28,
                          child: Center(
                            child: Material(
                              color: pal.cardSurface.withValues(alpha: 0.96),
                              elevation: 2,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(999),
                                side: BorderSide(color: pal.forest, width: 1.3),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: () =>
                                    widget.onFocusBuilding?.call(
                                      extra.buildingId,
                                    ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.layers_rounded,
                                        size: 12,
                                        color: pal.forest,
                                      ),
                                      const SizedBox(width: 4),
                                      Flexible(
                                        child: Text(
                                          '${extra.building.name} · L${extra.floor.number}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w800,
                                            color: pal.ink,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (alignment != null &&
                          showMergedIndoor &&
                          (!isSmallHouse || currentZoom >= 20.0))
                        for (final p in floor.places)
                          Marker(
                            key: ValueKey(
                              'rpin-${widget.activeId}-${floor.number}-${p.id}',
                            ),
                            point: alignment.at(
                              p.x / floor.width,
                              p.y / floor.length,
                            ),
                            width: isSmallHouse
                                ? (currentZoom >= 21.5 ? 66 : 26)
                                : currentZoom >= 20.0
                                ? 84
                                : (_isNumberedRoom(p)
                                      ? (floor.places.length > 14 ? 32 : 44)
                                      : (floor.places.length > 14 ? 22 : 28)),
                            height: isSmallHouse
                                ? (currentZoom >= 21.5 ? 24 : 26)
                                : currentZoom >= 20.0
                                ? 28
                                : (floor.places.length > 14 ? 18 : 24),
                            child: _MergedRoomPin(
                              place: p,
                              compact: isSmallHouse
                                  ? currentZoom < 21.5
                                  : currentZoom < 20.0,
                              forceIconOnly: isSmallHouse && currentZoom < 21.5,
                              dense: isSmallHouse || floor.places.length > 14,
                              confirmed:
                                  widget.confirmed?.floor == floor.number &&
                                  widget.confirmed?.id == p.id,
                              onTap: () => widget.onPlace(p),
                            ),
                          ),
                    ],
                  ),
                  CircleLayer(
                    key: const ValueKey('campus-gps-accuracy'),
                    circles: [
                      if (pos != null && loc.fresh)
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
                  MarkerLayer(
                    key: const ValueKey('campus-gps-dot'),
                    markers: [
                      if (pos != null && loc.fresh)
                        Marker(
                          key: const ValueKey('gps-user-dot'),
                          point: LatLng(pos.latitude, pos.longitude),
                          width: 40,
                          height: 40,
                          child: ListenableBuilder(
                            listenable: widget.sensors,
                            builder: (context, _) {
                              final bearing = widget.sensors.trueBearing(loc);
                              return Semantics(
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
                              );
                            },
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
                              child: Row(
                                children: [
                                  Expanded(
                                    child: InkWell(
                                      onTap: widget.onOpenSearch,
                                      child: Padding(
                                        padding: const EdgeInsets.fromLTRB(
                                          14,
                                          12,
                                          6,
                                          12,
                                        ),
                                        child: Row(
                                          children: [
                                            Icon(
                                              Icons.search_rounded,
                                              color: pal.forest,
                                              size: 21,
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Text(
                                                isManager
                                                    ? 'Cari bangunan atau ruang'
                                                    : 'Cari bangunan atau ruang',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: pal.mutedInk,
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.w500,
                                                ),
                                              ),
                                            ),
                                            ArahinStatusPill(
                                              label: isManager
                                                  ? 'Pengelola'
                                                  : 'ARAHIN',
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
                                  if (widget.onOpenVoiceSearch != null)
                                    IconButton(
                                      tooltip: 'Cari ruang dengan suara AI',
                                      icon: Icon(
                                        Icons.mic_rounded,
                                        color: pal.terracotta,
                                        size: 22,
                                      ),
                                      onPressed: widget.onOpenVoiceSearch,
                                    ),
                                ],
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
                          if (catalog != null && catalog.offline)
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
                                        Icons.cloud_off_rounded,
                                        size: 14,
                                        color: pal.terracotta,
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        'Mode offline · denah tersimpan siap',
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
                          if (alignment != null &&
                              (mergedBuildingIds.isNotEmpty ||
                                  distanceToActive == null ||
                                  distanceToActive <= 500.0))
                            ArahinStatusPill(
                              label: mergedBuildingIds.length > 1
                                  ? '${mergedBuildingIds.length} denah menyatu · fokus ${widget.building.name} Lt. ${floor.number}'
                                  : showMergedIndoor
                                  ? 'Denah menyatu · Lt. ${floor.number} · radius ${alignment.radiusM.round()} m'
                                  : visibleExtraOverlays.isNotEmpty
                                  ? 'Denah menyatu · ${visibleExtraOverlays.first.building.name} Lt. ${visibleExtraOverlays.first.floor.number}'
                                  : distanceToActive != null
                                  ? '${distanceToActive.round()} m · ketuk pin untuk denah'
                                  : 'Ketuk pin bangunan untuk denah',
                              background: mergedBuildingIds.isNotEmpty
                                  ? pal.forest
                                  : pal.cardSurface.withValues(alpha: 0.94),
                              foreground: mergedBuildingIds.isNotEmpty
                                  ? Colors.white
                                  : pal.ink,
                              icon: mergedBuildingIds.isNotEmpty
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
                            'Sebagian peta belum termuat. Denah tersimpan tetap tersedia.',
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

            // Bottom-left Google Maps-style vertical floor pill switcher (Item #9)
            if (showMergedIndoor &&
                floorNumbers.length > 1 &&
                widget.onFloorChanged != null)
              Positioned(
                left: 14,
                bottom: 206,
                child: ArahinFloorPillSwitcher(
                  floors: floorNumbers,
                  activeFloor: floor.number,
                  onSelected: (floorNum) {
                    final target = widget.building.floors
                        .where((f) => f.number == floorNum)
                        .firstOrNull;
                    if (target != null) widget.onFloorChanged!(target);
                  },
                ),
              ),

            // Right floating controls: Edit Denah (manager merged), Direction, & GPS
            Positioned(
              right: 14,
              bottom: 206,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (showMergedIndoor &&
                      isManager &&
                      widget.onEditMergedFloor != null) ...[
                    Material(
                      color: pal.cardSurface,
                      elevation: 3,
                      shadowColor: const Color(0x22000000),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: BorderSide(color: pal.terracotta, width: 1.4),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: widget.onEditMergedFloor,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.edit_location_alt_outlined,
                                color: pal.terracotta,
                                size: 22,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Edit',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: pal.terracotta,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (showMergedIndoor && widget.onOpenDirection != null) ...[
                    Material(
                      color: pal.forest,
                      elevation: 3,
                      shadowColor: const Color(0x22000000),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: IconButton(
                        tooltip: 'Arahkan antar ruang',
                        icon: const Icon(
                          Icons.directions_rounded,
                          color: Colors.white,
                        ),
                        onPressed: widget.onOpenDirection,
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (isManager &&
                      !isFarFromActive &&
                      widget.onClaimManualBuilding != null) ...[
                    Material(
                      color: pal.cardSurface,
                      elevation: 2,
                      shadowColor: const Color(0x1E000000),
                      shape: CircleBorder(
                        side: BorderSide(color: pal.terracotta, width: 1.2),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: IconButton(
                        tooltip: 'Klaim bangunan baru di peta',
                        icon: Icon(
                          Icons.add_location_alt_outlined,
                          color: pal.terracotta,
                        ),
                        onPressed: () =>
                            widget.onClaimManualBuilding!(manualTargetCenter),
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
                          title: const Text('Lisensi peta'),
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
                    if (isFarFromActive)
                      if (isManager && widget.onClaimManualBuilding != null)
                        Align(
                          alignment: Alignment.center,
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: pal.terracotta,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 14,
                              ),
                            ),
                            onPressed: () => widget.onClaimManualBuilding!(
                              manualTargetCenter,
                            ),
                            icon: const Icon(Icons.add_location_alt_outlined),
                            label: const Text('Klaim bangunan di lokasi ini'),
                          ),
                        )
                      else
                        const SizedBox.shrink()
                    else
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
                                      showMergedIndoor
                                          ? '${widget.building.name} · Lt. ${floor.number}'
                                          : widget.building.name,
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
                          if (isManager &&
                              showMergedIndoor &&
                              widget.onEditMergedFloor != null)
                            Row(
                              children: [
                                Expanded(
                                  flex: 3,
                                  child: FilledButton.icon(
                                    style: FilledButton.styleFrom(
                                      backgroundColor: pal.terracotta,
                                    ),
                                    onPressed: widget.onEditMergedFloor,
                                    icon: const Icon(Icons.edit_outlined),
                                    label: Text('Edit denah Lt. ${floor.number}'),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  flex: 2,
                                  child: OutlinedButton(
                                    onPressed: () =>
                                        widget.manage!(widget.activeId),
                                    child: const Text('Kelola'),
                                  ),
                                ),
                              ],
                            )
                          else if (!isManager &&
                              showMergedIndoor &&
                              widget.onOpenDirection != null)
                            Row(
                              children: [
                                Expanded(
                                  flex: 3,
                                  child: FilledButton.icon(
                                    onPressed: widget.browse == null
                                        ? widget.openFloor
                                        : () => widget.browse!(widget.activeId),
                                    icon: const Icon(Icons.layers_outlined),
                                    label: const Text('Buka denah'),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  flex: 2,
                                  child: OutlinedButton.icon(
                                    onPressed: widget.onOpenDirection,
                                    icon: const Icon(
                                      Icons.directions_rounded,
                                      size: 18,
                                    ),
                                    label: const Text('Arahkan'),
                                  ),
                                ),
                              ],
                            )
                          else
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

bool _isNumberedRoom(Place p) =>
    p.kind == 'classroom' || RegExp(r'^\d{3,4}[A-Za-z]?$').hasMatch(p.id);

class _BuildingPinButton extends StatelessWidget {
  const _BuildingPinButton({
    required this.pin,
    required this.managed,
    required this.isManager,
    required this.showLabel,
    required this.onPressed,
  });

  final BuildingPin pin;
  final bool? managed;
  final bool isManager;
  final bool showLabel;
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

    return Semantics(
      label: tooltip,
      button: true,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Material(
              color: bg,
              shape: const CircleBorder(
                side: BorderSide(color: Colors.white, width: 2.2),
              ),
              elevation: 3,
              child: SizedBox(
                width: 38,
                height: 38,
                child: Icon(
                  pin.category == 'house'
                      ? Icons.home_rounded
                      : managed == true
                      ? Icons.verified_rounded
                      : Icons.apartment_rounded,
                  color: Colors.white,
                  size: 20,
                ),
              ),
            ),
            if (showLabel) ...[
              const SizedBox(height: 2),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.94),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: managed == true ? pal.forest : pal.border,
                    width: 1,
                  ),
                ),
                child: Text(
                  pin.name.replaceFirst('Departemen ', '').replaceFirst(' ITS', ''),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                    color: pal.ink,
                  ),
                ),
              ),
            ],
          ],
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
    this.forceIconOnly = false,
    this.dense = false,
  });

  final Place place;
  final bool confirmed;
  final bool compact;
  final bool forceIconOnly;
  final bool dense;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pal = ArahinPalette.of(context);
    final spec = roomKindSpec(place.kind);
    final shortLabel = compactPlaceLabel(place);
    final numbered = _isNumberedRoom(place);

    if (forceIconOnly || (compact && !numbered)) {
      final box = dense ? 22.0 : 24.0;
      return Center(
        child: Semantics(
          label: place.name,
          button: true,
          child: Material(
            color: confirmed ? pal.terracotta : spec.color,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(dense ? 6 : 8),
              side: const BorderSide(color: Colors.white, width: 1.3),
            ),
            elevation: 2,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: SizedBox(
                width: box,
                height: box,
                child: Icon(
                  spec.icon,
                  size: dense ? 11.5 : 13.5,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Center(
      child: Semantics(
        label: place.name,
        button: true,
        child: Material(
          color: confirmed ? pal.terracotta : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(999),
            side: BorderSide(
              color: confirmed ? Colors.white : spec.color,
              width: dense && compact ? 1.1 : 1.4,
            ),
          ),
          elevation: 2,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? (dense ? 3.5 : 5) : 6,
                vertical: compact ? (dense ? 1.0 : 2) : 3,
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
                        fontSize: compact ? (dense ? 8.2 : 10) : 10.5,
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
