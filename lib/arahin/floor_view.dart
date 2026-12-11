import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'brand.dart';
import 'campus.dart';
import 'indoor_routing.dart';
import 'instruments.dart';
import 'location.dart';
import 'plan_geometry.dart';
import 'plan_symbols.dart';
import 'sensor_check.dart';

typedef ConfirmedPlace = ({int floor, String id, String name});

IconData placeIcon(String kind) => roomKindSpec(kind).icon;

String compactPlaceLabel(Place place) {
  if (place.kind == 'classroom' || RegExp(r'^\d{3,4}[A-Za-z]?$').hasMatch(place.id)) {
    return place.id;
  }
  return place.name
      .replaceFirst('Toilet perempuan', 'WC P')
      .replaceFirst('Toilet laki-laki', 'WC L')
      .replaceFirst('Toilet Wanita', 'WC W')
      .replaceFirst('Toilet Pria', 'WC P')
      .replaceFirst('Toilet Difabel', 'WC Dif.')
      .replaceFirst('Toilet ', 'WC ')
      .replaceFirst('Tangga ', 'Tg. ')
      .replaceFirst('Mushola ', 'Mus. ');
}

class FloorPage extends StatefulWidget {
  const FloorPage({
    super.key,
    required this.building,
    required this.floor,
    required this.confirmed,
    this.initialPlace,
    this.openDirectionOnStart = false,
    required this.onConfirm,
    required this.onFloor,
    required this.sensors,
    required this.location,
  });

  final CampusBuilding building;
  final CampusFloor floor;
  final Place? initialPlace;
  final bool openDirectionOnStart;
  final ConfirmedPlace? confirmed;
  final ValueChanged<ConfirmedPlace> onConfirm;
  final ValueChanged<CampusFloor> onFloor;
  final Instruments sensors;
  final CampusLocation location;

  @override
  State<FloorPage> createState() => _FloorPageState();
}

class _FloorPageState extends State<FloorPage> {
  late CampusFloor floor = widget.floor;
  late ConfirmedPlace? confirmed = widget.confirmed;
  bool directory = false;
  String? kindFilter;
  IndoorRoutePlan? activeRoute;
  int activeStepIndex = 0;
  bool preferLift = true;

  static const _filters = <(String?, String)>[
    (null, 'Semua'),
    ('classroom', 'Kelas'),
    ('office', 'Dosen / Kantor'),
    ('lift', 'Lift'),
    ('stairs', 'Tangga'),
    ('toilet', 'Toilet'),
    ('prayer', 'Musala'),
    ('canteen', 'Pantry'),
    ('exit', 'Darurat'),
  ];

