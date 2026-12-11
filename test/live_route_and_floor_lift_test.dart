import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:navbuilding/ai/assistant_providers.dart';
import 'package:navbuilding/ai/navigation_tool_executor.dart';
import 'package:navbuilding/ai/offline_navigation_fallback.dart';
import 'package:navbuilding/core/constants/app_tabs.dart';
import 'package:navbuilding/core/geo/coordinate_converter.dart';
import 'package:navbuilding/core/permissions/permission_service.dart';
import 'package:navbuilding/data/building_loader.dart';
import 'package:navbuilding/data/building_providers.dart';
import 'package:navbuilding/data/models/building_data.dart';
import 'package:navbuilding/main.dart';
import 'package:navbuilding/positioning/calibration_storage.dart';
import 'package:navbuilding/positioning/onboarding_storage.dart';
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

class _NoopCalibrationStorage extends CalibrationStorage {
  const _NoopCalibrationStorage();

  @override
  Future<StoredCalibration> load() async => const StoredCalibration();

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

class _ControllableSensorClient extends SensorPlatformClient {
  _ControllableSensorClient();

  int stepSubscriptions = 0;
  final StreamController<StepEvent> stepController =
      StreamController<StepEvent>.broadcast();

  @override
  Future<SensorAvailability> getAvailability() async => const SensorAvailability(
        stepDetector: true,
        gameRotationVector: true,
        rotationVector: true,
        pressure: false,
        accelerometer: true,
        magneticField: true,
      );

  @override
  Stream<StepEvent> stepDetectorStream() {
    stepSubscriptions++;
    return stepController.stream;
  }

  @override
  Stream<GameRotationReading> gameRotationVectorStream() =>
      const Stream.empty();

  @override
  Stream<RotationReading> rotationVectorStream() => const Stream.empty();

  @override
  Stream<PressureReading> pressureStream() => const Stream.empty();

  @override
  Stream<AccelerometerReading> accelerometerStream() => const Stream.empty();

  @override
  Stream<MagneticFieldReading> magneticFieldStream() => const Stream.empty();

  Future<void> dispose() => stepController.close();
}

class _UnusedScanAdapter extends ScanHardwareAdapter {
  const _UnusedScanAdapter();

  @override
  Future<ScanCameraSession> openBackCamera() =>
      throw const CameraUnavailableException('unused');

  @override
  OcrTextRecognizer createRecognizer() => throw UnimplementedError();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late BuildingData building;
  late AStarRouter router;

  setUpAll(() async {
    building = await const BuildingLoader().load();
    router = AStarRouter(building);
  });

  group('Virtual start from actual position (no backtracking, exact geometry)',
      () {
    test(
        'mid-edge corridor position starts polyline at exact user position without backtracking left or right',
        () {
      // Position x=27.0 is closer to L7_C_51 (40.8) than L7_C_15 (12.0).
      // Going LEFT to L7_701 (x=11.2, y=-2.8) must NOT backtrack to L7_C_51!
      final leftRoute = router.findRouteFromPosition(
        x: 27.0,
        y: 0.0,
        floor: 7,
        destinationId: 'L7_701',
      )!;
      final leftSeg = leftRoute.floorSegments(7).single;
      expect(leftSeg.first.x, closeTo(27.0, 1e-6));
      expect(leftSeg.first.y, closeTo(0.0, 1e-6));
      expect(leftRoute.containsNode('L7_C_51'), isFalse);
      // Walking distance: (27.0 - 11.2) + 2.8 = 18.6 m
      expect(leftRoute.walkingDistanceM, closeTo(18.6, 1e-6));

      // Going RIGHT to L7_703 (x=40.8, y=-2.8) must NOT backtrack to L7_C_15!
      final rightRoute = router.findRouteFromPosition(
        x: 27.0,
        y: 0.0,
        floor: 7,
        destinationId: 'L7_703',
      )!;
      final rightSeg = rightRoute.floorSegments(7).single;
      expect(rightSeg.first.x, closeTo(27.0, 1e-6));
      expect(rightSeg.first.y, closeTo(0.0, 1e-6));
      expect(rightRoute.containsNode('L7_C_15'), isFalse);
      // Walking distance: (40.8 - 27.0) + 2.8 = 16.6 m
      expect(rightRoute.walkingDistanceM, closeTo(16.6, 1e-6));
    });

    test('off-corridor position projects perpendicularly onto corridor edge',
        () {
      final route = router.findRouteFromPosition(
        x: 27.0,
        y: 1.5,
        floor: 7,
        destinationId: 'L7_703',
      )!;
      final seg = route.floorSegments(7).single;
      expect(seg[0].x, closeTo(27.0, 1e-6));
      expect(seg[0].y, closeTo(1.5, 1e-6));
      // Projects perpendicularly to (27.0, 0.0) before walking along corridor.
      expect(seg[1].x, closeTo(27.0, 1e-6));
      expect(seg[1].y, closeTo(0.0, 1e-6));
      expect(route.walkingDistanceM, closeTo(1.5 + 13.8 + 2.8, 1e-6));
    });
  });

