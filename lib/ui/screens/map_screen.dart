import 'dart:math' as math;

import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_tabs.dart';
import '../../core/geo/coordinate_converter.dart';
import '../../core/theme/app_theme.dart';
import '../../data/building_providers.dart';
import '../../data/models/building_data.dart';
import '../../positioning/positioning_providers.dart';
import '../../positioning/positioning_state.dart';
import '../../routing/route_result.dart';
import '../../routing/routing_providers.dart';
import '../navigation/app_shell.dart';

/// Optional custom [TileProvider] for [MapScreen] (overridden in widget tests
/// to avoid live network tile requests).
final mapTileProviderProvider = Provider<TileProvider?>((ref) => null);

/// Screen 1: Interactive OSM + Tower 2 ITS floor plan map with A* routing.
class MapScreen extends ConsumerStatefulWidget {
  const MapScreen({super.key});

  @override
  ConsumerState<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends ConsumerState<MapScreen> {
  static const String _osmUserAgentPackageName = 'com.fauzan.navbuilding';
  static const double _defaultZoom = 19.8;

  final MapController _mapController = MapController();
  bool _isSettingPosition = false;

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  void _recenter(CoordinateConverter converter) {
    _mapController.move(converter.buildingCenter, _defaultZoom);
  }

  @override
  Widget build(BuildContext context) {
    final buildingAsync = ref.watch(buildingDataProvider);
    final selectedFloor = ref.watch(selectedFloorProvider);
    final selection = ref.watch(routeSelectionProvider);
    final isLiveRoute = ref.watch(isLiveNavigationActiveProvider);
    final activeRoute = ref.watch(activeRouteProvider);
    final positioning = ref.watch(positioningProvider);
    final customTileProvider = ref.watch(mapTileProviderProvider);

    return buildingAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Gagal memuat peta gedung: $err'),
        ),
      ),
      data: (data) {
        final converter = CoordinateConverter(data.building);
        final doorNodes = data
            .nodesOnFloor(selectedFloor)
            .where((n) => n.type != NodeType.corridor)
            .toList(growable: false);

        final routePolylines = <Polyline>[];
        if (activeRoute != null) {
          for (final segment in activeRoute.floorSegments(selectedFloor)) {
            if (segment.length < 2) continue;
            final points = segment
                .map(converter.nodeToLatLng)
                .toList(growable: false);
            routePolylines.add(
              Polyline(
                points: points,
                strokeWidth: 9,
                color: Colors.white.withValues(alpha: 0.9),
              ),
            );
            routePolylines.add(
              Polyline(
                points: points,
                strokeWidth: 5,
                color: AppTheme.seedColor,
              ),
            );
          }
        }

        final originNode = selection.originId == null
            ? null
            : data.nodeById(selection.originId!);
        final destNode = selection.destinationId == null
            ? null
            : data.nodeById(selection.destinationId!);
        final userPosition = positioning.position;
        final showUserMarker =
            userPosition != null && userPosition.floor == selectedFloor;

        return Stack(
          children: [
            FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: converter.buildingCenter,
                initialZoom: _defaultZoom,
                minZoom: 16,
                maxZoom: 22,
                onTap: (_, latLng) {
                  if (!_isSettingPosition) return;
                  final local = converter.toLocalMeters(latLng);
                  ref.read(positioningProvider.notifier).setPositionAnchor(
                        x: local.x,
                        y: local.y,
                        floor: selectedFloor,
                        corridor: data.building.corridor,
                        label: 'Titik Peta',
                      );
                  final anchored = ref.read(positioningProvider).position;
                  setState(() => _isSettingPosition = false);
                  if (anchored != null && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          'Posisi sekarang diset: Lt. ${anchored.floor}, '
                          'x=${anchored.x.toStringAsFixed(1)} m, y=0.0 m',
                        ),
                      ),
                    );
                  }
                },
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: _osmUserAgentPackageName,
                  maxNativeZoom: 19,
                  maxZoom: 22,
                  tileProvider: customTileProvider,
                ),
                PolygonLayer(
                  polygons: [
                    Polygon(
                      points: converter.buildingBoundsPolygon,
                      color: const Color(0xFF1E293B).withValues(alpha: 0.14),
                      borderColor: const Color(0xFF334155)
                          .withValues(alpha: 0.85),
                      borderStrokeWidth: 2,
                    ),
                    Polygon(
                      points: converter.corridorPolygon,
                      color: const Color(0xFFFFFFFF).withValues(alpha: 0.78),
                      borderColor: AppTheme.seedColor.withValues(alpha: 0.7),
                      borderStrokeWidth: 1.5,
                    ),
                  ],
                ),
                if (routePolylines.isNotEmpty)
                  PolylineLayer(polylines: routePolylines),
                MarkerLayer(
                  markers: [
                    for (final node in doorNodes)
                      _buildDoorMarker(
                        context: context,
                        node: node,
                        corridor: data.building.corridor,
                        point: converter.nodeToLatLng(node),
                        isOrigin: !isLiveRoute &&
                            !selection.isLiveNavigation &&
                            node.id == selection.originId,
                        isDestination: node.id == selection.destinationId,
                      ),
                    if (showUserMarker)
                      _buildUserPositionMarker(
                        position: userPosition,
                        mapBearingDeg: positioning.isHeadingValid
                            ? converter.localHeadingToMapBearingDeg(
                                positioning.headingDeg!,
                              )
                            : null,
                        point: converter.toLatLng(
                          userPosition.x,
                          userPosition.y,
                        ),
                      ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 86, right: 8),
                  child: SimpleAttributionLayer(
                    builder: (_) => const Text('© OpenStreetMap contributors'),
                  ),
                ),
              ],
            ),
            SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _TopHeaderBar(
                      buildingName: data.building.name,
                      floors: data.floors,
                      selectedFloor: selectedFloor,
                      onSelectFloor: (floor) => ref
                          .read(selectedFloorProvider.notifier)
                          .selectFloor(floor),
                      onRecenter: () => _recenter(converter),
                    ),
                    const SizedBox(height: 8),
                    _RoutePickerCard(
                      origin: originNode,
                      destination: destNode,
                      activeRoute: activeRoute,
                      isLiveRoute: isLiveRoute,
                      isLiveNavigationMode: selection.isLiveNavigation,
                      userPosition: userPosition,
                      selectedFloor: selectedFloor,
                      onPickOrigin: () => _openNodePicker(
                        context: context,
                        title: 'Pilih Titik Asal',
                        nodes: data.destinationNodes(),
                        selectedId:
                            (isLiveRoute || selection.isLiveNavigation)
                                ? null
                                : selection.originId,
                        includeCurrentPositionOption: true,
                        userPosition: userPosition,
                        isCurrentPositionSelected:
                            isLiveRoute || selection.isLiveNavigation,
                        onSelectCurrentPosition: () {
                          if (userPosition == null) {
                            setState(() => _isSettingPosition = true);
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Posisi belum diketahui. Ketuk titik di peta untuk set posisi.',
                                ),
                              ),
                            );
                            return;
                          }
                          ref
                              .read(routeSelectionProvider.notifier)
                              .useCurrentPositionAsOrigin();
                          ref
                              .read(selectedFloorProvider.notifier)
                              .selectFloor(userPosition.floor);
                        },
                        onSelected: (node) {
                          ref
                              .read(routeSelectionProvider.notifier)
                              .setOrigin(node.id);
                          ref
                              .read(selectedFloorProvider.notifier)
                              .selectFloor(node.floor);
                        },
                      ),
                      onPickDestination: () => _openNodePicker(
                        context: context,
                        title: 'Pilih Tujuan',
                        nodes: data.destinationNodes(),
                        selectedId: selection.destinationId,
                        onSelected: (node) {
                          ref
                              .read(routeSelectionProvider.notifier)
                              .setDestination(node.id);
                        },
                      ),
                      onSwap: () =>
                          ref.read(routeSelectionProvider.notifier).swap(),
                      onClear: () =>
                          ref.read(routeSelectionProvider.notifier).clear(),
                      onSwitchFloor: (floor) => ref
                          .read(selectedFloorProvider.notifier)
                          .selectFloor(floor),
                      onOpenFinder: () {
                        final destId = selection.destinationId;
                        if (userPosition == null) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Posisi belum diketahui. Set posisi dulu lewat Peta atau Scan.',
                              ),
                            ),
                          );
                          return;
                        }
                        if (destId != null) {
                          ref
                              .read(routeSelectionProvider.notifier)
                              .startLiveNavigation(
                                destinationId: destId,
                                requiredTransitionKind:
                                    selection.requiredTransitionKind,
                              );
                        }
                        ref
                            .read(selectedTabProvider.notifier)
                            .select(AppTab.finder);
                      },
                    ),
                    if (_isSettingPosition) ...[
                      const SizedBox(height: 8),
                      GlassPill(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.touch_app_rounded,
                              size: 16,
                              color: AppTheme.seedColor,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Ketuk titik di peta untuk set posisi (Lt. $selectedFloor)',
                              style: Theme.of(context)
                                  .textTheme
                                  .labelMedium
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            Positioned(
              left: 12,
              bottom: 92,
              child: GlassPill(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: TextButton.icon(
                  onPressed: () {
                    setState(() => _isSettingPosition = !_isSettingPosition);
                  },
                  icon: Icon(
                    _isSettingPosition
                        ? Icons.close_rounded
                        : Icons.my_location_rounded,
                    size: 18,
                    color: _isSettingPosition
                        ? const Color(0xFFDC2626)
                        : AppTheme.seedColor,
                  ),
                  label: Text(
                    _isSettingPosition ? 'Batal set posisi' : 'Set posisi sekarang',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: _isSettingPosition
                          ? const Color(0xFFDC2626)
                          : Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Marker _buildUserPositionMarker({
    required UserPosition position,
    required double? mapBearingDeg,
    required LatLng point,
  }) {
    return Marker(
      point: point,
      width: 44,
      height: 44,
      alignment: Alignment.center,
      child: Tooltip(
        message:
            'Posisi Anda (Lt. ${position.floor}, x=${position.x.toStringAsFixed(1)} m)',
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppTheme.seedColor.withValues(alpha: 0.22),
              ),
            ),
            if (mapBearingDeg != null)
              Transform.rotate(
                angle: mapBearingDeg * math.pi / 180.0,
                child: const Icon(
                  Icons.navigation_rounded,
                  size: 20,
                  color: AppTheme.seedColor,
                ),
              ),
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppTheme.seedColor,
                border: Border.all(color: Colors.white, width: 2.2),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Marker _buildDoorMarker({
    required BuildContext context,
    required BuildingNode node,
    required CorridorBounds corridor,
    required LatLng point,
    required bool isOrigin,
    required bool isDestination,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final color = isOrigin
        ? const Color(0xFF16A34A)
        : isDestination
        ? const Color(0xFFDC2626)
        : _colorForNodeType(node.type);

    final label = _shortLabel(node);
    final isNorthSide = node.y > 0;
    final isSouthSide = node.y < 0;

    // Visually stagger closely spaced adjacent doors (701 & 702 are 0.8 m apart)
    // WITHOUT shifting their geographic LatLng coordinates.
    final horizontalShift = switch (node.id) {
      'L7_701' => -18.0,
      'L7_702' => 18.0,
      _ => 0.0,
    };

    final dot = Container(
      width: (isOrigin || isDestination) ? 12 : 9,
      height: (isOrigin || isDestination) ? 12 : 9,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 1.8),
      ),
    );

    final labelPill = Transform.translate(
      offset: Offset(horizontalShift, 0),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: isDark
              ? const Color(0xFF0F172A).withValues(alpha: 0.92)
              : Colors.white.withValues(alpha: 0.94),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: color,
            width: (isOrigin || isDestination) ? 2 : 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.14),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(_iconForNodeType(node.type), size: 12, color: color),
            const SizedBox(width: 3),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                ),
              ),
            ),
          ],
        ),
      ),
    );

    return Marker(
      point: point,
      width: 112,
      height: 56,
      alignment: isNorthSide
          ? Alignment.topCenter
          : isSouthSide
              ? Alignment.bottomCenter
              : Alignment.center,
      child: GestureDetector(
        onTap: () => _showNodeActionSheet(context, node, corridor),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: isNorthSide
              ? MainAxisAlignment.end
              : isSouthSide
                  ? MainAxisAlignment.start
                  : MainAxisAlignment.center,
          children: isSouthSide
              ? [dot, const SizedBox(height: 3), labelPill]
              : [labelPill, const SizedBox(height: 3), dot],
        ),
      ),
    );
  }

  Future<void> _showNodeActionSheet(
    BuildContext context,
    BuildingNode node,
    CorridorBounds corridor,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  node.name ?? node.id,
                  style: Theme.of(sheetContext).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  'Lantai ${node.floor} • x=${node.x.toStringAsFixed(1)} m, y=${node.y.toStringAsFixed(1)} m',
                  style: Theme.of(sheetContext).textTheme.bodySmall,
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      ref.read(positioningProvider.notifier).setPositionAnchor(
                            x: node.x,
                            y: node.y,
                            floor: node.floor,
                            corridor: corridor,
                            label: node.name ?? node.id,
                          );
                      ref
                          .read(selectedFloorProvider.notifier)
                          .selectFloor(node.floor);
                      Navigator.of(sheetContext).pop();
                    },
                    icon: const Icon(Icons.my_location_rounded),
                    label: const Text('Set Posisi Sekarang'),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: () {
                          ref
                              .read(routeSelectionProvider.notifier)
                              .setOrigin(node.id);
                          Navigator.of(sheetContext).pop();
                        },
                        icon: const Icon(Icons.trip_origin),
                        label: const Text('Jadikan Asal'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () {
                          ref
                              .read(routeSelectionProvider.notifier)
                              .setDestination(node.id);
                          Navigator.of(sheetContext).pop();
                        },
                        icon: const Icon(Icons.flag_rounded),
                        label: const Text('Jadikan Tujuan'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _openNodePicker({
    required BuildContext context,
    required String title,
    required List<BuildingNode> nodes,
    required String? selectedId,
    required ValueChanged<BuildingNode> onSelected,
    bool includeCurrentPositionOption = false,
    UserPosition? userPosition,
    bool isCurrentPositionSelected = false,
    VoidCallback? onSelectCurrentPosition,
  }) async {
    final sorted = [...nodes]
      ..sort((a, b) {
        final floorCmp = a.floor.compareTo(b.floor);
        if (floorCmp != 0) return floorCmp;
        return (a.name ?? a.id).compareTo(b.name ?? b.id);
      });

    final totalCount =
        sorted.length + (includeCurrentPositionOption ? 1 : 0);

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) {
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(sheetContext).size.height * 0.65,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                  child: Text(
                    title,
                    style: Theme.of(sheetContext).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: totalCount,
                    itemBuilder: (context, index) {
                      if (includeCurrentPositionOption && index == 0) {
                        return ListTile(
                          leading: CircleAvatar(
                            backgroundColor:
                                AppTheme.seedColor.withValues(alpha: 0.14),
                            child: const Icon(
                              Icons.my_location_rounded,
                              color: AppTheme.seedColor,
                              size: 20,
                            ),
                          ),
                          title: const Text('Posisi saya'),
                          subtitle: Text(
                            userPosition != null
                                ? 'Lantai ${userPosition.floor} • Navigasi langsung'
                                : 'Ketuk untuk atur posisi di peta',
                          ),
                          trailing: isCurrentPositionSelected
                              ? const Icon(
                                  Icons.check_circle,
                                  color: AppTheme.seedColor,
                                )
                              : null,
                          onTap: () {
                            Navigator.of(sheetContext).pop();
                            onSelectCurrentPosition?.call();
                          },
                        );
                      }
                      final node =
                          sorted[index - (includeCurrentPositionOption ? 1 : 0)];
                      final isSelected = node.id == selectedId;
                      return ListTile(
                        leading: CircleAvatar(
                          backgroundColor: _colorForNodeType(node.type)
                              .withValues(alpha: 0.14),
                          child: Icon(
                            _iconForNodeType(node.type),
                            color: _colorForNodeType(node.type),
                            size: 20,
                          ),
                        ),
                        title: Text(node.name ?? node.id),
                        subtitle: Text('Lantai ${node.floor}'),
                        trailing: isSelected
                            ? const Icon(
                                Icons.check_circle,
                                color: AppTheme.seedColor,
                              )
                            : null,
                        onTap: () {
                          onSelected(node);
                          Navigator.of(sheetContext).pop();
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  static String _shortLabel(BuildingNode node) {
    if (node.ocr != null && node.ocr != 'TOILET') {
      return node.ocr!;
    }
    return switch (node.type) {
      NodeType.toilet => 'Toilet',
      NodeType.lift => node.name ?? 'Lift',
      NodeType.stairs => (node.name ?? node.id).replaceFirst(
        'Tangga Darurat',
        'Tangga',
      ),
      _ => node.name ?? node.id,
    };
  }

  static Color _colorForNodeType(NodeType type) {
    return switch (type) {
      NodeType.classRoom => const Color(0xFF0A84FF),
      NodeType.lab => const Color(0xFF7C3AED),
      NodeType.toilet => const Color(0xFF0891B2),
      NodeType.lift => const Color(0xFFD97706),
      NodeType.stairs => const Color(0xFF475569),
      NodeType.corridor => const Color(0xFF64748B),
    };
  }

  static IconData _iconForNodeType(NodeType type) {
    return switch (type) {
      NodeType.classRoom => Icons.meeting_room_rounded,
      NodeType.lab => Icons.science_rounded,
      NodeType.toilet => Icons.wc_rounded,
      NodeType.lift => Icons.elevator_rounded,
      NodeType.stairs => Icons.stairs_rounded,
      NodeType.corridor => Icons.circle,
    };
  }
}

class _TopHeaderBar extends StatelessWidget {
  const _TopHeaderBar({
    required this.buildingName,
    required this.floors,
    required this.selectedFloor,
    required this.onSelectFloor,
    required this.onRecenter,
  });

  final String buildingName;
  final List<int> floors;
  final int selectedFloor;
  final ValueChanged<int> onSelectFloor;
  final VoidCallback onRecenter;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: GlassPill(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                const Icon(
                  Icons.apartment_rounded,
                  size: 18,
                  color: AppTheme.seedColor,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    buildingName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        GlassPill(
          padding: const EdgeInsets.all(4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final floor in floors)
                _FloorChip(
                  floor: floor,
                  selected: floor == selectedFloor,
                  onTap: () => onSelectFloor(floor),
                ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        GlassPill(
          padding: EdgeInsets.zero,
          child: IconButton(
            tooltip: 'Pusatkan peta',
            icon: const Icon(Icons.my_location_rounded, size: 20),
            onPressed: onRecenter,
          ),
        ),
      ],
    );
  }
}

class _FloorChip extends StatelessWidget {
  const _FloorChip({
    required this.floor,
    required this.selected,
    required this.onTap,
  });

  final int floor;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          color: selected ? AppTheme.seedColor : Colors.transparent,
        ),
        child: Text(
          'Lt. $floor',
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: selected
                ? Colors.white
                : Theme.of(context).colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _RoutePickerCard extends StatelessWidget {
  const _RoutePickerCard({
    required this.origin,
    required this.destination,
    required this.activeRoute,
    required this.isLiveRoute,
    required this.isLiveNavigationMode,
    required this.userPosition,
    required this.selectedFloor,
    required this.onPickOrigin,
    required this.onPickDestination,
    required this.onSwap,
    required this.onClear,
    required this.onSwitchFloor,
    required this.onOpenFinder,
  });

  final BuildingNode? origin;
  final BuildingNode? destination;
  final RouteResult? activeRoute;
  final bool isLiveRoute;
  final bool isLiveNavigationMode;
  final UserPosition? userPosition;
  final int selectedFloor;
  final VoidCallback onPickOrigin;
  final VoidCallback onPickDestination;
  final VoidCallback onSwap;
  final VoidCallback onClear;
  final ValueChanged<int> onSwitchFloor;
  final VoidCallback onOpenFinder;

  @override
  Widget build(BuildContext context) {
    final otherFloors =
        activeRoute?.floorsInvolved
            .where((f) => f != selectedFloor)
            .toList(growable: false) ??
        const <int>[];

    final showAsLiveOrigin = isLiveRoute || isLiveNavigationMode;
    final String originLabel;
    final bool originPlaceholder;
    if (showAsLiveOrigin) {
      originLabel = userPosition != null
          ? 'Posisi saya (Lt. ${userPosition!.floor})'
          : 'Posisi saya (belum diatur)';
      originPlaceholder = false;
    } else if (origin != null) {
      originLabel = 'Lt. ${origin!.floor} • ${origin!.name ?? origin!.id}';
      originPlaceholder = false;
    } else {
      originLabel = 'Pilih asal...';
      originPlaceholder = true;
    }

    final hasClearable =
        origin != null || destination != null || isLiveNavigationMode;
    final canSwap =
        !showAsLiveOrigin && (origin != null || destination != null);

    return GlassPill(
      borderRadius: 24,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  children: [
                    _SelectorButton(
                      icon: showAsLiveOrigin
                          ? Icons.my_location_rounded
                          : Icons.trip_origin,
                      iconColor: showAsLiveOrigin
                          ? AppTheme.seedColor
                          : const Color(0xFF16A34A),
                      label: originLabel,
                      isPlaceholder: originPlaceholder,
                      onTap: onPickOrigin,
                    ),
                    const SizedBox(height: 6),
                    _SelectorButton(
                      icon: Icons.flag_rounded,
                      iconColor: const Color(0xFFDC2626),
                      label: destination == null
                          ? 'Pilih tujuan...'
                          : 'Lt. ${destination!.floor} • ${destination!.name ?? destination!.id}',
                      isPlaceholder: destination == null,
                      onTap: onPickDestination,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Tukar asal & tujuan',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.swap_vert_rounded, size: 20),
                    onPressed: canSwap ? onSwap : null,
                  ),
                  if (hasClearable)
                    IconButton(
                      tooltip: 'Hapus rute',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.close_rounded, size: 18),
                      onPressed: onClear,
                    ),
                ],
              ),
            ],
          ),
          if (activeRoute != null) ...[
            const Divider(height: 14),
            Row(
              children: [
                Icon(
                  isLiveRoute
                      ? Icons.navigation_rounded
                      : Icons.directions_walk_rounded,
                  size: 18,
                  color: AppTheme.seedColor,
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(999),
                    color: (isLiveRoute
                            ? AppTheme.seedColor
                            : const Color(0xFF475569))
                        .withValues(alpha: 0.14),
                  ),
                  child: Text(
                    isLiveRoute ? 'Navigasi' : 'Preview',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: isLiveRoute
                          ? AppTheme.seedColor
                          : Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    _routeSummaryText(activeRoute!),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final floor in otherFloors)
                    ActionChip(
                      label: Text('Lihat Lt. $floor'),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => onSwitchFloor(floor),
                    ),
                  ActionChip(
                    avatar: const Icon(Icons.explore_rounded, size: 16),
                    label: Text(isLiveRoute ? 'Buka Finder' : 'Mulai Navigasi'),
                    visualDensity: VisualDensity.compact,
                    onPressed: onOpenFinder,
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  static String _routeSummaryText(RouteResult route) {
    final dist = '${route.walkingDistanceM.toStringAsFixed(1)} m';
    final transitions = route.floorTransitions;
    if (transitions.isEmpty) {
      return 'Jarak jalan: $dist';
    }
    final via = transitions.first.from.name ?? transitions.first.from.id;
    return 'Jalan $dist • Lewat $via (Lt. ${route.origin.floor} → Lt. ${route.destination.floor})';
  }
}

class _SelectorButton extends StatelessWidget {
  const _SelectorButton({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.isPlaceholder,
    required this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final bool isPlaceholder;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: isDark
              ? scheme.surfaceContainerHighest.withValues(alpha: 0.72)
              : Colors.white.withValues(alpha: 0.72),
          border: Border.all(
            color: scheme.outlineVariant.withValues(alpha: 0.8),
          ),
        ),
        child: Row(
          children: [
            Icon(icon, size: 16, color: iconColor),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: isPlaceholder
                      ? scheme.onSurfaceVariant
                      : scheme.onSurface,
                  fontWeight: isPlaceholder ? FontWeight.w500 : FontWeight.w600,
                ),
              ),
            ),
            Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 18,
              color: scheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}
