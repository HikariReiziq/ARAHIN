import 'dart:async';

import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'brand.dart';
import 'building_footprint.dart';
import 'building_plans.dart';
import 'campus.dart';
import 'campus_map.dart';
import 'catalog.dart';
import 'claim_building_page.dart';
import 'floor_view.dart';
import 'indoor_routing.dart';
import 'instruments.dart';
import 'location.dart';
import 'management.dart';
import 'manual_building_picker.dart';
import 'my_buildings_page.dart';
import 'onboarding.dart';
import 'plan_drafts.dart';
import 'plan_editor.dart';
import 'plan_geometry.dart';
import 'plan_symbols.dart';
import 'sensor_check.dart';
import 'settings_page.dart';
import 'voice_search.dart';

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
                    onPressed: () => setState(() {
                      data = CampusBuilding.load();
                    }),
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
    semanticLabel: 'ARAHIN, navigasi bangunan',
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
  Map<String, CampusBuilding> bundledExtras = const {};
  List<CustomBuildingRecord> customBuildings = const [];
  Map<String, CampusBuilding> resolvedBuildings = {};
  final _publishedFloors = <String, List<CampusFloor>>{};
  StreamSubscription<AuthState>? auth;
  bool? managerMode;
  bool modeLoaded = false;
  int tab = 0;
  bool detail = false, foreground = true, sensorScreen = false;
  bool _refreshingSession = false;

  bool get isManager => managerMode == true;
  int get settingsTabIndex => isManager ? 3 : 2;
  int get directoryTabIndex => isManager ? 2 : 1;

  Set<String> get localBuildingIds => {
    towerId,
    ...bundledExtras.keys,
    for (final c in customBuildings) c.id,
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    location.addListener(_maybeSwitchToNearbyBuilding);
    unawaited(_refreshBuildingsAndFloors(towerId));
    if (widget.client case final client?) {
      catalog = CampusCatalog(client)..addListener(catalogUpdated);
      unawaited(catalog!.refresh());
      auth = client.auth.onAuthStateChange.listen(
        (_) => checkManagerSession(),
        onError: (Object _) => checkManagerSession(),
      );
    }
    restore();
  }

  Future<void> _loadPresetAndLocalBuildings() async {
    final presets = await BuildingFootprintService.loadBundledBuildings();
    final extras = await CampusBuilding.loadBundledExtras();
    final customs = await CustomBuildingStore.list();
    if (!mounted) return;
    setState(() {
      bundledExtras = extras;
      customBuildings = customs;
      presetPins = [
        for (final p in presets)
          BuildingPin(id: p.id, name: p.name, center: p.center),
        for (final entry in extras.entries)
          BuildingPin(
            id: entry.key,
            name: entry.value.name,
            center: entry.value.center,
            category: 'house',
            address: 'Jalan Ubud III, Surabaya',
          ),
        for (final c in customs) c.toPin(),
      ];
    });
    _syncLocationTargets();
    await _refreshAllLocalOverlays();
    _maybeSwitchToNearbyBuilding();
  }

  /// Dynamically loads floors (bundled + saved local/cloud drafts + metadata
  /// overrides) for EVERY local/custom/bundled building so adjacent houses
  /// overlay simultaneously on OSM and appear in AI Voice Search without hardcoding.
  Future<void> _refreshAllLocalOverlays() async {
    final ids = <String>{
      towerId,
      ...bundledExtras.keys,
      for (final c in customBuildings) c.id,
    };
    final nextMap = <String, CampusBuilding>{};
    for (final id in ids) {
      final resolved = await _resolveBuildingFloors(id, fetchCloud: false);
      if (resolved != null && resolved.floors.isNotEmpty) {
        nextMap[id] = resolved;
      }
    }
    if (!mounted) return;
    setState(() {
      resolvedBuildings = nextMap;
      // If the active building was deleted, cleanly switch to another available one.
      if (!ids.contains(activeId) && catalog?.pins.every((p) => p.id != activeId) != false) {
        activeId = bundledExtras.keys.firstOrNull ?? towerId;
        final fallbackBldg = resolvedBuildings[activeId] ?? widget.building;
        activeBuilding = fallbackBldg;
        floor = fallbackBldg.floors.first;
      } else if (nextMap[activeId] case final updatedActive?) {
        activeBuilding = updatedActive;
        floor =
            updatedActive.floors.where((f) => f.number == floor.number).firstOrNull ??
            (activeId == towerId
                ? updatedActive.floors.where((f) => f.number == 7).firstOrNull
                : null) ??
            updatedActive.floors.first;
      }
    });
  }

  Future<CampusBuilding?> _resolveBuildingFloors(
    String id, {
    required bool fetchCloud,
  }) async {
    final bundled = _bundledFor(id);
    final hidden = await PlaceMetadataOverrideStore.hiddenBundledFloors(id);
    final floors = <int, CampusFloor>{};
    if (bundled != null) {
      for (final f in bundled.floors) {
        if (hidden.contains(f.number)) continue;
        floors[f.number] = f;
      }
    }
    if (fetchCloud && widget.client != null) {
      try {
        final rows = await widget.client!
            .from('indoor_plans')
            .select('floor_number,document')
            .eq('building_id', id)
            .order('floor_number')
            .timeout(const Duration(seconds: 4));
        // Hanya respons sukses yang menggantikan salinan sesi, termasuk daftar kosong.
        final published = <CampusFloor>[];
        for (final row in rows) {
          try {
            published.add(publishedFloor(row));
          } catch (_) {
            // Denah yang rusak tidak menghalangi pemuatan lantai lain.
          }
        }
        _publishedFloors[id] = published;
      } catch (_) {}
    }
    for (final f in _publishedFloors[id] ?? const <CampusFloor>[]) {
      floors[f.number] = f;
    }
    final drafts = await PlanDraftRepository.listDraftsForBuilding(
      fetchCloud ? widget.client : null,
      id,
    );
    for (final d in drafts) {
      try {
        final f = publishedFloor(d);
        floors[f.number] = f;
      } catch (_) {}
    }
    if (floors.isEmpty) return null;
    final sorted = [
      for (final f in floors.values)
        await PlaceMetadataOverrideStore.applyToFloor(id, f),
    ]..sort((a, b) => a.number.compareTo(b.number));
    final pin = pinFor(id);
    return CampusBuilding(
      name: pin.name,
      center: pin.center,
      floors: sorted,
    );
  }

  List<MergedFloorOverlay> _buildExtraOverlays() {
    final out = <MergedFloorOverlay>[];
    for (final entry in resolvedBuildings.entries) {
      if (entry.key == activeId) continue;
      final b = entry.value;
      final alignedFloor = b.floors
          .where((f) => f.alignment != null)
          .firstOrNull;
      if (alignedFloor != null) {
        out.add(
          MergedFloorOverlay(
            buildingId: entry.key,
            building: b,
            floor: alignedFloor,
          ),
        );
      }
    }
    return out;
  }

  void focusBuilding(String id) {
    final target = resolvedBuildings[id];
    if (target == null || target.floors.isEmpty) {
      unawaited(refreshPublishedFloors(id));
      return;
    }
    setState(() {
      if (activeId != id) confirmed = null;
      activeId = id;
      activeBuilding = target;
      floor =
          (id == towerId
              ? target.floors.where((f) => f.number == 7).firstOrNull
              : null) ??
          target.floors.where((f) => f.number == 1).firstOrNull ??
          target.floors.first;
    });
  }

  void _syncLocationTargets() {
    location.targets = {
      towerId: widget.building.center,
      for (final e in bundledExtras.entries) e.key: e.value.center,
      for (final c in customBuildings) c.id: c.center,
      for (final pin in catalog?.pins ?? <BuildingPin>[]) pin.id: pin.center,
    };
  }

  /// Automatically switches the merged indoor overlay to a nearby building
  /// (e.g. Rumah Hikari within 25 m at Jalan Ubud III, or Tower 2 ITS at ITS).
  void _maybeSwitchToNearbyBuilding() {
    final pos = location.last;
    if (!mounted || detail || pos == null || !location.fresh) return;

    String? nearestId;
    double nearestDist = double.infinity;

    void consider(String id, LatLng center, double radiusM) {
      final d = Geolocator.distanceBetween(
        pos.latitude,
        pos.longitude,
        center.latitude,
        center.longitude,
      );
      if (d <= radiusM && d < nearestDist) {
        nearestDist = d;
        nearestId = id;
      }
    }

    consider(towerId, widget.building.center, 55.0);
    for (final entry in bundledExtras.entries) {
      final r = entry.value.floors.firstOrNull?.alignment?.radiusM ?? 25.0;
      consider(entry.key, entry.value.center, r + 5.0);
    }
    for (final c in customBuildings) {
      final resolved = resolvedBuildings[c.id];
      final r =
          resolved?.floors.firstOrNull?.alignment?.radiusM ??
          c.toFootprint()?.radiusM ??
          25.0;
      if (resolved != null && resolved.floors.isNotEmpty) {
        consider(c.id, c.center, r + 5.0);
      }
    }

    if (nearestId != null && nearestId != activeId) {
      final targetId = nearestId!;
      if (resolvedBuildings.containsKey(targetId)) {
        focusBuilding(targetId);
        unawaited(refreshPublishedFloors(targetId));
      } else {
        unawaited(
          refreshPublishedFloors(targetId).then((_) {
            if (mounted && !detail && resolvedBuildings.containsKey(targetId)) {
              focusBuilding(targetId);
            }
          }),
        );
      }
    }
  }

  CampusBuilding? _bundledFor(String id) =>
      id == towerId ? widget.building : bundledExtras[id];

  Future<void> _refreshBuildingsAndFloors([String? targetId]) async {
    await _loadPresetAndLocalBuildings();
    if (!mounted) return;
    await refreshPublishedFloors(targetId);
  }

  Future<void> refreshPublishedFloors([String? targetId]) async {
    final id = targetId ?? activeId;
    final resolved = await _resolveBuildingFloors(id, fetchCloud: true);
    if (!mounted || detail || resolved == null || resolved.floors.isEmpty) {
      return;
    }
    setState(() {
      resolvedBuildings[id] = resolved;
      if (id == activeId) {
        activeBuilding = resolved;
        floor =
            resolved.floors.where((f) => f.number == floor.number).firstOrNull ??
            (id == towerId
                ? resolved.floors.where((f) => f.number == 7).firstOrNull
                : null) ??
            resolved.floors.where((f) => f.number == 1).firstOrNull ??
            resolved.floors.where((f) => f.number == 0).firstOrNull ??
            resolved.floors.first;
      }
    });
  }

  BuildingPin pinFor(String id) =>
      customBuildings.where((c) => c.id == id).firstOrNull?.toPin() ??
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
    final bundled = _bundledFor(id);
    final hidden = await PlaceMetadataOverrideStore.hiddenBundledFloors(id);
    final all = <int, CampusFloor>{};
    if (bundled != null) {
      for (final f in bundled.floors) {
        if (hidden.contains(f.number)) continue;
        all[f.number] = await PlaceMetadataOverrideStore.applyToFloor(id, f);
      }
    }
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
        final f = await PlaceMetadataOverrideStore.applyToFloor(
          id,
          publishedFloor(row),
        );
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
      floor: (id == towerId ? all[7] : null) ?? all[1] ?? all[0] ?? floors.first,
    ));
  }

  void catalogUpdated() {
    _syncLocationTargets();
    if (mounted) setState(() {});
  }

  Future<void> completeOnboarding(bool manager) async {
    if (manager && signedInUser(widget.client) == null) {
      await openProfile(loginOnly: true);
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
    } catch (_) {}
    if (!sensorSetup && mounted) {
      sync();
      await location.start();
    }
  }

  Future<void> switchModeFromSettings(bool manager) async {
    if (manager && signedInUser(widget.client) == null) {
      await openProfile(loginOnly: true);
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
    if (!mounted || !isManager) return;
    if (signedInUser(widget.client) != null) return;
    final client = widget.client;
    if (client != null && hasRecoverableSession(client)) {
      if (_refreshingSession) return;
      _refreshingSession = true;
      unawaited(() async {
        var revoked = false;
        try {
          await client.auth.refreshSession().timeout(const Duration(seconds: 4));
        } on AuthException {
          revoked = true;
        } catch (_) {
          // Temporarily offline: keep manager UI active for local drafts until
          // connectivity returns; cloud publish still requires non-expired JWT.
        } finally {
          _refreshingSession = false;
        }
        if (mounted &&
            isManager &&
            (revoked || !hasRecoverableSession(client))) {
          _exitManagerModeSafely();
        }
      }());
      return;
    }
    _exitManagerModeSafely();
  }

  void _exitManagerModeSafely() {
    if (!mounted || !isManager) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !isManager) return;
      if (detail) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
      setState(() {
        managerMode = false;
        tab = 0;
        intro = false;
        detail = false;
      });
      sync();
      unawaited(() async {
        try {
          await (await SharedPreferences.getInstance()).setBool(
            'arahin.managerMode',
            false,
          );
        } catch (_) {}
      }());
    });
  }

  /// Opens pure Account & Identity Verification CRUD (decoupled from building
  /// claims as requested).
  Future<void> openProfile({bool loginOnly = false}) async {
    if (detail || widget.client == null) return;
    detail = true;
    sync();
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ManagementPage(
          client: widget.client!,
          buildingId: activeId,
          building: widget.building,
          loginOnly: loginOnly,
          profileOnly: true,
        ),
      ),
    );
    if (!mounted) return;
    detail = false;
    sync();
  }

  Future<bool> _hasApprovedClaim(String buildingId) async {
    final user = signedInUser(widget.client);
    if (user == null) return false;
    try {
      final claim = await widget.client!
          .from('building_claims')
          .select('status')
          .eq('building_id', buildingId)
          .eq('applicant_id', user.id)
          .maybeSingle()
          .timeout(const Duration(seconds: 4));
      return claim?['status'] == 'approved' &&
          signedInUser(widget.client)?.id == user.id;
    } catch (_) {
      return false;
    }
  }

  Future<void> manageBuilding(String buildingId) async {
    if (detail || widget.client == null) return;
    final user = sessionUserOfflineTolerant(widget.client);
    if (user == null) {
      await openProfile(loginOnly: true);
      return;
    }
    final pin = pinFor(buildingId);
    final isLocalOrBundled = localBuildingIds.contains(buildingId);
    final approved = await _hasApprovedClaim(buildingId);
    if (!mounted) return;
    detail = true;
    sync();
    OpenedFloor? selected;
    if (approved || isLocalOrBundled) {
      selected = await Navigator.push<OpenedFloor>(
        context,
        MaterialPageRoute(
          builder: (_) => BuildingPlans(
            pin: pin,
            client: widget.client,
            bundled: _bundledFor(buildingId),
            defaultBuilding: widget.building,
            owner: true,
            canPublish: approved,
            onBuildingChanged: () {
              unawaited(_refreshBuildingsAndFloors(buildingId));
              unawaited(catalog?.refresh());
            },
          ),
        ),
      );
    } else {
      await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => ClaimBuildingPage(
            client: widget.client!,
            pin: pin,
            defaultBuilding: widget.building,
          ),
        ),
      );
    }
    if (!mounted) return;
    detail = false;
    sync();
    await _loadPresetAndLocalBuildings();
    await catalog?.refresh();
    await refreshPublishedFloors(buildingId);
    if (selected != null) {
      await showSelected(buildingId, selected);
    }
  }

  /// Opens the interactive manual building picker (outside campus / personal
  /// house) and opens BuildingPlans directly so the user can immediately build
  /// or apply an AI/architectural floor plan, see it overlay on the map, edit/
  /// delete the pin, and submit a claim in 1 tap when ready.
  Future<void> claimManualBuildingAt(LatLng initialCenter) async {
    if (detail || widget.client == null) return;
    if (!hasRecoverableSession(widget.client)) {
      await openProfile(loginOnly: true);
      if (!mounted || signedInUser(widget.client) == null) return;
    }
    detail = true;
    sync();
    final record = await Navigator.push<CustomBuildingRecord>(
      context,
      MaterialPageRoute(
        builder: (_) => ManualBuildingPickerPage(initialCenter: initialCenter),
      ),
    );
    OpenedFloor? selected;
    if (record != null && mounted) {
      await CustomBuildingStore.save(record);
      if (mounted) {
        selected = await Navigator.push<OpenedFloor>(
          context,
          MaterialPageRoute(
            builder: (_) => BuildingPlans(
              pin: record.toPin(),
              client: widget.client,
              defaultBuilding: widget.building,
              owner: true,
              canPublish: false,
              onBuildingChanged: () {
                unawaited(_loadPresetAndLocalBuildings());
                unawaited(catalog?.refresh());
              },
            ),
          ),
        );
      }
    }
    if (!mounted) return;
    detail = false;
    sync();
    await _loadPresetAndLocalBuildings();
    await catalog?.refresh();
    if (record != null) {
      final stillExists = customBuildings.any((c) => c.id == record.id);
      if (stillExists) {
        final loaded = resolvedBuildings[record.id];
        if (loaded != null && loaded.floors.isNotEmpty) {
          focusBuilding(record.id);
        } else {
          await refreshPublishedFloors(record.id);
        }
      }
    }
    if (selected != null && record != null) {
      await showSelected(record.id, selected);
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
    } catch (_) {}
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
    location.removeListener(_maybeSwitchToNearbyBuilding);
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
    final approved = isManager && await _hasApprovedClaim(pin.id);
    if (!mounted) return;
    var changed = false;
    final selected = await Navigator.push<OpenedFloor>(
      context,
      MaterialPageRoute(
        builder: (_) => BuildingPlans(
          pin: pin,
          client: widget.client,
          bundled: _bundledFor(pin.id),
          defaultBuilding: widget.building,
          owner: isManager,
          canPublish: approved,
          onBuildingChanged: () => changed = true,
        ),
      ),
    );
    if (!mounted) return;
    detail = false;
    sync();
    if (changed) {
      unawaited(catalog?.refresh());
      await _refreshBuildingsAndFloors(pin.id);
      if (!mounted) return;
    }
    if (selected != null) await showSelected(pin.id, selected);
  }

  Future<void> showSelected(String id, OpenedFloor selection) async {
    setState(() {
      if (activeId != id) confirmed = null;
      activeId = id;
      activeBuilding = selection.building;
      floor = selection.floor;
      resolvedBuildings[id] = selection.building;
      tab = 0;
    });
    await openFloor();
  }

  Future<void> openFloor([
    Place? initial,
    bool openDirection = false,
    IndoorStop? initialOriginStop,
    IndoorStop? initialDestinationStop,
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
          buildingId: activeId,
          canEditPlaces: isManager,
          initialPlace: initial,
          initialOriginStop: initialOriginStop,
          initialDestinationStop: initialDestinationStop,
          openDirectionOnStart: openDirection,
          confirmed: confirmed,
          sensors: sensors,
          location: location,
          onConfirm: (v) => setState(() => confirmed = v),
          onFloor: (v) {
            setState(() => floor = v);
            sync();
          },
          onFloorUpdated: (updated) {
            final nextFloors = [
              for (final f in activeBuilding.floors)
                f.number == updated.number ? updated : f,
            ];
            final updatedBldg = CampusBuilding(
              name: activeBuilding.name,
              center: activeBuilding.center,
              floors: nextFloors,
            );
            setState(() {
              activeBuilding = updatedBldg;
              resolvedBuildings[activeId] = updatedBldg;
              floor = updated;
            });
          },
        ),
      ),
    );
    if (!mounted) return;
    detail = false;
    sync();
  }

  Future<void> openVoiceSearch() async {
    if (!mounted || detail) return;
    final allBuildings = <String, CampusBuilding>{
      towerId: widget.building,
      ...bundledExtras,
      ...resolvedBuildings,
      activeId: activeBuilding,
    };
    final voiceCatalog = ArahinVoiceSearchService.buildCatalog(allBuildings);
    final service = ArahinVoiceSearchService(client: widget.client);
    await VoiceSearchSheet.show(
      context,
      service: service,
      catalog: voiceCatalog,
      activeBuildingId: activeId,
      confirmed: confirmed,
      gpsFix: location.fresh ? location.last : null,
      onNavigate: (dest, origin) {
        setState(() {
          if (activeId != dest.buildingId) confirmed = null;
          activeId = dest.buildingId;
          activeBuilding = dest.building;
          floor = dest.floor;
          tab = 0;
        });
        unawaited(
          openFloor(
            null,
            false,
            origin?.toStop(),
            dest.toStop(),
          ),
        );
      },
      onInspectRoom: (dest) {
        setState(() {
          if (activeId != dest.buildingId) confirmed = null;
          activeId = dest.buildingId;
          activeBuilding = dest.building;
          floor = dest.floor;
          tab = 0;
        });
        unawaited(openFloor(dest.place));
      },
    );
  }

  Future<void> editActiveMergedFloor() async {
    if (!mounted || detail || !isManager) return;
    final user = sessionUserOfflineTolerant(widget.client);
    if (user == null) {
      await openProfile(loginOnly: true);
      return;
    }
    detail = true;
    sync();
    var canPublish = await _hasApprovedClaim(activeId);
    Json? row = await PlanLocalDraftStore.loadDraft(activeId, floor.number);
    if (row == null && signedInUser(widget.client) != null) {
      try {
        row = await widget.client!
            .from('indoor_plans')
            .select()
            .eq('building_id', activeId)
            .eq('floor_number', floor.number)
            .maybeSingle()
            .timeout(const Duration(seconds: 4));
      } catch (_) {
        // Tanpa revisi server, buka salinan yang terlihat hanya sebagai draf.
        canPublish = false;
      }
    }
    row ??= await PlanLocalDraftStore.rowFromImplementedFloor(
      buildingId: activeId,
      buildingName: activeBuilding.name,
      floor: floor,
    );
    row = await PlaceMetadataOverrideStore.applyToEditorRow(activeId, row);
    if (!mounted) return;
    if (sessionUserOfflineTolerant(widget.client)?.id != user.id) {
      detail = false;
      sync();
      return;
    }
    var draftSaved = false;
    final ok = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => PlanEditor(
          client: widget.client,
          pin: pinFor(activeId),
          row: row,
          canPublish: canPublish && signedInUser(widget.client)?.id == user.id,
          onDraftSaved: () => draftSaved = true,
        ),
      ),
    );
    if (!mounted) return;
    detail = false;
    sync();
    if (ok == true || draftSaved) {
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

  List<BuildingPin> _mergedAllPins() {
    final map = <String, BuildingPin>{
      towerId: pinFor(towerId),
      for (final p in presetPins) p.id: p,
      for (final p in catalog?.pins ?? <BuildingPin>[]) p.id: p,
      for (final c in customBuildings) c.id: c.toPin(),
    };
    return map.values.toList();
  }

  Widget _buildDirectoryTab() {
    final pal = ArahinPalette.of(context);
    final pins = _mergedAllPins();
    final matchingPins = pins
        .where((p) => p.name.toLowerCase().contains(query))
        .toList();
    final matchingPlaces = <(String, CampusBuilding, CampusFloor, Place)>[];
    if (query.isNotEmpty) {
      final searchedBuildings = <String, CampusBuilding>{
        towerId: widget.building,
        ...bundledExtras,
        ...resolvedBuildings,
        activeId: activeBuilding,
      };
      for (final entry in searchedBuildings.entries) {
        for (final f in entry.value.floors) {
          for (final place in f.places) {
            if (place.name.toLowerCase().contains(query) ||
                (roomNumber(
                      place.id,
                      place.name,
                    )?.toLowerCase().contains(query) ??
                    false) ||
                (place.description?.toLowerCase().contains(query) ?? false)) {
              matchingPlaces.add((entry.key, entry.value, f, place));
            }
          }
        }
      }
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 28),
      children: [
        TextField(
          onChanged: (v) => setState(() => query = v.trim().toLowerCase()),
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search_rounded),
            hintText: 'Cari bangunan atau ruang (mis. 601, 704, Dapur)',
            suffixIcon: IconButton(
              tooltip: 'Cari ruang dengan suara AI',
              icon: Icon(Icons.mic_rounded, color: pal.terracotta),
              onPressed: openVoiceSearch,
            ),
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
            title: 'Daftar bangunan',
            children: [
              for (final pin in matchingPins)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  leading: ArahinIconBadge(
                    icon: pin.category == 'house'
                        ? Icons.home_rounded
                        : catalog?.managed?.contains(pin.id) == true
                        ? Icons.verified_rounded
                        : Icons.apartment_rounded,
                  ),
                  title: Text(pin.name),
                  subtitle: Text(
                    localBuildingIds.contains(pin.id) ||
                            catalog?.managed?.contains(pin.id) == true
                        ? '${buildingCategoryLabel(pin.category)} · Lihat pilihan lantai'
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
            title: 'Ruang ditemukan',
            children: [
              for (final entry in matchingPlaces)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 4,
                  ),
                  leading: ArahinIconBadge(
                    icon: roomKindSpec(entry.$4.kind).icon,
                    background: roomKindSpec(
                      entry.$4.kind,
                    ).color.withValues(alpha: 0.14),
                    foreground: roomKindSpec(entry.$4.kind).color,
                  ),
                  title: Text(entry.$4.name),
                  subtitle: Text(
                    '${entry.$2.name} · Lantai ${entry.$3.number}',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    setState(() {
                      activeId = entry.$1;
                      activeBuilding = entry.$2;
                      floor = entry.$3;
                    });
                    openFloor(entry.$4);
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

  @override
  Widget build(BuildContext context) {
    if (!modeLoaded) {
      return const Scaffold(
        key: ValueKey('shell-splash'),
        body: Center(child: _ArahinSplash()),
      );
    }
    if (sensorSetup) {
      return SensorCheck(
        key: const ValueKey('shell-sensor-setup'),
        onContinue: finishSetup,
      );
    }
    if (managerMode == null || intro) {
      return OnboardingFlow(
        key: const ValueKey('shell-onboarding'),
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
        ? const ['Peta', 'Kelola Gedung', 'Direktori', 'Pengaturan'][safeTab]
        : const ['Jelajah', 'Direktori', 'Pengaturan'][safeTab];
    final currentPos = location.last;
    final manualStartCenter = currentPos != null && location.fresh
        ? LatLng(currentPos.latitude, currentPos.longitude)
        : activeBuilding.center;
    final canOperateManagerLocal =
        isManager && hasRecoverableSession(widget.client);

    return Scaffold(
      key: ValueKey('shell-main-${isManager ? "mgr" : "vis"}'),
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
          key: const ValueKey('tab-map'),
          activeId: activeId,
          confirmed: confirmed,
          browse: (id) => browse(pinFor(id)),
          catalog: catalog,
          presetPins: presetPins,
          localBuildingIds: localBuildingIds,
          extraOverlays: _buildExtraOverlays(),
          manage: canOperateManagerLocal ? manageBuilding : null,
          onClaimManualBuilding:
              canOperateManagerLocal ? claimManualBuildingAt : null,
          onFocusBuilding: focusBuilding,
          building: activeBuilding,
          floor: floor,
          sensors: sensors,
          location: location,
          openFloor: openFloor,
          onPlace: openFloor,
          onFloorChanged: (f) => setState(() => floor = f),
          onEditMergedFloor:
              canOperateManagerLocal ? editActiveMergedFloor : null,
          onOpenDirection: () => openFloor(null, true),
          onOpenSearch: () {
            setState(() => tab = directoryTabIndex);
            sync();
          },
          onOpenVoiceSearch: openVoiceSearch,
          onOpenSensors: openSensors,
        ),
        (true, 1) => MyBuildingsPage(
          key: const ValueKey('tab-buildings'),
          client: widget.client,
          defaultBuilding: widget.building,
          bundledBuildings: bundledExtras,
          catalogPins: _mergedAllPins(),
          initialMapCenter: manualStartCenter,
          onOpenFloor: showSelected,
          onChanged: () {
            unawaited(_refreshBuildingsAndFloors());
            unawaited(catalog?.refresh());
          },
        ),
        (false, 1) || (true, 2) => KeyedSubtree(
          key: const ValueKey('tab-directory'),
          child: _buildDirectoryTab(),
        ),
        _ => SettingsPage(
          key: const ValueKey('tab-settings'),
          client: widget.client,
          managerMode: isManager,
          autoOpen: location.autoOpen,
          onToggleAuto: toggleAuto,
          onSwitchMode: () => switchModeFromSettings(!isManager),
          onOpenAccount: () => openProfile(),
          onOpenSensors: openSensors,
          onOpenBuildings: isManager
              ? () {
                  setState(() => tab = 1);
                  sync();
                }
              : null,
        ),
      },
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: ArahinPalette.of(context).border),
          ),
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
                    icon: Icon(Icons.domain_outlined),
                    selectedIcon: Icon(Icons.domain_rounded),
                    label: 'Gedung',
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
