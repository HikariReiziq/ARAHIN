import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:navbuilding/data/building_loader.dart';
import 'package:navbuilding/data/models/building_data.dart';
import 'package:navbuilding/positioning/calibration_storage.dart';
import 'package:navbuilding/positioning/positioning_math.dart';
import 'package:navbuilding/positioning/positioning_providers.dart';
import 'package:navbuilding/positioning/positioning_state.dart';
import 'package:navbuilding/routing/astar_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _InMemoryCalibrationStorage extends CalibrationStorage {
  _InMemoryCalibrationStorage();

  final StoredCalibration initial = const StoredCalibration();
  double? savedStepLength;
  double? savedHeadingOffset;
  bool cleared = false;

  @override
  Future<StoredCalibration> load() async => initial;

  @override
  Future<void> saveStepLength(double stepLengthM) async {
    savedStepLength = stepLengthM;
  }

  @override
  Future<void> saveHeadingOffset(double offsetDeg) async {
    savedHeadingOffset = offsetDeg;
  }

  @override
  Future<void> clear() async {
    cleared = true;
    savedStepLength = null;
    savedHeadingOffset = null;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const corridor = CorridorBounds(
    xMin: 0.0,
    xMax: 49.6,
    yMin: -2.8,
    yMax: 2.8,
  );

  late BuildingData building;
  late AStarRouter router;

  setUpAll(() async {
    building = await const BuildingLoader().load();
    router = AStarRouter(building);
  });

  group('Angle normalization including 359°/0° wrap-around', () {
    test('normalizeAngle360 wraps negative and >= 360 values', () {
      expect(PositioningMath.normalizeAngle360(0), 0.0);
      expect(PositioningMath.normalizeAngle360(360), 0.0);
      expect(PositioningMath.normalizeAngle360(359), 359.0);
      expect(PositioningMath.normalizeAngle360(361), 1.0);
      expect(PositioningMath.normalizeAngle360(-1), 359.0);
      expect(PositioningMath.normalizeAngle360(-360), 0.0);
      expect(PositioningMath.normalizeAngle360(725), 5.0);
    });

    test('normalizeAngleSigned handles 359°/0° shortest turn', () {
      expect(PositioningMath.normalizeAngleSigned(0 - 359), 1.0);
      expect(PositioningMath.normalizeAngleSigned(359 - 0), -1.0);
      expect(PositioningMath.normalizeAngleSigned(10 - 350), 20.0);
      expect(PositioningMath.normalizeAngleSigned(350 - 10), -20.0);
      expect(PositioningMath.normalizeAngleSigned(180), -180.0);
      expect(PositioningMath.normalizeAngleSigned(-180), -180.0);
    });

    test('heading calibration sets offset = 90 - yawGame so heading = 90°', () {
      for (final yaw in [0.0, 35.0, 90.0, 180.0, 270.0, 359.0]) {
        final offset = PositioningMath.computeHeadingOffset(yaw);
        final heading = PositioningMath.computeHeading(yaw, offset);
        expect(heading, closeTo(90.0, 1e-6));
      }
    });
  });

  group('Dead reckoning and map matching', () {
    test('moves east (+X) when heading is 90° and locks y to 0', () {
      final next = PositioningMath.applyDeadReckoningStep(
        x: 10.0,
        y: 0.0,
        headingDeg: 90.0,
        stepLengthM: 0.65,
        corridor: corridor,
      );
      expect(next.x, closeTo(10.65, 1e-6));
      expect(next.y, 0.0);
    });

    test('moves west (-X) when heading is 270°', () {
      final next = PositioningMath.applyDeadReckoningStep(
        x: 10.0,
        y: 0.0,
        headingDeg: 270.0,
        stepLengthM: 0.80,
        corridor: corridor,
      );
      expect(next.x, closeTo(9.20, 1e-6));
      expect(next.y, 0.0);
    });

    test('diagonal heading uses sin(rad) for X and cos(rad) for Y before map matching',
        () {
      final raw = PositioningMath.applyDeadReckoningStep(
        x: 10.0,
        y: 0.0,
        headingDeg: 30.0,
        stepLengthM: 1.0,
        corridor: corridor,
        applyMapMatching: false,
      );
      expect(raw.x, closeTo(10.5, 1e-6));
      expect(raw.y, closeTo(0.8660254, 1e-6));

      final matched = PositioningMath.applyDeadReckoningStep(
        x: 10.0,
        y: 0.0,
        headingDeg: 30.0,
        stepLengthM: 1.0,
        corridor: corridor,
        applyMapMatching: true,
      );
      expect(matched.x, closeTo(10.5, 1e-6));
      expect(matched.y, 0.0);
    });

    test('map matching clamps x to [0.0, 49.6] and locks y to 0.0', () {
      final low = PositioningMath.mapMatch(x: -5.2, y: 2.8, corridor: corridor);
      expect(low.x, 0.0);
      expect(low.y, 0.0);

      final high =
          PositioningMath.mapMatch(x: 62.4, y: -2.8, corridor: corridor);
      expect(high.x, 49.6);
      expect(high.y, 0.0);
    });
  });

  group('Step length calibration and persistence', () {
    test('computes L = 8 / steps and rejects zero or invalid counts', () {
      expect(PositioningMath.computeStepLength(10), closeTo(0.80, 1e-6));
      expect(PositioningMath.computeStepLength(12), closeTo(8.0 / 12, 1e-6));
      expect(PositioningMath.computeStepLength(0), isNull);
      expect(PositioningMath.computeStepLength(-4), isNull);
      // 8 / 2 = 4.0 m exceeds max valid step length (2.0 m)
      expect(PositioningMath.computeStepLength(2), isNull);
    });

    test('SharedPreferencesCalibrationStorage ignores invalid stored values',
        () async {
      SharedPreferences.setMockInitialValues({
        SharedPreferencesCalibrationStorage.stepLengthKey: -0.5,
        SharedPreferencesCalibrationStorage.headingOffsetKey: 'not-a-number',
      });
      const storage = SharedPreferencesCalibrationStorage();
      final loaded = await storage.load();
      expect(loaded.stepLengthM, isNull);
      expect(loaded.headingOffsetDeg, isNull);

      await storage.saveStepLength(0.72);
      await storage.saveHeadingOffset(15.5);
      final reloaded = await storage.load();
      expect(reloaded.stepLengthM, closeTo(0.72, 1e-6));
      expect(reloaded.headingOffsetDeg, closeTo(15.5, 1e-6));
    });

    test('PositioningNotifier handles 0 steps without dividing by zero',
        () async {
      final storage = _InMemoryCalibrationStorage();
      final container = ProviderContainer(
        overrides: [calibrationStorageProvider.overrideWithValue(storage)],
      );
      addTearDown(container.dispose);

      final notifier = container.read(positioningProvider.notifier);
      notifier.startStepCalibration(10);
      final zeroResult = await notifier.finishStepCalibration(10);
      expect(zeroResult.isSuccess, isFalse);
      expect(
        container.read(positioningProvider).stepLengthM,
        PositioningMath.defaultStepLengthM,
      );
      expect(storage.savedStepLength, isNull);

      notifier.startStepCalibration(10);
      final okResult = await notifier.finishStepCalibration(20);
      expect(okResult.isSuccess, isTrue);
      expect(okResult.stepLengthM, closeTo(0.80, 1e-6));
      expect(storage.savedStepLength, closeTo(0.80, 1e-6));
    });
  });

  group('Arrow angle, door side (left/right), and Finder guidance', () {
    test('computeArrowAngleDeg handles 359°/0° boundary cleanly', () {
      // Target due North (+Y, bearing 0°), user facing 359° -> turn right +1°.
      final angleRight = PositioningMath.computeArrowAngleDeg(
        fromX: 10.0,
        fromY: 0.0,
        toX: 10.0,
        toY: 5.0,
        headingDeg: 359.0,
      );
      expect(angleRight, closeTo(1.0, 1e-6));

      // Target slightly West of North (bearing ~359°), user facing 0° -> turn left ~-1°.
      final angleLeft = PositioningMath.computeArrowAngleDeg(
        fromX: 10.0,
        fromY: 0.0,
        toX: 10.0 - 0.1,
        toY: 5.729,
        headingDeg: 0.0,
      );
      expect(angleLeft, closeTo(-1.0, 0.05));
    });

    test('determineDoorSide matches PRD Section 8 for +X and -X headings', () {
      // Facing +X (90°): +Y door is on the LEFT, -Y door is on the RIGHT.
      expect(
        PositioningMath.determineDoorSide(doorY: 2.8, headingDeg: 90.0),
        DoorSide.left,
      );
      expect(
        PositioningMath.determineDoorSide(doorY: -2.8, headingDeg: 90.0),
        DoorSide.right,
      );

      // Facing -X (270°): +Y door is on the RIGHT, -Y door is on the LEFT.
      expect(
        PositioningMath.determineDoorSide(doorY: 2.8, headingDeg: 270.0),
        DoorSide.right,
      );
      expect(
        PositioningMath.determineDoorSide(doorY: -2.8, headingDeg: 270.0),
        DoorSide.left,
      );

      // Door on centerline (y = 0, e.g. Tangga 1 / 2) is AHEAD.
      expect(
        PositioningMath.determineDoorSide(doorY: 0.0, headingDeg: 90.0),
        DoorSide.ahead,
      );
    });

    test('mergeCollinearWaypoints removes intermediate corridor nodes', () {
      final route = router.findRoute('L7_701', 'L7_703')!;
      final rawFloor7 = route.floorSegments(7).single;
      // L7_701 -> L7_C_14 -> L7_C_15 -> L7_C_51 -> L7_703 (5 nodes)
      expect(rawFloor7.length, 5);

      final merged = PositioningMath.mergeCollinearWaypoints(rawFloor7);
      // L7_C_15 is collinear between L7_C_14 and L7_C_51, so it is merged out.
      expect(
        merged.map((n) => n.id).toList(),
        ['L7_701', 'L7_C_14', 'L7_C_51', 'L7_703'],
      );
    });

    test(
        'computeFinderGuidance excludes lift weight and detects arrival <= 2 m with door side',
        () {
      // Cross-floor from anchored L7_701 (11.2, 0) to L9_904:
      // Remaining walk on L7: (44.0 - 11.2) + 2.8 = 35.6 m
      // Walk on L9: 2.8 + 3.2 + 2.8 = 8.8 m
      // Total walk = 44.4 m (lift weight 20.0 NOT included!).
      final crossFloor = computeFinderGuidance(
        building: building,
        router: router,
        position: const UserPosition(x: 11.2, y: 0.0, floor: 7),
        headingDeg: 90.0,
        destination: building.nodeById('L9_904')!,
      )!;
      expect(crossFloor.remainingWalkDistanceM, closeTo(44.4, 1e-6));
      expect(crossFloor.needsFloorChange, isTrue);
      expect(crossFloor.isAligned, isTrue);
      expect(crossFloor.hasArrived, isFalse);

      // Arrival within 2.0 m corridor distance of L7_703 (x=40.8, y=-2.8) facing +X -> RIGHT.
      final arrived = computeFinderGuidance(
        building: building,
        router: router,
        position: const UserPosition(x: 39.2, y: 0.0, floor: 7),
        headingDeg: 90.0,
        destination: building.nodeById('L7_703')!,
      )!;
      expect(arrived.remainingCorridorDistanceM, closeTo(1.6, 1e-6));
      expect(arrived.hasArrived, isTrue);
      expect(arrived.doorSide, DoorSide.right);
    });
  });
}
