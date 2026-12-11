import 'package:flutter_test/flutter_test.dart';
import 'package:navbuilding/data/building_loader.dart';
import 'package:navbuilding/data/models/building_data.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('BuildingLoader loads and parses assets/building.json', () async {
    const loader = BuildingLoader();
    final data = await loader.load();

    expect(data.version, 1);
    expect(data.building.name, 'Tower 2 ITS');
    expect(data.building.origin.lat, closeTo(-7.2852404, 1e-7));
    expect(data.building.origin.lon, closeTo(112.7951178, 1e-7));
    expect(data.building.axis.xBearingDeg, closeTo(91.35, 1e-6));
    expect(data.building.axis.yBearingDeg, closeTo(1.35, 1e-6));
    expect(data.building.corridor.xMin, 0.0);
    expect(data.building.corridor.xMax, 49.6);
    expect(data.building.corridor.yMin, -2.8);
    expect(data.building.corridor.yMax, 2.8);
    expect(data.building.roomDepthM, 8.8);
    expect(data.building.tileM, 0.8);

    expect(data.barometer.floorHeightM, 7.6);
    expect(data.barometer.deltaHpa7To9, -0.9);
    expect(data.barometer.survey?.l7Hpa, 1004.2);
    expect(data.barometer.survey?.l9Hpa, 1003.3);

    expect(data.floors, [7, 9]);
    expect(data.nodes.length, 26);
    expect(data.edges.length, 28);

    final corridorNode = data.nodeById('L7_C_LIFT2');
    expect(corridorNode, isNotNull);
    expect(corridorNode!.type, NodeType.corridor);
    expect(corridorNode.name, isNull);
    expect(corridorNode.aliases, isEmpty);

    final room701 = data.nodeById('L7_701');
    expect(room701, isNotNull);
    expect(room701!.name, 'Kelas 701');
    expect(room701.type, NodeType.classRoom);
    expect(room701.ocr, '701');
    expect(room701.aliases, contains('kelas 701'));

    final lab904 = data.nodeById('L9_904');
    expect(lab904, isNotNull);
    expect(lab904!.type, NodeType.lab);
    expect(lab904.floor, 9);
    expect(lab904.ocr, '904');

    expect(data.nodesOnFloor(7).length, 15);
    expect(data.nodesOnFloor(9).length, 11);
    expect(data.destinationNodes().length, 17);

    final liftEdge = data.edges.firstWhere(
      (e) => e.from == 'L7_LIFT1' && e.to == 'L9_LIFT1',
    );
    expect(liftEdge.kind, EdgeKind.lift);
    expect(liftEdge.cost, 20.0);

    final walkEdge = data.edges.firstWhere(
      (e) => e.from == 'L7_LIFT2' && e.to == 'L7_C_LIFT2',
    );
    expect(walkEdge.kind, EdgeKind.walk);
    expect(walkEdge.cost, isNull);
  });
}
