import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navbuilding/arahin/campus.dart';
import 'package:navbuilding/arahin/campus_map.dart';
import 'package:navbuilding/arahin/instruments.dart';
import 'package:navbuilding/arahin/location.dart';
import 'package:navbuilding/arahin/manual_building_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('footprintFromCenterBox creates right-handed metric box and CustomBuildingStore CRUD persists', () async {
    SharedPreferences.setMockInitialValues({});
    const center = LatLng(-7.3377398, 112.7888014);
    final fp = footprintFromCenterBox(
      center: center,
      widthM: 6.0,
      lengthM: 10.0,
      rotationDeg: 180.0,
      buildingName: 'Rumah Uji',
    );
    expect(fp.widthM, closeTo(6.0, 0.3));
    expect(fp.lengthM, closeTo(10.0, 0.3));

    final align = fp.toFloorAlignment();
    final area =
        (align.topRight.longitude - align.topLeft.longitude) *
            (align.bottomLeft.latitude - align.topLeft.latitude) -
        (align.topRight.latitude - align.topLeft.latitude) *
            (align.bottomLeft.longitude - align.topLeft.longitude);
    expect(area, lessThan(0), reason: 'Box corners must not be mirrored');

    final rec = CustomBuildingRecord(
      id: 'custom-rumah-uji-1234',
      name: 'Rumah Uji',
      category: 'house',
      address: 'Jalan Ubud III',
      center: center,
      alignmentJson: fp.toAlignmentJson(),
    );
    await CustomBuildingStore.save(rec);
    expect((await CustomBuildingStore.list()).single.name, 'Rumah Uji');

    // Update
    await CustomBuildingStore.save(
      CustomBuildingRecord(
        id: rec.id,
        name: 'Rumah Uji Renovasi',
        category: 'house',
        address: 'Jalan Ubud III No 5',
        center: center,
        alignmentJson: fp.toAlignmentJson(),
      ),
    );
    expect((await CustomBuildingStore.list()).single.name, 'Rumah Uji Renovasi');

    // Delete
    await CustomBuildingStore.delete(rec.id);
    expect(await CustomBuildingStore.list(), isEmpty);
  });

  testWidgets(
    'CampusMap hides Tower 2 ITS card when user is far away (>250m) and shows manual claim CTA for managers without Supabase label',
    (tester) async {
      final tower2 = await CampusBuilding.load();
      final loc = CampusLocation(tower2.center, () {});
      loc.enabled = true;
      loc.precise = true;
      loc.last = Position(
        longitude: 112.7888014,
        latitude: -7.3377398,
        timestamp: DateTime.now(),
        accuracy: 7.0,
        altitude: 0,
        altitudeAccuracy: 0,
        heading: 0,
        headingAccuracy: 0,
        speed: 0,
        speedAccuracy: 0,
      );
      final sensors = Instruments();
      LatLng? claimedCenter;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CampusMap(
              building: tower2,
              floor: tower2.floors.first,
              location: loc,
              sensors: sensors,
              openFloor: () {},
              onPlace: (_) {},
              manage: (_) {},
              onClaimManualBuilding: (c) => claimedCenter = c,
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.textContaining('Katalog Supabase'), findsNothing);
      expect(find.text('Kelola gedung ini'), findsNothing);
      expect(find.text('Klaim bangunan di lokasi ini'), findsOneWidget);

      await tester.tap(find.text('Klaim bangunan di lokasi ini'));
      await tester.pump();
      expect(claimedCenter, isNotNull);

      loc.dispose();
      sensors.dispose();
    },
  );
}
