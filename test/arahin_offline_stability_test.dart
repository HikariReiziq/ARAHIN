import 'dart:convert';

import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navbuilding/arahin/app.dart';
import 'package:navbuilding/arahin/brand.dart';
import 'package:navbuilding/arahin/building_plans.dart';
import 'package:navbuilding/arahin/campus.dart';
import 'package:navbuilding/arahin/campus_map.dart';
import 'package:navbuilding/arahin/instruments.dart';
import 'package:navbuilding/arahin/location.dart';
import 'package:navbuilding/arahin/management.dart';
import 'package:navbuilding/arahin/manual_building_picker.dart';
import 'package:navbuilding/arahin/plan_drafts.dart';
import 'package:navbuilding/arahin/plan_editor.dart';
import 'package:navbuilding/arahin/settings_page.dart';
import 'package:navbuilding/arahin/voice_search.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'arahin_campus_test.dart' show TestLocation;
import 'support/campus_platform.dart';

String _fakeJwt(int expEpochSeconds) {
  final header = base64Url.encode(utf8.encode('{"alg":"HS256","typ":"JWT"}'));
  final payload = base64Url.encode(
    utf8.encode('{"sub":"u-1","exp":$expEpochSeconds,"role":"authenticated"}'),
  );
  return '$header.$payload.sig';
}

Map<String, dynamic> _sessionJson({
  required int expEpochSeconds,
  required String refreshToken,
  String email = 'manager@example.test',
}) => {
  'access_token': _fakeJwt(expEpochSeconds),
  'token_type': 'bearer',
  'expires_in':
      expEpochSeconds - (DateTime.now().millisecondsSinceEpoch ~/ 1000),
  'expires_at': expEpochSeconds,
  'refresh_token': refreshToken,
  'user': {
    'id': 'u-1',
    'aud': 'authenticated',
    'role': 'authenticated',
    'email': email,
    'is_anonymous': false,
    'app_metadata': {'provider': 'email'},
    'user_metadata': <String, dynamic>{},
    'created_at': '2026-01-01T00:00:00.000Z',
  },
};

class _TestInstruments extends Instruments {
  void tick() => notifyListeners();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(mockCampusSensors);

  late TestLocation gps;
  late GeolocatorPlatform originalGps;
  late CampusBuilding building;

