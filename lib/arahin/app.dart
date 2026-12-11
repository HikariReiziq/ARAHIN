import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'brand.dart';
import 'building_footprint.dart';
import 'building_plans.dart';
import 'campus.dart';
import 'campus_map.dart';
import 'catalog.dart';
import 'floor_view.dart';
import 'instruments.dart';
import 'location.dart';
import 'management.dart';
import 'onboarding.dart';
import 'plan_drafts.dart';
import 'plan_editor.dart';
import 'plan_geometry.dart';
import 'plan_symbols.dart';
import 'sensor_check.dart';
import 'settings_page.dart';

const forest = Color(0xff185640);
const paper = Color(0xffFAF6F0);

class ArahinApp extends StatefulWidget {
  const ArahinApp({super.key, this.client});
  final SupabaseClient? client;
  @override
  State<ArahinApp> createState() => _ArahinAppState();
}

class _ArahinAppState extends State<ArahinApp> {
  late Future<CampusBuilding> data = CampusBuilding.load();
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'ARAHIN',
    debugShowCheckedModeBanner: false,
    theme: arahinTheme(),
    home: FutureBuilder(
      future: data,
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          return CampusShell(
            building: snapshot.requireData,
            client: widget.client,
          );
        }
        return Scaffold(
          body: Center(
            child: snapshot.hasError
                ? TextButton(
                    onPressed: () =>
                        setState(() => data = CampusBuilding.load()),
                    child: const Text('Denah gagal dibaca · coba lagi'),
                  )
                : const _ArahinSplash(),
          ),
        );
      },
    ),
  );
}

class _ArahinSplash extends StatelessWidget {
  const _ArahinSplash();

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/arahin/splash.webp',
    height: 174,
    fit: BoxFit.contain,
    semanticLabel: 'ARAHIN, navigasi kampus',
  );
}

class CampusShell extends StatefulWidget {
  const CampusShell({super.key, required this.building, this.client});
  final SupabaseClient? client;
  final CampusBuilding building;
  @override
  State<CampusShell> createState() => _CampusShellState();
}

class _CampusShellState extends State<CampusShell> with WidgetsBindingObserver {
  late CampusBuilding activeBuilding = widget.building;
  String activeId = towerId, query = '';
  bool intro = false, sensorSetup = false, reviewedSensors = false;
  late CampusFloor floor = widget.building.floors.first;
  late final location = CampusLocation(widget.building.center, nearby);
  final sensors = Instruments();
  ConfirmedPlace? confirmed;
  CampusCatalog? catalog;
  List<BuildingPin> presetPins = const [];
  StreamSubscription<AuthState>? auth;
  bool? managerMode;
  bool modeLoaded = false;
  int tab = 0;
  bool detail = false, foreground = true, sensorScreen = false;

