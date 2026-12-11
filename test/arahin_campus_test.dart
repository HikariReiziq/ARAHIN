import 'dart:async';
import 'dart:convert';

import 'support/campus_platform.dart';

import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navbuilding/arahin/app.dart';
import 'package:navbuilding/arahin/campus.dart';
import 'package:navbuilding/arahin/campus_map.dart';
import 'package:navbuilding/arahin/floor_view.dart';
import 'package:navbuilding/arahin/instruments.dart';
import 'package:navbuilding/arahin/location.dart';
import 'package:shared_preferences/shared_preferences.dart';

class TestLocation extends GeolocatorPlatform {
  LocationPermission permission = LocationPermission.denied;
  LocationAccuracyStatus precision = LocationAccuracyStatus.precise;
  bool service = true;
  int prompts = 0;
  final positions = StreamController<Position>.broadcast();
  @override
  Future<bool> isLocationServiceEnabled() async => service;
  @override
  Future<LocationPermission> checkPermission() async => permission;
  @override
  Future<LocationPermission> requestPermission() async {
    prompts++;
    return permission;
  }

  @override
  Future<LocationAccuracyStatus> getLocationAccuracy() async => precision;
  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) =>
      positions.stream;
}

Future<void> enterVisitor(WidgetTester tester) async {
  for (final label in [
    'Lanjut pilih mode',
    'Pengunjung',
    'Lanjut ke peta sekitar',
    'Lanjutkan',
  ]) {
    await tester.ensureVisible(find.text(label));
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(mockCampusSensors);
  late TestLocation gps;
  late GeolocatorPlatform original;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    original = GeolocatorPlatform.instance;
    gps = TestLocation();
    GeolocatorPlatform.instance = gps;
  });
  tearDown(() async {
    GeolocatorPlatform.instance = original;
    await gps.positions.close();
  });

  test('Two precise fixes open once until two clearly outside samples', () {
    final gate = VisitGate(), now = DateTime.utc(2026);
    bool fix(
      int seconds,
      double d, {
      double a = 5,
      bool precise = true,
      int age = 0,
    }) {
      final stamp = now.add(Duration(seconds: seconds));
      return gate.observe(
        now: stamp.add(Duration(seconds: age)),
        stamp: stamp,
        distance: d,
        accuracy: a,
        precise: precise,
      );
    }

    expect(fix(0, 10, precise: false), isFalse);
    expect(fix(1, 10, age: 11), isFalse);
    expect(fix(2, 25), isFalse);
    expect(fix(2, 25), isFalse);
    expect(fix(1, 25), isFalse);
    expect(fix(3, 25), isTrue);
    expect(fix(4, 20), isFalse);
    expect(fix(5, 50), isFalse);
    expect(fix(6, 51), isFalse);
    expect(fix(7, 51), isFalse);
    expect(fix(8, 25), isFalse);
    expect(fix(19, 25), isFalse);
    expect(fix(20, 25), isTrue);
  });

  test('IndoorRadiusGate merges floorplan only inside radius with hysteresis', () {
    final gate = IndoorRadiusGate();
    expect(gate.evaluate(distanceM: null, radiusM: 20), isFalse);
    expect(gate.evaluate(distanceM: 35, radiusM: 20), isFalse);
    expect(gate.evaluate(distanceM: 20, radiusM: 20), isTrue);
    // Inside 5m exit hysteresis buffer: stays merged.
    expect(gate.evaluate(distanceM: 24, radiusM: 20), isTrue);
    // Beyond radius + 5m: hides merged overlay again.
    expect(gate.evaluate(distanceM: 26, radiusM: 20), isFalse);
    expect(gate.evaluate(distanceM: 24, radiusM: 20), isFalse);
  });

  test('Azimuth covers eight Indonesian directions and wraps across north', () {
    expect(
      [for (var i = 0; i < 360; i += 45) cardinal(i.toDouble())],
      [
        'Utara',
        'Timur laut',
        'Timur',
        'Tenggara',
        'Selatan',
        'Barat daya',
        'Barat',
        'Barat laut',
      ],
    );
    expect(cardinal(359), 'Utara');
    expect(cardinal(-90), 'Barat');
  });

  test(
    'Overlay uses the verified floor corners, radiusM, and the same pin coordinates',
    () {
      expect(FloorAlignment.verified({'verified': false}), isNull);
      final alignment = FloorAlignment.verified({
        'verified': true,
        'radiusM': 40,
        'topLeft': [-7.0, 112.0],
        'topRight': [-7.0, 112.002],
        'bottomLeft': [-7.001, 112.0],
      })!;
      expect(alignment.radiusM, 40.0);
      expect(alignment.at(1, 1).latitude, closeTo(-7.001, 1e-10));
      expect(alignment.at(.5, .25).longitude, closeTo(112.001, 1e-10));
      expect(alignment.upBearing, closeTo(0, 1e-7));
    },
  );

  testWidgets(
    'CampusMap shows pin only outside manager radius and merges floorplan inside radius',
    (tester) async {
      final building = CampusBuilding.fromJson({
        'name': 'Tower 2 ITS',
        'latitude': -7.2852456,
        'longitude': 112.7953424,
        'floors': [
          {
            'number': 7,
            'image': 'assets/arahin/tower2-l7.png',
            'widthM': 100,
            'lengthM': 75,
            'alignment': {
              'verified': true,
              'radiusM': 20,
              'topLeft': [-7.2851, 112.7952],
              'topRight': [-7.2851, 112.7955],
              'bottomLeft': [-7.2854, 112.7952],
            },
            'places': [
              {
                'id': '704',
                'name': 'Kelas 704',
                'kind': 'classroom',
                'xM': 50,
                'yM': 35,
              },
            ],
          },
        ],
      });
      gps.permission = LocationPermission.whileInUse;
      final location = CampusLocation(building.center, () {});
      final sensors = Instruments();
      addTearDown(location.dispose);
      addTearDown(sensors.dispose);
      await location.start();

      String? browsedId;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CampusMap(
              building: building,
              floor: building.floors.first,
              location: location,
              sensors: sensors,
              openFloor: () {},
              onPlace: (_) {},
              browse: (id) => browsedId = id,
            ),
          ),
        ),
      );
      await tester.pump();

      // 1. Far outside 20m radius (~110m away): no OverlayImageLayer, building pin visible and clickable.
      final now = DateTime.now();
      gps.positions.add(
        Position(
          latitude: -7.28625,
          longitude: 112.79535,
          timestamp: now.subtract(const Duration(seconds: 2)),
          accuracy: 5,
          altitude: 0,
          altitudeAccuracy: 0,
          heading: 0,
          headingAccuracy: 0,
          speed: 0,
          speedAccuracy: 0,
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(OverlayImageLayer), findsNothing);
      expect(find.text('Kelas 704'), findsNothing);
      await tester.tap(find.byIcon(Icons.verified_rounded));
      expect(browsedId, 'its-tower-2');

      // 2. Inside 20m radius (at overlay center): OverlayImageLayer merges with room pin!
      final center = building.floors.first.alignment!.at(0.5, 0.5);
      gps.positions.add(
        Position(
          latitude: center.latitude,
          longitude: center.longitude,
          timestamp: now.subtract(const Duration(seconds: 1)),
          accuracy: 4,
          altitude: 0,
          altitudeAccuracy: 0,
          heading: 0,
          headingAccuracy: 0,
          speed: 0,
          speedAccuracy: 0,
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(OverlayImageLayer), findsOneWidget);
      expect(find.text('704'), findsOneWidget);
      expect(find.byIcon(Icons.verified_rounded), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  test('GPS off, denied and approximate all retain manual access', () async {
    final location = CampusLocation(
      const LatLng(-7, 112),
      () => fail('unexpected entry'),
    );
    addTearDown(location.dispose);
    gps.service = false;
    await location.start(ask: true);
    expect(location.status, contains('mati'));
    expect(gps.prompts, 0);
    gps.service = true;
    await location.start();
    expect(gps.prompts, 0);
    await location.start(ask: true);
    expect(gps.prompts, 1);
    expect(location.enabled, isFalse);
    gps.permission = LocationPermission.whileInUse;
    gps.precision = LocationAccuracyStatus.reduced;
    await location.start();
    expect(location.enabled, isTrue);
    expect(location.precise, isFalse);
    location.setActive(false);
    expect(gps.positions.hasListener, isFalse);
  });

  testWidgets(
    'Unreliable compass readings retain a provisional direction in diagnostics',
    (tester) async {
      final sensors = Instruments()..magnetic = 90;
      final location = CampusLocation(const LatLng(-7, 112), () {});
      addTearDown(sensors.dispose);
      addTearDown(location.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: SensorPage(location: location, sensors: sensors),
        ),
      );
      expect(find.textContaining('Perkiraan Timur · 90°'), findsOneWidget);
      expect(find.textContaining('Arah belum andal'), findsOneWidget);
      expect(sensors.trueBearing(location), isNull);
    },
  );

  testWidgets(
    'Offline first launch opens 704 and selecting another floor preserves the confirmed position',
    (tester) async {
      final data =
          jsonDecode(await rootBundle.loadString('assets/arahin/tower2.json'))
              as Json;
      final floorsList = (data['floors'] as List).cast<Json>();
      expect(floorsList.map((e) => e['number']), containsAll([7, 10]));
      final f = floorsList.firstWhere((e) => e['number'] == 7);
      final bundledAlign = FloorAlignment.verified(f['alignment'] as Json?)!;
      expect(bundledAlign.radiusM, 45.0);
      expect(bundledAlign.upBearing, closeTo(91.35, 1.0));
      final loaded = CampusBuilding.fromJson(data);
      final l7 = loaded.floors.firstWhere((e) => e.number == 7);
      final liftStat = l7.places.firstWhere(
        (p) => p.id == 'lift-stat',
      );
      final liftEl = l7.places.firstWhere(
        (p) => p.id == 'lift-el',
      );
      final statGeo = bundledAlign.at(
        liftStat.x / l7.width,
        liftStat.y / l7.length,
      );
      final elGeo = bundledAlign.at(
        liftEl.x / l7.width,
        liftEl.y / l7.length,
      );
      expect(statGeo.longitude, lessThan(elGeo.longitude));
      expect((f['places'] as List).length, 11);
      data['floors'] = [
        f,
        {
          ...f,
          'number': 8,
          'places': [
            {
              'id': 'test',
              'name': 'Ruang uji',
              'kind': 'classroom',
              'xM': 4,
              'yM': 12,
            },
          ],
        },
      ];
      await tester.pumpWidget(
        MaterialApp(home: CampusShell(building: CampusBuilding.fromJson(data))),
      );
      await tester.pumpAndSettle();
      await enterVisitor(tester);
      expect(gps.prompts, 0);
      await tester.tap(find.text('Buka denah'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lantai 7'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Buka denah manual'));
      await tester.tap(find.text('Buka denah manual'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('704'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Saya di ruang ini'));
      await tester.pumpAndSettle();
      expect(find.text('Posisi pilihanmu · Kelas 704 (L7)'), findsOneWidget);
      await tester.tap(find.text('8'));
      await tester.pumpAndSettle();
      expect(find.text('Posisi pilihanmu · Kelas 704 (L7)'), findsOneWidget);
      await tester.tap(find.byTooltip('Daftar tempat'));
      await tester.pumpAndSettle();
      expect(find.text('Ruang uji'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Kelas 704 · Lantai 7'), findsOneWidget);
    },
  );

  testWidgets(
    'Launch opens the floor once per visit and ignores inaccurate and stale samples',
    (tester) async {
      Future<void> advance() async {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump();
      }

      gps.permission = LocationPermission.whileInUse;
      const asset = 'assets/arahin/tower2.json';
      rootBundle.evict(asset);
      await rootBundle.loadString(asset);
      await tester.pumpWidget(const ArahinApp());
      await advance();
      await enterVisitor(tester);
      expect(
        find.text('Buka denah'),
        findsOneWidget,
        reason: tester
            .widgetList<Text>(find.byType(Text))
            .map((t) => t.data)
            .join(', '),
      );
      final now = DateTime.now();
      Future<void> report(int secondsAgo, double radius) async {
        gps.positions.add(
          Position(
            latitude: -7.2852456,
            longitude: 112.7953424,
            timestamp: now.subtract(Duration(seconds: secondsAgo)),
            accuracy: radius,
            altitude: 0,
            altitudeAccuracy: 0,
            heading: 180,
            headingAccuracy: 0,
            speed: 0,
            speedAccuracy: 0,
          ),
        );
        await advance();
      }

      await report(20, 2);
      await report(8, 100);
      expect(find.text('Buka denah'), findsOneWidget);
      await report(6, 6);
      expect(find.text('Buka denah'), findsOneWidget);
      await report(4, 6);
      await tester.ensureVisible(find.text('Buka denah manual'));
      await tester.tap(find.text('Buka denah manual'));
      await advance();
      expect(
        find.descendant(
          of: find.byType(FloorPage),
          matching: find.text('704'),
        ),
        findsOneWidget,
      );
      await tester.pageBack();
      await advance();
      await report(2, 5);
      await report(1, 5);
      expect(find.text('Buka denah'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
