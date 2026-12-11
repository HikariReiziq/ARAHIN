import 'package:flutter_test/flutter_test.dart';
import 'package:navbuilding/data/building_loader.dart';
import 'package:navbuilding/data/models/building_data.dart';
import 'package:navbuilding/routing/astar_router.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late BuildingData buildingData;
  late AStarRouter router;

  setUpAll(() async {
    const loader = BuildingLoader();
    buildingData = await loader.load();
    router = AStarRouter(buildingData);
  });

  group('AStarRouter PRD Section 6 & 9 routes', () {
    test('L7_701 -> L7_703 equals 35.2 m on floor 7', () {
      final route = router.findRoute('L7_701', 'L7_703');

      expect(route, isNotNull);
      expect(route!.walkingDistanceM, closeTo(35.2, 1e-6));
      expect(route.totalCost, closeTo(35.2, 1e-6));
      expect(route.floorTransitions, isEmpty);
      expect(route.floorsInvolved, [7]);
      expect(route.floorSegments(7).length, 1);
      expect(route.floorSegments(9), isEmpty);
    });

    test('L7_701 -> L7_WC equals 38.4 m on floor 7', () {
      final route = router.findRoute('L7_701', 'L7_WC');

      expect(route, isNotNull);
      expect(route!.walkingDistanceM, closeTo(38.4, 1e-6));
      expect(route.totalCost, closeTo(38.4, 1e-6));
      expect(route.floorTransitions, isEmpty);
      expect(route.floorsInvolved, [7]);
    });

    test('L7_701 -> L9_904 goes via LIFT1 with 47.2 m walking distance', () {
      final route = router.findRoute('L7_701', 'L9_904');

      expect(route, isNotNull);
      expect(route!.walkingDistanceM, closeTo(47.2, 1e-6));
      // 47.2 m walk + 20.0 lift routing weight (not included in walkingDistanceM).
      expect(route.totalCost, closeTo(67.2, 1e-6));
      expect(route.containsNode('L7_LIFT1'), isTrue);
      expect(route.containsNode('L9_LIFT1'), isTrue);
      expect(route.floorTransitions.length, 1);
      expect(route.floorTransitions.single.kind, EdgeKind.lift);
      expect(route.floorTransitions.single.from.id, 'L7_LIFT1');
      expect(route.floorTransitions.single.to.id, 'L9_LIFT1');
      expect(route.floorsInvolved, [7, 9]);
      expect(route.floorSegments(7).length, 1);
      expect(route.floorSegments(9).length, 1);
    });

    test(
      'reverse route L9_904 -> L7_701 has identical 47.2 m walk via LIFT1',
      () {
        final route = router.findRoute('L9_904', 'L7_701');

        expect(route, isNotNull);
        expect(route!.walkingDistanceM, closeTo(47.2, 1e-6));
        expect(route.containsNode('L9_LIFT1'), isTrue);
        expect(route.containsNode('L7_LIFT1'), isTrue);
      },
    );

    test('same origin and destination returns zero distance', () {
      final route = router.findRoute('L7_701', 'L7_701');

      expect(route, isNotNull);
      expect(route!.walkingDistanceM, 0.0);
      expect(route.steps, isEmpty);
      expect(route.nodes.length, 1);
    });

    test('unknown node returns null', () {
      expect(router.findRoute('UNKNOWN', 'L7_701'), isNull);
      expect(router.findRoute('L7_701', 'UNKNOWN'), isNull);
    });
  });
}
