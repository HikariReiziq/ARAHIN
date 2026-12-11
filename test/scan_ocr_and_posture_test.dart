import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navbuilding/core/constants/app_tabs.dart';
import 'package:navbuilding/core/permissions/permission_service.dart';
import 'package:navbuilding/data/building_loader.dart';
import 'package:navbuilding/data/building_providers.dart';
import 'package:navbuilding/data/models/building_data.dart';
import 'package:navbuilding/main.dart';
import 'package:navbuilding/positioning/calibration_storage.dart';
import 'package:navbuilding/positioning/positioning_providers.dart';
import 'package:navbuilding/routing/routing_providers.dart';
import 'package:navbuilding/scan/phone_posture_detector.dart';
import 'package:navbuilding/scan/room_sign_parser.dart';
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

class _ControllablePermissionGateway extends PermissionGateway {
  _ControllablePermissionGateway({this.cameraStatus = PermissionStatus.granted});

  PermissionStatus cameraStatus;

  @override
  Future<PermissionStatus> status(Permission permission) async {
    if (permission == Permission.camera) return cameraStatus;
    return PermissionStatus.granted;
  }

  @override
  Future<Map<Permission, PermissionStatus>> requestAll(
    List<Permission> permissions,
  ) async {
    return {
      for (final p in permissions)
        p: p == Permission.camera ? cameraStatus : PermissionStatus.granted,
    };
  }
}

class _ControllableSensorClient extends SensorPlatformClient {
  _ControllableSensorClient();

  final accelController = StreamController<AccelerometerReading>.broadcast();

  @override
  Future<SensorAvailability> getAvailability() async {
    return const SensorAvailability(
      stepDetector: true,
      gameRotationVector: true,
      rotationVector: true,
      pressure: false, // Simulates Xiaomi without barometer
      accelerometer: true,
      magneticField: true,
    );
  }

  @override
  Stream<StepEvent> stepDetectorStream() => const Stream.empty();

  @override
  Stream<GameRotationReading> gameRotationVectorStream() => const Stream.empty();

  @override
  Stream<RotationReading> rotationVectorStream() => const Stream.empty();

  @override
  Stream<PressureReading> pressureStream() => const Stream.empty();

  @override
  Stream<AccelerometerReading> accelerometerStream() => accelController.stream;

  @override
  Stream<MagneticFieldReading> magneticFieldStream() => const Stream.empty();

  Future<void> dispose() => accelController.close();
}

class _MockCameraSession implements ScanCameraSession {
  _MockCameraSession(this.adapter);

  final _MockScanAdapter adapter;
  bool disposed = false;

  @override
  Widget buildPreview() => const ColoredBox(color: Colors.black54);

  @override
  Future<String> capturePhotoPath() async {
    adapter.captureCalls++;
    return '/tmp/mock_capture.jpg';
  }

  @override
  Future<void> dispose() async {
    if (!disposed) {
      disposed = true;
      adapter.activeCameras--;
    }
  }
}

class _MockRecognizer implements OcrTextRecognizer {
  _MockRecognizer(this.adapter);

  final _MockScanAdapter adapter;
  bool closed = false;

  @override
  Future<String> recognizeTextFromFile(String filePath) async {
    return adapter.nextOcrText;
  }

  @override
  Future<void> close() async {
    if (!closed) {
      closed = true;
      adapter.closedRecognizers++;
    }
  }
}

class _MockScanAdapter extends ScanHardwareAdapter {
  _MockScanAdapter({this.nextOcrText = '', this.openError});

  String nextOcrText;
  Object? openError;
  int openCalls = 0;
  int activeCameras = 0;
  int captureCalls = 0;
  int deletedFiles = 0;
  int closedRecognizers = 0;

  @override
  Future<ScanCameraSession> openBackCamera() async {
    openCalls++;
    if (openError != null) {
      throw openError!;
    }
    activeCameras++;
    return _MockCameraSession(this);
  }

  @override
  OcrTextRecognizer createRecognizer() => _MockRecognizer(this);