  setUpAll(() async => building = await CampusBuilding.load());

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    originalGps = GeolocatorPlatform.instance;
    gps = TestLocation()..permission = LocationPermission.whileInUse;
    GeolocatorPlatform.instance = gps;
  });

  tearDown(() async {
    GeolocatorPlatform.instance = originalGps;
    await gps.positions.close();
  });

  testWidgets(
    'CampusMap survives rapid sensor ticks, GPS freshness toggles, floor switches, and tab switch to SettingsPage without framework errors',
    (tester) async {
      final location = CampusLocation(building.center, () {});
      final sensors = _TestInstruments();
      addTearDown(() {
        location.dispose();
        sensors.dispose();
      });
      await location.start();

      var activeTab = 0;
      var floorIdx = 0;
      late StateSetter setHostState;

      await tester.pumpWidget(
        MaterialApp(
          theme: arahinTheme(),
          home: StatefulBuilder(
            builder: (context, setState) {
              setHostState = setState;
              return Scaffold(
                body: activeTab == 0
                    ? CampusMap(
                        key: const ValueKey('tab-map'),
                        building: building,
                        floor: building.floors[floorIdx],
                        location: location,
                        sensors: sensors,
                        openFloor: () {},
                        onPlace: (_) {},
                        browse: (_) {},
                      )
                    : SettingsPage(
                        key: const ValueKey('tab-settings'),
                        client: null,
                        managerMode: true,
                        autoOpen: true,
                        onToggleAuto: (_) {},
                        onSwitchMode: () {},
                        onOpenAccount: () {},
                        onOpenSensors: () {},
                      ),
              );
            },
          ),
        ),
      );
      await tester.pump();

      final center = building.floors.first.alignment!.at(0.5, 0.5);
      Position makeFix(double lat, double lon, Duration age) => Position(
        latitude: lat,
        longitude: lon,
        timestamp: DateTime.now().subtract(age),
        accuracy: 6,
        altitude: 0,
        altitudeAccuracy: 0,
        heading: 45,
        headingAccuracy: 0,
        speed: 1,
        speedAccuracy: 0,
      );

      // 1. Inside radius: overlay + all room pins (including 701 at tail) mount.
      gps.positions.add(
        makeFix(center.latitude, center.longitude, const Duration(seconds: 1)),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(OverlayImageLayer), findsOneWidget);
      expect(find.text('701'), findsOneWidget);

      // 2. Rapid compass/sensor notifications (simulating 50 Hz walking).
      for (var i = 0; i < 25; i++) {
        sensors.tick();
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(tester.takeException(), isNull);

      // 3. Toggle GPS freshness (stale -> far -> inside) and switch floors.
      gps.positions.add(
        makeFix(center.latitude, center.longitude, const Duration(seconds: 45)),
      );
      await tester.pump(const Duration(milliseconds: 30));
      gps.positions.add(makeFix(-7.2870, 112.7965, const Duration(seconds: 1)));
      await tester.pump(const Duration(milliseconds: 30));
      gps.positions.add(
        makeFix(center.latitude, center.longitude, const Duration(seconds: 1)),
      );
      await tester.pump(const Duration(milliseconds: 50));
      for (var i = 0; i < building.floors.length; i++) {
        setHostState(() => floorIdx = i);
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(tester.takeException(), isNull);

      // 4. Switch tab back and forth to SettingsPage (checks no _dependents.isEmpty).
      setHostState(() => activeTab = 1);
      await tester.pumpAndSettle();
      expect(find.text('Navigasi dan peta'), findsOneWidget);
      expect(tester.takeException(), isNull);

      setHostState(() => activeTab = 0);
      await tester.pumpAndSettle();
      expect(find.byType(FlutterMap), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Offline expired session with refreshToken stays recoverable for Settings display while strict signedInUser blocks cloud writes',
    (tester) async {
      final pastExp = (DateTime.now().millisecondsSinceEpoch ~/ 1000) - 3600;
      final clientWithRefresh = (await tester.runAsync(
        () async => SupabaseClient(
          'https://example.test',
          'test',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
          httpClient: MockClient((req) async {
            if (req.url.path.endsWith('/token')) {
              return http.Response(
                jsonEncode(
                  _sessionJson(
                    expEpochSeconds: pastExp,
                    refreshToken: 'offline-rt-123',
                    email: 'pengelola@example.test',
                  ),
                ),
                200,
                request: req,
              );
            }
            throw http.ClientException('offline');
          }),
        ),
      ))!;
      addTearDown(() async => tester.runAsync(clientWithRefresh.dispose));

      await tester.runAsync(
        () => clientWithRefresh.auth.signInWithPassword(
          email: 'pengelola@example.test',
          password: 'secret',
        ),
      );

      expect(signedInUser(clientWithRefresh), isNull);
      expect(hasRecoverableSession(clientWithRefresh), isTrue);
      expect(
        sessionUserOfflineTolerant(clientWithRefresh)?.email,
        'pengelola@example.test',
      );

      // Expired session WITHOUT refreshToken is NOT recoverable.
      final clientNoRefresh = (await tester.runAsync(
        () async => SupabaseClient(
          'https://example.test',
          'test',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
          httpClient: MockClient((req) async {
            if (req.url.path.endsWith('/token')) {
              return http.Response(
                jsonEncode(
                  _sessionJson(
                    expEpochSeconds: pastExp,
                    refreshToken: '',
                    email: 'expired@example.test',
                  ),
                ),
                200,
                request: req,
              );
            }
            throw http.ClientException('offline');
          }),
        ),
      ))!;
      addTearDown(() async => tester.runAsync(clientNoRefresh.dispose));

      await tester.runAsync(
        () => clientNoRefresh.auth.signInWithPassword(
          email: 'expired@example.test',
          password: 'secret',
        ),
      );
      expect(signedInUser(clientNoRefresh), isNull);
      expect(hasRecoverableSession(clientNoRefresh), isFalse);
      expect(sessionUserOfflineTolerant(clientNoRefresh), isNull);

      // SettingsPage displays offline session email honestly instead of guest mode.
      await tester.pumpWidget(
        MaterialApp(
          theme: arahinTheme(),
          home: Scaffold(
            body: SettingsPage(
              client: clientWithRefresh,
              managerMode: true,
              autoOpen: true,
              onToggleAuto: (_) {},
              onSwitchMode: () {},
              onOpenAccount: () {},
              onOpenSensors: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('pengelola@example.test'), findsAtLeastNWidgets(1));
      expect(find.text('Sesi offline · sinkron saat online'), findsOneWidget);
      expect(find.text('Mode tamu ARAHIN'), findsNothing);
    },
  );

  testWidgets(
    'Offline BuildingPlans delete completes cleanly even when Supabase client fails',
    (tester) async {
      final fp = footprintFromCenterBox(
        center: const LatLng(-7.33785, 112.78880),
        widthM: 6,
        lengthM: 8,
      );
      final rec = CustomBuildingRecord(
        id: 'custom-offline-delete-1',
        name: 'Rumah Uji Offline',
        category: 'house',
        address: 'Jalan Ubud III',
        center: const LatLng(-7.33785, 112.78880),
        alignmentJson: fp.toAlignmentJson(),
      );
      await CustomBuildingStore.save(rec);

      final offlineClient = (await tester.runAsync(
        () async => SupabaseClient(
          'https://example.test',
          'test',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
          httpClient: MockClient(
            (_) async => throw http.ClientException('No internet'),
          ),
        ),
      ))!;
      addTearDown(() async => tester.runAsync(offlineClient.dispose));

      await tester.pumpWidget(
        MaterialApp(
          theme: arahinTheme(),
          home: Builder(
            builder: (ctx) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () {
                    Navigator.push<void>(
                      ctx,
                      MaterialPageRoute(
                        builder: (_) => BuildingPlans(
                          pin: rec.toPin(),
                          client: offlineClient,
                          owner: true,
                          canPublish: false,
                        ),
                      ),
                    );
                  },
                  child: const Text('Buka'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Buka'));
      await tester.pumpAndSettle();
      expect(find.text('Rumah Uji Offline'), findsOneWidget);

      await tester.tap(find.byTooltip('Hapus bangunan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hapus'));
      // Advance fake clock past the 4-second offline RPC/load timeout guard.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      expect(find.text('Buka'), findsOneWidget);
      expect(await CustomBuildingStore.list(), isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Pemilik tetap di lantai terbit setelah suara, direktori, dan Studio',
    (tester) async {
      const id = 'tpl_corridor_straight_3';
      const tower = 'its-tower-2';
      SharedPreferences.setMockInitialValues({
        'arahin.managerMode': true,
        'arahin.sensorSetup': true,
        'arahin.autoOpen': false,
      });
      await PlaceMetadataOverrideStore.saveOverride(
        buildingId: tower,
        floorNumber: 5,
        placeId: id,
        name: 'Kelas 501A',
      );
      final row = {
        'building_id': tower,
        'floor_number': 5,
        'revision': 'v1',
        'name': 'Lantai 5',
        'document': {
          'preview': 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
          'elements': [
            {
              'id': id,
              'tool': 'pin',
              'label': 'Kelas 101',
              'roomKind': 'classroom',
              'x': 0.5,
              'y': 0.5,
            },
          ],
        },
      };
      var approved = false;
      var offline = false;
      var published = true;
      final client = (await tester.runAsync(() async {
        final mock = SupabaseClient(
          'https://example.test',
          'test',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
          httpClient: MockClient((req) async {
            if (offline) throw http.ClientException('Offline');
            final single =
                req.headers['accept']?.contains('vnd.pgrst.object') ?? false;
            final body = switch (req.url.pathSegments.last) {
              'indoor_plans' when single => row,
              'indoor_plans' => [if (published) row],
              'building_claims' => [
                {'status': approved ? 'approved' : 'pending'},
              ],
              _ => [],
            };
            return http.Response(
              jsonEncode(body),
              200,
              request: req,
              headers: {'content-type': 'application/json'},
            );
          }),
        );
        await mock.auth.recoverSession(
          jsonEncode(
            _sessionJson(
              expEpochSeconds:
                  DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600,
              refreshToken: 'test',
            ),
          ),
        );
        return mock;
      }))!;
      addTearDown(() async => tester.runAsync(client.dispose));
      await tester.pumpWidget(
        MaterialApp(
          theme: arahinTheme(),
          home: CampusShell(building: building, client: client),
        ),
      );
      await tester.pumpAndSettle();
      final start = find.text('Lanjut ke ruang pengelola');
      await tester.ensureVisible(start);
      await tester.tap(start);
      await tester.pumpAndSettle();

      CampusMap map() => tester.widget<CampusMap>(find.byType(CampusMap));
      final fifth = map().building.floors.singleWhere((f) => f.number == 5);
      map().onFloorChanged!(fifth);
      await tester.pump();
      for (var i = 0; i < 3; i++) {
        map().onOpenVoiceSearch!();
        await tester.pumpAndSettle();
        final voice = tester.widget<VoiceSearchSheet>(
          find.byType(VoiceSearchSheet),
        );
        expect(
          voice.catalog.singleWhere((e) => e.place.id == id).place.name,
          'Kelas 501A',
        );
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(map().floor.number, 5);
      }
      map().browse!(tower);
      await tester.pumpAndSettle();
      expect(
        tester.widget<BuildingPlans>(find.byType(BuildingPlans)).canPublish,
        isFalse,
      );
      final edit = find.byTooltip('Edit lantai 5');
      await tester.ensureVisible(edit);
      await tester.tap(edit);
      await tester.pumpAndSettle();
      expect(
        tester.widget<PlanEditor>(find.byType(PlanEditor)).canPublish,
        isFalse,
      );
      expect(find.text('501A'), findsOneWidget);
      tester.widget<PlanEditor>(find.byType(PlanEditor)).onDraftSaved!();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.textContaining('Denah gagal diproses'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(map().floor.number, 5);
      approved = true;
      map().onEditMergedFloor!();
      await tester.pumpAndSettle();
      final editor = tester.widget<PlanEditor>(find.byType(PlanEditor));
      expect(editor.canPublish, isTrue);
      expect(editor.row!['document']['elements'].single['label'], 'Kelas 501A');
      expect(find.text('501A'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(map().floor.places.single.name, 'Kelas 501A');
      for (final disconnected in [true, false]) {
        map().manage!(tower);
        await tester.pumpAndSettle();
        expect(find.byType(BuildingPlans), findsOneWidget);
        offline = disconnected;
        published = false;
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(map().floor.number, disconnected ? 5 : 7);
        offline = false;
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
}
