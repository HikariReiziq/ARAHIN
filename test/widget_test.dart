import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navbuilding/core/permissions/permission_service.dart';
import 'package:navbuilding/main.dart';
import 'package:navbuilding/scan/scan_providers.dart';
import 'package:navbuilding/scan/scan_service.dart';
import 'package:navbuilding/sensors/models/sensor_readings.dart';
import 'package:navbuilding/sensors/sensor_platform_client.dart';
import 'package:navbuilding/sensors/sensor_providers.dart';
import 'package:navbuilding/ui/screens/map_screen.dart';
import 'package:permission_handler/permission_handler.dart';

import 'support/fake_tile_provider.dart';

class _FakePermissionGateway extends PermissionGateway {
  const _FakePermissionGateway();

  @override
  Future<PermissionStatus> status(Permission permission) async {
    return PermissionStatus.granted;
  }

  @override
  Future<Map<Permission, PermissionStatus>> requestAll(
    List<Permission> permissions,
  ) async {
    return {
      for (final permission in permissions)
        permission: PermissionStatus.granted,
    };
  }
}

class _FakeSensorClient extends SensorPlatformClient {
  const _FakeSensorClient();

  @override
  Future<SensorAvailability> getAvailability() async {
    return const SensorAvailability(
      stepDetector: true,
      gameRotationVector: true,
      rotationVector: true,
      pressure: true,
      accelerometer: true,
      magneticField: true,
    );
  }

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

class _FakeCameraSession implements ScanCameraSession {
  @override
  Widget buildPreview() => const ColoredBox(color: Colors.black);

  @override
  Future<String> capturePhotoPath() async => '/tmp/fake.jpg';

  @override
  Future<void> dispose() async {}
}

class _FakeOcrRecognizer implements OcrTextRecognizer {
  @override
  Future<String> recognizeTextFromFile(String filePath) async => '';

  @override
  Future<void> close() async {}
}

class _FakeScanAdapter extends ScanHardwareAdapter {
  const _FakeScanAdapter();

  @override
  Future<ScanCameraSession> openBackCamera() async => _FakeCameraSession();

  @override
  OcrTextRecognizer createRecognizer() => _FakeOcrRecognizer();

  @override
  Future<void> deleteTempFile(String path) async {}
}

void main() {
  testWidgets('Navigates across 5 screens and loads building & permissions', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          permissionGatewayProvider.overrideWithValue(
            const _FakePermissionGateway(),
          ),
          sensorClientProvider.overrideWithValue(const _FakeSensorClient()),
          mapTileProviderProvider.overrideWithValue(FakeTileProvider()),
          scanHardwareAdapterProvider.overrideWithValue(const _FakeScanAdapter()),
        ],
        child: const NavBuildingApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Tower 2 ITS'), findsOneWidget);
    expect(find.text('Lt. 7'), findsOneWidget);
    expect(find.text('Lt. 9'), findsOneWidget);
    expect(find.text('© OpenStreetMap contributors'), findsOneWidget);

    Future<void> choosePlace(String selector, String place) async {
      await tester.tap(find.text(selector));
      await tester.pumpAndSettle();
      final option = find.widgetWithText(ListTile, place);
      await tester.scrollUntilVisible(option, 180);
        await tester.pumpAndSettle();
      await Scrollable.ensureVisible(tester.element(option), alignment: 0.5);
        await tester.pumpAndSettle();
      await tester.tap(option);
      await tester.pumpAndSettle();
    }

    await choosePlace('Pilih asal...', 'Kelas 701');
    await choosePlace('Pilih tujuan...', 'Kelas 703');
    expect(find.text('Jarak jalan: 35.2 m'), findsOneWidget);
    expect(
      tester.widget<PolylineLayer>(find.byType(PolylineLayer)).polylines,
      hasLength(2),
    );

    await choosePlace('Lt. 7 • Kelas 703', 'Toilet Lt. 7');
    expect(find.text('Jarak jalan: 38.4 m'), findsOneWidget);

    await choosePlace('Lt. 7 • Toilet Lt. 7', 'Lab 904');
    expect(find.textContaining('Jalan 47.2 m • Lewat Lift 1'), findsOneWidget);
    await tester.tap(find.text('Lihat Lt. 9'));
    await tester.pumpAndSettle();
    expect(find.text('904'), findsOneWidget);
    expect(find.text('701'), findsNothing);
    expect(
      tester.widget<PolylineLayer>(find.byType(PolylineLayer)).polylines,
      hasLength(2),
    );

    await tester.tap(find.byTooltip('Tukar asal & tujuan'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Lt. 9 → Lt. 7'), findsOneWidget);
    await tester.tap(find.byTooltip('Hapus rute'));
    await tester.pumpAndSettle();
    expect(find.text('Pilih asal...'), findsOneWidget);
    expect(find.byType(PolylineLayer), findsNothing);

    await tester.tap(find.text('Finder'));
    await tester.pumpAndSettle();
    expect(find.text('Posisi & tujuan belum diatur'), findsOneWidget);

    await tester.tap(find.text('Scan'));
    await tester.pumpAndSettle();
    expect(find.text('Ambil Foto'), findsOneWidget);

    await tester.tap(find.text('Asisten'));
    await tester.pumpAndSettle();
    expect(find.text('Asisten Navigasi'), findsOneWidget);

    await tester.tap(find.text('Debug'));
    await tester.pumpAndSettle();
    expect(find.text('Debug & Kalibrasi'), findsOneWidget);
    expect(
      find.textContaining(
        'Data: Tower 2 ITS • Lantai 7, 9 • 26 node • 28 edge',
      ),
      findsOneWidget,
    );
    expect(find.text('CAMERA: Diizinkan'), findsOneWidget);
    expect(find.text('ACTIVITY_RECOGNITION: Diizinkan'), findsOneWidget);
  });
}
