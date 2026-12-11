import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navbuilding/core/constants/app_tabs.dart';
import 'package:navbuilding/core/device/screen_wake_service.dart';
import 'package:navbuilding/core/permissions/permission_service.dart';
import 'package:navbuilding/core/theme/app_theme.dart';
import 'package:navbuilding/data/building_loader.dart';
import 'package:navbuilding/data/building_providers.dart';
import 'package:navbuilding/data/models/building_data.dart';
import 'package:navbuilding/main.dart';
import 'package:navbuilding/positioning/calibration_storage.dart';
import 'package:navbuilding/positioning/onboarding_storage.dart';
import 'package:navbuilding/positioning/positioning_providers.dart';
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

class _InMemoryOnboardingStorage extends OnboardingStorage {
  _InMemoryOnboardingStorage({this.completed = false});

  bool completed;

  @override
  Future<bool> isCompleted() async => completed;

  @override
  Future<void> markCompleted() async {
    completed = true;
  }

  @override
  Future<void> reset() async {
    completed = false;
  }
}

class _FixedCalibrationStorage extends CalibrationStorage {
  _FixedCalibrationStorage(this.stored);

  final StoredCalibration stored;
  bool saveCalled = false;

  @override
  Future<StoredCalibration> load() async => stored;

  @override
  Future<void> saveStepLength(double stepLengthM) async {
    saveCalled = true;
  }

  @override
  Future<void> saveHeadingOffset(double offsetDeg) async {
    saveCalled = true;
  }

  @override
  Future<void> clear() async {}
}

class _RecordingScreenWakeClient extends ScreenWakeClient {
  final List<bool> calls = <bool>[];

  @override
  Future<void> setKeepScreenOn(bool enabled) async {
    calls.add(enabled);
  }
}

class _FakePermissionGateway extends PermissionGateway {
  const _FakePermissionGateway({
    this.activity = PermissionStatus.granted,
  });

  final PermissionStatus activity;

  @override
  Future<PermissionStatus> status(Permission permission) async {
    if (permission == Permission.camera) return PermissionStatus.granted;
    return activity;
  }

  @override
  Future<Map<Permission, PermissionStatus>> requestAll(
    List<Permission> permissions,
  ) async =>
      {
        for (final p in permissions)
          p: p == Permission.camera ? PermissionStatus.granted : activity,
      };
}

class _ConfigurableSensorClient extends SensorPlatformClient {
  const _ConfigurableSensorClient(this.availability);

  final SensorAvailability availability;

  @override
  Future<SensorAvailability> getAvailability() async => availability;

  @override
  Stream<StepEvent> stepDetectorStream() => const Stream.empty();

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
}

class _FakeScanAdapter extends ScanHardwareAdapter {
  const _FakeScanAdapter();

  @override
  Future<ScanCameraSession> openBackCamera() =>
      throw const CameraUnavailableException('unused');

  @override
  OcrTextRecognizer createRecognizer() => throw UnimplementedError();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late BuildingData building;

  setUpAll(() async {
    building = await const BuildingLoader().load();
  });

  testWidgets(
      'first-run onboarding shows, can be skipped, persists completion, and preserves saved calibration',
      (WidgetTester tester) async {
    final onboardingStorage = _InMemoryOnboardingStorage(completed: false);
    final calibrationStorage = _FixedCalibrationStorage(
      const StoredCalibration(stepLengthM: 0.72, headingOffsetDeg: 15.0),
    );
    final wakeClient = _RecordingScreenWakeClient();

    late ProviderContainer container;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          buildingDataProvider.overrideWith((ref) => building),
          onboardingStorageProvider.overrideWithValue(onboardingStorage),
          calibrationStorageProvider.overrideWithValue(calibrationStorage),
          screenWakeClientProvider.overrideWithValue(wakeClient),
          permissionGatewayProvider
              .overrideWithValue(const _FakePermissionGateway()),
          sensorClientProvider.overrideWithValue(
            const _ConfigurableSensorClient(
              SensorAvailability.allUnavailable(),
            ),
          ),
          mapTileProviderProvider.overrideWithValue(FakeTileProvider()),
          scanHardwareAdapterProvider
              .overrideWithValue(const _FakeScanAdapter()),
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

    // Onboarding appears on first launch.
    expect(find.text('Panduan Awal NavBuilding (1/3)'), findsOneWidget);
    expect(onboardingStorage.completed, isFalse);

    // Skip onboarding.
    await tester.tap(find.text('Lewati'));
    await tester.pumpAndSettle();

    expect(find.text('Panduan Awal NavBuilding (1/3)'), findsNothing);
    expect(onboardingStorage.completed, isTrue);

    // Saved valid calibration (both step length and heading offset) must be
    // preserved across reload without being overwritten by skipping onboarding.
    final posState = container.read(positioningProvider);
    expect(posState.stepLengthM, closeTo(0.72, 1e-6));
    expect(posState.headingOffsetDeg, closeTo(15.0, 1e-6));
    expect(posState.hasStepCalibration, isTrue);
    expect(posState.hasHeadingCalibration, isTrue);
    expect(calibrationStorage.saveCalled, isFalse);
  });

