import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:navbuilding/data/building_loader.dart';
import 'package:navbuilding/data/building_providers.dart';
import 'package:navbuilding/data/models/building_data.dart';
import 'package:navbuilding/positioning/barometer_floor_detector.dart';
import 'package:navbuilding/positioning/calibration_storage.dart';
import 'package:navbuilding/positioning/positioning_providers.dart';
import 'package:navbuilding/routing/routing_providers.dart';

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late BuildingData building;
  final t0 = DateTime.utc(2026, 12, 8, 10, 0, 0);

  DateTime atMs(int ms) => t0.add(Duration(milliseconds: ms));

  setUpAll(() async {
    building = await const BuildingLoader().load();
  });

  group('BarometerFloorDetector core PRD Section 8 logic', () {
    test('detects 7 -> 9 after sustained 3 s below -0.65 hPa and shifts reference by -0.90 hPa',
        () {
      final detector = BarometerFloorDetector(
        initialFloor: 7,
        referenceHpa: 1004.20,
      );

      // Feed steady 1003.30 hPa (dp = -0.90) every 500 ms.
      FloorDetectionUpdate? last;
      for (var ms = 0; ms <= 2500; ms += 500) {
        last = detector.addSample(hpa: 1003.30, timestamp: atMs(ms));
        expect(last.floorChanged, isFalse);
        expect(last.currentFloor, 7);
      }

      // At t = 3000 ms (full 3 s sustained), floor switches to 9.
      final triggered = detector.addSample(hpa: 1003.30, timestamp: atMs(3000));
      expect(triggered.floorChanged, isTrue);
      expect(triggered.previousFloor, 7);
      expect(triggered.currentFloor, 9);
      expect(triggered.referenceHpa, closeTo(1003.30, 1e-6));

      // Continued samples at 1003.30 hPa must not trigger repeated switches.
      for (var ms = 3500; ms <= 8000; ms += 500) {
        final followUp = detector.addSample(hpa: 1003.30, timestamp: atMs(ms));
        expect(followUp.floorChanged, isFalse);
        expect(followUp.currentFloor, 9);
      }
    });

    test('detects 9 -> 7 after sustained 3 s above +0.65 hPa and shifts reference by +0.90 hPa',
        () {
      final detector = BarometerFloorDetector(
        initialFloor: 9,
        referenceHpa: 1003.30,
      );

      for (var ms = 0; ms <= 2500; ms += 500) {
        final update = detector.addSample(hpa: 1004.20, timestamp: atMs(ms));
        expect(update.floorChanged, isFalse);
        expect(update.currentFloor, 9);
      }

      final triggered = detector.addSample(hpa: 1004.20, timestamp: atMs(3000));
      expect(triggered.floorChanged, isTrue);
      expect(triggered.previousFloor, 9);
      expect(triggered.currentFloor, 7);
      expect(triggered.referenceHpa, closeTo(1004.20, 1e-6));
    });

    test('changes lasting less than 3 seconds do not trigger floor switch', () {
      final detector = BarometerFloorDetector(
        initialFloor: 7,
        referenceHpa: 1004.20,
      );

      for (var ms = 0; ms <= 2900; ms += 100) {
        final update = detector.addSample(hpa: 1003.30, timestamp: atMs(ms));
        expect(update.floorChanged, isFalse);
        expect(update.currentFloor, 7);
      }
      expect(detector.sustainedDuration, const Duration(milliseconds: 2900));
    });

    test('resets hold duration when pressure returns within safe band', () {
      final detector = BarometerFloorDetector(
        initialFloor: 7,
        referenceHpa: 1004.20,
      );

      // Hold below -0.65 for 2.0 s.
      for (var ms = 0; ms <= 2000; ms += 500) {
        detector.addSample(hpa: 1003.30, timestamp: atMs(ms));
      }
      expect(detector.sustainedDuration, const Duration(seconds: 2));

      // Spike back up so smoothed pressure is above -0.65 -> duration must reset.
      for (var ms = 2500; ms <= 4500; ms += 500) {
        detector.addSample(hpa: 1004.20, timestamp: atMs(ms));
      }
      expect(detector.sustainedDuration, Duration.zero);

      // Drop again for 2.5 s -> must NOT trigger because timer restarted.
      for (var ms = 5000; ms <= 7500; ms += 500) {
        final update = detector.addSample(hpa: 1003.30, timestamp: atMs(ms));
        expect(update.floorChanged, isFalse);
        expect(update.currentFloor, 7);
      }
    });

    test('floor 8 synthetic pressure (dp = -0.45 hPa) never triggers floor change',
        () {
      final detector = BarometerFloorDetector(
        initialFloor: 7,
        referenceHpa: 1004.20,
      );

      // 1004.20 - 0.45 = 1003.75 hPa sustained for 12 seconds.
      for (var ms = 0; ms <= 12000; ms += 500) {
        final update = detector.addSample(hpa: 1003.75, timestamp: atMs(ms));
        expect(update.floorChanged, isFalse);
        expect(update.currentFloor, 7);
        expect(update.deltaHpa, closeTo(-0.45, 1e-6));
        expect(update.sustainedDuration, Duration.zero);
      }
    });

    test('exact ±0.65 hPa boundary follows strict PRD < -0.65 and > +0.65 operators',
        () {
      // Floor 7: dp == -0.65 must NOT trigger.
      final downBoundary = BarometerFloorDetector(
        initialFloor: 7,
        referenceHpa: 1004.20,
      );
      for (var ms = 0; ms <= 5000; ms += 500) {
        final update = downBoundary.addSample(hpa: 1003.55, timestamp: atMs(ms));
        expect(update.floorChanged, isFalse);
        expect(update.currentFloor, 7);
      }

      // Floor 9: dp == +0.65 must NOT trigger.
      final upBoundary = BarometerFloorDetector(
        initialFloor: 9,
        referenceHpa: 1003.30,
      );
      for (var ms = 0; ms <= 5000; ms += 500) {
        final update = upBoundary.addSample(hpa: 1003.95, timestamp: atMs(ms));
        expect(update.floorChanged, isFalse);
        expect(update.currentFloor, 9);
      }
    });

    test('handles invalid samples, missing reference, and stream/background gaps',
        () {
      // 1. Missing reference: never triggers floor change.
      final noRef = BarometerFloorDetector(initialFloor: 7);
      for (var ms = 0; ms <= 5000; ms += 500) {
        final update = noRef.addSample(hpa: 1003.0, timestamp: atMs(ms));
        expect(update.floorChanged, isFalse);
        expect(update.referenceHpa, isNull);
      }

      // 2. Invalid samples (NaN, Infinity, out-of-range, out-of-order timestamps).
      final detector = BarometerFloorDetector(
        initialFloor: 7,
        referenceHpa: 1004.20,
      );
      expect(
        detector.addSample(hpa: double.nan, timestamp: atMs(0)).ignoredInvalidSample,
        isTrue,
      );
      expect(
        detector
            .addSample(hpa: double.infinity, timestamp: atMs(500))
            .ignoredInvalidSample,
        isTrue,
      );
      expect(
        detector.addSample(hpa: 50.0, timestamp: atMs(1000)).ignoredInvalidSample,
        isTrue,
      );
      expect(
        detector.addSample(hpa: 1500.0, timestamp: atMs(1500)).ignoredInvalidSample,
        isTrue,
      );

      // Start holding below threshold at t = 2000 ms.
      detector.addSample(hpa: 1003.30, timestamp: atMs(2000));
      // Out-of-order earlier timestamp is ignored.
      expect(
        detector.addSample(hpa: 1003.30, timestamp: atMs(1900)).ignoredInvalidSample,
        isTrue,
      );

      // 3. Stream gap of 4 seconds (e.g., background pause) must NOT count as 3 s hold!
      final afterGap = detector.addSample(hpa: 1003.30, timestamp: atMs(6000));
      expect(afterGap.gapResetOccurred, isTrue);
      expect(afterGap.floorChanged, isFalse);
      expect(afterGap.currentFloor, 7);
      expect(afterGap.sustainedDuration, Duration.zero);

      // 4. Explicit onStreamPaused() resets timer too.
      detector.addSample(hpa: 1003.30, timestamp: atMs(7000));
      detector.addSample(hpa: 1003.30, timestamp: atMs(8000));
      expect(detector.sustainedDuration, const Duration(seconds: 2));
      detector.onStreamPaused();
      final afterResume = detector.addSample(hpa: 1003.30, timestamp: atMs(15000));
      expect(afterResume.floorChanged, isFalse);
      expect(afterResume.sustainedDuration, Duration.zero);
    });
  });

  group('Cross-floor route integration & manual floor correction', () {
    test(
        'reaching L7_LIFT1 waits for floor change without premature arrival, then barometer switch continues on L9_LIFT1 to L9_904',
        () {
      final container = ProviderContainer(
        overrides: [
          buildingDataProvider.overrideWith((ref) => building),
          calibrationStorageProvider.overrideWithValue(
            const _NoopCalibrationStorage(),
          ),
        ],
      );
      addTearDown(container.dispose);

      // Wait for buildingDataProvider to resolve.
      container.read(buildingDataProvider);

      final posNotifier = container.read(positioningProvider.notifier);
      final routeNotifier = container.read(routeSelectionProvider.notifier);

      // Establish baseline actual pressure at floor 7, anchor near Lift 1, destination Lab 904.
      posNotifier.onPressureReading(
        1004.20,
        timestamp: atMs(0),
        buildingOverride: building,
      );
      posNotifier.setPositionAnchor(
        x: 44.0,
        y: 0.0,
        floor: 7,
        corridor: building.building.corridor,
        label: 'Lift 1',
      );
      routeNotifier.setOrigin('L7_701');
      routeNotifier.setDestination('L9_904');

      // At L7_LIFT1: must wait for floor change, NOT mark arrived prematurely.
      final beforeSwitch = container.read(finderGuidanceProvider)!;
      expect(beforeSwitch.hasArrived, isFalse);
      expect(beforeSwitch.isWaitingForFloorChange, isTrue);
      expect(beforeSwitch.floorChangeInstruction, 'Naik Lift 1 ke lantai 9');
      expect(beforeSwitch.activeTransition?.from.id, 'L7_LIFT1');
      expect(beforeSwitch.activeTransition?.to.id, 'L9_LIFT1');

      // Feed 3 seconds of Floor 9 pressure (1003.30 hPa).
      for (var ms = 500; ms <= 3500; ms += 500) {
        posNotifier.onPressureReading(
          1003.30,
          timestamp: atMs(ms),
          buildingOverride: building,
        );
      }

      // Position must have moved to L9_LIFT1 (x=44.0, y=0.0, floor=9) and synced Map floor.
      final newPos = container.read(positioningProvider).position!;
      expect(newPos.floor, 9);
      expect(newPos.x, closeTo(44.0, 1e-6));
      expect(newPos.y, 0.0);
      expect(newPos.referencePressureHpa, closeTo(1003.30, 1e-6));
      expect(container.read(selectedFloorProvider), 9);

      // Finder continues seamlessly to L9_904 on Floor 9 (3.2 + 2.8 = 6.0 m from corridor at x=44.0).
      final afterSwitch = container.read(finderGuidanceProvider)!;
      expect(afterSwitch.destination.id, 'L9_904');
      expect(afterSwitch.hasArrived, isFalse);
      expect(afterSwitch.needsFloorChange, isFalse);
      expect(afterSwitch.remainingWalkDistanceM, closeTo(6.0, 1e-6));
    });

    test(
        'manual floor correction works without barometer and moves to paired route connector',
        () {
      final container = ProviderContainer(
        overrides: [
          buildingDataProvider.overrideWith((ref) => building),
          calibrationStorageProvider.overrideWithValue(
            const _NoopCalibrationStorage(),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.read(buildingDataProvider);

      final posNotifier = container.read(positioningProvider.notifier);
      final routeNotifier = container.read(routeSelectionProvider.notifier);

      // No barometer samples emitted (simulating Xiaomi without hardware barometer).
      posNotifier.setPositionAnchor(
        x: 44.0,
        y: 0.0,
        floor: 7,
        corridor: building.building.corridor,
        label: 'Lift 1',
      );
      routeNotifier.setDestination('L9_904');

      // Manual correction to floor 9.
      posNotifier.applyManualFloorChange(9, buildingOverride: building);

      final newPos = container.read(positioningProvider).position!;
      expect(newPos.floor, 9);
      expect(newPos.x, closeTo(44.0, 1e-6));
      expect(newPos.y, 0.0);
      expect(newPos.referencePressureHpa, isNull);
      expect(container.read(selectedFloorProvider), 9);

      final guidance = container.read(finderGuidanceProvider)!;
      expect(guidance.destination.id, 'L9_904');
      expect(guidance.hasArrived, isFalse);
      expect(guidance.needsFloorChange, isFalse);
    });
  });
}
