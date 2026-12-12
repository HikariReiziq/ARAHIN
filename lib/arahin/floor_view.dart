import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'brand.dart';
import 'campus.dart';
import 'indoor_navigation_tracker.dart';
import 'indoor_routing.dart';
import 'instruments.dart';
import 'location.dart';
import 'plan_drafts.dart';
import 'plan_geometry.dart';
import 'plan_symbols.dart';
import 'sensor_check.dart';
import 'steps.dart';

typedef ConfirmedPlace = ({int floor, String id, String name});

IconData placeIcon(String kind) => roomKindSpec(kind).icon;

String compactPlaceLabel(Place place) => compactRoomLabel(place.id, place.name);

class FloorPage extends StatefulWidget {
  const FloorPage({
    super.key,
    required this.building,
    required this.floor,
    required this.confirmed,
    this.buildingId,
    this.canEditPlaces = false,
    this.initialPlace,
    this.initialOriginStop,
    this.initialDestinationStop,
    this.openDirectionOnStart = false,
    required this.onConfirm,
    required this.onFloor,
    this.onFloorUpdated,
    required this.sensors,
    required this.location,
  });

  final CampusBuilding building;
  final CampusFloor floor;
  final String? buildingId;
  final bool canEditPlaces;
  final Place? initialPlace;
  final IndoorStop? initialOriginStop;
  final IndoorStop? initialDestinationStop;
  final bool openDirectionOnStart;
  final ConfirmedPlace? confirmed;
  final ValueChanged<ConfirmedPlace?> onConfirm;
  final ValueChanged<CampusFloor> onFloor;
  final ValueChanged<CampusFloor>? onFloorUpdated;
  final Instruments sensors;
  final CampusLocation location;

  @override
  State<FloorPage> createState() => _FloorPageState();
}

class _FloorPageState extends State<FloorPage> {
  late CampusBuilding building = widget.building;
  late CampusFloor floor = widget.floor;
  late ConfirmedPlace? confirmed = widget.confirmed;
  bool directory = false;
  String? kindFilter;
  IndoorNavigationTracker? tracker;
  StepSession? _navSteps;
  int _lastObservedStepCount = 0;
  bool preferLift = true;

  static const _filters = <(String?, String)>[
    (null, 'Semua'),
    ('classroom', 'Kelas'),
    ('office', 'Dosen / Kantor'),
    ('bedroom', 'Kamar Tidur'),
    ('living', 'Ruang Tamu'),
    ('kitchen', 'Dapur'),
    ('garage', 'Carport'),
    ('balcony', 'Balkon'),
    ('lift', 'Lift'),
    ('stairs', 'Tangga'),
    ('toilet', 'Toilet'),
    ('prayer', 'Musala'),
    ('canteen', 'Pantry'),
    ('exit', 'Pintu / Teras'),
  ];

