import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navbuilding/ai/assistant_models.dart';
import 'package:navbuilding/ai/assistant_providers.dart';
import 'package:navbuilding/ai/gemini_key_storage.dart';
import 'package:navbuilding/core/permissions/permission_service.dart';
import 'package:navbuilding/data/building_loader.dart';
import 'package:navbuilding/data/building_providers.dart';
import 'package:navbuilding/data/models/building_data.dart';
import 'package:navbuilding/main.dart';
import 'package:navbuilding/positioning/calibration_storage.dart';
import 'package:navbuilding/positioning/positioning_providers.dart';
import 'package:navbuilding/routing/routing_providers.dart';
import 'package:navbuilding/scan/scan_providers.dart';
import 'package:navbuilding/scan/scan_service.dart';
import 'package:navbuilding/sensors/models/sensor_readings.dart';
import 'package:navbuilding/sensors/sensor_platform_client.dart';
import 'package:navbuilding/sensors/sensor_providers.dart';
import 'package:navbuilding/ui/screens/assistant_screen.dart';
import 'package:navbuilding/ui/screens/debug_screen.dart';
import 'package:navbuilding/ui/screens/map_screen.dart';
import 'package:permission_handler/permission_handler.dart';

import 'support/fake_tile_provider.dart';

class _InMemoryGeminiKeyStorage extends GeminiKeyStorage {
  _InMemoryGeminiKeyStorage({this.storedKey});

  String? storedKey;
  int writeCalls = 0;
  int deleteCalls = 0;

  @override
  Future<String?> readKey() async => storedKey;

  @override
  Future<void> writeKey(String apiKey) async {
    writeCalls++;
    storedKey = apiKey.trim();
  }

  @override
  Future<void> deleteKey() async {
    deleteCalls++;
    storedKey = null;
  }
}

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

class _FakePermissionGateway extends PermissionGateway {
  const _FakePermissionGateway();

  @override
  Future<PermissionStatus> status(Permission permission) async =>
      PermissionStatus.granted;

  @override
  Future<Map<Permission, PermissionStatus>> requestAll(
    List<Permission> permissions,
  ) async =>
      {for (final p in permissions) p: PermissionStatus.granted};
}

class _FakeSensorClient extends SensorPlatformClient {
  const _FakeSensorClient();

  @override
  Future<SensorAvailability> getAvailability() async {
    return const SensorAvailability(
      stepDetector: true,
      gameRotationVector: true,
      rotationVector: true,
      pressure: false,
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

  group('GeminiKeyNotifier secure storage, validation, and connection tests', () {
    test('rejects empty/whitespace key without writing to secure storage',
        () async {
      final storage = _InMemoryGeminiKeyStorage();
      final container = ProviderContainer(
        overrides: [
          geminiKeyStorageProvider.overrideWithValue(storage),
          assistantHttpClientProvider.overrideWithValue(
            MockClient((_) async => http.Response('{}', 200)),
          ),
        ],
      );
      addTearDown(container.dispose);

      final ok = await container
          .read(geminiKeyProvider.notifier)
          .saveAndTestKey('   ');
      expect(ok, isFalse);
      expect(storage.writeCalls, 0);
      expect(container.read(geminiKeyProvider).status, GeminiKeyStatus.failed);
      expect(container.read(geminiApiKeyProvider), isEmpty);
    });

    test(
        'saves key, verifies HTTP 200, reloads across restart, and deletes cleanly',
        () async {
      final storage = _InMemoryGeminiKeyStorage();
      final okHttp = MockClient((req) async {
        expect(req.headers['x-goog-api-key'], 'USER_KEY_123');
        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'role': 'model',
                  'parts': [
                    {'text': 'OK'},
                  ],
                },
              },
            ],
          }),
          200,
        );
      });

      final container1 = ProviderContainer(
        overrides: [
          geminiKeyStorageProvider.overrideWithValue(storage),
          assistantHttpClientProvider.overrideWithValue(okHttp),
        ],
      );
      addTearDown(container1.dispose);

      final ok = await container1
          .read(geminiKeyProvider.notifier)
          .saveAndTestKey('  USER_KEY_123  ');
      expect(ok, isTrue);
      expect(storage.storedKey, 'USER_KEY_123');
      expect(
        container1.read(geminiKeyProvider).status,
        GeminiKeyStatus.verified,
      );
      expect(container1.read(geminiApiKeyProvider), 'USER_KEY_123');
      expect(container1.read(geminiRestClientProvider).apiKey, 'USER_KEY_123');

