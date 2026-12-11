import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'brand.dart';
import 'campus.dart';
import 'instruments.dart';
import 'location.dart';
import 'plan_geometry.dart';
import 'plan_symbols.dart';
import 'sensor_check.dart';

typedef ConfirmedPlace = ({int floor, String id, String name});

IconData placeIcon(String kind) => roomKindSpec(kind).icon;

class FloorPage extends StatefulWidget {
  const FloorPage({
    super.key,
    required this.building,
    required this.floor,
    required this.confirmed,
    this.initialPlace,
    required this.onConfirm,
    required this.onFloor,
    required this.sensors,
    required this.location,
  });
  final CampusBuilding building;
  final CampusFloor floor;
  final Place? initialPlace;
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

  static const _filters = <(String?, String)>[
    (null, 'Semua'),
    ('classroom', 'Kelas'),
    ('lift', 'Lift'),
    ('stairs', 'Tangga'),
    ('toilet', 'Toilet'),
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
    }
  }

  List<Place> get visiblePlaces {
    if (kindFilter == null) return floor.places;
    return floor.places.where((p) => p.kind == kindFilter).toList();
  }

  Future<void> select(Place p) async {
    final pal = ArahinPalette.of(context);
    final spec = roomKindSpec(p.kind);
    final confirm = await showModalBottomSheet<bool>(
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
                onPressed: () => Navigator.pop(context, true),
                icon: const Icon(Icons.person_pin_circle_rounded),
                label: const Text('Saya di ruang ini'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || confirm != true) return;
    final value = (floor: floor.number, id: p.id, name: p.name);
    setState(() => confirmed = value);
    widget.onConfirm(value);
  }

  @override
  Widget build(BuildContext context) {
    final pal = ArahinPalette.of(context);
    final places = visiblePlaces;
    return Scaffold(
      backgroundColor: pal.warmPaper,
      appBar: AppBar(
        title: Text(widget.building.name),
        actions: [
          IconButton(
            tooltip: directory ? 'Tampilkan denah' : 'Daftar tempat',
            icon: Icon(
              directory ? Icons.map_outlined : Icons.format_list_bulleted_rounded,
            ),
            onPressed: () => setState(() => directory = !directory),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: pal.cardSurface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: pal.border),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<int>(
                          isExpanded: true,
                          value: floor.number,
                          items: [
                            for (final f in widget.building.floors)
                              DropdownMenuItem(
                                value: f.number,
                                child: Text('Lantai ${f.number}'),
                              ),
                          ],
                          onChanged: (number) {
                            final next = widget.building.floors.firstWhere(
                              (f) => f.number == number,
                            );
                            setState(() {
                              floor = next;
                              kindFilter = null;
                            });
                            widget.onFloor(next);
                          },
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            IndoorSensorStatus(sensors: widget.sensors),
            if (confirmed case final c?)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: pal.terracottaSoft,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.person_pin_circle_rounded,
                        size: 19,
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
                  : LayoutBuilder(
                      builder: (context, box) {
                        final w = math
                            .min(
                              box.maxWidth - 20,
                              (box.maxHeight - 12) * floor.width / floor.length,
                            )
                            .clamp(1.0, box.maxWidth);
                        final h = w * floor.length / floor.width;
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
                                    if (floor.alignment case final alignment?)
                                      Positioned.fill(
                                        child: IgnorePointer(
                                          child: ListenableBuilder(
                                            listenable: widget.location,
                                            builder: (context, _) {
                                              final fix = widget.location.last;
                                              if (fix == null ||
                                                  !widget.location.enabled ||
                                                  !widget.location.fresh) {
                                                return const SizedBox.shrink();
                                              }
                                              final point = alignment.fractions(
                                                fix.latitude,
                                                fix.longitude,
                                              );
                                              if (point == null) {
                                                return const SizedBox.shrink();
                                              }
                                              return Stack(
                                                children: [
                                                  Positioned(
                                                    left: point.x * w - 10,
                                                    top: point.y * h - 10,
                                                    child: Semantics(
                                                      label:
                                                          'Perkiraan GPS pada denah · ±${fix.accuracy.round()} meter',
                                                      child: Icon(
                                                        Icons.gps_fixed_rounded,
                                                        size: 20,
                                                        color: pal.gpsBlue,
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
                                            w * p.x / floor.width - w * 0.175,
                                        top: h * p.y / floor.length - 16,
                                        width: w * 0.35,
                                        isConfirmed:
                                            confirmed?.floor == floor.number &&
                                            confirmed?.id == p.id,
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

class _FloorPinMarker extends StatelessWidget {
  const _FloorPinMarker({
    required this.place,
    required this.left,
    required this.top,
    required this.width,
    required this.isConfirmed,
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
  final CampusFloor floor;
  final Instruments sensors;
  final CampusLocation location;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pal = ArahinPalette.of(context);
    final spec = roomKindSpec(place.kind);
    final bg = isConfirmed ? pal.terracotta : Colors.white;
    final fg = isConfirmed ? Colors.white : pal.ink;
    final badgeColor = isConfirmed ? Colors.white : spec.color;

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
                    color: isConfirmed ? Colors.white : spec.color,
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
                      place.kind == 'classroom'
                          ? place.id
                          : place.name.replaceFirst('Toilet ', 'WC '),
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
