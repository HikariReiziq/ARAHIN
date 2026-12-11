import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:navbuilding/core/permissions/permission_service.dart';
import 'package:navbuilding/data/building_loader.dart';
import 'package:navbuilding/data/building_providers.dart';
import 'package:navbuilding/data/models/building_data.dart';
import 'package:navbuilding/main.dart';
import 'package:navbuilding/sensors/models/sensor_readings.dart';
import 'package:navbuilding/sensors/sensor_platform_client.dart';
import 'package:navbuilding/sensors/sensor_providers.dart';
import 'package:navbuilding/ui/screens/map_screen.dart';
import 'package:permission_handler/permission_handler.dart';

import 'support/fake_tile_provider.dart';

class _ConfigurablePermissionGateway extends PermissionGateway {
  _ConfigurablePermissionGateway({
    this.activityStatus = PermissionStatus.granted,
  });

  PermissionStatus activityStatus;

  @override
  Future<PermissionStatus> status(Permission permission) async {
    if (permission == Permission.activityRecognition) return activityStatus;
    return PermissionStatus.granted;
  }

  @override
  Future<Map<Permission, PermissionStatus>> requestAll(
    List<Permission> permissions,
  ) async {
    return {
      for (final p in permissions)
        p: p == Permission.activityRecognition
            ? activityStatus
            : PermissionStatus.granted,
    };
  }
}

class _TestSensorClient extends SensorPlatformClient {
  _TestSensorClient({
    required this.availability,
  });

  final SensorAvailability availability;
  int activeListeners = 0;

  final stepController = StreamController<StepEvent>.broadcast();
  final gameRotController = StreamController<GameRotationReading>.broadcast();
  final rotVecController = StreamController<RotationReading>.broadcast();
  final pressureController = StreamController<PressureReading>.broadcast();
  final accelController = StreamController<AccelerometerReading>.broadcast();
  final magController = StreamController<MagneticFieldReading>.broadcast();

  Stream<T> _tracked<T>(StreamController<T> controller) {
    late StreamSubscription<T> sub;
    late StreamController<T> proxy;
    proxy = StreamController<T>(
      onListen: () {
        activeListeners++;
        sub = controller.stream.listen(
          proxy.add,
          onError: proxy.addError,
        );
      },
      onCancel: () async {
        activeListeners--;
        await sub.cancel();
      },
    );
    return proxy.stream;
  }

  @override
  Future<SensorAvailability> getAvailability() async => availability;

  @override
  Stream<StepEvent> stepDetectorStream() => _tracked(stepController);

  @override
  Stream<GameRotationReading> gameRotationVectorStream() =>
      _tracked(gameRotController);

  @override
  Stream<RotationReading> rotationVectorStream() => _tracked(rotVecController);

  @override
  Stream<PressureReading> pressureStream() => _tracked(pressureController);

  @override
  Stream<AccelerometerReading> accelerometerStream() =>
      _tracked(accelController);

  @override
  Stream<MagneticFieldReading> magneticFieldStream() => _tracked(magController);

