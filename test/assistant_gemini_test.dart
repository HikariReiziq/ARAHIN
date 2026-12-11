import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navbuilding/ai/assistant_models.dart';
import 'package:navbuilding/ai/assistant_providers.dart';
import 'package:navbuilding/ai/gemini_config.dart';
import 'package:navbuilding/ai/gemini_rest_client.dart';
import 'package:navbuilding/ai/navigation_tool_executor.dart';
import 'package:navbuilding/ai/offline_navigation_fallback.dart';
import 'package:navbuilding/core/constants/app_tabs.dart';
import 'package:navbuilding/core/permissions/permission_service.dart';
import 'package:navbuilding/data/building_loader.dart';
import 'package:navbuilding/data/building_providers.dart';
import 'package:navbuilding/data/models/building_data.dart';
import 'package:navbuilding/main.dart';
import 'package:navbuilding/positioning/calibration_storage.dart';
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
  late AStarRouter router;

  setUpAll(() async {
    building = await const BuildingLoader().load();
    router = AStarRouter(building);
  });

  group('GeminiConfig model default', () {
    test('uses verified default model gemini-3.5-flash-lite', () {
      expect(GeminiConfig.defaultModelName, 'gemini-3.5-flash-lite');
      expect(GeminiRestClient.modelName, 'gemini-3.5-flash-lite');
    });
  });

  group('GeminiRestClient protocol, thoughtSignature, auth, multi-call, limits & errors',
      () {
    test(
        'sends x-goog-api-key header, preserves intact Content + thoughtSignature, and pairs functionCall/functionResponse name+id',
        () async {
      final capturedRequests = <http.Request>[];
      var callIndex = 0;

      final mockHttp = MockClient((request) async {
        capturedRequests.add(request);
        callIndex++;

        if (callIndex == 1) {
          // Return TWO parallel functionCalls in one turn: one with id + thoughtSignature,
          // one without id (must NOT invent id).
          return http.Response(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'role': 'model',
                    'parts': [
                      {
                        'thought': true,
                        'text': 'Cek lokasi lalu cari rute 904',
                        'thoughtSignature': 'SIG_PART_0',
                      },
                      {
                        'functionCall': {
                          'id': 'call_loc_1',
                          'name': 'get_current_location',
                          'args': <String, dynamic>{},
                        },
                        'thoughtSignature': 'SIG_CALL_1',
                      },
                      {
                        'functionCall': {
                          'name': 'start_navigation',
                          'args': {'place_id': 'L9_904'},
                        },
                      },
                    ],
                  },
                },
              ],
            }),
            200,
          );
        }

        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'role': 'model',
                  'parts': [
                    {
                      'text':
                          'Rute ke Lab 904 lewat Lift 1 siap. Perkiraan jalan 44.4 m.',
                    },
                  ],
                },
              },
            ],
          }),
          200,
        );
      });

      final client = GeminiRestClient(
        apiKey: 'TEST_SECRET_KEY',
        httpClient: mockHttp,
      );
      final executor = NavigationToolExecutor(
        building: building,
        router: router,
        getCurrentPosition: () =>
            const UserPosition(x: 11.2, y: 0.0, floor: 7),
        onStopNavigation: () {},
      );

      final result = await client.sendMessage(
        userMessage: 'antar aku ke lab 904',
        history: const [],
        executor: executor,
      );

      expect(capturedRequests.length, 2);
      expect(capturedRequests[0].url, GeminiRestClient.endpointUri);
      expect(capturedRequests[0].headers['x-goog-api-key'], 'TEST_SECRET_KEY');

      // Inspect 2nd request payload to verify intact model Content + thoughtSignature
      // AND exact functionResponse pairing/ordering.
      final secondPayload =
          jsonDecode(capturedRequests[1].body) as Map<String, dynamic>;
      final contents = secondPayload['contents'] as List<dynamic>;
      expect(contents.length, 3);

      final echoedModelContent = contents[1] as Map<String, dynamic>;
      final echoedParts = echoedModelContent['parts'] as List<dynamic>;
      expect(echoedParts.length, 3);
      expect(echoedParts[0]['thoughtSignature'], 'SIG_PART_0');
      expect(echoedParts[1]['thoughtSignature'], 'SIG_CALL_1');

      final fnRespTurn = contents[2] as Map<String, dynamic>;
      final fnRespParts = fnRespTurn['parts'] as List<dynamic>;
      expect(fnRespParts.length, 2);

      final resp0 = fnRespParts[0]['functionResponse'] as Map<String, dynamic>;
      expect(resp0['name'], 'get_current_location');
      expect(resp0['id'], 'call_loc_1');

      final resp1 = fnRespParts[1]['functionResponse'] as Map<String, dynamic>;
      expect(resp1['name'], 'start_navigation');
      expect(resp1.containsKey('id'), isFalse); // Never invented!

      // RouteProposal uses A* walking distance without +20 lift weight.
      expect(result.routeProposal, isNotNull);
      expect(result.routeProposal!.placeId, 'L9_904');
      expect(result.routeProposal!.viaConnectorName, 'Lift 1');
      expect(result.routeProposal!.walkingDistanceM, closeTo(44.4, 1e-6));
      expect(result.toolRoundsUsed, 1);
    });

    test('enforces max 5 tool rounds, timeout, missing key, and HTTP errors',
        () async {
      final executor = NavigationToolExecutor(
        building: building,
        router: router,
        getCurrentPosition: () => null,
        onStopNavigation: () {},
      );

      // 1. Missing API key
      final noKeyClient = GeminiRestClient(
        apiKey: '',
        httpClient: MockClient((_) async => http.Response('{}', 200)),
      );
      await expectLater(
        noKeyClient.sendMessage(
          userMessage: 'halo',
          history: const [],
          executor: executor,
        ),
        throwsA(
          isA<GeminiApiException>()
              .having((e) => e.kind, 'kind', GeminiErrorKind.missingApiKey),
        ),
      );

      // 2. Infinite tool loop capped at 5 rounds
      var roundCalls = 0;
      final loopingClient = GeminiRestClient(
        apiKey: 'KEY',
        httpClient: MockClient((_) async {
          roundCalls++;
          return http.Response(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'role': 'model',
                    'parts': [
                      {
                        'functionCall': {
                          'name': 'get_current_location',
                          'args': <String, dynamic>{},
                        },
                      },
                    ],
                  },
                },
              ],
            }),
            200,
          );
        }),
      );
      await expectLater(
        loopingClient.sendMessage(
          userMessage: 'cek lokasi',
          history: const [],
          executor: executor,
        ),
        throwsA(
          isA<GeminiApiException>().having(
            (e) => e.kind,
            'kind',
            GeminiErrorKind.toolRoundLimitReached,
          ),
        ),
      );
      expect(roundCalls, 6); // 5 allowed rounds + 6th response still requesting tool

      // 3. Timeout
      final slowClient = GeminiRestClient(
        apiKey: 'KEY',
        timeout: const Duration(milliseconds: 50),
        httpClient: MockClient((_) async {
          await Future<void>.delayed(const Duration(milliseconds: 200));
          return http.Response('{}', 200);
        }),
      );
      await expectLater(
        slowClient.sendMessage(
          userMessage: 'antar ke 904',
          history: const [],
          executor: executor,
        ),
        throwsA(
          isA<GeminiApiException>()
              .having((e) => e.kind, 'kind', GeminiErrorKind.timeout),
        ),
      );

      // 4. HTTP 401/403, 404 model unavailable, 429, 500, malformed JSON, empty candidates
      for (final entry in <int, GeminiErrorKind>{
        401: GeminiErrorKind.unauthorized,
        403: GeminiErrorKind.unauthorized,
        404: GeminiErrorKind.modelUnavailable,
        429: GeminiErrorKind.rateLimited,
        500: GeminiErrorKind.serverError,
      }.entries) {
        final errClient = GeminiRestClient(
          apiKey: 'SECRET_SHOULD_NOT_LEAK',
          httpClient: MockClient(
            (_) async => http.Response('{"error":{"message":"err"}}', entry.key),
          ),
        );
        await expectLater(
          errClient.sendMessage(
            userMessage: 'tes',
            history: const [],
            executor: executor,
          ),
          throwsA(
            isA<GeminiApiException>()
                .having((e) => e.kind, 'kind', entry.value)
                .having(
                  (e) => e.userMessage.contains('SECRET_SHOULD_NOT_LEAK'),
                  'no key leak',
                  isFalse,
                ),
          ),
        );
      }

      final badJsonClient = GeminiRestClient(
        apiKey: 'KEY',
        httpClient: MockClient((_) async => http.Response('{not-json', 200)),
      );
      await expectLater(
        badJsonClient.sendMessage(
          userMessage: 'tes',
          history: const [],
          executor: executor,
        ),
        throwsA(
          isA<GeminiApiException>()
              .having((e) => e.kind, 'kind', GeminiErrorKind.invalidResponse),
        ),
      );

      final emptyCandClient = GeminiRestClient(
        apiKey: 'KEY',
        httpClient: MockClient((_) async => http.Response('{"candidates":[]}', 200)),
      );
      await expectLater(
        emptyCandClient.sendMessage(
          userMessage: 'tes',
          history: const [],
          executor: executor,
        ),
        throwsA(
          isA<GeminiApiException>()
              .having((e) => e.kind, 'kind', GeminiErrorKind.invalidResponse),
        ),
      );
    });
  });

  group('NavigationToolExecutor validation & OfflineNavigationFallback', () {
    test('rejects unknown function, invalid args, invalid place_id, and handles unknown position',
        () {
      final executor = NavigationToolExecutor(
        building: building,
        router: router,
        getCurrentPosition: () => null,
        onStopNavigation: () {},
      );

      expect(executor.execute('hack_system', const {}).response['ok'], isFalse);
      expect(
        executor.execute('list_places', {'floor': 8}).response['ok'],
        isFalse,
      );
      expect(
        executor.execute('list_places', {'type': 'kantin'}).response['ok'],
        isFalse,
      );
      expect(
        executor.execute('start_navigation', {'place_id': 'L9_999'}).response['ok'],
        isFalse,
      );
      // Unknown position: find_nearest reports needs_position without inventing distance.
      final nearestNoPos = executor.execute('find_nearest', {'type': 'toilet'});
      expect(nearestNoPos.response['ok'], isFalse);
      expect(nearestNoPos.response['needs_position'], isTrue);

      // Unknown position: start_navigation returns proposal with requiresPosition=true and null distance.
      final navNoPos =
          executor.execute('start_navigation', {'place_id': 'L9_904'});
      expect(navNoPos.routeProposal?.requiresPosition, isTrue);
      expect(navNoPos.routeProposal?.walkingDistanceM, isNull);
    });

    test(
        'offline fallback handles 904, kebelet kencing, toilet terdekat, hentikan navigasi, ambiguity, and rejects 1701/7010',
        () {
      var stopped = false;
      final executor = NavigationToolExecutor(
        building: building,
        router: router,
        getCurrentPosition: () =>
            const UserPosition(x: 11.2, y: 0.0, floor: 7),
        onStopNavigation: () => stopped = true,
      );
      final fallback = OfflineNavigationFallback(
        building: building,
        executor: executor,
      );

      // "antar ke 904" & "antar aku ke lab 904"
      for (final q in ['antar ke 904', 'antar aku ke lab 904']) {
        final res = fallback.handle(q);
        expect(res.routeProposal?.placeId, 'L9_904');
        expect(res.routeProposal?.viaConnectorName, 'Lift 1');
        expect(res.routeProposal?.walkingDistanceM, closeTo(44.4, 1e-6));
      }

      // "aku kebelet kencing" & "toilet terdekat" -> A* picks L7_WC (35.6 m from x=11.2, y=0)
      for (final q in ['aku kebelet kencing', 'toilet terdekat']) {
        final res = fallback.handle(q);
        expect(res.routeProposal?.placeId, 'L7_WC');
        expect(res.routeProposal?.walkingDistanceM, closeTo(35.6, 1e-6));
      }

      // "hentikan navigasi"
      final stopRes = fallback.handle('hentikan navigasi');
      expect(stopRes.stoppedNavigation, isTrue);
      expect(stopped, isTrue);

      // Ambiguous query ("antar ke lab") returns clarification options (902 & 904).
      final ambig = fallback.handle('antar ke lab');
      expect(ambig.routeProposal, isNull);
      expect(ambig.clarificationOptions.length, 2);

      // Must NOT match 1701 or 7010 as 701.
      expect(fallback.handle('antar ke 1701').routeProposal, isNull);
      expect(fallback.handle('antar ke 7010').routeProposal, isNull);
    });
  });

  group('AssistantScreen widget integration', () {
    testWidgets(
        'Mulai rute card opens Finder with correct destination and tab switches preserve chat history',
        (WidgetTester tester) async {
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
            // Empty key exercises offline fallback + configuration notice.
            geminiApiKeyProvider.overrideWithValue(''),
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

      // Anchor position at Kelas 701 (Lt. 7, x=11.2, y=0).
      container.read(positioningProvider.notifier).setPositionAnchor(
            x: 11.2,
            y: 0.0,
            floor: 7,
            corridor: building.building.corridor,
            label: 'Kelas 701',
          );

      await tester.tap(find.text('Asisten'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'antar aku ke lab 904');
      await tester.tap(find.byTooltip('Kirim'));
      await tester.pumpAndSettle();

      expect(find.text('Lab 904'), findsOneWidget);
      expect(find.textContaining('Jalan 44.4 m • Lewat Lift 1'), findsOneWidget);
      expect(find.text('Mulai rute'), findsOneWidget);

      // Tap "Mulai rute" -> opens Finder with destination L9_904!
      await tester.tap(find.text('Mulai rute'));
      await tester.pumpAndSettle();

      expect(container.read(selectedTabProvider), AppTab.finder);
      expect(container.read(routeSelectionProvider).destinationId, 'L9_904');

      // Switch back to Asisten -> chat history is preserved!
      await tester.tap(find.text('Asisten'));
      await tester.pumpAndSettle();
      expect(find.text('antar aku ke lab 904'), findsOneWidget);
      expect(find.text('Mulai rute'), findsOneWidget);
    });

    testWidgets(
        'HTTP 503 stops loading, shows fallback notice, builds Mulai rute card as Pencarian Lokal without duplicate history/calls',
        (WidgetTester tester) async {
      var httpCallCount = 0;
      final mock503Client = MockClient((_) async {
        httpCallCount++;
        return http.Response(
          jsonEncode({
            'error': {
              'code': 503,
              'message':
                  'This model is currently experiencing high demand. Spikes in demand are usually temporary.',
              'status': 'UNAVAILABLE',
            },
          }),
          503,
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
            geminiApiKeyProvider.overrideWithValue('DEMO_KEY_FOR_MOCK'),
            assistantHttpClientProvider.overrideWithValue(mock503Client),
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

      // Known position at Kelas 701 (Lt. 7, x=11.2, y=0).
      container.read(positioningProvider.notifier).setPositionAnchor(
            x: 11.2,
            y: 0.0,
            floor: 7,
            corridor: building.building.corridor,
            label: 'Kelas 701',
          );

      await tester.tap(find.text('Asisten'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'antar ke 904');
      await tester.tap(find.byTooltip('Kirim'));
      await tester.pumpAndSettle();

      // 1. Loading stopped & single HTTP attempt (no retry storm).
      expect(container.read(assistantChatProvider).isLoading, isFalse);
      expect(find.text('Memproses permintaan...'), findsNothing);
      expect(httpCallCount, 1);

      // 2. Exact UI notice shown.
      expect(
        find.text('Gemini sementara tidak tersedia. Pencarian lokal aktif.'),
        findsOneWidget,
      );

      // 3. Mulai rute card generated from A* for Lab 904.
      expect(find.text('Lab 904'), findsOneWidget);
      expect(find.textContaining('Jalan 44.4 m • Lewat Lift 1'), findsOneWidget);
      expect(find.text('Mulai rute'), findsOneWidget);

      // 4. Labeled Pencarian Lokal, NOT Gemini.
      expect(find.text('Pencarian Lokal'), findsWidgets);
      expect(find.text('Gemini'), findsNothing);

      // 5. No duplicated history or route activation before tapping card.
      final messages = container.read(assistantChatProvider).messages;
      expect(messages.length, 3); // welcome + 1 user + 1 offline fallback
      expect(messages.last.source, AssistantSource.offlineFallback);
      expect(container.read(routeSelectionProvider).destinationId, isNull);
    });

    testWidgets(
        'timeout with unknown position stops loading, shows fallback notice & set-position guidance as Pencarian Lokal',
        (WidgetTester tester) async {
      var httpCallCount = 0;
      final timeoutClient = MockClient((_) async {
        httpCallCount++;
        throw TimeoutException('Request timed out');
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
            geminiApiKeyProvider.overrideWithValue('DEMO_KEY_FOR_MOCK'),
            assistantHttpClientProvider.overrideWithValue(timeoutClient),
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

      // Position intentionally NOT set (unknown).
      expect(container.read(positioningProvider).position, isNull);

      await tester.tap(find.text('Asisten'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'antar ke 904');
      await tester.tap(find.byTooltip('Kirim'));
      await tester.pumpAndSettle();

      // Loading stopped, single attempt, exact notice shown.
      expect(container.read(assistantChatProvider).isLoading, isFalse);
      expect(find.text('Memproses permintaan...'), findsNothing);
      expect(httpCallCount, 1);
      expect(
        find.text('Gemini sementara tidak tersedia. Pencarian lokal aktif.'),
        findsOneWidget,
      );

      // Shows set-position guidance without inventing distance, labeled Pencarian Lokal.
      expect(find.textContaining('Set posisi dulu'), findsWidgets);
      expect(find.text('Pencarian Lokal'), findsWidgets);
      expect(find.text('Gemini'), findsNothing);

      // Tapping Mulai rute without position keeps user out of Finder and prompts to set position.
      await tester.tap(find.text('Mulai rute'));
      await tester.pumpAndSettle();
      expect(container.read(selectedTabProvider), AppTab.assistant);
      expect(
        find.text(
          'Posisi belum diketahui. Atur posisi dulu lewat Peta atau Scan.',
        ),
        findsOneWidget,
      );

      // No duplicated messages.
      expect(container.read(assistantChatProvider).messages.length, 3);
    });
  });
}