  @override
  void initState() {
    super.initState();
    final p = widget.initialPlace;
    if (p != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) select(p);
      });
    } else if (widget.openDirectionOnStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) openRoutePicker();
      });
    }
  }

  List<Place> get visiblePlaces {
    if (kindFilter == null) return floor.places;
    return floor.places.where((p) => p.kind == kindFilter).toList();
  }

  List<IndoorStop> get allBuildingStops => [
    for (final f in widget.building.floors)
      for (final p in f.places) IndoorStop.fromPlace(f, p),
  ];

  IndoorStop? _confirmedStop() {
    final c = confirmed;
    if (c == null) return null;
    for (final f in widget.building.floors) {
      if (f.number != c.floor) continue;
      for (final p in f.places) {
        if (p.id == c.id) return IndoorStop.fromPlace(f, p);
      }
    }
    return null;
  }

  void _switchFloor(int number) {
    final next = widget.building.floors
        .where((f) => f.number == number)
        .firstOrNull;
    if (next == null || next.number == floor.number) return;
    setState(() {
      floor = next;
      kindFilter = null;
    });
    widget.onFloor(next);
  }

  Future<void> openRoutePicker({
    IndoorStop? initialOrigin,
    IndoorStop? initialDestination,
  }) async {
    final stops = allBuildingStops;
    if (stops.length < 2) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Minimal 2 ruang diperlukan untuk menentukan rute.'),
          ),
        );
      }
      return;
    }

    final currentFloorStops = [
      for (final p in floor.places) IndoorStop.fromPlace(floor, p),
    ];
    final preferredCurrent = currentFloorStops
        .where((s) => s.kind == 'classroom' || s.kind == 'office')
        .toList();
    final defaultPool = preferredCurrent.length >= 2
        ? preferredCurrent
        : (currentFloorStops.length >= 2 ? currentFloorStops : stops);

    var origin = initialOrigin ?? _confirmedStop() ?? defaultPool.first;
    var destination =
        initialDestination ??
        defaultPool.lastWhere(
          (s) => s.id != origin.id || s.floorNumber != origin.floorNumber,
          orElse: () => stops.firstWhere(
            (s) => s.id != origin.id || s.floorNumber != origin.floorNumber,
            orElse: () => stops.last,
          ),
        );
    var useLift = preferLift;
    final pal = ArahinPalette.of(context);

    Future<IndoorStop?> pickStop(String title, IndoorStop current) async {
      var search = '';
      return showModalBottomSheet<IndoorStop>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        backgroundColor: pal.cardSurface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setPick) {
            final filtered = stops.where((s) {
              if (search.isEmpty) return true;
              final q = search.toLowerCase();
              return s.name.toLowerCase().contains(q) ||
                  s.id.toLowerCase().contains(q) ||
                  'lantai ${s.floorNumber}'.contains(q);
            }).toList();
            return SafeArea(
              child: SizedBox(
                height: MediaQuery.sizeOf(ctx).height * 0.72,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
                      child: Text(
                        title,
                        style: Theme.of(ctx).textTheme.headlineSmall,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                      child: TextField(
                        autofocus: false,
                        onChanged: (v) => setPick(() => search = v.trim()),
                        decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.search_rounded),
                          hintText: 'Cari nomor atau nama ruang (mis. 705, 1001, Lift)',
                        ),
                      ),
                    ),
                    Expanded(
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 6),
                        itemBuilder: (ctx, i) {
                          final s = filtered[i];
                          final spec = roomKindSpec(s.kind);
                          final isCurrent =
                              s.id == current.id &&
                              s.floorNumber == current.floorNumber;
                          return Material(
                            color: isCurrent ? pal.forestSoft : pal.warmPaper,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                              side: BorderSide(
                                color: isCurrent ? pal.forest : pal.border,
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: ListTile(
                              leading: ArahinIconBadge(
                                icon: spec.icon,
                                background: spec.color.withValues(alpha: 0.14),
                                foreground: spec.color,
                                size: 38,
                                iconSize: 19,
                              ),
                              title: Text(s.name),
                              subtitle: Text(
                                'Lantai ${s.floorNumber} · ${spec.label}',
                              ),
                              trailing: isCurrent
                                  ? Icon(Icons.check_circle_rounded, color: pal.forest)
                                  : null,
                              onTap: () => Navigator.pop(ctx, s),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      );
    }

    final result = await showModalBottomSheet<
      ({IndoorStop origin, IndoorStop destination, bool lift})
    >(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: pal.cardSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final multiFloor = origin.floorNumber != destination.floorNumber;
          final sameStop =
              origin.id == destination.id &&
              origin.floorNumber == destination.floorNumber;
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Arahkan dalam gedung',
                    style: Theme.of(ctx).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Pilih ruang asal dan tujuan, lalu ikuti panah kompas sesuai arah mata angin.',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          children: [
                            _RouteStopField(
                              label: 'Dari ruang',
                              stop: origin,
                              accent: pal.forest,
                              onTap: () async {
                                final picked = await pickStop(
                                  'Pilih ruang asal',
                                  origin,
                                );
                                if (picked != null && ctx.mounted) {
                                  setSheet(() => origin = picked);
                                }
                              },
                            ),
                            const SizedBox(height: 8),
                            _RouteStopField(
                              label: 'Ke ruang',
                              stop: destination,
                              accent: pal.terracotta,
                              onTap: () async {
                                final picked = await pickStop(
                                  'Pilih ruang tujuan',
                                  destination,
                                );
                                if (picked != null && ctx.mounted) {
                                  setSheet(() => destination = picked);
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filledTonal(
                        tooltip: 'Tukar asal dan tujuan',
                        onPressed: () => setSheet(() {
                          final tmp = origin;
                          origin = destination;
                          destination = tmp;
                        }),
                        icon: const Icon(Icons.swap_vert_rounded),
                      ),
                    ],
                  ),
                  if (multiFloor) ...[
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      children: [
                        ChoiceChip(
                          avatar: const Icon(Icons.elevator_outlined, size: 17),
                          label: const Text('Utamakan Lift'),
                          selected: useLift,
                          onSelected: (_) => setSheet(() => useLift = true),
                        ),
                        ChoiceChip(
                          avatar: const Icon(Icons.stairs_outlined, size: 17),
                          label: const Text('Utamakan Tangga'),
                          selected: !useLift,
                          onSelected: (_) => setSheet(() => useLift = false),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: sameStop
                        ? null
                        : () => Navigator.pop(ctx, (
                            origin: origin,
                            destination: destination,
                            lift: useLift,
                          )),
                    icon: const Icon(Icons.navigation_rounded),
                    label: const Text('Mulai arahkan'),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    if (!mounted || result == null) return;
    final route = IndoorRouter.findRoute(
      building: widget.building,
      origin: result.origin,
      destination: result.destination,
      preferLift: result.lift,
    );
    if (route == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Rute antar ruang tersebut belum dapat dihitung.'),
        ),
      );
      return;
    }
    setState(() {
      preferLift = result.lift;
      activeRoute = route;
      activeStepIndex = 0;
      directory = false;
    });
    _switchFloor(route.origin.floorNumber);
  }

  Future<void> select(Place p) async {
    final pal = ArahinPalette.of(context);
    final spec = roomKindSpec(p.kind);
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: pal.cardSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 4, 22, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  ArahinIconBadge(
                    icon: spec.icon,
                    background: spec.color.withValues(alpha: 0.14),
                    foreground: spec.color,
                    size: 46,
                    iconSize: 23,
                    radius: 14,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.name,
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${widget.building.name} · Lantai ${floor.number}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  ArahinStatusPill(
                    label: spec.label,
                    background: spec.color.withValues(alpha: 0.14),
                    foreground: spec.color,
                  ),
                ],
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: pal.terracotta),
                onPressed: () => Navigator.pop(context, 'confirm'),
                icon: const Icon(Icons.person_pin_circle_rounded),
                label: const Text('Saya di ruang ini'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => Navigator.pop(context, 'route'),
                icon: const Icon(Icons.directions_rounded),
                label: const Text('Arahkan ke ruang ini'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'confirm') {
      final value = (floor: floor.number, id: p.id, name: p.name);
      setState(() => confirmed = value);
      widget.onConfirm(value);
    } else if (action == 'route') {
      await openRoutePicker(
        initialDestination: IndoorStop.fromPlace(floor, p),
      );
    }
  }

  void _advanceStep(int delta) {
    final route = activeRoute;
    if (route == null || route.segments.isEmpty) return;
    final next = (activeStepIndex + delta).clamp(0, route.segments.length - 1);
    setState(() => activeStepIndex = next);
    final seg = route.segments[next];
    final targetFloor = seg.isFloorTransition
        ? (seg.toFloorNumber ?? seg.floorNumber)
        : seg.floorNumber;
    _switchFloor(targetFloor);
  }

  @override
  Widget build(BuildContext context) {
    final pal = ArahinPalette.of(context);
    final places = visiblePlaces;
    final floorNumbers = [for (final f in widget.building.floors) f.number];
    final route = activeRoute;
    final currentSeg =
        route != null &&
            route.segments.isNotEmpty &&
            activeStepIndex < route.segments.length
        ? route.segments[activeStepIndex]
        : null;

    return Scaffold(
      backgroundColor: pal.warmPaper,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.building.name),
            Text(
              'Lantai ${floor.number}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Arahkan antar ruang',
            icon: Icon(
              Icons.directions_rounded,
              color: route != null ? pal.terracotta : pal.forest,
            ),
            onPressed: () => openRoutePicker(),
          ),
          IconButton(
            tooltip: directory ? 'Tampilkan denah' : 'Daftar tempat',
            icon: Icon(
              directory
                  ? Icons.map_outlined
                  : Icons.format_list_bulleted_rounded,
            ),
            onPressed: () => setState(() => directory = !directory),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            IndoorSensorStatus(sensors: widget.sensors),
            if (confirmed case final c?)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: pal.terracottaSoft,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.person_pin_circle_rounded,
                        size: 18,
                        color: pal.terracotta,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Posisi pilihanmu · ${c.name} (L${c.floor})',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: pal.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
              child: Row(
                children: [
                  for (final f in _filters)
                    if (f.$1 == null ||
                        floor.places.any((p) => p.kind == f.$1))
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(f.$2),
                          selected: kindFilter == f.$1,
                          onSelected: (_) => setState(() => kindFilter = f.$1),
                        ),
                      ),
                ],
              ),
            ),
            Expanded(
              child: directory
                  ? ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                      itemCount: places.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, i) {
                        final p = places[i];
                        final spec = roomKindSpec(p.kind);
                        return Material(
                          color: pal.cardSurface,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: BorderSide(color: pal.border),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: ListTile(
                            leading: ArahinIconBadge(
                              icon: spec.icon,
                              background: spec.color.withValues(alpha: 0.14),
                              foreground: spec.color,
                              size: 38,
                              iconSize: 19,
                            ),
                            title: Text(p.name),
                            subtitle: Text(spec.label),
                            trailing: const Icon(Icons.chevron_right_rounded),
                            onTap: () => select(p),
                          ),
                        );
                      },
                    )
                  : Stack(
                      children: [
                        Positioned.fill(
                          child: LayoutBuilder(
                            builder: (context, box) {
                              final w = math
                                  .min(
                                    box.maxWidth - 20,
                                    (box.maxHeight - 12) *
                                        floor.width /
                                        floor.length,
                                  )
                                  .clamp(1.0, box.maxWidth);
                              final h = w * floor.length / floor.width;
                              final floorRoutePts =
                                  route?.polylineForFloor(floor.number) ??
                                  const <RoutePoint>[];

                              return ClipRect(
                                child: InteractiveViewer(
                                  key: ValueKey(floor.number),
                                  minScale: 1,
                                  maxScale: 5,
                                  child: Center(
                                    child: Container(
                                      width: w,
                                      height: h,
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(16),
                                        border: Border.all(color: pal.border),
                                      ),
                                      clipBehavior: Clip.antiAlias,
                                      child: Stack(
                                        clipBehavior: Clip.none,
                                        children: [
                                          Positioned.fill(
                                            child: Image(
                                              image: planImage(floor.image),
                                              fit: BoxFit.fill,
                                              excludeFromSemantics: true,
                                            ),
                                          ),
                                          if (floorRoutePts.length >= 2)
                                            Positioned.fill(
                                              child: IgnorePointer(
                                                child: CustomPaint(
                                                  painter: _IndoorRoutePainter(
                                                    points: floorRoutePts,
                                                    activeSegment:
                                                        currentSeg != null &&
                                                            !currentSeg
                                                                .isFloorTransition &&
                                                            currentSeg
                                                                    .floorNumber ==
                                                                floor.number
                                                        ? currentSeg
                                                        : null,
                                                    floorWidthM: floor.width,
                                                    floorLengthM: floor.length,
                                                    primary: pal.forest,
                                                    accent: pal.terracotta,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          if (floor.alignment
                                              case final alignment?)
                                            Positioned.fill(
                                              child: IgnorePointer(
                                                child: ListenableBuilder(
                                                  listenable: widget.location,
                                                  builder: (context, _) {
                                                    final fix =
                                                        widget.location.last;
                                                    if (fix == null ||
                                                        !widget
                                                            .location
                                                            .enabled ||
                                                        !widget
                                                            .location
                                                            .fresh) {
                                                      return const SizedBox.shrink();
                                                    }
                                                    final point = alignment
                                                        .fractions(
                                                          fix.latitude,
                                                          fix.longitude,
                                                        );
                                                    if (point == null) {
                                                      return const SizedBox.shrink();
                                                    }
                                                    return Stack(
                                                      children: [
                                                        Positioned(
                                                          left:
                                                              point.x * w - 10,
                                                          top: point.y * h - 10,
                                                          child: Semantics(
                                                            label:
                                                                'Perkiraan GPS pada denah · ±${fix.accuracy.round()} meter',
                                                            child: Icon(
                                                              Icons
                                                                  .gps_fixed_rounded,
                                                              size: 20,
                                                              color:
                                                                  pal.gpsBlue,
                                                            ),
                                                          ),
                                                        ),
                                                      ],
                                                    );
                                                  },
                                                ),
                                              ),
                                            ),
                                          for (final p in places)
                                            _FloorPinMarker(
                                              place: p,
                                              left:
                                                  w * p.x / floor.width -
                                                  w * 0.175,
                                              top: h * p.y / floor.length - 16,
                                              width: w * 0.35,
                                              isConfirmed:
                                                  confirmed?.floor ==
                                                      floor.number &&
                                                  confirmed?.id == p.id,
                                              isRouteEndpoint:
                                                  route != null &&
                                                  ((route.origin.floorNumber ==
                                                              floor.number &&
                                                          route.origin.id ==
                                                              p.id) ||
                                                      (route
                                                                  .destination
                                                                  .floorNumber ==
                                                              floor.number &&
                                                          route
                                                                  .destination
                                                                  .id ==
                                                              p.id)),
                                              floor: floor,
                                              sensors: widget.sensors,
                                              location: widget.location,
                                              onTap: () => select(p),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        if (floorNumbers.length > 1)
                          Positioned(
                            left: 14,
                            bottom: 14,
                            child: ArahinFloorPillSwitcher(
                              floors: floorNumbers,
                              activeFloor: floor.number,
                              onSelected: _switchFloor,
                            ),
                          ),
                        Positioned(
                          right: 14,
                          bottom: 14,
                          child: FloatingActionButton.small(
                            heroTag: 'floor_direction_fab',
                            tooltip: 'Arahkan antar ruang',
                            backgroundColor: route != null
                                ? pal.terracotta
                                : pal.forest,
                            foregroundColor: Colors.white,
                            onPressed: () => openRoutePicker(),
                            child: const Icon(Icons.directions_rounded),
                          ),
                        ),
                      ],
                    ),
            ),
            if (route != null && currentSeg != null)
              _CompassDirectionHud(
                route: route,
                stepIndex: activeStepIndex,
                segment: currentSeg,
                sensors: widget.sensors,
                location: widget.location,
                onPrev: activeStepIndex > 0 ? () => _advanceStep(-1) : null,
                onNext: activeStepIndex + 1 < route.segments.length
                    ? () => _advanceStep(1)
                    : null,
                onEditRoute: () => openRoutePicker(
                  initialOrigin: route.origin,
                  initialDestination: route.destination,
                ),
                onClose: () => setState(() {
                  activeRoute = null;
                  activeStepIndex = 0;
                }),
              )
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                child: Text(
                  floor.alignment == null
                      ? 'Denah skematis · posisi pin perkiraan'
                      : 'Denah terpasang pada peta kampus · radius ${floor.alignment!.radiusM.round()} m',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _RouteStopField extends StatelessWidget {
  const _RouteStopField({
    required this.label,
    required this.stop,
    required this.accent,
    required this.onTap,
  });

  final String label;
  final IndoorStop stop;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = ArahinPalette.of(context);
    return Material(
      color: p.warmPaper,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: p.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: Theme.of(context).textTheme.bodySmall),
                    Text(
                      '${stop.name} · Lt. ${stop.floorNumber}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: p.mutedInk),
            ],
          ),
        ),
      ),
    );
  }
}

class _CompassDirectionHud extends StatelessWidget {
  const _CompassDirectionHud({
    required this.route,
    required this.stepIndex,
    required this.segment,
    required this.sensors,
    required this.location,
    required this.onPrev,
    required this.onNext,
    required this.onEditRoute,
    required this.onClose,
  });

  final IndoorRoutePlan route;
  final int stepIndex;
  final RouteSegment segment;
  final Instruments sensors;
  final CampusLocation location;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;
  final VoidCallback onEditRoute;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final p = ArahinPalette.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([sensors, location]),
      builder: (context, _) {
        final trueHead = sensors.trueBearing(location);
        final deviceHeading = trueHead ?? sensors.magnetic;
        final targetDeg = segment.effectiveBearingDeg;
        final double? relDelta =
            deviceHeading != null && !segment.isFloorTransition
            ? shortestAngleDeltaDeg(targetDeg, deviceHeading)
            : null;
        final arrowAngleRad = relDelta != null
            ? relDelta * math.pi / 180.0
            : targetDeg * math.pi / 180.0;
        final turnText = segment.isFloorTransition
            ? '${segment.cardinalLabel} ke Lantai ${segment.toFloorNumber}'
            : relDelta != null
            ? '${relativeTurnGuidance(relDelta)} · Arah ${segment.cardinalLabel}'
            : 'Menuju arah ${segment.cardinalLabel} (${targetDeg.round()}°)';
        final headingSummary = segment.isFloorTransition
            ? 'Gunakan ${segment.connectorName ?? "lift/tangga"} lalu tekan Lanjut'
            : deviceHeading != null
            ? 'HP menghadap ${cardinal(deviceHeading)} (${deviceHeading.round()}°)${sensors.reliable ? "" : " · kalibrasi kompas"}'
            : 'Kompas perangkat belum terbaca · ikuti mata angin ${segment.cardinalLabel}';

        return Container(
          margin: const EdgeInsets.fromLTRB(12, 4, 12, 10),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            color: p.cardSurface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: p.forest.withValues(alpha: 0.45), width: 1.4),
            boxShadow: const [
              BoxShadow(
                color: Color(0x1C000000),
                blurRadius: 12,
                offset: Offset(0, 3),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  // Rotating compass dial + direction arrow
                  SizedBox(
                    width: 64,
                    height: 64,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Container(
                          width: 62,
                          height: 62,
                          decoration: BoxDecoration(
                            color: p.forestSoft,
                            shape: BoxShape.circle,
                            border: Border.all(color: p.forest, width: 1.6),
                          ),
                        ),
                        if (deviceHeading != null && !segment.isFloorTransition)
                          Transform.rotate(
                            angle: -deviceHeading * math.pi / 180.0,
                            child: const SizedBox(
                              width: 58,
                              height: 58,
                              child: Stack(
                                children: [
                                  Align(
                                    alignment: Alignment.topCenter,
                                    child: Text(
                                      'U',
                                      style: TextStyle(
                                        fontSize: 9,
                                        fontWeight: FontWeight.w800,
                                        color: Color(0xffAE3E15),
                                      ),
                                    ),
                                  ),
                                  Align(
                                    alignment: Alignment.bottomCenter,
                                    child: Text(
                                      'S',
                                      style: TextStyle(
                                        fontSize: 8.5,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xff4E635B),
                                      ),
                                    ),
                                  ),
                                  Align(
                                    alignment: Alignment.centerRight,
                                    child: Padding(
                                      padding: EdgeInsets.only(right: 2),
                                      child: Text(
                                        'T',
                                        style: TextStyle(
                                          fontSize: 8.5,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xff4E635B),
                                        ),
                                      ),
                                    ),
                                  ),
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: Padding(
                                      padding: EdgeInsets.only(left: 2),
                                      child: Text(
                                        'B',
                                        style: TextStyle(
                                          fontSize: 8.5,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xff4E635B),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        if (segment.isFloorTransition)
                          Icon(
                            segment.connectorKind == 'lift'
                                ? Icons.elevator_rounded
                                : Icons.stairs_rounded,
                            size: 30,
                            color: p.terracotta,
                          )
                        else
                          TweenAnimationBuilder<double>(
                            tween: Tween<double>(end: arrowAngleRad),
                            duration: const Duration(milliseconds: 140),
                            builder: (_, angle, child) =>
                                Transform.rotate(angle: angle, child: child),
                            child: Icon(
                              Icons.navigation_rounded,
                              size: 32,
                              color: relDelta != null && relDelta.abs() <= 22
                                  ? p.forest
                                  : p.terracotta,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                turnText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                            ),
                            InkWell(
                              onTap: onClose,
                              borderRadius: BorderRadius.circular(999),
                              child: Padding(
                                padding: const EdgeInsets.all(4),
                                child: Icon(
                                  Icons.close_rounded,
                                  size: 20,
                                  color: p.mutedInk,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          segment.instruction,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          headingSummary,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: onEditRoute,
                      borderRadius: BorderRadius.circular(10),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Text(
                          '${route.origin.name} -> ${route.destination.name} · ${route.totalDistanceM.round()} m (~${route.estimatedSteps} langkah)',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: p.forest,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '${stepIndex + 1}/${route.segments.length}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  IconButton(
                    tooltip: 'Segmen sebelumnya',
                    visualDensity: VisualDensity.compact,
                    onPressed: onPrev,
                    icon: const Icon(Icons.chevron_left_rounded),
                  ),
                  FilledButton.tonal(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 38),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      backgroundColor: p.forestSoft,
                      foregroundColor: p.forest,
                    ),
                    onPressed: onNext ?? onClose,
                    child: Text(onNext != null ? 'Lanjut' : 'Selesai'),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _IndoorRoutePainter extends CustomPainter {
  const _IndoorRoutePainter({
    required this.points,
    required this.activeSegment,
    required this.floorWidthM,
    required this.floorLengthM,
    required this.primary,
    required this.accent,
  });

  final List<RoutePoint> points;
  final RouteSegment? activeSegment;
  final double floorWidthM;
  final double floorLengthM;
  final Color primary;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    Offset toCanvas(RoutePoint p) => Offset(
      size.width * p.xM / floorWidthM,
      size.height * p.yM / floorLengthM,
    );

    final path = Path()..moveTo(toCanvas(points.first).dx, toCanvas(points.first).dy);
    for (var i = 1; i < points.length; i++) {
      final o = toCanvas(points[i]);
      path.lineTo(o.dx, o.dy);
    }

    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.92)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = primary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    if (activeSegment case final seg?) {
      final a = toCanvas(seg.from);
      final b = toCanvas(seg.to);
      canvas.drawLine(
        a,
        b,
        Paint()
          ..color = accent
          ..strokeWidth = 5.0
          ..strokeCap = StrokeCap.round,
      );
      // Draw directional chevron at segment midpoint.
      final mid = Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
      final angle = math.atan2(b.dy - a.dy, b.dx - a.dx);
      canvas.save();
      canvas.translate(mid.dx, mid.dy);
      canvas.rotate(angle);
      final arrow = Path()
        ..moveTo(6, 0)
        ..lineTo(-5, -5)
        ..lineTo(-2, 0)
        ..lineTo(-5, 5)
        ..close();
      canvas.drawPath(arrow, Paint()..color = accent);
      canvas.restore();
    }

    // Origin & destination dots
    final start = toCanvas(points.first);
    final end = toCanvas(points.last);
    canvas.drawCircle(start, 6, Paint()..color = Colors.white);
    canvas.drawCircle(start, 4.2, Paint()..color = primary);
    canvas.drawCircle(end, 6.5, Paint()..color = Colors.white);
    canvas.drawCircle(end, 4.6, Paint()..color = accent);
  }

  @override
  bool shouldRepaint(_IndoorRoutePainter old) =>
      old.points != points || old.activeSegment != activeSegment;
}

class _FloorPinMarker extends StatelessWidget {
  const _FloorPinMarker({
    required this.place,
    required this.left,
    required this.top,
    required this.width,
    required this.isConfirmed,
    required this.isRouteEndpoint,
    required this.floor,
    required this.sensors,
    required this.location,
    required this.onTap,
  });

  final Place place;
  final double left;
  final double top;
  final double width;
  final bool isConfirmed;
  final bool isRouteEndpoint;
  final CampusFloor floor;
  final Instruments sensors;
  final CampusLocation location;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pal = ArahinPalette.of(context);
    final spec = roomKindSpec(place.kind);
    final highlight = isConfirmed || isRouteEndpoint;
    final bg = isConfirmed
        ? pal.terracotta
        : isRouteEndpoint
        ? pal.forest
        : Colors.white;
    final fg = highlight ? Colors.white : pal.ink;
    final badgeColor = highlight ? Colors.white : spec.color;

    return Positioned(
      left: left,
      top: top,
      width: width,
      height: 32,
      child: Semantics(
        button: true,
        label: place.name,
        excludeSemantics: true,
        onTap: onTap,
        child: InkWell(
          onTap: onTap,
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: highlight ? Colors.white : spec.color,
                    width: 1.4,
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x26000000),
                      blurRadius: 4,
                      offset: Offset(0, 1.5),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isConfirmed)
                      ListenableBuilder(
                        listenable: Listenable.merge([sensors, location]),
                        builder: (context, _) {
                          final bearing = sensors.trueBearing(location);
                          final align = floor.alignment;
                          return bearing != null && align != null
                              ? Transform.rotate(
                                  angle:
                                      (bearing - align.upBearing) *
                                      math.pi /
                                      180,
                                  child: const Icon(
                                    Icons.navigation_rounded,
                                    size: 16,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(
                                  Icons.person_pin_circle_rounded,
                                  size: 16,
                                  color: Colors.white,
                                );
                        },
                      )
                    else
                      Icon(spec.icon, size: 14, color: badgeColor),
                    const SizedBox(width: 3),
                    Text(
                      compactPlaceLabel(place),
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                        color: fg,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