  Future<void> dispose() async {
    await Future.wait([
      stepController.close(),
      gameRotController.close(),
      rotVecController.close(),
      pressureController.close(),
      accelController.close(),
      magController.close(),
    ]);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late BuildingData buildingData;
  setUpAll(() async {
    buildingData = await const BuildingLoader().load();
  });

  test('Sensor models parse maps and detect magnetic disturbance outside 25-65 uT',
      () {
    final normalLow = MagneticFieldReading.fromMap({
      'timestampNs': 1,
      'x': 25.0,
      'y': 0.0,
      'z': 0.0,
      'magnitudeUt': 25.0,
      'accuracy': 3,
    });
    final normalHigh = MagneticFieldReading.fromMap({
      'timestampNs': 2,
      'x': 65.0,
      'y': 0.0,
      'z': 0.0,
      'magnitudeUt': 65.0,
      'accuracy': 3,
    });
    final disturbedLow = MagneticFieldReading.fromMap({
      'timestampNs': 3,
      'x': 24.9,
      'y': 0.0,
      'z': 0.0,
      'magnitudeUt': 24.9,
      'accuracy': 2,
    });
    final disturbedHigh = MagneticFieldReading.fromMap({
      'timestampNs': 4,
      'x': 80.0,
      'y': 0.0,
      'z': 0.0,
      'magnitudeUt': 80.0,
      'accuracy': 1,
    });

    expect(normalLow.isDisturbed, isFalse);
    expect(normalHigh.isDisturbed, isFalse);
    expect(disturbedLow.isDisturbed, isTrue);
    expect(disturbedHigh.isDisturbed, isTrue);
  });

  testWidgets(
      'DebugScreen shows live values, step counter, availability, magnet warning, and cancels listeners when leaving tab',
      (WidgetTester tester) async {
    final client = _TestSensorClient(
      availability: const SensorAvailability(
        stepDetector: true,
        gameRotationVector: true,
        rotationVector: true,
        pressure: false,
        accelerometer: true,
        magneticField: true,
      ),
    );
    addTearDown(client.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          permissionGatewayProvider.overrideWithValue(
            _ConfigurablePermissionGateway(),
          ),
          sensorClientProvider.overrideWithValue(client),
          buildingDataProvider.overrideWith((ref) => buildingData),
          mapTileProviderProvider.overrideWithValue(FakeTileProvider()),
        ],
        child: const NavBuildingApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Starts on Peta tab: no sensor listeners should be active.
    expect(client.activeListeners, 0);

    // Switch to Debug tab: all 6 sensor streams subscribe.
    await tester.tap(find.text('Debug'));
    await tester.pumpAndSettle();
    expect(client.activeListeners, 6);

    expect(find.text('Tersedia'), findsNWidgets(5));
    expect(find.text('Tidak tersedia'), findsOneWidget);

    // Emit live sensor readings.
    client.stepController.add(const StepEvent(timestampNs: 100, value: 1.0));
    client.stepController.add(const StepEvent(timestampNs: 200, value: 1.0));
    client.gameRotController.add(
      const GameRotationReading(
        timestampNs: 300,
        yawDeg: 92.5,
        pitchDeg: -1.2,
        rollDeg: 0.4,
      ),
    );
    client.rotVecController.add(
      const RotationReading(timestampNs: 400, azimuthDeg: 185.0, accuracy: 3),
    );
    client.accelController.add(
      const AccelerometerReading(
        timestampNs: 500,
        x: 0.1,
        y: 0.2,
        z: 9.81,
        magnitude: 9.81,
      ),
    );
    client.magController.add(
      const MagneticFieldReading(
        timestampNs: 600,
        x: 20.0,
        y: 30.0,
        z: 20.0,
        magnitudeUt: 41.2,
        accuracy: 3,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Langkah terhitung: 2'), findsOneWidget);
    expect(find.textContaining('Yaw: 92.5°'), findsOneWidget);
    expect(find.textContaining('Azimuth: 185.0°'), findsOneWidget);
    expect(find.textContaining('Magnitudo: 9.81 m/s²'), findsOneWidget);
    expect(find.text('Medan Magnet Normal'), findsOneWidget);

    // Magnetic disturbance > 65 uT triggers warning.
    client.magController.add(
      const MagneticFieldReading(
        timestampNs: 700,
        x: 70.0,
        y: 30.0,
        z: 20.0,
        magnitudeUt: 78.7,
        accuracy: 1,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Gangguan Medan Magnet Terdeteksi'), findsOneWidget);

    // Reset step counter.
    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    expect(find.text('Langkah terhitung: 0'), findsOneWidget);

    // Switch back to Peta tab: all sensor listeners must cancel.
    await tester.tap(find.text('Peta'));
    await tester.pumpAndSettle();
    expect(client.activeListeners, 0);
  });

  testWidgets(
      'Step detector waits for ACTIVITY_RECOGNITION permission before subscribing',
      (WidgetTester tester) async {
    final client = _TestSensorClient(
      availability: const SensorAvailability(
        stepDetector: true,
        gameRotationVector: true,
        rotationVector: true,
        pressure: true,
        accelerometer: true,
        magneticField: true,
      ),
    );
    addTearDown(client.dispose);

    final gateway = _ConfigurablePermissionGateway(
      activityStatus: PermissionStatus.denied,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          permissionGatewayProvider.overrideWithValue(gateway),
          sensorClientProvider.overrideWithValue(client),
          buildingDataProvider.overrideWith((ref) => buildingData),
          mapTileProviderProvider.overrideWithValue(FakeTileProvider()),
        ],
        child: const NavBuildingApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Debug'));
    await tester.pumpAndSettle();

    expect(
      find.text('Menunggu izin ACTIVITY_RECOGNITION agar penghitung langkah aktif.'),
      findsOneWidget,
    );
    // Only 5 hardware streams active because step detector waits for permission.
    expect(client.activeListeners, 5);

    // Grant permission and tap Minta Izin Android.
    gateway.activityStatus = PermissionStatus.granted;
    await tester.tap(find.text('Minta Izin Android'));
    await tester.pumpAndSettle();

    expect(client.activeListeners, 6);
  });
}
