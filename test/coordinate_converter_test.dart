import 'package:flutter_test/flutter_test.dart';
import 'package:navbuilding/core/geo/coordinate_converter.dart';
import 'package:navbuilding/data/building_loader.dart';
import 'package:navbuilding/data/models/building_data.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  BuildingInfo makeBuilding({
    required double lat,
    required double lon,
    required double xBearingDeg,
    required double yBearingDeg,
  }) {
    return BuildingInfo(
      name: 'Test Building',
      origin: BuildingOrigin(lat: lat, lon: lon),
      axis: BuildingAxis(
        xBearingDeg: xBearingDeg,
        yBearingDeg: yBearingDeg,
      ),
      corridor: const CorridorBounds(
        xMin: 0.0,
        xMax: 49.6,
        yMin: -2.8,
        yMax: 2.8,
      ),
      roomDepthM: 8.8,
      tileM: 0.8,
    );
  }

  group('CoordinateConverter origin, bearing rotation, and exact inverse', () {
    test('origin (0, 0) maps to building.origin and round-trips cleanly', () {
      final info = makeBuilding(
        lat: -7.2852404,
        lon: 112.7951178,
        xBearingDeg: 91.35,
        yBearingDeg: 1.35,
      );
      final converter = CoordinateConverter(info);

      final originGeo = converter.toLatLng(0.0, 0.0);
      expect(originGeo.latitude, closeTo(-7.2852404, 1e-9));
      expect(originGeo.longitude, closeTo(112.7951178, 1e-9));

      final back = converter.toLocalMeters(originGeo);
      expect(back.x, closeTo(0.0, 1e-6));
      expect(back.y, closeTo(0.0, 1e-6));
    });

    test('round-trips local <-> LatLng accurately under rotated axis bearings',
        () {
      for (final (xB, yB) in [
        (90.0, 0.0),
        (91.35, 1.35),
        (135.0, 45.0),
        (0.0, 270.0),
      ]) {
        final converter = CoordinateConverter(
          makeBuilding(
            lat: -7.2852404,
            lon: 112.7951178,
            xBearingDeg: xB,
            yBearingDeg: yB,
          ),
        );

        for (final (x, y) in [
          (0.0, 0.0),
          (11.2, -2.8),
          (24.8, 0.0),
          (40.8, 2.8),
          (49.6, -11.6),
          (5.6, 11.6),
        ]) {
          final latLng = converter.toLatLng(x, y);
          final roundTrip = converter.toLocalMeters(latLng);
          expect(roundTrip.x, closeTo(x, 1e-6));
          expect(roundTrip.y, closeTo(y, 1e-6));
        }
      }
    });

    test('applies clockwise rotation for x_bearing > 90 and y_bearing > 0', () {
      final converter = CoordinateConverter(
        makeBuilding(
          lat: -7.2852404,
          lon: 112.7951178,
          xBearingDeg: 91.35,
          yBearingDeg: 1.35,
        ),
      );

      final origin = converter.toLatLng(0.0, 0.0);
      final eastPoint = converter.toLatLng(49.6, 0.0);
      final northPoint = converter.toLatLng(0.0, 11.6);

      // +X at 91.35° moves East (lon increases) and slightly South (lat decreases).
      expect(eastPoint.longitude, greaterThan(origin.longitude));
      expect(eastPoint.latitude, lessThan(origin.latitude));

      // +Y at 1.35° moves North (lat increases) and slightly East (lon increases).
      expect(northPoint.latitude, greaterThan(origin.latitude));
      expect(northPoint.longitude, greaterThan(origin.longitude));
    });

    test('localHeadingToMapBearingDeg rotates heading by y_bearing_deg with 360° wrap',
        () {
      final converter = CoordinateConverter(
        makeBuilding(
          lat: -7.2852404,
          lon: 112.7951178,
          xBearingDeg: 91.35,
          yBearingDeg: 1.35,
        ),
      );

      expect(converter.localHeadingToMapBearingDeg(0.0), closeTo(1.35, 1e-6));
      expect(converter.localHeadingToMapBearingDeg(90.0), closeTo(91.35, 1e-6));
      expect(
        converter.localHeadingToMapBearingDeg(359.5),
        closeTo(0.85, 1e-6),
      );
    });

    test('building.json center aligns with OSM way/1392707940 and floors stack identically',
        () async {
      final data = await const BuildingLoader().load();
      final converter = CoordinateConverter(data.building);

      // OSM way/1392707940 centroid: (-7.2852456, 112.7953424)
      final center = converter.buildingCenter;
      expect(center.latitude, closeTo(-7.2852456, 1e-6));
      expect(center.longitude, closeTo(112.7953424, 1e-6));

      // Floor 7 and Floor 9 Lift 1 share exact geographic position.
      final l7Lift1 = converter.nodeToLatLng(data.nodeById('L7_LIFT1')!);
      final l9Lift1 = converter.nodeToLatLng(data.nodeById('L9_LIFT1')!);
      expect(l7Lift1.latitude, closeTo(l9Lift1.latitude, 1e-9));
      expect(l7Lift1.longitude, closeTo(l9Lift1.longitude, 1e-9));
    });
  });
}