  testWidgets(
      'screen wake activates only during active foreground navigation and releases on stop/background',
      (WidgetTester tester) async {
    final wakeClient = _RecordingScreenWakeClient();
    final onboardingStorage = _InMemoryOnboardingStorage(completed: true);

    late ProviderContainer container;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          buildingDataProvider.overrideWith((ref) => building),
          onboardingStorageProvider.overrideWithValue(onboardingStorage),
          calibrationStorageProvider.overrideWithValue(
            _FixedCalibrationStorage(const StoredCalibration()),
          ),
          screenWakeClientProvider.overrideWithValue(wakeClient),
          permissionGatewayProvider
              .overrideWithValue(const _FakePermissionGateway()),
          sensorClientProvider.overrideWithValue(
            const _ConfigurableSensorClient(
              SensorAvailability(
                stepDetector: true,
                gameRotationVector: true,
                rotationVector: true,
                pressure: false,
                accelerometer: true,
                magneticField: true,
              ),
            ),
          ),
          mapTileProviderProvider.overrideWithValue(FakeTileProvider()),
          scanHardwareAdapterProvider
              .overrideWithValue(const _FakeScanAdapter()),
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

    // Passive Map route preview must NOT activate keep-screen-on.
    container.read(routeSelectionProvider.notifier).setOrigin('L7_701');
    container.read(routeSelectionProvider.notifier).setDestination('L7_703');
    await tester.pumpAndSettle();
    expect(container.read(keepScreenOnActiveProvider), isFalse);

    // Anchor position and switch to Finder -> active navigation turns wake ON.
    container.read(positioningProvider.notifier).setPositionAnchor(
          x: 11.2,
          y: 0.0,
          floor: 7,
          corridor: building.building.corridor,
        );
    container.read(selectedTabProvider.notifier).select(AppTab.finder);
    await tester.pumpAndSettle();
    expect(container.read(keepScreenOnActiveProvider), isTrue);
    expect(wakeClient.calls.last, isTrue);

    // Backgrounding app releases keep-screen-on.
    container.read(isAppResumedProvider.notifier).setResumed(false);
    await tester.pumpAndSettle();
    expect(container.read(keepScreenOnActiveProvider), isFalse);
    expect(wakeClient.calls.last, isFalse);

    // Resuming re-enables keep-screen-on; stopping navigation releases it.
    container.read(isAppResumedProvider.notifier).setResumed(true);
    await tester.pumpAndSettle();
    expect(container.read(keepScreenOnActiveProvider), isTrue);

    container.read(routeSelectionProvider.notifier).clear();
    await tester.pumpAndSettle();
    expect(container.read(keepScreenOnActiveProvider), isFalse);
    expect(wakeClient.calls.last, isFalse);
  });

  testWidgets(
      'dark mode renders cleanly and Finder reports unavailable sensors honestly while keeping manual controls usable',
      (WidgetTester tester) async {
    final onboardingStorage = _InMemoryOnboardingStorage(completed: true);
    late ProviderContainer container;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          buildingDataProvider.overrideWith((ref) => building),
          onboardingStorageProvider.overrideWithValue(onboardingStorage),
          calibrationStorageProvider.overrideWithValue(
            _FixedCalibrationStorage(const StoredCalibration()),
          ),
          screenWakeClientProvider
              .overrideWithValue(_RecordingScreenWakeClient()),
          permissionGatewayProvider.overrideWithValue(
            const _FakePermissionGateway(activity: PermissionStatus.denied),
          ),
          sensorClientProvider.overrideWithValue(
            const _ConfigurableSensorClient(
              SensorAvailability.allUnavailable(),
            ),
          ),
          mapTileProviderProvider.overrideWithValue(FakeTileProvider()),
          scanHardwareAdapterProvider
              .overrideWithValue(const _FakeScanAdapter()),
        ],
        child: Builder(
          builder: (context) {
            container = ProviderScope.containerOf(context);
            return MaterialApp(
              theme: AppTheme.light(),
              darkTheme: AppTheme.dark(),
              themeMode: ThemeMode.dark,
              home: const AppShell(),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Anchor position + destination and open Finder in dark mode with all sensors unavailable.
    container.read(positioningProvider.notifier).setPositionAnchor(
          x: 11.2,
          y: 0.0,
          floor: 7,
          corridor: building.building.corridor,
        );
    container.read(routeSelectionProvider.notifier).setDestination('L9_904');
    container.read(selectedTabProvider.notifier).select(AppTab.finder);
    await tester.pumpAndSettle();

    expect(find.textContaining('Step detector tidak tersedia'), findsOneWidget);
    expect(find.textContaining('Sensor arah'), findsAtLeastNWidgets(1));
    expect(find.text('Sensor arah tidak tersedia'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('Koreksi Lantai Manual'), 200);
    await tester.pumpAndSettle();
    expect(find.textContaining('Barometer tidak tersedia'), findsOneWidget);
    expect(find.text('Koreksi Lantai Manual'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('Buka Scan'), 200);
    await tester.pumpAndSettle();
    expect(find.text('Buka Scan'), findsOneWidget);
  });
}