  bool get isManager => managerMode == true;
  int get settingsTabIndex => isManager ? 3 : 2;
  int get directoryTabIndex => isManager ? 2 : 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_loadPresetPins());
    if (widget.client case final client?) {
      catalog = CampusCatalog(client)..addListener(catalogUpdated);
      refreshPublishedFloors(towerId);
      unawaited(catalog!.refresh());
      auth = client.auth.onAuthStateChange.listen(
        (_) => checkManagerSession(),
        onError: (Object _) => checkManagerSession(),
      );
    }
    restore();
  }

  Future<void> _loadPresetPins() async {
    final presets = await BuildingFootprintService.loadBundledBuildings();
    if (!mounted || presets.isEmpty) return;
    setState(() {
      presetPins = [
        for (final p in presets)
          BuildingPin(id: p.id, name: p.name, center: p.center),
      ];
    });
  }

  Future<void> refreshPublishedFloors([String? targetId]) async {
    final id = targetId ?? activeId;
    final floors = {
      if (id == towerId)
        for (final f in widget.building.floors) f.number: f,
    };
    final published = <CampusFloor>[];
    if (widget.client case final client?) {
      try {
        final rows = await client
            .from('indoor_plans')
            .select('floor_number,document')
            .eq('building_id', id)
            .order('floor_number');
        for (final row in rows) {
          final f = publishedFloor(row);
          published.add(f);
          floors[f.number] = f;
        }
      } catch (_) {
        /* Installed campus floors remain available offline. */
      }
    }
    if (isManager) {
      final drafts = await PlanLocalDraftStore.listDrafts(id);
      for (final d in drafts) {
        try {
          final f = publishedFloor(d);
          floors[f.number] = f;
        } catch (_) {}
      }
    }
    if (!mounted || detail || id != activeId || floors.isEmpty) return;
    final sorted = floors.values.toList()
      ..sort((a, b) => a.number.compareTo(b.number));
    final pin = pinFor(id);
    setState(() {
      activeBuilding = CampusBuilding(
        name: pin.name,
        center: pin.center,
        floors: sorted,
      );
      floor =
          floors[floor.number] ??
          published.where((f) => f.number == 1).firstOrNull ??
          published.where((f) => f.number == 0).firstOrNull ??
          sorted.first;
    });
  }

  BuildingPin pinFor(String id) =>
      catalog?.pins.where((p) => p.id == id).firstOrNull ??
      presetPins.where((p) => p.id == id).firstOrNull ??
      BuildingPin.fromJson({
        'id': id,
        'name': id == towerId ? widget.building.name : id,
        'latitude': widget.building.center.latitude,
        'longitude': widget.building.center.longitude,
      });

  Future<void> nearby() async {
    if (!mounted || detail || intro || sensorSetup) return;
    final id = location.nearestId ?? towerId;
    final pin = pinFor(id);
    final all = {
      if (id == towerId)
        for (final f in widget.building.floors) f.number: f,
    };
    detail = true;
    sync();
    try {
      final rows = await widget.client
          ?.from('indoor_plans')
          .select('floor_number,document')
          .eq('building_id', id)
          .order('floor_number')
          .timeout(const Duration(seconds: 5));
      for (final row in rows ?? <Json>[]) {
        final f = publishedFloor(row);
        all[f.number] = f;
      }
    } catch (_) {}
    if (!mounted) return;
    detail = false;
    sync();
    if (!foreground ||
        intro ||
        sensorSetup ||
        isManager ||
        !location.autoOpen ||
        tab == settingsTabIndex) {
      return;
    }
    if (all.isEmpty) {
      await browse(pin);
      return;
    }
    final floors = all.values.toList()
      ..sort((a, b) => a.number.compareTo(b.number));
    await showSelected(id, (
      building: CampusBuilding(
        name: pin.name,
        center: pin.center,
        floors: floors,
      ),
      floor: all[1] ?? all[0] ?? floors.first,
    ));
  }

  void catalogUpdated() {
    location.targets = {
      for (final pin in catalog?.pins ?? <BuildingPin>[]) pin.id: pin.center,
    };
    if (mounted) setState(() {});
  }

  Future<void> completeOnboarding(bool manager) async {
    if (manager && signedInUser(widget.client) == null) {
      await account(towerId, true);
      if (!mounted || signedInUser(widget.client) == null) return;
    }
    setState(() {
      managerMode = manager;
      tab = 0;
      intro = false;
      sensorSetup = !reviewedSensors;
    });
    try {
      await (await SharedPreferences.getInstance()).setBool(
        'arahin.managerMode',
        manager,
      );
    } catch (_) {
      /* Mode remains usable for this session. */
    }
    if (!sensorSetup && mounted) {
      sync();
      await location.start();
    }
  }

  Future<void> switchModeFromSettings(bool manager) async {
    if (manager && signedInUser(widget.client) == null) {
      await account(towerId, true);
      if (!mounted || signedInUser(widget.client) == null) return;
    }
    setState(() {
      managerMode = manager;
      tab = 0;
      intro = true;
    });
    sync();
    try {
      await (await SharedPreferences.getInstance()).setBool(
        'arahin.managerMode',
        manager,
      );
    } catch (_) {}
  }

  Future<void> finishSetup() async {
    setState(() {
      sensorSetup = false;
      reviewedSensors = true;
    });
    sync();
    try {
      await (await SharedPreferences.getInstance()).setBool(
        'arahin.sensorSetup',
        true,
      );
    } catch (_) {}
    if (mounted) await location.start();
  }

  void checkManagerSession() {
    if (mounted && isManager && signedInUser(widget.client) == null) {
      unawaited(switchModeFromSettings(false));
    }
  }

  Future<void> account([
    String buildingId = towerId,
    bool loginOnly = false,
  ]) async {
    if (detail || widget.client == null) return;
    detail = true;
    sync();
    OpenedFloor? selected;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ManagementPage(
          client: widget.client!,
          buildingId: buildingId,
          building: widget.building,
          loginOnly: loginOnly,
          pin: pinFor(buildingId),
          onOpenFloor: (v) => selected = v,
        ),
      ),
    );
    if (!mounted) return;
    detail = false;
    sync();
    if (selected != null) {
      await showSelected(buildingId, selected!);
    }
    if (!loginOnly) {
      await catalog?.refresh();
      await refreshPublishedFloors(buildingId);
    }
  }

  Future<void> restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        location.autoOpen = prefs.getBool('arahin.autoOpen') ?? true;
        managerMode = prefs.getBool('arahin.managerMode');
        if (managerMode == true && signedInUser(widget.client) == null) {
          managerMode = null;
        }
        reviewedSensors = prefs.getBool('arahin.sensorSetup') ?? false;
        intro = managerMode != null;
        tab = 0;
      });
    } catch (_) {
      /* Default works without storage. */
    }
    if (!mounted) return;
    setState(() => modeLoaded = true);
    sync();
    if (foreground && managerMode != null && !intro && !sensorSetup) {
      await location.start();
    }
  }

  void sync() {
    location.setEligible(
      foreground &&
          !detail &&
          !intro &&
          !sensorSetup &&
          managerMode != null &&
          tab != settingsTabIndex &&
          (catalog == null || !isManager),
    );
    sensors.setActive(
      foreground &&
          (sensorScreen ||
              (!intro &&
                  !sensorSetup &&
                  managerMode != null &&
                  (tab == 0 || detail))),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive) return;
    foreground = state == AppLifecycleState.resumed;
    if (foreground) checkManagerSession();
    location.setActive(foreground);
    sync();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    auth?.cancel();
    sensors.dispose();
    catalog?.dispose();
    location.dispose();
    super.dispose();
  }

  Future<void> browse(BuildingPin pin) async {
    if (detail) return;
    detail = true;
    sync();
    final selected = await Navigator.push<OpenedFloor>(
      context,
      MaterialPageRoute(
        builder: (_) => BuildingPlans(
          pin: pin,
          client: widget.client,
          bundled: pin.id == towerId ? widget.building : null,
        ),
      ),
    );
    if (!mounted) return;
    detail = false;
    sync();
    if (selected != null) await showSelected(pin.id, selected);
  }

  Future<void> showSelected(String id, OpenedFloor selection) async {
    setState(() {
      if (activeId != id) confirmed = null;
      activeId = id;
      activeBuilding = selection.building;
      floor = selection.floor;
      tab = 0;
    });
    await openFloor();
  }

  Future<void> openFloor([
    Place? initial,
    bool openDirection = false,
  ]) async {
    if (!mounted || detail) return;
    location.gate.markOpened();
    detail = true;
    sync();
    final proceed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (ctx) => SensorCheck(
          indoor: true,
          onContinue: () => Navigator.pop(ctx, true),
        ),
      ),
    );
    if (!mounted) return;
    if (proceed != true) {
      detail = false;
      sync();
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => FloorPage(
          building: activeBuilding,
          floor: floor,
          initialPlace: initial,
          openDirectionOnStart: openDirection,
          confirmed: confirmed,
          sensors: sensors,
          location: location,
          onConfirm: (v) => setState(() => confirmed = v),
          onFloor: (v) {
            setState(() => floor = v);
            sync();
          },
        ),
      ),
    );
    if (!mounted) return;
    detail = false;
    sync();
  }

  /// Opens Studio Denah directly for the currently merged floor on the map
  /// (Items #1 & #10): approved owners can publish live to `indoor_plans`;
  /// unapproved or offline managers can edit and save as a local draft.
  Future<void> editActiveMergedFloor() async {
    if (!mounted || detail || !isManager) return;
    final user = signedInUser(widget.client);
    if (user == null) {
      await account(activeId, true);
      return;
    }
    detail = true;
    sync();
    var approved = false;
    Json? row = await PlanLocalDraftStore.loadDraft(activeId, floor.number);
    try {
      final claimRow = await widget.client!
          .from('building_claims')
          .select('status')
          .eq('building_id', activeId)
          .eq('applicant_id', user.id)
          .maybeSingle()
          .timeout(const Duration(seconds: 4));
      approved = claimRow?['status'] == 'approved';
      row ??= await widget.client!
          .from('indoor_plans')
          .select()
          .eq('building_id', activeId)
          .eq('floor_number', floor.number)
          .maybeSingle()
          .timeout(const Duration(seconds: 4));
    } catch (_) {
      approved = false;
    }
    row ??= await PlanLocalDraftStore.rowFromImplementedFloor(
      buildingId: activeId,
      buildingName: activeBuilding.name,
      floor: floor,
    );
    if (!mounted) return;
    final ok = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => PlanEditor(
          client: widget.client,
          pin: pinFor(activeId),
          row: row,
          canPublish: approved,
        ),
      ),
    );
    if (!mounted) return;
    detail = false;
    sync();
    if (ok == true) {
      await refreshPublishedFloors(activeId);
    }
  }

  Future<void> openSensors() async {
    detail = sensorScreen = true;
    sync();
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => SensorPage(location: location, sensors: sensors),
      ),
    );
    if (!mounted) return;
    detail = sensorScreen = false;
    sync();
  }

  Future<void> toggleAuto(bool value) async {
    setState(() => location.autoOpen = value);
    location.gate.resetSequence();
    try {
      await (await SharedPreferences.getInstance()).setBool(
        'arahin.autoOpen',
        value,
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Pilihan berlaku untuk sesi ini')),
        );
      }
    }
  }

  Widget _buildDirectoryTab() {
    final pal = ArahinPalette.of(context);
    final pins = {
      towerId: pinFor(towerId),
      for (final p in presetPins) p.id: p,
      for (final p in catalog?.pins ?? <BuildingPin>[]) p.id: p,
    }.values.toList();
    final matchingPins = pins
        .where((p) => p.name.toLowerCase().contains(query))
        .toList();
    final matchingPlaces = <(CampusFloor, Place)>[
      if (query.isNotEmpty)
        for (final f in activeBuilding.floors)
          for (final place in f.places)
            if (place.name.toLowerCase().contains(query)) (f, place),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 28),
      children: [
        TextField(
          onChanged: (v) => setState(() => query = v.trim().toLowerCase()),
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search_rounded),
            hintText: 'Cari gedung atau ruang (mis. 704, Lift)',
          ),
        ),
        if (confirmed case final c?) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: pal.terracottaSoft,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                Icon(Icons.person_pin_circle_rounded, color: pal.terracotta),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Posisi terakhir: ${c.name} · Lantai ${c.floor}',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: pal.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        if (matchingPins.isNotEmpty)
          ArahinSectionCard(
            title: 'Gedung kampus',
            children: [
              for (final pin in matchingPins)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  leading: ArahinIconBadge(
                    icon: catalog?.managed?.contains(pin.id) == true
                        ? Icons.verified_rounded
                        : Icons.apartment_rounded,
                  ),
                  title: Text(pin.name),
                  subtitle: Text(
                    catalog?.managed?.contains(pin.id) == true
                        ? 'Sudah dikelola · Lihat pilihan lantai'
                        : 'Lihat pilihan lantai',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => browse(pin),
                ),
            ],
          ),
        if (matchingPlaces.isNotEmpty) ...[
          const SizedBox(height: 16),
          ArahinSectionCard(
            title: 'Ruang di ${activeBuilding.name}',
            children: [
              for (final entry in matchingPlaces)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 4,
                  ),
                  leading: ArahinIconBadge(
                    icon: roomKindSpec(entry.$2.kind).icon,
                    background: roomKindSpec(
                      entry.$2.kind,
                    ).color.withValues(alpha: 0.14),
                    foreground: roomKindSpec(entry.$2.kind).color,
                  ),
                  title: Text(entry.$2.name),
                  subtitle: Text(
                    '${activeBuilding.name} · Lantai ${entry.$1.number}',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    setState(() => floor = entry.$1);
                    openFloor(entry.$2);
                  },
                ),
            ],
          ),
        ],
        if (query.isNotEmpty &&
            matchingPins.isEmpty &&
            matchingPlaces.isEmpty) ...[
          const SizedBox(height: 24),
          Center(
            child: Text(
              'Tidak ada hasil untuk pencarian ini.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildManagerStudioTab() {
    final pal = ArahinPalette.of(context);
    final pins = {
      towerId: pinFor(towerId),
      for (final p in presetPins) p.id: p,
      for (final p in catalog?.pins ?? <BuildingPin>[]) p.id: p,
    }.values.toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 28),
      children: [
        const CampusBanner(scene: CampusScene.manager, height: 124),
        const SizedBox(height: 14),
        Text(
          'Pilih gedung untuk mengajukan klaim (wajib minimal 1 lantai denah awal) atau mengelola denah, radius peta, dan survei checkpoint.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 14),
        ArahinSectionCard(
          title: 'Daftar gedung',
          children: [
            for (final pin in pins)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                leading: ArahinIconBadge(
                  icon: Icons.architecture_rounded,
                  background: catalog?.managed?.contains(pin.id) == true
                      ? pal.forestSoft
                      : pal.terracottaSoft,
                  foreground: catalog?.managed?.contains(pin.id) == true
                      ? pal.forest
                      : pal.terracotta,
                ),
                title: Text(pin.name),
                subtitle: Text(
                  catalog?.managed?.contains(pin.id) == true
                      ? 'Sudah dikelola · Buka akun & studio denah'
                      : 'Belum diklaim · Ajukan klaim + denah awal',
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => account(pin.id),
              ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!modeLoaded) {
      return const Scaffold(body: Center(child: _ArahinSplash()));
    }
    if (sensorSetup) return SensorCheck(onContinue: finishSetup);
    if (managerMode == null || intro) {
      return OnboardingFlow(
        initialStage: managerMode == null
            ? OnboardingStage.welcome
            : OnboardingStage.roleSummary,
        initialManager: managerMode == true,
        allowRoleChange: managerMode == null,
        canManage: widget.client != null,
        signedIn: signedInUser(widget.client) != null,
        onFinish: completeOnboarding,
      );
    }

    final safeTab = tab.clamp(0, isManager ? 3 : 2);
    final showTopBar = safeTab != 0;
    final pageTitle = isManager
        ? const ['Peta', 'Studio', 'Direktori', 'Pengaturan'][safeTab]
        : const ['Jelajah', 'Direktori', 'Pengaturan'][safeTab];

    return Scaffold(
      appBar: showTopBar
          ? AppBar(
              title: Text(pageTitle),
              actions: [
                if (safeTab != settingsTabIndex)
                  IconButton(
                    tooltip: 'Cek sensor',
                    icon: const Icon(Icons.sensors_rounded),
                    onPressed: openSensors,
                  ),
              ],
            )
          : null,
      body: switch ((isManager, safeTab)) {
        (_, 0) => CampusMap(
          activeId: activeId,
          confirmed: confirmed,
          browse: (id) => browse(pinFor(id)),
          catalog: catalog,
          presetPins: presetPins,
          manage: isManager && signedInUser(widget.client) != null
              ? account
              : null,
          building: activeBuilding,
          floor: floor,
          sensors: sensors,
          location: location,
          openFloor: openFloor,
          onPlace: openFloor,
          onFloorChanged: (f) => setState(() => floor = f),
          onEditMergedFloor: isManager && signedInUser(widget.client) != null
              ? editActiveMergedFloor
              : null,
          onOpenDirection: () => openFloor(null, true),
          onOpenSearch: () {
            setState(() => tab = directoryTabIndex);
            sync();
          },
          onOpenSensors: openSensors,
        ),
        (true, 1) => _buildManagerStudioTab(),
        (false, 1) || (true, 2) => _buildDirectoryTab(),
        _ => SettingsPage(
          client: widget.client,
          managerMode: isManager,
          autoOpen: location.autoOpen,
          onToggleAuto: toggleAuto,
          onSwitchMode: () => switchModeFromSettings(!isManager),
          onOpenAccount: () => account(),
          onOpenSensors: openSensors,
          onOpenStudio: isManager
              ? () {
                  setState(() => tab = 1);
                  sync();
                }
              : null,
        ),
      },
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: ArahinPalette.of(context).border)),
        ),
        child: NavigationBar(
          selectedIndex: safeTab,
          onDestinationSelected: (i) {
            setState(() => tab = i);
            sync();
          },
          destinations: isManager
              ? const [
                  NavigationDestination(
                    icon: Icon(Icons.map_outlined),
                    selectedIcon: Icon(Icons.map_rounded),
                    label: 'Peta',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.architecture_outlined),
                    selectedIcon: Icon(Icons.architecture_rounded),
                    label: 'Studio',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.search_outlined),
                    selectedIcon: Icon(Icons.search_rounded),
                    label: 'Direktori',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.settings_outlined),
                    selectedIcon: Icon(Icons.settings_rounded),
                    label: 'Pengaturan',
                  ),
                ]
              : const [
                  NavigationDestination(
                    icon: Icon(Icons.explore_outlined),
                    selectedIcon: Icon(Icons.explore_rounded),
                    label: 'Jelajah',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.search_outlined),
                    selectedIcon: Icon(Icons.search_rounded),
                    label: 'Direktori',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.settings_outlined),
                    selectedIcon: Icon(Icons.settings_rounded),
                    label: 'Pengaturan',
                  ),
                ],
        ),
      ),
    );
  }
}