  group('Cross-floor lift intent ("ke lantai 9 lewat lift")', () {
    test(
        'selects paired lift on floor 9 based on position, respects lift over stairs, and explains when already on floor 9',
        () {
      // 1. User at x=40.0 on Floor 7 -> closer to Lift 1 -> L7_LIFT1 -> L9_LIFT1.
      UserPosition? currentPos = const UserPosition(x: 40.0, y: 0.0, floor: 7);
      final executor = NavigationToolExecutor(
        building: building,
        router: router,
        getCurrentPosition: () => currentPos,
        onStopNavigation: () {},
      );
      final fallback = OfflineNavigationFallback(
        building: building,
        executor: executor,
      );

      final res1 = fallback.handle('ingin ke lantai 9 lewat lift');
      expect(res1.routeProposal, isNotNull);
      expect(res1.routeProposal!.placeId, 'L9_LIFT1');
      expect(res1.routeProposal!.destinationFloor, 9);
      expect(res1.routeProposal!.viaConnectorName, 'Lift 1');
      expect(res1.routeProposal!.requiredTransitionKind, EdgeKind.lift);
      // Walk distance: (44.0 - 40.0) + 2.8 = 6.8 m
      expect(res1.routeProposal!.walkingDistanceM, closeTo(6.8, 1e-6));

      // 2. User at x=10.0 on Floor 7 -> closer to Lift 2 -> L7_LIFT2 -> L9_LIFT2.
      currentPos = const UserPosition(x: 10.0, y: 0.0, floor: 7);
      final res2 = fallback.handle('ke lantai 9 lewat lift');
      expect(res2.routeProposal, isNotNull);
      expect(res2.routeProposal!.placeId, 'L9_LIFT2');
      expect(res2.routeProposal!.destinationFloor, 9);
      expect(res2.routeProposal!.viaConnectorName, 'Lift 2');
      expect(res2.routeProposal!.requiredTransitionKind, EdgeKind.lift);
      // Walk distance: (10.0 - 5.6) + 2.8 = 7.2 m
      expect(res2.routeProposal!.walkingDistanceM, closeTo(7.2, 1e-6));

      // 3. Standing right at Tangga Darurat 1 (x=49.6, Floor 7) asking for lift:
      //    MUST still use Lift 1 (not stairs!).
      currentPos = const UserPosition(x: 49.6, y: 0.0, floor: 7);
      final res3 = fallback.handle('ingin ke lantai 9 lewat lift');
      expect(res3.routeProposal, isNotNull);
      expect(res3.routeProposal!.placeId, 'L9_LIFT1');
      expect(res3.routeProposal!.viaConnectorName, 'Lift 1');
      expect(res3.routeProposal!.requiredTransitionKind, EdgeKind.lift);

      // 4. Already on Floor 9 -> explains condition clearly without bogus route.
      currentPos = const UserPosition(x: 30.0, y: 0.0, floor: 9);
      final res4 = fallback.handle('ingin ke lantai 9 lewat lift');
      expect(res4.routeProposal, isNull);
      expect(res4.text, contains('sudah berada di Lantai 9'));
    });

    test(
        'tool safeguard upgrades origin-floor lift place_id to floor 9 lift when user requested floor 9 via lift',
        () {
      const pos = UserPosition(x: 38.0, y: 0.0, floor: 7);
      final executor = NavigationToolExecutor(
        building: building,
        router: router,
        getCurrentPosition: () => pos,
        onStopNavigation: () {},
        userInput: 'ingin ke lantai 9 lewat lift',
      );

      // Simulate Gemini mistakenly calling start_navigation(place_id: 'L7_LIFT1').
      final outcome = executor.execute('start_navigation', {
        'place_id': 'L7_LIFT1',
      });
      expect(outcome.routeProposal, isNotNull);
      expect(outcome.routeProposal!.placeId, 'L9_LIFT1');
      expect(outcome.routeProposal!.destinationFloor, 9);
      expect(outcome.routeProposal!.requiredTransitionKind, EdgeKind.lift);
    });

    test(
        'reaching L7_LIFT1 does NOT mark arrival; manual floor 9 confirmation moves to L9_LIFT1 and completes/continues',
        () {
      final container = ProviderContainer(
        overrides: [
          buildingDataProvider.overrideWith((ref) => building),
          calibrationStorageProvider
              .overrideWithValue(const _NoopCalibrationStorage()),
        ],
      );
      addTearDown(container.dispose);
      container.read(buildingDataProvider);

      // Anchor at x=43.0, floor 7 (approaching Lift 1) and activate "ke lantai 9 lewat lift".
      container.read(positioningProvider.notifier).setPositionAnchor(
            x: 43.0,
            y: 0.0,
            floor: 7,
            corridor: building.building.corridor,
          );
      container.read(routeSelectionProvider.notifier).startLiveNavigation(
            destinationId: 'L9_LIFT1',
            requiredTransitionKind: EdgeKind.lift,
          );

      // At x=43.0 (within 2 m corridor distance of L7_LIFT1 at x=44.0):
      // MUST wait for floor change, NOT mark arrived!
      final atL7Lift = container.read(finderGuidanceProvider)!;
      expect(atL7Lift.hasArrived, isFalse);
      expect(atL7Lift.needsFloorChange, isTrue);
      expect(atL7Lift.isWaitingForFloorChange, isTrue);
      expect(atL7Lift.floorChangeInstruction, contains('Naik Lift 1'));
      expect(atL7Lift.floorChangeInstruction, contains('lantai 9'));
      expect(atL7Lift.activeTransition?.kind, EdgeKind.lift);
      expect(atL7Lift.activeTransition?.to.id, 'L9_LIFT1');

      // Floor segments must NEVER draw cross-floor walking segments.
      expect(
        atL7Lift.route.floorSegments(7).every((seg) => seg.every((n) => n.floor == 7)),
        isTrue,
      );
      expect(
        atL7Lift.route.floorSegments(9).every((seg) => seg.every((n) => n.floor == 9)),
        isTrue,
      );

      // User confirms manual floor change to floor 9 (Xiaomi has no barometer).
      container.read(positioningProvider.notifier).applyManualFloorChange(9);
      final posOnL9 = container.read(positioningProvider).position!;
      expect(posOnL9.floor, 9);
      expect(posOnL9.x, closeTo(44.0, 1e-6));
      expect(posOnL9.anchorLabel, 'Lift 1');

      // Now on floor 9 at L9_LIFT1 -> arrived!
      final arrivedOnL9 = container.read(finderGuidanceProvider)!;
      expect(arrivedOnL9.hasArrived, isTrue);
      expect(arrivedOnL9.needsFloorChange, isFalse);
    });
  });