  @override
  void initState() {
    super.initState();
    widget.sensors.addListener(_onSensorOrLocationUpdate);
    widget.location.addListener(_onSensorOrLocationUpdate);
    final p = widget.initialPlace;
    final initDest = widget.initialDestinationStop;
    if (initDest != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final resolvedOrigin = widget.initialOriginStop ?? _confirmedStop();
        if (resolvedOrigin != null &&
            (resolvedOrigin.id != initDest.id ||
                resolvedOrigin.floorNumber != initDest.floorNumber)) {
          final route = IndoorRouter.findRoute(
            building: building,
            origin: resolvedOrigin,
            destination: initDest,
            preferLift: preferLift,
          );
          if (route != null) {
            _startNavigation(route);
            return;
          }
        }
        openRoutePicker(
          initialOrigin: resolvedOrigin,
          initialDestination: initDest,
        );
      });
    } else if (p != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) select(p);
      });
    } else if (widget.openDirectionOnStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) openRoutePicker();
      });
    }
  }

  @override
  void dispose() {
    widget.sensors.removeListener(_onSensorOrLocationUpdate);
    widget.location.removeListener(_onSensorOrLocationUpdate);
    _stopNavigation();
    super.dispose();
  }

  void _onSensorOrLocationUpdate() {
    final t = tracker;
    if (t == null) return;
    final heading =
        widget.sensors.trueBearing(widget.location) ?? widget.sensors.magnetic;
    if (heading != null) {
      t.updateHeading(heading);
    }
    final fix = widget.location.last;
    if (fix != null && widget.location.enabled && widget.location.fresh) {
      t.updateGps(
        latitude: fix.latitude,
        longitude: fix.longitude,
        accuracyM: fix.accuracy,
      );
    }
    if (mounted && t.currentFloorNumber != floor.number) {
      _switchFloor(t.currentFloorNumber);
    }
  }

  void _onStepSessionTick() {
    final steps = _navSteps;
    final t = tracker;
    if (steps == null || t == null) return;
    final delta = steps.count - _lastObservedStepCount;
    if (delta > 0) {
      _lastObservedStepCount = steps.count;
      t.recordSteps(delta);
      if (mounted && t.currentFloorNumber != floor.number) {
        _switchFloor(t.currentFloorNumber);
      }
    }
  }

  void _startNavigation(IndoorRoutePlan route) {
    _stopNavigation();
    final t = IndoorNavigationTracker(route: route, building: building);
    final stepSession = StepSession()..addListener(_onStepSessionTick);
    _lastObservedStepCount = 0;
    unawaited(stepSession.start());
    setState(() {
      tracker = t;
      _navSteps = stepSession;
      directory = false;
    });
    _switchFloor(route.origin.floorNumber);
    _onSensorOrLocationUpdate();
  }

  void _stopNavigation() {
    final steps = _navSteps;
    _navSteps = null;
    if (steps != null) {
      steps.removeListener(_onStepSessionTick);
      steps.dispose();
    }
    tracker?.dispose();
    tracker = null;
  }

  List<Place> get visiblePlaces {
    if (kindFilter == null) return floor.places;
    return floor.places.where((p) => p.kind == kindFilter).toList();
  }

  List<IndoorStop> get allBuildingStops => [
    for (final f in building.floors)
      for (final p in f.places) IndoorStop.fromPlace(f, p),
  ];

  IndoorStop? _confirmedStop() {
    final c = confirmed;
    if (c == null) return null;
    for (final f in building.floors) {
      if (f.number != c.floor) continue;
      for (final p in f.places) {
        if (p.id == c.id) return IndoorStop.fromPlace(f, p);
      }
    }
    return null;
  }

  void _switchFloor(int number) {
    final next = building.floors.where((f) => f.number == number).firstOrNull;
    if (next == null || next.number == floor.number) return;
    setState(() {
      floor = next;
      kindFilter = null;
    });
    widget.onFloor(next);
  }

  void _applyUpdatedFloor(CampusFloor updated) {
    if (!mounted) return;
    final nextFloors = [
      for (final f in building.floors) f.number == updated.number ? updated : f,
    ];
    setState(() {
      building = CampusBuilding(
        name: building.name,
        center: building.center,
        floors: nextFloors,
      );
      floor = updated;
      if (kindFilter != null &&
          !floor.places.any((p) => p.kind == kindFilter)) {
        kindFilter = null;
      }
    });
    final current = confirmed;
    if (current != null && current.floor == updated.number) {
      final pin = updated.places.where((p) => p.id == current.id).firstOrNull;
      confirmed = pin == null
          ? null
          : (floor: updated.number, id: pin.id, name: pin.name);
      if (confirmed != current) widget.onConfirm(confirmed);
    }
    widget.onFloor(updated);
    widget.onFloorUpdated?.call(updated);
  }

  Future<void> _editRoomMetadata(Place place) async {
    var name = place.name;
    var desc = place.description ?? '';
    var selectedKind = place.kind;

    final result = await showDialog<({String action, String name, String kind, String desc})>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Edit info & deskripsi ruang'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  initialValue: place.name,
                  onChanged: (value) => setDlg(() => name = value),
                  decoration: const InputDecoration(labelText: 'Nama ruang'),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  initialValue: place.description ?? '',
                  onChanged: (value) => desc = value,
                  maxLines: 3,
                  maxLength: 240,
                  decoration: const InputDecoration(
                    labelText: 'Deskripsi ruang (opsional)',
                    hintText: 'Contoh: Ruang co-working space dosen',
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Kategori ruang',
                  style: Theme.of(ctx).textTheme.titleSmall,
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final rk in roomKinds)
                      ChoiceChip(
                        avatar: Icon(rk.icon, size: 15, color: rk.color),
                        label: Text(rk.label),
                        selected: selectedKind == rk.id,
                        onSelected: (_) => setDlg(() => selectedKind = rk.id),
                      ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, (
                action: 'delete',
                name: place.name,
                kind: place.kind,
                desc: '',
              )),
              child: Text(
                'Hapus pin',
                style: TextStyle(color: ArahinPalette.of(ctx).terracotta),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: name.trim().isEmpty
                  ? null
                  : () => Navigator.pop(ctx, (
                      action: 'save',
                      name: name.trim(),
                      kind: selectedKind,
                      desc: desc.trim(),
                    )),
              child: const Text('Simpan'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || result == null) return;

    final bId = widget.buildingId ?? 'its-tower-2';
    if (result.action == 'delete') {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Hapus ruang ${place.name}?'),
          content: const Text(
            'Pin ruang ini akan dihapus dari tampilan lantai.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Hapus'),
            ),
          ],
        ),
      );
      if (confirm != true || !mounted) return;
    }

    final original = floor;
    final deleted = result.action == 'delete';
    try {
      await PlaceMetadataOverrideStore.saveOverride(
        buildingId: bId,
        floorNumber: original.number,
        placeId: place.id,
        name: result.name,
        kind: result.kind,
        description: result.desc,
        deleted: deleted,
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Perubahan ruang belum tersimpan di perangkat.'),
          ),
        );
      }
      return;
    }
    if (!mounted || floor != original) return;
    final updatedPlaces = [
      for (final p in floor.places)
        if (p.id != place.id)
          p
        else if (!deleted)
          p.copyWith(
            name: result.name,
            kind: result.kind,
            description: result.desc,
            clearDescription: result.desc.isEmpty,
          ),
    ];
    _applyUpdatedFloor(floor.copyWith(places: updatedPlaces));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          deleted
              ? '${place.name} dihapus dari denah di perangkat ini.'
              : 'Info ${result.name} tersimpan di perangkat ini.',
        ),
      ),
    );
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
        .where(
          (s) =>
              s.kind == 'classroom' ||
              s.kind == 'office' ||
              s.kind == 'living' ||
              s.kind == 'bedroom',
        )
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
                  (roomNumber(s.id, s.name)?.toLowerCase().contains(q) ??
                      false) ||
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
                          hintText:
                              'Cari nomor atau nama ruang (mis. 601, 705, 1015, Dapur)',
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
                                  ? Icon(
                                      Icons.check_circle_rounded,
                                      color: pal.forest,
                                    )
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
                    'Arahkan dalam bangunan',
                    style: Theme.of(ctx).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Pilih ruang asal dan tujuan. Panah belok kanan/kiri akan berubah otomatis mengikuti gerakan Anda.',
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
      building: building,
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
    preferLift = result.lift;
    _startNavigation(route);
  }

  Future<void> select(Place p) async {
    final pal = ArahinPalette.of(context);
    final spec = roomKindSpec(p.kind);
    final hasDesc = p.description != null && p.description!.trim().isNotEmpty;
    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: pal.cardSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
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
                          '${building.name} · Lantai ${floor.number}',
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
              if (hasDesc) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: pal.warmPaper,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: pal.border),
                  ),
                  child: Text(
                    p.description!,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: pal.ink,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 18),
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
              if (widget.canEditPlaces) ...[
                const SizedBox(height: 10),
                TextButton.icon(
                  onPressed: () => Navigator.pop(context, 'edit'),
                  icon: const Icon(Icons.edit_note_rounded),
                  label: Text(
                    hasDesc
                        ? 'Edit info & deskripsi ruang'
                        : 'Tambah deskripsi / edit ruang',
                  ),
                ),
              ],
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
    } else if (action == 'edit') {
      await _editRoomMetadata(p);
    }
  }

  void _showRouteStepsSheet(IndoorRoutePlan route, int currentIdx) {
    final pal = ArahinPalette.of(context);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: pal.cardSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: ListView.separated(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 22),
          itemCount: route.segments.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (ctx, i) {
            final seg = route.segments[i];
            final active = i == currentIdx;
            return ListTile(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: active ? pal.forest : pal.border),
              ),
              tileColor: active ? pal.forestSoft : pal.warmPaper,
              leading: CircleAvatar(
                radius: 14,
                backgroundColor: active ? pal.forest : pal.softSurface,
                child: Text(
                  '${i + 1}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: active ? Colors.white : pal.ink,
                  ),
                ),
              ),
              title: Text(seg.instruction),
              subtitle: Text('Lantai ${seg.floorNumber}'),
              onTap: () {
                Navigator.pop(ctx);
                tracker?.setStepIndex(i);
                _switchFloor(
                  seg.isFloorTransition
                      ? (seg.toFloorNumber ?? seg.floorNumber)
                      : seg.floorNumber,
                );
              },
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pal = ArahinPalette.of(context);
    final places = visiblePlaces;
    final floorNumbers = [for (final f in building.floors) f.number];
    final nav = tracker;
    final route = nav?.route;

    return Scaffold(
      backgroundColor: pal.warmPaper,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(building.name),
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
                            subtitle: Text(
                              p.description?.isNotEmpty == true
                                  ? '${spec.label} · ${p.description}'
                                  : spec.label,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: const Icon(Icons.chevron_right_rounded),
                            onTap: () => select(p),
                          ),
                        );
                      },
                    )
                  : Stack(
                      children: [
                        Positioned.fill(
                          left: floorNumbers.length > 1 ? 58 : 0,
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
                              final pinWidth =
                                  w * (floor.places.length > 18 ? 0.17 : 0.35);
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
                                          if (floorRoutePts.length >= 2 &&
                                              nav != null)
                                            Positioned.fill(
                                              child: IgnorePointer(
                                                child: ListenableBuilder(
                                                  listenable: nav,
                                                  builder: (context, _) {
                                                    final curSeg =
                                                        nav.activeSegment;
                                                    return CustomPaint(
                                                      painter:
                                                          _IndoorRoutePainter(
                                                            points:
                                                                floorRoutePts,
                                                            activeSegment:
                                                                curSeg != null &&
                                                                    !curSeg
                                                                        .isFloorTransition &&
                                                                    curSeg
                                                                            .floorNumber ==
                                                                        floor
                                                                            .number
                                                                ? curSeg
                                                                : null,
                                                            userPosition:
                                                                nav.currentFloorNumber ==
                                                                    floor.number
                                                                ? nav
                                                                      .userPosition
                                                                : null,
                                                            floorWidthM:
                                                                floor.width,
                                                            floorLengthM:
                                                                floor.length,
                                                            primary: pal.forest,
                                                            accent:
                                                                pal.terracotta,
                                                          ),
                                                    );
                                                  },
                                                ),
                                              ),
                                            ),
                                          // Live GPS halo & dot on floor plan
                                          if (floor.alignment
                                              case final alignment?)
                                            Positioned.fill(
                                              child: IgnorePointer(
                                                child: ListenableBuilder(
                                                  listenable: Listenable.merge([
                                                    widget.location,
                                                    widget.sensors,
                                                  ]),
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
                                                    final haloPx =
                                                        ((fix.accuracy /
                                                                    floor
                                                                        .width) *
                                                                w)
                                                            .clamp(22.0, 74.0);
                                                    final head =
                                                        widget.sensors
                                                            .trueBearing(
                                                              widget.location,
                                                            ) ??
                                                        widget.sensors.magnetic;
                                                    final relAngle =
                                                        head == null
                                                        ? null
                                                        : (head -
                                                                  alignment
                                                                      .upBearing) *
                                                              math.pi /
                                                              180.0;
                                                    return Stack(
                                                      children: [
                                                        Positioned(
                                                          left:
                                                              point.x * w -
                                                              haloPx / 2,
                                                          top:
                                                              point.y * h -
                                                              haloPx / 2,
                                                          child: Container(
                                                            width: haloPx,
                                                            height: haloPx,
                                                            decoration:
                                                                BoxDecoration(
                                                                  shape: BoxShape
                                                                      .circle,
                                                                  color: pal
                                                                      .gpsBlue
                                                                      .withValues(
                                                                        alpha:
                                                                            0.16,
                                                                      ),
                                                                  border: Border.all(
                                                                    color: pal
                                                                        .gpsBlue
                                                                        .withValues(
                                                                          alpha:
                                                                              0.55,
                                                                        ),
                                                                    width: 1.2,
                                                                  ),
                                                                ),
                                                          ),
                                                        ),
                                                        Positioned(
                                                          left:
                                                              point.x * w - 12,
                                                          top: point.y * h - 12,
                                                          child: Semantics(
                                                            label:
                                                                'Perkiraan GPS pada denah · ±${fix.accuracy.round()} meter',
                                                            child:
                                                                relAngle == null
                                                                ? Icon(
                                                                    Icons
                                                                        .gps_fixed_rounded,
                                                                    size: 24,
                                                                    color: pal
                                                                        .gpsBlue,
                                                                  )
                                                                : Transform.rotate(
                                                                    angle:
                                                                        relAngle,
                                                                    child: Icon(
                                                                      Icons
                                                                          .navigation_rounded,
                                                                      size: 24,
                                                                      color: pal
                                                                          .gpsBlue,
                                                                    ),
                                                                  ),
                                                          ),
                                                        ),
                                                      ],
                                                    );
                                                  },
                                                ),
                                              ),
                                            ),
                                          // Live moving user position marker during active turn-by-turn navigation
                                          if (nav != null)
                                            Positioned.fill(
                                              child: IgnorePointer(
                                                child: ListenableBuilder(
                                                  listenable: Listenable.merge([
                                                    nav,
                                                    widget.sensors,
                                                  ]),
                                                  builder: (context, _) {
                                                    if (nav.currentFloorNumber !=
                                                        floor.number) {
                                                      return const SizedBox.shrink();
                                                    }
                                                    final pt = nav.userPosition;
                                                    final px =
                                                        w * pt.xM / floor.width;
                                                    final py =
                                                        h *
                                                        pt.yM /
                                                        floor.length;
                                                    final align =
                                                        floor.alignment;
                                                    final head = nav.headingDeg;
                                                    final segBear =
                                                        nav
                                                            .activeSegment
                                                            ?.floorBearingDeg ??
                                                        0.0;
                                                    final arrowRad =
                                                        (head != null &&
                                                            align != null)
                                                        ? (head -
                                                                  align
                                                                      .upBearing) *
                                                              math.pi /
                                                              180.0
                                                        : segBear *
                                                              math.pi /
                                                              180.0;
                                                    return Stack(
                                                      children: [
                                                        Positioned(
                                                          left: px - 16,
                                                          top: py - 16,
                                                          child: Container(
                                                            width: 32,
                                                            height: 32,
                                                            decoration:
                                                                BoxDecoration(
                                                                  color: pal
                                                                      .gpsBlue,
                                                                  shape: BoxShape
                                                                      .circle,
                                                                  border:
                                                                      Border.all(
                                                                        color: Colors
                                                                            .white,
                                                                        width:
                                                                            2.5,
                                                                      ),
                                                                  boxShadow: const [
                                                                    BoxShadow(
                                                                      color: Color(
                                                                        0x33000000,
                                                                      ),
                                                                      blurRadius:
                                                                          6,
                                                                    ),
                                                                  ],
                                                                ),
                                                            alignment: Alignment
                                                                .center,
                                                            child:
                                                                Transform.rotate(
                                                                  angle:
                                                                      arrowRad,
                                                                  child: const Icon(
                                                                    Icons
                                                                        .navigation_rounded,
                                                                    size: 18,
                                                                    color: Colors
                                                                        .white,
                                                                  ),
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
                                                  pinWidth / 2,
                                              top: h * p.y / floor.length - 16,
                                              width: pinWidth,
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
                            left: 6,
                            top: 4,
                            bottom: 66,
                            child: Align(
                              alignment: Alignment.bottomLeft,
                              child: ArahinFloorPillSwitcher(
                                floors: floorNumbers,
                                activeFloor: floor.number,
                                onSelected: _switchFloor,
                              ),
                            ),
                          ),
                        Positioned(
                          left: floorNumbers.length > 1 ? 12 : null,
                          right: floorNumbers.length > 1 ? null : 14,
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
            if (nav != null)
              _TurnByTurnHud(
                tracker: nav,
                location: widget.location,
                onShowSteps: () =>
                    _showRouteStepsSheet(nav.route, nav.activeStepIndex),
                onEditRoute: () => openRoutePicker(
                  initialOrigin: nav.route.origin,
                  initialDestination: nav.route.destination,
                ),
                onAdvanceManual: () {
                  final seg = nav.activeSegment;
                  if (seg != null && seg.isFloorTransition) {
                    nav.completeFloorTransition();
                  } else if (nav.activeStepIndex + 1 <
                      nav.route.segments.length) {
                    nav.setStepIndex(nav.activeStepIndex + 1);
                  } else {
                    setState(_stopNavigation);
                    return;
                  }
                  if (mounted && nav.currentFloorNumber != floor.number) {
                    _switchFloor(nav.currentFloorNumber);
                  }
                },
                onClose: () => setState(_stopNavigation),
              )
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                child: Text(
                  floor.alignment == null
                      ? 'Denah skematis · posisi pin perkiraan'
                      : 'Denah terpasang pada peta · radius ${floor.alignment!.radiusM.round()} m',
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

/// Real-time turn-by-turn navigation card with zero compass-cardinal jargon.
class _TurnByTurnHud extends StatelessWidget {
  const _TurnByTurnHud({
    required this.tracker,
    required this.location,
    required this.onShowSteps,
    required this.onEditRoute,
    required this.onAdvanceManual,
    required this.onClose,
  });

  final IndoorNavigationTracker tracker;
  final CampusLocation location;
  final VoidCallback onShowSteps;
  final VoidCallback onEditRoute;
  final VoidCallback onAdvanceManual;
  final VoidCallback onClose;

  IconData _maneuverIcon(NavigationManeuver m) => switch (m) {
    NavigationManeuver.straight => Icons.straight_rounded,
    NavigationManeuver.slightLeft => Icons.turn_slight_left_rounded,
    NavigationManeuver.turnLeft => Icons.turn_left_rounded,
    NavigationManeuver.slightRight => Icons.turn_slight_right_rounded,
    NavigationManeuver.turnRight => Icons.turn_right_rounded,
    NavigationManeuver.uTurn => Icons.u_turn_left_rounded,
    NavigationManeuver.floorUp => Icons.stairs_rounded,
    NavigationManeuver.floorDown => Icons.stairs_rounded,
    NavigationManeuver.arrived => Icons.flag_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final p = ArahinPalette.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([tracker, location]),
      builder: (context, _) {
        final g = tracker.guidance;
        final route = tracker.route;
        final accentBg = g.isAlignedStraight ? p.forest : p.terracotta;
        final gpsText = location.fresh && location.last != null
            ? 'GPS ±${location.last!.accuracy.round()} m'
            : 'GPS mencari';
        final stepText = '${tracker.stepsTaken} langkah';
        final isLastStep =
            g.arrived || tracker.activeStepIndex + 1 >= route.segments.length;
        final isFloorStep = tracker.activeSegment?.isFloorTransition == true;

        return Container(
          margin: const EdgeInsets.fromLTRB(12, 4, 12, 10),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            color: p.cardSurface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: accentBg.withValues(alpha: 0.55),
              width: 1.5,
            ),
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
                  Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      color: accentBg,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    alignment: Alignment.center,
                    child: g.arrived || isFloorStep
                        ? Icon(
                            _maneuverIcon(g.maneuver),
                            size: 32,
                            color: Colors.white,
                          )
                        : Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              TweenAnimationBuilder<double>(
                                tween: Tween<double>(end: g.arrowAngleRad),
                                duration: const Duration(milliseconds: 140),
                                builder: (_, angle, child) => Transform.rotate(
                                  angle: angle,
                                  child: child,
                                ),
                                child: const Icon(
                                  Icons.navigation_rounded,
                                  size: 30,
                                  color: Colors.white,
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
                                g.primaryCommand,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleMedium
                                    ?.copyWith(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 17,
                                    ),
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
                          g.nextCue,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '$gpsText · $stepText · Sisa ${g.remainingTotalM.round()} m',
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
                          '${route.origin.name} -> ${route.destination.name}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: p.forest,
                          ),
                        ),
                      ),
                    ),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(44, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: onShowSteps,
                    child: Text(
                      'Urutan (${tracker.activeStepIndex + 1}/${route.segments.length})',
                    ),
                  ),
                  const SizedBox(width: 4),
                  FilledButton.tonal(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      backgroundColor: p.forestSoft,
                      foregroundColor: p.forest,
                    ),
                    onPressed: onAdvanceManual,
                    child: Text(
                      g.arrived || isLastStep
                          ? 'Selesai'
                          : isFloorStep
                          ? 'Sudah pindah'
                          : 'Lanjut',
                    ),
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
    required this.userPosition,
    required this.floorWidthM,
    required this.floorLengthM,
    required this.primary,
    required this.accent,
  });

  final List<RoutePoint> points;
  final RouteSegment? activeSegment;
  final RoutePoint? userPosition;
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

    final path = Path()
      ..moveTo(toCanvas(points.first).dx, toCanvas(points.first).dy);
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
      final a = toCanvas(userPosition ?? seg.from);
      final b = toCanvas(seg.to);
      canvas.drawLine(
        a,
        b,
        Paint()
          ..color = accent
          ..strokeWidth = 5.0
          ..strokeCap = StrokeCap.round,
      );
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

    final start = toCanvas(points.first);
    final end = toCanvas(points.last);
    canvas.drawCircle(start, 6, Paint()..color = Colors.white);
    canvas.drawCircle(start, 4.2, Paint()..color = primary);
    canvas.drawCircle(end, 6.5, Paint()..color = Colors.white);
    canvas.drawCircle(end, 4.6, Paint()..color = accent);
  }

  @override
  bool shouldRepaint(_IndoorRoutePainter old) =>
      old.points != points ||
      old.activeSegment != activeSegment ||
      old.userPosition != userPosition;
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
    final dense = floor.places.length > 18;
    final numbered = roomNumber(place.id, place.name) != null;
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
                padding: EdgeInsets.symmetric(
                  horizontal: dense ? 4 : 7,
                  vertical: 3,
                ),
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
                    else if (!dense || !numbered)
                      Icon(spec.icon, size: 14, color: badgeColor),
                    if (!dense || numbered) ...[
                      if (!dense || isConfirmed) const SizedBox(width: 3),
                      Text(
                        compactPlaceLabel(place),
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 12.5,
                          color: fg,
                        ),
                      ),
                    ],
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
