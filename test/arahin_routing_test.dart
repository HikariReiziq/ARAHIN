import 'package:flutter_test/flutter_test.dart';
import 'package:navbuilding/arahin/campus.dart';
import 'package:navbuilding/arahin/indoor_routing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CampusBuilding tower2;
  setUpAll(() async {
    tower2 = await CampusBuilding.load();
  });

  test('Tower 2 ITS bundles Lantai 7 and Lantai 10 with rooms 1001..1020', () {
    final numbers = tower2.floors.map((f) => f.number).toList();
    expect(numbers, containsAll([7, 10]));

    final l10 = tower2.floors.firstWhere((f) => f.number == 10);
    expect(l10.alignment, isNotNull);
    expect(l10.corridors, isNotEmpty);
    final ids = l10.places.map((p) => p.id).toSet();
    for (var n = 1001; n <= 1020; n++) {
      expect(ids, contains('$n'), reason: 'Missing Ruang Dosen $n on Lantai 10');
    }
    expect(ids, containsAll(['mushola-l10', 'wc-pria-l10', 'wc-wanita-l10', 'lift-el-l10', 'stair-el-l10']));
  });

  test('IndoorRouter routes Kelas 705 -> Kelas 701 via central corridor with compass bearings', () {
    final l7 = tower2.floors.firstWhere((f) => f.number == 7);
    final p705 = l7.places.firstWhere((p) => p.id == '705');
    final p701 = l7.places.firstWhere((p) => p.id == '701');

    final plan = IndoorRouter.findRoute(
      building: tower2,
      origin: IndoorStop.fromPlace(l7, p705),
      destination: IndoorStop.fromPlace(l7, p701),
    );
    expect(plan, isNotNull);
    expect(plan!.segments.length, greaterThanOrEqualTo(3));
    expect(plan.totalDistanceM, greaterThan(25.0));
    expect(plan.estimatedSteps, greaterThan(35));

    // Must pass through central corridor xM ~= 10.0 instead of cutting through rooms.
    final poly = plan.polylineForFloor(7);
    expect(poly.any((pt) => (pt.xM - 10.0).abs() < 0.2), isTrue);

    // Every walkable segment on an aligned floor has a real world compass bearing & cardinal label.
    for (final s in plan.segments) {
      expect(s.worldBearingDeg, isNotNull);
      expect(s.cardinalLabel, isNotEmpty);
    }
  });

  test('IndoorRouter routes across floors (Lantai 7 -> Lantai 10) preferring Lift or Stairs', () {
    final l7 = tower2.floors.firstWhere((f) => f.number == 7);
    final l10 = tower2.floors.firstWhere((f) => f.number == 10);
    final origin = IndoorStop.fromPlace(
      l7,
      l7.places.firstWhere((p) => p.id == '704'),
    );
    final dest = IndoorStop.fromPlace(
      l10,
      l10.places.firstWhere((p) => p.id == '1015'),
    );

    final liftRoute = IndoorRouter.findRoute(
      building: tower2,
      origin: origin,
      destination: dest,
      preferLift: true,
    );
    expect(liftRoute, isNotNull);
    expect(liftRoute!.floorsInvolved, [7, 10]);
    final liftTrans = liftRoute.segments.where((s) => s.isFloorTransition).single;
    expect(liftTrans.connectorKind, 'lift');
    expect(liftTrans.toFloorNumber, 10);

    final stairRoute = IndoorRouter.findRoute(
      building: tower2,
      origin: origin,
      destination: dest,
      preferLift: false,
    );
    expect(stairRoute, isNotNull);
    final stairTrans = stairRoute!.segments.where((s) => s.isFloorTransition).single;
    expect(stairTrans.connectorKind, 'stairs');
  });

  test('Compass angle wrap-around and Indonesian turn guidance are accurate', () {
    expect(shortestAngleDeltaDeg(10, 350), closeTo(20, 1e-6));
    expect(shortestAngleDeltaDeg(350, 10), closeTo(-20, 1e-6));
    expect(shortestAngleDeltaDeg(90, 0), closeTo(90, 1e-6));
    expect(relativeTurnGuidance(12), 'Lurus ke depan');
    expect(relativeTurnGuidance(85), 'Belok kanan');
    expect(relativeTurnGuidance(-90), 'Belok kiri');
    expect(relativeTurnGuidance(170), 'Putar balik');
  });
}
