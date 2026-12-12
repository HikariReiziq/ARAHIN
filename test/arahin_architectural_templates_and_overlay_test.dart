import 'dart:convert';

import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navbuilding/arahin/brand.dart';
import 'package:navbuilding/arahin/campus.dart';
import 'package:navbuilding/arahin/campus_map.dart';
import 'package:navbuilding/arahin/instruments.dart';
import 'package:navbuilding/arahin/location.dart';
import 'package:navbuilding/arahin/manual_building_picker.dart';
import 'package:navbuilding/arahin/plan_architectural_renderer.dart';
import 'package:navbuilding/arahin/plan_drafts.dart';
import 'package:navbuilding/arahin/plan_geometry.dart';
import 'package:navbuilding/arahin/plan_templates.dart';
import 'package:shared_preferences/shared_preferences.dart';

Position _fakePosition(double lat, double lon) => Position(
  longitude: lon,
  latitude: lat,
  timestamp: DateTime.now(),
  accuracy: 4.0,
  altitude: 5.0,
  altitudeAccuracy: 3.0,
  heading: 0.0,
  headingAccuracy: 10.0,
  speed: 0.0,
  speedAccuracy: 1.0,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test(
    'ArchitecturalFloorplateRenderer produces valid PNG blueprints for house & campus templates',
    () async {
      final houseFp = footprintFromCenterBox(
        center: const LatLng(-7.33785, 112.78880),
        widthM: 6,
        lengthM: 10,
      );
      final campusFp = footprintFromCenterBox(
        center: const LatLng(-7.28525, 112.79534),
        widthM: 49,
        lengthM: 33,
      );

      for (final pair in [
        ('house_floor1', houseFp),
        ('house_upper', houseFp),
        ('boarding_house', houseFp),
        ('corridor_straight', campusFp),
        ('office_grid', campusFp),
        ('wing_l', campusFp),
        ('atrium_u', campusFp),
        ('lab_auditorium', campusFp),
      ]) {
        final png = await ArchitecturalFloorplateRenderer.render(
          templateId: pair.$1,
          footprint: pair.$2,
          maxDimension: 240,
        );
        expect(png.length, greaterThan(400), reason: '${pair.$1} PNG too small');
        // PNG magic header bytes: 89 50 4E 47
        expect(png.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
      }
    },
  );

  testWidgets(
    'Non-hardcoded demo: newly pinned neighbor house overlays OSM simultaneously alongside Rumah Hikari',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);

      // 1. Load bundled Rumah Hikari at Jalan Ubud III
      final extras = await CampusBuilding.loadBundledExtras();
      final rumahHikari = extras['rumah-hikari']!;
      final hikariCenter = rumahHikari.center;

      // 2. Dynamically create a brand-new neighbor house 11 m south of Rumah Hikari
      final neighborCenter = LatLng(
        hikariCenter.latitude - 0.00010,
        hikariCenter.longitude,
      );
      final neighborFp = footprintFromCenterBox(
        center: neighborCenter,
        widthM: 6.5,
        lengthM: 9.5,
        rotationDeg: 0,
        radiusM: 25.0,
        buildingName: 'Rumah Tetangga',
      );
      final tpl = PlanTemplateGenerator.generate(
        templateId: 'house_floor1',
        footprint: neighborFp,
        floorNumber: 1,
        buildingName: 'Rumah Tetangga',
      );
      late final String pngB64;
      await tester.runAsync(() async {
        final png = await ArchitecturalFloorplateRenderer.render(
          templateId: 'house_floor1',
          footprint: neighborFp,
          maxDimension: 200,
        );
        pngB64 = base64Encode(png);
      });

      final draftDoc = {
        'elements': tpl.elements,
        'preview': pngB64,
        'alignment': {
          ...neighborFp.toAlignmentJson(),
          'verified': true,
          'orientationConfirmed': true,
          'radiusM': 25.0,
        },
        'widthM': neighborFp.widthM,
        'lengthM': neighborFp.lengthM,
        'corridors': [for (final c in tpl.corridors) c.toJson()],
      };
      await PlanDraftRepository.saveDraft(
        client: null,
        buildingId: 'custom-rumah-tetangga',
        buildingName: 'Rumah Tetangga',
        floorNumber: 1,
        name: 'Rumah Tetangga · Lantai 1',
        document: draftDoc,
      );

      final drafts = await PlanDraftRepository.listDraftsForBuilding(
        null,
        'custom-rumah-tetangga',
      );
      expect(drafts.length, 1);
      final neighborFloor = publishedFloor(drafts.first);
      final neighborBuilding = CampusBuilding(
        name: 'Rumah Tetangga',
        center: neighborCenter,
        floors: [neighborFloor],
      );

      // 3. Mount CampusMap with GPS at Rumah Hikari (both houses within radius!)
      final loc = CampusLocation(hikariCenter, () {});
      loc.last = _fakePosition(hikariCenter.latitude, hikariCenter.longitude);
      final sensors = Instruments();
      String? focusedId;

      await tester.pumpWidget(
        MaterialApp(
          theme: arahinTheme(),
          home: Scaffold(
            body: CampusMap(
              activeId: 'rumah-hikari',
              building: rumahHikari,
              floor: rumahHikari.floors.first,
              extraOverlays: [
                MergedFloorOverlay(
                  buildingId: 'custom-rumah-tetangga',
                  building: neighborBuilding,
                  floor: neighborFloor,
                ),
              ],
              localBuildingIds: const {'rumah-hikari', 'custom-rumah-tetangga'},
              location: loc,
              sensors: sensors,
              openFloor: () {},
              onPlace: (_) {},
              onFocusBuilding: (id) => focusedId = id,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));

      // Verify BOTH Rumah Hikari AND Rumah Tetangga render RotatedOverlayImage simultaneously!
      final overlayLayer = tester.widget<OverlayImageLayer>(
        find.byType(OverlayImageLayer),
      );
      expect(overlayLayer.overlayImages.length, 2);
      expect(find.textContaining('2 denah menyatu'), findsOneWidget);
      expect(find.text('Rumah Tetangga · L1'), findsOneWidget);

      // Tapping the neighbor overlay badge focuses it
      await tester.tap(find.text('Rumah Tetangga · L1'));
      await tester.pump();
      expect(focusedId, 'custom-rumah-tetangga');

      loc.dispose();
      sensors.dispose();
    },
  );
}
