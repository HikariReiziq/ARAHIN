import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:navbuilding/core/constants/app_tabs.dart';
import 'package:navbuilding/core/permissions/permission_service.dart';
import 'package:navbuilding/data/building_loader.dart';
import 'package:navbuilding/data/building_providers.dart';
import 'package:navbuilding/data/models/building_data.dart';
import 'package:navbuilding/main.dart';
import 'package:navbuilding/positioning/calibration_storage.dart';
import 'package:navbuilding/positioning/onboarding_storage.dart';
import 'package:navbuilding/positioning/positioning_math.dart';
import 'package:navbuilding/positioning/positioning_providers.dart';
import 'package:navbuilding/positioning/positioning_state.dart';
import 'package:navbuilding/routing/astar_router.dart';
import 'package:navbuilding/routing/routing_providers.dart';
import 'package:navbuilding/scan/scan_providers.dart';
import 'package:navbuilding/scan/scan_service.dart';
import 'package:navbuilding/sensors/models/sensor_readings.dart';
import 'package:navbuilding/sensors/sensor_platform_client.dart';
import 'package:navbuilding/sensors/sensor_providers.dart';
import 'package:navbuilding/ui/navigation/app_shell.dart';
import 'package:navbuilding/ui/screens/map_screen.dart';
import 'package:permission_handler/permission_handler.dart';

import 'support/fake_tile_provider.dart';

class _PresetCalibrationStorage extends CalibrationStorage {
  _PresetCalibrationStorage(this.initial);

  final StoredCalibration initial;

  @override
  Future<StoredCalibration> load() async => initial;

  @override
  Future<void> saveStepLength(double stepLengthM) async {}

  @override
  Future<void> saveHeadingOffset(double offsetDeg) async {}

  @override
  Future<void> clear() async {}
}

class _DoneOnboardingStorage extends OnboardingStorage {
  const _DoneOnboardingStorage();

  @override
  Future<bool> isCompleted() async => true;

  @override
  Future<void> markCompleted() async {}

  @override
  Future<void> reset() async {}
}

class _GrantedPermissionGateway extends PermissionGateway {
  const _GrantedPermissionGateway();

  @override
  Future<PermissionStatus> status(Permission permission) async =>
      PermissionStatus.granted;

  @override
  Future<Map<Permission, PermissionStatus>> requestAll(
    List<Permission> permissions,
  ) async =>
      {for (final p in permissions) p: PermissionStatus.granted};
}

class _LiveYawSensorClient extends SensorPlatformClient {
  _LiveYawSensorClient({required this.availability});

  final SensorAvailability availability;
  final StreamController<GameRotationReading> yawController =
      StreamController<GameRotationReading>.broadcast();

  @override
  Future<SensorAvailability> getAvailability() async => availability;

  @override
  Stream<StepEvent> stepDetectorStream() => const Stream.empty();

  @override
  Stream<GameRotationReading> gameRotationVectorStream() =>
      yawController.stream;

  @override
  Stream<RotationReading> rotationVectorStream() => const Stream.empty();

  @override
  Stream<PressureReading> pressureStream() => const Stream.empty();

  @override
  Stream<AccelerometerReading> accelerometerStream() => const Stream.empty();

  @override
  Stream<MagneticFieldReading> magneticFieldStream() => const Stream.empty();

  Future<void> dispose() => yawController.close();
}

class _UnusedScanAdapter extends ScanHardwareAdapter {
  const _UnusedScanAdapter();

  @override
  Future<ScanCameraSession> openBackCamera() =>
      throw const CameraUnavailableException('unused');

  @override
  OcrTextRecognizer createRecognizer() => throw UnimplementedError();
}