  @override
  Future<void> deleteTempFile(String path) async {
    deletedFiles++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late BuildingData building;
  final t0 = DateTime.utc(2026, 12, 8, 12, 0, 0);
  DateTime atMs(int ms) => t0.add(Duration(milliseconds: ms));

  setUpAll(() async {
    building = await const BuildingLoader().load();
  });

  group('RoomSignParser OCR matching rules', () {
    test('recognizes all valid room numbers 701-705, 902, 904 with node floors',
        () {
      final expected = {
        '701': ('L7_701', 7),
        '702': ('L7_702', 7),
        '703': ('L7_703', 7),
        '704': ('L7_704', 7),
        '705': ('L7_705', 7),
        '902': ('L9_902', 9),
        '904': ('L9_904', 9),
      };

      for (final entry in expected.entries) {
        final result = RoomSignParser.parse(
          rawText: 'Ruang ${entry.key} Tower 2',
          building: building,
          activeFloor: 7,
        );
        expect(result.isSingleMatch, isTrue);
        expect(result.candidates.single.id, entry.value.$1);
        expect(result.candidates.single.floor, entry.value.$2);
      }
    });

    test('maps TOILET case-insensitively to active floor 7 or 9', () {
      final onFloor7 = RoomSignParser.parse(
        rawText: 'toilet pria',
        building: building,
        activeFloor: 7,
      );
      expect(onFloor7.isSingleMatch, isTrue);
      expect(onFloor7.candidates.single.id, 'L7_WC');
      expect(onFloor7.candidates.single.floor, 7);

      final onFloor9 = RoomSignParser.parse(
        rawText: 'TOILET',
        building: building,
        activeFloor: 9,
      );
      expect(onFloor9.isSingleMatch, isTrue);
      expect(onFloor9.candidates.single.id, 'L9_WC');
      expect(onFloor9.candidates.single.floor, 9);
    });

    test('rejects invalid numbers and digits inside longer numbers', () {
      for (final text in [
        '1701',
        '7010',
        '9045',
        '0703',
        '706',
        '901',
        '903',
        '801',
        'Ruang Rapat',
      ]) {
        final result = RoomSignParser.parse(
          rawText: text,
          building: building,
          activeFloor: 7,
        );
        expect(result.isEmpty, isTrue, reason: 'Should not match "$text"');
      }
    });

    test('deduplicates repeated matches and flags ambiguous multi-place results',
        () {
      final duplicate = RoomSignParser.parse(
        rawText: '701\nKelas 701\n701',
        building: building,
        activeFloor: 7,
      );
      expect(duplicate.isSingleMatch, isTrue);
      expect(duplicate.candidates.single.id, 'L7_701');

      final ambiguous = RoomSignParser.parse(
        rawText: 'Kelas 701 dan 704 serta TOILET',
        building: building,
        activeFloor: 7,
      );
      expect(ambiguous.isAmbiguous, isTrue);
      expect(
        ambiguous.candidates.map((n) => n.id).toList(),
        ['L7_701', 'L7_704', 'L7_WC'],
      );
    });
  });

  group('PhonePostureDetector hysteresis, 1s hold, and jitter rejection', () {
    test('transitions flat -> upright only after 1 full second and never repeats',
        () {
      final detector = PhonePostureDetector(initialPosture: PhonePosture.flat);

      // Upright: x=0, y=9.81, z=0 (tilt = 90°).
      for (var ms = 0; ms <= 900; ms += 100) {
        final u = detector.addSample(x: 0, y: 9.81, z: 0, timestamp: atMs(ms));
        expect(u.transition, PostureTransition.none);
      }

      // At 1000 ms -> emits toUpright once.
      final trigger =
          detector.addSample(x: 0, y: 9.81, z: 0, timestamp: atMs(1000));
      expect(trigger.transition, PostureTransition.toUpright);
      expect(trigger.posture, PhonePosture.upright);

      // Subsequent upright readings do not re-trigger.
      for (var ms = 1100; ms <= 2500; ms += 100) {
        final u = detector.addSample(x: 0, y: 9.81, z: 0, timestamp: atMs(ms));
        expect(u.transition, PostureTransition.none);
      }
    });

    test('hysteresis prevents jitter around 55° from bouncing or resetting', () {
      final detector = PhonePostureDetector(initialPosture: PhonePosture.flat);

      // 55° is below uprightEnterDeg (60°) -> must NOT start upright hold.
      for (var ms = 0; ms <= 1500; ms += 100) {
        final u = detector.addSample(
          x: 0,
          y: 8.03,
          z: 5.63, // atan2(8.03, 5.63) ≈ 55°
          timestamp: atMs(ms),
        );
        expect(u.transition, PostureTransition.none);
        expect(u.sustainedDuration, Duration.zero);
      }
    });

    test('transitions upright -> flat after 1 second when flattened', () {
      final detector =
          PhonePostureDetector(initialPosture: PhonePosture.upright);

      // Flat: x=0, y=0, z=9.81 (tilt = 0°).
      for (var ms = 0; ms <= 900; ms += 100) {
        final u = detector.addSample(x: 0, y: 0, z: 9.81, timestamp: atMs(ms));
        expect(u.transition, PostureTransition.none);
      }

      final trigger =
          detector.addSample(x: 0, y: 0, z: 9.81, timestamp: atMs(1000));
      expect(trigger.transition, PostureTransition.toFlat);
      expect(trigger.posture, PhonePosture.flat);
    });
  });

  group('ScanScreen widget integration: confirmation, lifecycle, permissions, orientation',
      () {
    testWidgets(
        'camera stays inactive on Map, opens on Scan, requires confirmation before anchoring, preserves destination, and cleans up on exit',
        (WidgetTester tester) async {
      final adapter = _MockScanAdapter(nextOcrText: 'LAB 904');
      final sensorClient = _ControllableSensorClient();
      addTearDown(sensorClient.dispose);

      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            buildingDataProvider.overrideWith((ref) => building),
            calibrationStorageProvider
                .overrideWithValue(const _NoopCalibrationStorage()),
            permissionGatewayProvider
                .overrideWithValue(_ControllablePermissionGateway()),
            sensorClientProvider.overrideWithValue(sensorClient),
            mapTileProviderProvider.overrideWithValue(FakeTileProvider()),
            scanHardwareAdapterProvider.overrideWithValue(adapter),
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

      // IndexedStack safety: camera must NOT open while on Map tab.
      expect(adapter.openCalls, 0);
      expect(adapter.activeCameras, 0);

      // Set an active destination before scanning.
      container.read(routeSelectionProvider.notifier).setDestination('L9_902');

      // Open Scan tab manually.
      await tester.tap(find.text('Scan'));
      await tester.pumpAndSettle();
      expect(adapter.openCalls, 1);
      expect(adapter.activeCameras, 1);

      // Take photo -> shows confirmation, position must NOT change yet!
      await tester.tap(find.text('Ambil Foto'));
      await tester.pumpAndSettle();
      expect(find.text('Konfirmasi Posisi Papan Ruangan'), findsOneWidget);
      expect(find.text('Lab 904'), findsOneWidget);
      expect(container.read(positioningProvider).position, isNull);
      expect(adapter.deletedFiles, 1);

      // Cancel -> position still null.
      await tester.tap(find.text('Scan Ulang / Batal'));
      await tester.pumpAndSettle();
      expect(container.read(positioningProvider).position, isNull);

      // Take photo again & confirm -> position anchored at L9_904 (x=40.8, y=0, floor=9),
      // destination L9_902 preserved, even without barometer!
      await tester.tap(find.text('Ambil Foto'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Konfirmasi Posisi'));
      await tester.pumpAndSettle();

      final anchored = container.read(positioningProvider).position!;
      expect(anchored.floor, 9);
      expect(anchored.x, closeTo(40.8, 1e-6));
      expect(anchored.y, 0.0);
      expect(anchored.referencePressureHpa, isNull);
      expect(container.read(selectedFloorProvider), 9);
      expect(container.read(routeSelectionProvider).destinationId, 'L9_902');

      // Leave Scan tab -> camera & recognizer must be released.
      await tester.tap(find.text('Peta'));
      await tester.pumpAndSettle();
      expect(adapter.activeCameras, 0);
      expect(adapter.closedRecognizers, greaterThanOrEqualTo(1));
    });

    testWidgets(
        'manual Scan tab stays open when phone is flat, whereas Finder-opened Scan auto-returns to Finder when flat for 1s',
        (WidgetTester tester) async {
      final adapter = _MockScanAdapter();
      final sensorClient = _ControllableSensorClient();
      addTearDown(sensorClient.dispose);

      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            buildingDataProvider.overrideWith((ref) => building),
            calibrationStorageProvider
                .overrideWithValue(const _NoopCalibrationStorage()),
            permissionGatewayProvider
                .overrideWithValue(_ControllablePermissionGateway()),
            sensorClientProvider.overrideWithValue(sensorClient),
            mapTileProviderProvider.overrideWithValue(FakeTileProvider()),
            scanHardwareAdapterProvider.overrideWithValue(adapter),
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

      // 1. Open Scan manually via bottom tab and emit 1.5s of flat readings.
      await tester.tap(find.text('Scan'));
      await tester.pumpAndSettle();
      for (var ms = 0; ms <= 1500; ms += 250) {
        sensorClient.accelController.add(
          AccelerometerReading(
            timestampNs: (1000000 + ms) * 1000000,
            x: 0,
            y: 0,
            z: 9.81,
            magnitude: 9.81,
          ),
        );
      }
      await tester.pumpAndSettle();
      // Manual Scan must NOT auto-close!
      expect(container.read(selectedTabProvider), AppTab.scan);

      // 2. Switch to Finder, tilt upright for 1s -> auto-opens Scan.
      await tester.tap(find.text('Finder'));
      await tester.pumpAndSettle();
      for (var ms = 0; ms <= 1100; ms += 250) {
        sensorClient.accelController.add(
          AccelerometerReading(
            timestampNs: (2000000 + ms) * 1000000,
            x: 0,
            y: 9.81,
            z: 0,
            magnitude: 9.81,
          ),
        );
      }
      await tester.pumpAndSettle();
      expect(container.read(selectedTabProvider), AppTab.scan);
      expect(container.read(scanLaunchSourceProvider), ScanLaunchSource.finderAuto);

      // 3. Flatten phone for 1s -> Finder-opened Scan auto-returns to Finder!
      for (var ms = 0; ms <= 1100; ms += 250) {
        sensorClient.accelController.add(
          AccelerometerReading(
            timestampNs: (3000000 + ms) * 1000000,
            x: 0,
            y: 0,
            z: 9.81,
            magnitude: 9.81,
          ),
        );
      }
      await tester.pumpAndSettle();
      expect(container.read(selectedTabProvider), AppTab.finder);
    });

    testWidgets('shows permission denied and camera error states cleanly',
        (WidgetTester tester) async {
      final adapter = _MockScanAdapter(
        openError: const CameraUnavailableException('Kamera tidak tersedia'),
      );
      final gateway = _ControllablePermissionGateway(
        cameraStatus: PermissionStatus.denied,
      );
      final sensorClient = _ControllableSensorClient();
      addTearDown(sensorClient.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            buildingDataProvider.overrideWith((ref) => building),
            calibrationStorageProvider
                .overrideWithValue(const _NoopCalibrationStorage()),
            permissionGatewayProvider.overrideWithValue(gateway),
            sensorClientProvider.overrideWithValue(sensorClient),
            mapTileProviderProvider.overrideWithValue(FakeTileProvider()),
            scanHardwareAdapterProvider.overrideWithValue(adapter),
          ],
          child: const NavBuildingApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Scan'));
      await tester.pumpAndSettle();
      expect(find.text('Izin kamera dibutuhkan'), findsOneWidget);
      expect(adapter.openCalls, 0);

      // Grant permission -> camera adapter throws unavailable error -> shows retry UI.
      gateway.cameraStatus = PermissionStatus.granted;
      await tester.tap(find.text('Minta Izin Kamera'));
      await tester.pumpAndSettle();
      expect(find.text('Kamera tidak dapat dibuka'), findsOneWidget);
      expect(find.text('Coba Lagi'), findsOneWidget);
    });
  });
}