      // Simulate app restart with a fresh ProviderContainer reading same storage.
      final container2 = ProviderContainer(
        overrides: [
          geminiKeyStorageProvider.overrideWithValue(storage),
          assistantHttpClientProvider.overrideWithValue(okHttp),
        ],
      );
      addTearDown(container2.dispose);
      container2.read(geminiKeyProvider);
      await Future<void>.delayed(Duration.zero);
      expect(container2.read(geminiApiKeyProvider), 'USER_KEY_123');
      expect(
        container2.read(geminiKeyProvider).status,
        GeminiKeyStatus.savedUnverified,
      );

      // Delete truly removes stored key.
      await container2.read(geminiKeyProvider.notifier).deleteKey();
      expect(storage.storedKey, isNull);
      expect(storage.deleteCalls, 1);
      expect(container2.read(geminiApiKeyProvider), isEmpty);
      expect(container2.read(geminiKeyProvider).status, GeminiKeyStatus.unset);
    });

    test('distinguishes 401/403, 404, 429, 503, and timeout on testConnection without leaking key',
        () async {
      for (final entry in <int, String>{
        401: '401',
        403: '403',
        404: '404',
        429: '429',
        503: 'sementara tidak tersedia',
      }.entries) {
        final storage = _InMemoryGeminiKeyStorage();
        final container = ProviderContainer(
          overrides: [
            geminiKeyStorageProvider.overrideWithValue(storage),
            assistantHttpClientProvider.overrideWithValue(
              MockClient(
                (_) async =>
                    http.Response('{"error":{"message":"err"}}', entry.key),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        final ok = await container
            .read(geminiKeyProvider.notifier)
            .saveAndTestKey('SECRET_DO_NOT_LEAK');
        final state = container.read(geminiKeyProvider);
        expect(ok, isFalse);
        expect(state.status, GeminiKeyStatus.failed);
        expect(state.statusMessage, contains(entry.value));
        expect(state.statusMessage!.contains('SECRET_DO_NOT_LEAK'), isFalse);
      }

      // Timeout case
      final storage = _InMemoryGeminiKeyStorage();
      final container = ProviderContainer(
        overrides: [
          geminiKeyStorageProvider.overrideWithValue(storage),
          assistantHttpClientProvider.overrideWithValue(
            MockClient((_) async => throw TimeoutException('timeout')),
          ),
        ],
      );
      addTearDown(container.dispose);

      final ok = await container
          .read(geminiKeyProvider.notifier)
          .saveAndTestKey('SECRET_TIMEOUT_KEY');
      final state = container.read(geminiKeyProvider);
      expect(ok, isFalse);
      expect(state.status, GeminiKeyStatus.failed);
      expect(state.statusMessage, contains('timeout'));
      expect(state.statusMessage!.contains('SECRET_TIMEOUT_KEY'), isFalse);
    });

    test(
        'ignores stale in-flight response when key is replaced/deleted, resets protocol history, and preserves UI messages & position/destination',
        () async {
      final storage = _InMemoryGeminiKeyStorage(storedKey: 'OLD_KEY');
      final slowCompleter = Completer<http.Response>();

      final container = ProviderContainer(
        overrides: [
          buildingDataProvider.overrideWith((ref) => building),
          calibrationStorageProvider
              .overrideWithValue(const _NoopCalibrationStorage()),
          geminiKeyStorageProvider.overrideWithValue(storage),
          assistantHttpClientProvider.overrideWithValue(
            MockClient((req) async {
              if (req.headers['x-goog-api-key'] == 'OLD_KEY') {
                return slowCompleter.future;
              }
              return http.Response(
                jsonEncode({
                  'candidates': [
                    {
                      'content': {
                        'role': 'model',
                        'parts': [
                          {'text': 'OK'},
                        ],
                      },
                    },
                  ],
                }),
                200,
              );
            }),
          ),
        ],
      );
      addTearDown(container.dispose);

      container.read(buildingDataProvider);
      container.read(geminiKeyProvider);
      await Future<void>.delayed(Duration.zero);

      // Anchor position & set destination before chat.
      container.read(positioningProvider.notifier).setPositionAnchor(
            x: 11.2,
            y: 0.0,
            floor: 7,
            corridor: building.building.corridor,
          );
      container.read(routeSelectionProvider.notifier).setDestination('L9_904');

      // Start slow request with OLD_KEY.
      final pendingSend = container
          .read(assistantChatProvider.notifier)
          .sendMessage('antar ke 703');
      await Future<void>.delayed(Duration.zero);
      expect(container.read(assistantChatProvider).isLoading, isTrue);

      // Replace key while request is still in-flight!
      await container
          .read(geminiKeyProvider.notifier)
          .saveAndTestKey('NEW_KEY');

      // Now complete the old request from OLD_KEY.
      slowCompleter.complete(
        http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'role': 'model',
                  'parts': [
                    {'text': 'STALE_REPLY_FROM_OLD_KEY'},
                  ],
                },
              },
            ],
          }),
          200,
        ),
      );
      await pendingSend;

      final chat = container.read(assistantChatProvider);
      // Stale reply must be ignored; visible user message preserved; protocol history reset;
      // position & destination preserved!
      expect(
        chat.messages.any((m) => m.text.contains('STALE_REPLY_FROM_OLD_KEY')),
        isFalse,
      );
      expect(chat.messages.any((m) => m.text == 'antar ke 703'), isTrue);
      expect(chat.geminiHistory, isEmpty);
      expect(container.read(positioningProvider).position?.x, closeTo(11.2, 1e-6));
      expect(container.read(routeSelectionProvider).destinationId, 'L9_904');
    });
  });

  group('UI integration: Debug Konfigurasi Gemini & Assistant 401/unset fallback',
      () {
    testWidgets(
        'DebugScreen shows Konfigurasi Gemini (obscured, toggle, save & test, delete) and Assistant falls back on unset & 401',
        (WidgetTester tester) async {
      final storage = _InMemoryGeminiKeyStorage();
      var mockStatusCode = 401;

      final mockHttp = MockClient((_) async {
        if (mockStatusCode == 200) {
          return http.Response(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'role': 'model',
                    'parts': [
                      {'text': 'OK'},
                    ],
                  },
                },
              ],
            }),
            200,
          );
        }
        return http.Response(
          '{"error":{"code":401,"message":"API key invalid"}}',
          mockStatusCode,
        );
      });

      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            buildingDataProvider.overrideWith((ref) => building),
            calibrationStorageProvider
                .overrideWithValue(const _NoopCalibrationStorage()),
            permissionGatewayProvider
                .overrideWithValue(const _FakePermissionGateway()),
            sensorClientProvider.overrideWithValue(const _FakeSensorClient()),
            mapTileProviderProvider.overrideWithValue(FakeTileProvider()),
            scanHardwareAdapterProvider
                .overrideWithValue(const _FakeScanAdapter()),
            geminiKeyStorageProvider.overrideWithValue(storage),
            assistantHttpClientProvider.overrideWithValue(mockHttp),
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
            x: 11.2,
            y: 0.0,
            floor: 7,
            corridor: building.building.corridor,
          );

      // 1. Without key, Assistant shows "Atur API key di Debug & Kalibrasi" & runs local fallback.
      await tester.tap(find.text('Asisten'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Atur API key di Debug & Kalibrasi'),
        findsOneWidget,
      );

      // 2. Open Debug & Kalibrasi -> scroll to Konfigurasi Gemini.
      await tester.tap(find.text('Debug'));
      await tester.pumpAndSettle();
      final debugScrollable = find
          .descendant(
            of: find.byType(DebugScreen),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('Konfigurasi Gemini'),
        250,
        scrollable: debugScrollable,
      );
      await tester.pumpAndSettle();

      expect(find.text('Konfigurasi Gemini'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Simpan & Uji Koneksi'),
        200,
        scrollable: debugScrollable,
      );
      await tester.pumpAndSettle();
      expect(find.text('Simpan & Uji Koneksi'), findsOneWidget);
      expect(find.text('Hapus Key'), findsOneWidget);

      // Field starts obscured; toggle shows key.
      final debugKeyFieldFinder = find.descendant(
        of: find.byType(DebugScreen),
        matching: find.byType(TextField),
      );
      expect(tester.widget<TextField>(debugKeyFieldFinder).obscureText, isTrue);
      await tester.tap(find.byTooltip('Tampilkan key'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(debugKeyFieldFinder).obscureText, isFalse);

      // Enter invalid key -> 401 -> status shows Gagal (never verified).
      await tester.enterText(debugKeyFieldFinder, 'BAD_KEY_401');
      await tester.tap(find.text('Simpan & Uji Koneksi'));
      await tester.pumpAndSettle();
      expect(find.text('Gagal'), findsOneWidget);

      // 3. Send message in Assistant with 401 key -> auth notice + local fallback + Mulai rute card!
      await tester.tap(find.text('Asisten'));
      await tester.pumpAndSettle();
      final assistantFieldFinder = find.descendant(
        of: find.byType(AssistantScreen),
        matching: find.byType(TextField),
      );
      await tester.enterText(assistantFieldFinder, 'antar ke 904');
      await tester.tap(find.byTooltip('Kirim'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Autentikasi Gemini gagal (HTTP 401)'), findsOneWidget);
      expect(find.text('Pencarian Lokal'), findsWidgets);
      expect(find.text('Gemini'), findsNothing);
      expect(find.text('Mulai rute'), findsOneWidget);
      expect(
        container.read(assistantChatProvider).messages.last.source,
        AssistantSource.offlineFallback,
      );
    });
  });
}