double _extractZRotationRad(Transform transform) {
  final m = transform.transform;
  // For Matrix4.rotationZ(theta): entry(0,0) = cos(theta), entry(1,0) = sin(theta).
  return math.atan2(m.entry(1, 0), m.entry(0, 0));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late BuildingData building;
  late AStarRouter router;

  setUpAll(() async {
    building = await const BuildingLoader().load();
    router = AStarRouter(building);
  });

  group('Complete direction convention table (+X, -X, +Y, -Y)', () {
    test('target +X (bearing 90°): 90°=up/aligned, 0°=right, 180°=left, 270°=turn around',
        () {
      const targetX = 30.0;
      const targetY = 0.0;

      // Facing +X (90°) -> 0° (up)
      expect(
        PositioningMath.computeArrowAngleDeg(
          fromX: 10,
          fromY: 0,
          toX: targetX,
          toY: targetY,
          headingDeg: 90,
        ),
        closeTo(0.0, 1e-6),
      );
      // Facing +Y (0°) -> +90° (right)
      expect(
        PositioningMath.computeArrowAngleDeg(
          fromX: 10,
          fromY: 0,
          toX: targetX,
          toY: targetY,
          headingDeg: 0,
        ),
        closeTo(90.0, 1e-6),
      );
      // Facing -Y (180°) -> -90° (left)
      expect(
        PositioningMath.computeArrowAngleDeg(
          fromX: 10,
          fromY: 0,
          toX: targetX,
          toY: targetY,
          headingDeg: 180,
        ),
        closeTo(-90.0, 1e-6),
      );
      // Facing -X (270°) -> -180° (turn around, NOT aligned!)
      expect(
        PositioningMath.computeArrowAngleDeg(
          fromX: 10,
          fromY: 0,
          toX: targetX,
          toY: targetY,
          headingDeg: 270,
        ).abs(),
        closeTo(180.0, 1e-6),
      );
    });

    test('target -X (bearing 270°): 270°=up, 180°=right, 0°=left, 90°=turn around',
        () {
      expect(
        PositioningMath.computeArrowAngleDeg(
          fromX: 30,
          fromY: 0,
          toX: 10,
          toY: 0,
          headingDeg: 270,
        ),
        closeTo(0.0, 1e-6),
      );
      expect(
        PositioningMath.computeArrowAngleDeg(
          fromX: 30,
          fromY: 0,
          toX: 10,
          toY: 0,
          headingDeg: 180,
        ),
        closeTo(90.0, 1e-6),
      );
      expect(
        PositioningMath.computeArrowAngleDeg(
          fromX: 30,
          fromY: 0,
          toX: 10,
          toY: 0,
          headingDeg: 0,
        ),
        closeTo(-90.0, 1e-6),
      );
      expect(
        PositioningMath.computeArrowAngleDeg(
          fromX: 30,
          fromY: 0,
          toX: 10,
          toY: 0,
          headingDeg: 90,
        ).abs(),
        closeTo(180.0, 1e-6),
      );
    });

    test('target +Y (bearing 0°) and -Y (bearing 180°) match clockwise-right convention',
        () {
      // Target +Y (bearing 0°)
      expect(
        PositioningMath.computeArrowAngleDeg(
          fromX: 0,
          fromY: 0,
          toX: 0,
          toY: 5,
          headingDeg: 0,
        ),
        closeTo(0.0, 1e-6),
      );
      expect(
        PositioningMath.computeArrowAngleDeg(
          fromX: 0,
          fromY: 0,
          toX: 0,
          toY: 5,
          headingDeg: 270,
        ),
        closeTo(90.0, 1e-6),
      );
      expect(
        PositioningMath.computeArrowAngleDeg(
          fromX: 0,
          fromY: 0,
          toX: 0,
          toY: 5,
          headingDeg: 90,
        ),
        closeTo(-90.0, 1e-6),
      );
      expect(
        PositioningMath.computeArrowAngleDeg(
          fromX: 0,
          fromY: 0,
          toX: 0,
          toY: 5,
          headingDeg: 180,
        ).abs(),
        closeTo(180.0, 1e-6),
      );

      // Target -Y (bearing 180°)
      expect(
        PositioningMath.computeArrowAngleDeg(
          fromX: 0,
          fromY: 0,
          toX: 0,
          toY: -5,
          headingDeg: 180,
        ),
        closeTo(0.0, 1e-6),
      );
      expect(
        PositioningMath.computeArrowAngleDeg(
          fromX: 0,
          fromY: 0,
          toX: 0,
          toY: -5,
          headingDeg: 90,
        ),
        closeTo(90.0, 1e-6),
      );
      expect(
        PositioningMath.computeArrowAngleDeg(
          fromX: 0,
          fromY: 0,
          toX: 0,
          toY: -5,
          headingDeg: 270,
        ),
        closeTo(-90.0, 1e-6),
      );
      expect(
        PositioningMath.computeArrowAngleDeg(
          fromX: 0,
          fromY: 0,
          toX: 0,
          toY: -5,
          headingDeg: 0,
        ).abs(),
        closeTo(180.0, 1e-6),
      );
    });

    test('computeFinderGuidance never marks aligned without valid calibration or live yaw',
        () {
      final dest = building.nodeById('L7_703')!;
      const pos = UserPosition(x: 15.0, y: 0.0, floor: 7);

      // Even if raw yaw happens to be 90° (matching +X), uncalibrated -> NOT valid/aligned!
      final uncalibrated = computeFinderGuidance(
        building: building,
        router: router,
        position: pos,
        headingDeg: 90.0,
        hasHeadingCalibration: false,
        destination: dest,
      )!;
      expect(uncalibrated.isHeadingValid, isFalse);
      expect(uncalibrated.isAligned, isFalse);
      expect(uncalibrated.arrowAngleDeg, isNull);

      // Null yaw (sensor not yet available) -> NOT valid/aligned!
      final noYaw = computeFinderGuidance(
        building: building,
        router: router,
        position: pos,
        headingDeg: null,
        hasHeadingCalibration: true,
        destination: dest,
      )!;
      expect(noYaw.isHeadingValid, isFalse);
      expect(noYaw.isAligned, isFalse);
      expect(noYaw.arrowAngleDeg, isNull);
    });
  });

  group('FinderScreen rendering, Transform.rotate, haptics, and stale session calibration',
      () {
    testWidgets(
        'blocks false Arah pas when uncalibrated or after stale session load, then renders exact Transform.rotate angles after calibration',
        (WidgetTester tester) async {
      final hapticCalls = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (MethodCall call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            hapticCalls.add(call.arguments?.toString() ?? '');
          }
          return null;
        },
      );
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        );
      });

      final sensorClient = _LiveYawSensorClient(
        availability: const SensorAvailability(
          stepDetector: true,
          gameRotationVector: true,
          rotationVector: true,
          pressure: false,
          accelerometer: true,
          magneticField: true,
        ),
      );
      addTearDown(sensorClient.dispose);

      // Simulate fresh session with saved step length only (heading uncalibrated).
      final storage = _PresetCalibrationStorage(
        const StoredCalibration(stepLengthM: 0.74),
      );

      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            buildingDataProvider.overrideWith((ref) => building),
            calibrationStorageProvider.overrideWithValue(storage),
            onboardingStorageProvider
                .overrideWithValue(const _DoneOnboardingStorage()),
            permissionGatewayProvider
                .overrideWithValue(const _GrantedPermissionGateway()),
            sensorClientProvider.overrideWithValue(sensorClient),
            mapTileProviderProvider.overrideWithValue(FakeTileProvider()),
            scanHardwareAdapterProvider
                .overrideWithValue(const _UnusedScanAdapter()),
          ],
          child: Builder(
            builder: (context) {
              container = ProviderScope.containerOf(context);
              return const NavBuildingApp();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Step length preserved; heading uncalibrated when no offset was saved.
      expect(container.read(positioningProvider).stepLengthM, closeTo(0.74, 1e-6));
      expect(container.read(positioningProvider).hasStepCalibration, isTrue);
      expect(container.read(positioningProvider).hasHeadingCalibration, isFalse);
      expect(container.read(positioningProvider).headingDeg, isNull);

      // Set position x=15.0, destination L7_703 (x=40.8, +X direction) and open Finder.
      container.read(positioningProvider.notifier).setPositionAnchor(
            x: 15.0,
            y: 0.0,
            floor: 7,
            corridor: building.building.corridor,
          );
      container.read(routeSelectionProvider.notifier).startLiveNavigation(
            destinationId: 'L7_703',
          );
      container.read(selectedTabProvider.notifier).select(AppTab.finder);
      await tester.pumpAndSettle();

      // Emit raw yaw=90° (would previously trigger FALSE "Arah pas" & haptic!).
      sensorClient.yawController.add(
        const GameRotationReading(
          yawDeg: 90.0,
          pitchDeg: 0.0,
          rollDeg: 0.0,
          timestampNs: 1000,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Kalibrasi arah diperlukan'), findsOneWidget);
      expect(find.textContaining('Arah pas'), findsNothing);
      expect(find.byKey(const ValueKey<String>('finder_arrow_transform')), findsNothing);
      expect(hapticCalls, isEmpty);

      // Now calibrate facing +X while arbitrary Game Rotation Vector reads yaw=137°.
      sensorClient.yawController.add(
        const GameRotationReading(
          yawDeg: 137.0,
          pitchDeg: 0.0,
          rollDeg: 0.0,
          timestampNs: 2000,
        ),
      );
      await tester.pumpAndSettle();
      await container.read(positioningProvider.notifier).calibrateHeadingFacingEast();
      await tester.pumpAndSettle();

      // 1. Facing +X (heading = 90°) -> arrow UP (0 rad), "Arah pas — jalan lurus", haptic fired!
      expect(find.text('Arah pas — jalan lurus'), findsOneWidget);
      expect(hapticCalls.length, 1);
      final upTransform = tester.widget<Transform>(
        find.byKey(const ValueKey<String>('finder_arrow_transform')),
      );
      expect(_extractZRotationRad(upTransform), closeTo(0.0, 1e-3));

      // 2. Rotate phone 180° opposite (yaw = 317°, heading = 270°) -> DOWN (±π rad), "Putar balik (180°)", NOT aligned!
      sensorClient.yawController.add(
        const GameRotationReading(
          yawDeg: 317.0,
          pitchDeg: 0.0,
          rollDeg: 0.0,
          timestampNs: 3000,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Putar balik (180°)'), findsOneWidget);
      expect(find.textContaining('Arah pas'), findsNothing);
      expect(container.read(finderGuidanceProvider)!.isAligned, isFalse);
      final downTransform = tester.widget<Transform>(
        find.byKey(const ValueKey<String>('finder_arrow_transform')),
      );
      expect(_extractZRotationRad(downTransform).abs(), closeTo(math.pi, 1e-3));

      // 3. Rotate phone 90° left of +X (yaw = 47°, heading = 0°) -> target +X is to the RIGHT (+π/2 rad)!
      sensorClient.yawController.add(
        const GameRotationReading(
          yawDeg: 47.0,
          pitchDeg: 0.0,
          rollDeg: 0.0,
          timestampNs: 4000,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Belok kanan 90°'), findsOneWidget);
      final rightTransform = tester.widget<Transform>(
        find.byKey(const ValueKey<String>('finder_arrow_transform')),
      );
      expect(_extractZRotationRad(rightTransform), closeTo(math.pi / 2, 1e-3));

      // 4. Rotate phone 90° right of +X (yaw = 227°, heading = 180°) -> target +X is to the LEFT (-π/2 rad)!
      sensorClient.yawController.add(
        const GameRotationReading(
          yawDeg: 227.0,
          pitchDeg: 0.0,
          rollDeg: 0.0,
          timestampNs: 5000,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Belok kiri 90°'), findsOneWidget);
      final leftTransform = tester.widget<Transform>(
        find.byKey(const ValueKey<String>('finder_arrow_transform')),
      );
      expect(_extractZRotationRad(leftTransform), closeTo(-math.pi / 2, 1e-3));

      // 5. Backgrounding/resuming preserves BOTH heading and step calibration!
      container.read(isAppResumedProvider.notifier).setResumed(false);
      await tester.pumpAndSettle();
      container.read(isAppResumedProvider.notifier).setResumed(true);
      await tester.pumpAndSettle();

      expect(container.read(positioningProvider).hasHeadingCalibration, isTrue);
      expect(container.read(positioningProvider).stepLengthM, closeTo(0.74, 1e-6));
    });

    testWidgets(
        'shows Sensor arah tidak tersedia when Game Rotation Vector hardware is unavailable',
        (WidgetTester tester) async {
      final sensorClient = _LiveYawSensorClient(
        availability: const SensorAvailability.allUnavailable(),
      );
      addTearDown(sensorClient.dispose);

      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            buildingDataProvider.overrideWith((ref) => building),
            calibrationStorageProvider.overrideWithValue(
              _PresetCalibrationStorage(const StoredCalibration()),
            ),
            onboardingStorageProvider
                .overrideWithValue(const _DoneOnboardingStorage()),
            permissionGatewayProvider
                .overrideWithValue(const _GrantedPermissionGateway()),
            sensorClientProvider.overrideWithValue(sensorClient),
            mapTileProviderProvider.overrideWithValue(FakeTileProvider()),
            scanHardwareAdapterProvider
                .overrideWithValue(const _UnusedScanAdapter()),
          ],
          child: Builder(
            builder: (context) {
              container = ProviderScope.containerOf(context);
              return const NavBuildingApp();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      container.read(positioningProvider.notifier).setPositionAnchor(
            x: 15.0,
            y: 0.0,
            floor: 7,
            corridor: building.building.corridor,
          );
      container.read(routeSelectionProvider.notifier).startLiveNavigation(
            destinationId: 'L7_703',
          );
      container.read(selectedTabProvider.notifier).select(AppTab.finder);
      await tester.pumpAndSettle();

      expect(find.text('Sensor arah tidak tersedia'), findsOneWidget);
      expect(find.textContaining('Arah pas'), findsNothing);
      expect(find.byKey(const ValueKey<String>('finder_arrow_transform')), findsNothing);
    });
  });
}