  group('MapScreen, Finder, manual preview, and live sensor updates', () {
    testWidgets(
        'Map polyline starts at exact blue marker, shows Posisi saya, updates with steps/anchor, keeps sensors active on Map during live nav, and preserves manual preview',
        (WidgetTester tester) async {
      final sensorClient = _ControllableSensorClient();
      addTearDown(sensorClient.dispose);

      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            buildingDataProvider.overrideWith((ref) => building),
            calibrationStorageProvider
                .overrideWithValue(const _NoopCalibrationStorage()),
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

      // Initially on Map with no navigation: sensors are inactive.
      expect(container.read(positioningSensorsNeededProvider), isFalse);

      // Set user position in the middle of corridor edge L7_C_15..L7_C_51 (x=27.0, y=0.0).
      container.read(positioningProvider.notifier).setPositionAnchor(
            x: 27.0,
            y: 0.0,
            floor: 7,
            corridor: building.building.corridor,
          );
      container.read(positioningProvider.notifier).onYawReading(90.0);
      await tester.pumpAndSettle();

      // 1. Manual preview between L7_701 and L7_703 must NOT move user's blue marker.
      container.read(routeSelectionProvider.notifier).setOrigin('L7_701');
      container.read(routeSelectionProvider.notifier).setDestination('L7_703');
      await tester.pumpAndSettle();
      expect(container.read(isLiveNavigationActiveProvider), isFalse);
      expect(container.read(positioningProvider).position!.x, closeTo(27.0, 1e-6));
      expect(find.text('Preview'), findsOneWidget);

      // 2. Activate live navigation via assistant proposal ("ingin ke lantai 9 lewat lift").
      final fallback = OfflineNavigationFallback(
        building: building,
        executor: NavigationToolExecutor(
          building: building,
          router: router,
          getCurrentPosition: () => container.read(positioningProvider).position,
          onStopNavigation: () {},
        ),
      );
      final proposal = fallback.handle('ingin ke lantai 9 lewat lift').routeProposal!;
      final started = container
          .read(assistantChatProvider.notifier)
          .activateRouteProposal(proposal);
      expect(started, isTrue);
      // Switch to Map tab to inspect polyline, label, distance, and live sensor updates.
      container.read(selectedTabProvider.notifier).select(AppTab.map);
      await tester.pumpAndSettle();

      expect(container.read(isLiveNavigationActiveProvider), isTrue);
      expect(container.read(positioningSensorsNeededProvider), isTrue);
      expect(sensorClient.stepSubscriptions, 1);

      // Map card displays "Posisi saya", NEVER internal ID like L7_C_51.
      expect(find.textContaining('Posisi saya'), findsOneWidget);
      expect(find.textContaining('L7_C_51'), findsNothing);

      // Distance on Map == distance on Finder.
      final mapRoute1 = container.read(activeRouteProvider)!;
      final finder1 = container.read(finderGuidanceProvider)!;
      expect(mapRoute1.walkingDistanceM, closeTo(finder1.remainingWalkDistanceM, 1e-6));

      // First point of rendered PolylineLayer == exact blue marker LatLng!
      final converter = CoordinateConverter(building.building);
      final expectedStart = converter.toLatLng(27.0, 0.0);
      final polylineLayer =
          tester.widget<PolylineLayer>(find.byType(PolylineLayer));
      final renderedFirst = polylineLayer.polylines.first.points.first;
      expect(renderedFirst.latitude, closeTo(expectedStart.latitude, 1e-9));
      expect(renderedFirst.longitude, closeTo(expectedStart.longitude, 1e-9));

      // 3. Emit a live step sensor event while on Map tab -> position & distance update
      //    without creating duplicate sensor subscriptions!
      final beforeDist = mapRoute1.walkingDistanceM;
      sensorClient.stepController
          .add(const StepEvent(value: 1.0, timestampNs: 1000));
      await tester.pumpAndSettle();
      expect(sensorClient.stepSubscriptions, 1);

      final updatedPos = container.read(positioningProvider).position!;
      expect(updatedPos.x, greaterThan(27.0));
      final mapRoute2 = container.read(activeRouteProvider)!;
      final finder2 = container.read(finderGuidanceProvider)!;
      expect(mapRoute2.walkingDistanceM, closeTo(finder2.remainingWalkDistanceM, 1e-6));
      expect(mapRoute2.walkingDistanceM, lessThan(beforeDist));

      final polylineLayer2 =
          tester.widget<PolylineLayer>(find.byType(PolylineLayer));
      final updatedExpected = converter.toLatLng(updatedPos.x, updatedPos.y);
      final renderedFirst2 = polylineLayer2.polylines.first.points.first;
      expect(renderedFirst2.latitude, closeTo(updatedExpected.latitude, 1e-9));
      expect(renderedFirst2.longitude, closeTo(updatedExpected.longitude, 1e-9));
    });
  });
}
