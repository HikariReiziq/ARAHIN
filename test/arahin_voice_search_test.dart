import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navbuilding/arahin/brand.dart';
import 'package:navbuilding/arahin/campus.dart';
import 'package:navbuilding/arahin/gemini_key_pool.dart';
import 'package:navbuilding/arahin/plan_drafts.dart';
import 'package:navbuilding/arahin/voice_search.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test(
    'Offline voice resolver matches room descriptions (Pak Irzal & co-working space) and dari-ke routes',
    () async {
      final tower = await CampusBuilding.load();
      // Simulate user adding "Ruang Dosen Pak Irzal" to Ruang Dosen 1019 on HP
      await PlaceMetadataOverrideStore.saveOverride(
        buildingId: 'its-tower-2',
        floorNumber: 10,
        placeId: '1019',
        description: 'Ruang Dosen Pak Irzal',
      );
      final floors = [
        for (final f in tower.floors)
          await PlaceMetadataOverrideStore.applyToFloor('its-tower-2', f),
      ];
      final updatedTower = CampusBuilding(
        name: tower.name,
        center: tower.center,
        floors: floors,
      );
      final catalog = ArahinVoiceSearchService.buildCatalog({
        'its-tower-2': updatedTower,
      });

      // 1. Natural Indonesian voice query matching manual room description
      final irzal = ArahinVoiceSearchService.resolveOffline(
        query: 'saya mau cari ruang dosen pak Irzal ada dimana',
        catalog: catalog,
        activeBuildingId: 'its-tower-2',
      );
      expect(irzal.matched, isTrue);
      expect(irzal.destination!.place.id, '1019');
      expect(irzal.destination!.floor.number, 10);

      // 2. Query matching bundled description on Kelas 701
      final cowork = ArahinVoiceSearchService.resolveOffline(
        query: 'cari ruang co-working space dosen',
        catalog: catalog,
        activeBuildingId: 'its-tower-2',
      );
      expect(cowork.matched, isTrue);
      expect(cowork.destination!.place.id, '701');
      expect(cowork.destination!.floor.number, 7);

      // 3. Explicit "dari X ke Y" voice route query
      final routeQ = ArahinVoiceSearchService.resolveOffline(
        query: 'arahkan saya dari kelas 704 ke kelas 701',
        catalog: catalog,
        activeBuildingId: 'its-tower-2',
      );
      expect(routeQ.matched, isTrue);
      expect(routeQ.origin, isNotNull);
      expect(routeQ.origin!.place.id, '704');
      expect(routeQ.destination!.place.id, '701');
    },
  );

  test(
    'AI Voice Search grounds valid Gemini response and rejects hallucinated room IDs',
    () async {
      final tower = await CampusBuilding.load();
      final catalog = ArahinVoiceSearchService.buildCatalog({
        'its-tower-2': tower,
      });

      // Mock Gemini returning a valid grounded room
      final validClient = MockClient((_) async {
        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {
                      'text': jsonEncode({
                        'matched': true,
                        'destinationBuildingId': 'its-tower-2',
                        'destinationFloorNumber': 7,
                        'destinationPlaceId': '701',
                        'answerText':
                            'Ruang co-working space dosen ada di Kelas 701, Lantai 7, Tower 2 ITS.',
                      }),
                    },
                  ],
                },
              },
            ],
          }),
          200,
        );
      });
      final validService = ArahinVoiceSearchService(
        keyPool: GeminiKeyPoolRouter(
          keys: const ['AIzaMockKey1'],
          httpClient: validClient,
        ),
      );
      final grounded = await validService.resolve(
        query: 'dimana ruang co-working space dosen',
        catalog: catalog,
        activeBuildingId: 'its-tower-2',
      );
      expect(grounded.matched, isTrue);
      expect(grounded.source, startsWith('gemini_pool_'));
      expect(grounded.destination!.place.id, '701');

      // Mock Gemini hallucinating a nonexistent room ID -> must be rejected!
      final halluClient = MockClient((_) async {
        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {
                      'text': jsonEncode({
                        'matched': true,
                        'destinationBuildingId': 'its-tower-2',
                        'destinationFloorNumber': 99,
                        'destinationPlaceId': 'HALLUCINATED_9999',
                        'answerText': 'Ada di lantai 99.',
                      }),
                    },
                  ],
                },
              },
            ],
          }),
          200,
        );
      });
      final halluService = ArahinVoiceSearchService(
        keyPool: GeminiKeyPoolRouter(
          keys: const ['AIzaMockKey1'],
          httpClient: halluClient,
        ),
      );
      final safe = await halluService.resolve(
        query: 'ruang fiktif xyzzy',
        catalog: catalog,
      );
      expect(safe.matched, isFalse);
      expect(safe.destination, isNull);
    },
  );

  testWidgets(
    'VoiceSearchSheet searches catalog and triggers Arahkan ke ruang ini CTA',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);

      final tower = (await tester.runAsync(CampusBuilding.load))!;
      final catalog = ArahinVoiceSearchService.buildCatalog({
        'its-tower-2': tower,
      });
      VoiceRoomEntry? navigatedDest;

      await tester.pumpWidget(
        MaterialApp(
          theme: arahinTheme(),
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: FilledButton(
                  onPressed: () => VoiceSearchSheet.show(
                    ctx,
                    service: ArahinVoiceSearchService(
                      keyPool: GeminiKeyPoolRouter(keys: const []),
                    ),
                    catalog: catalog,
                    activeBuildingId: 'its-tower-2',
                    onNavigate: (dest, _) => navigatedDest = dest,
                    onInspectRoom: (_) {},
                  ),
                  child: const Text('Buka Suara'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Buka Suara'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(TextField),
        'saya mau cari ruang co-working space dosen',
      );
      await tester.tap(find.text('Cari'));
      await tester.pumpAndSettle();

      expect(find.text('Kelas 701'), findsOneWidget);
      expect(find.text('Arahkan ke ruang ini'), findsOneWidget);

      await tester.tap(find.text('Arahkan ke ruang ini'));
      await tester.pumpAndSettle();

      expect(navigatedDest, isNotNull);
      expect(navigatedDest!.place.id, '701');
    },
  );
}
