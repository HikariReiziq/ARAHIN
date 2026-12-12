import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navbuilding/arahin/building_footprint.dart';
import 'package:navbuilding/arahin/catalog.dart';
import 'package:navbuilding/arahin/gemini_key_pool.dart';
import 'package:navbuilding/arahin/plan_ai_standardizer.dart';
import 'package:navbuilding/arahin/plan_drafts.dart';
import 'package:navbuilding/arahin/plan_editor.dart';
import 'package:navbuilding/arahin/plan_geometry.dart';
import 'package:navbuilding/arahin/plan_symbols.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  setUpAll(() async {
    temp = await Directory.systemTemp.createTemp('arahin_map_test');
    BuiltInMapCachingProvider.getOrCreateInstance(cacheDirectory: temp.path);
  });
  tearDownAll(() async {
    await BuiltInMapCachingProvider.getOrCreateInstance().destroy();
    await temp.delete(recursive: true);
  });

  test('Graphic library covers all 10 categories and compiled external icon assets exist', () {
    expect(SymbolCategory.values.length, 10);
    for (final cat in SymbolCategory.values) {
      expect(
        symbolsForCategory(cat),
        isNotEmpty,
        reason: 'Missing symbols in ${cat.label}',
      );
    }
    final externalIcons = planSymbols.where((s) => s.iconAsset != null).toList();
    expect(externalIcons.length, greaterThanOrEqualTo(35));
    for (final s in externalIcons) {
      expect(
        File(s.iconAsset!).existsSync(),
        isTrue,
        reason: 'Missing external asset ${s.iconAsset}',
      );
    }
  });

  test(
    'PlanAiStandardizer normalizes Gemini JSON, snaps angles, clamps bounds, and infers room kinds',
    () async {
      final pool = GeminiKeyPoolRouter(
        keys: const ['mock-key'],
        httpClient: MockClient((req) async {
          expect(req.headers['x-goog-api-key'], 'mock-key');
          return http.Response(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'parts': [
                      {
                        'text': jsonEncode({
                          'floorName': 'Lantai 7 Tower 2',
                          'elements': [
                            {
                              'tool': 'room',
                              'label': 'Ruang utama',
                              'x': 1.2,
                              'y': -0.3,
                              'angle': 87,
                            },
                            {
                              'tool': 'pin',
                              'label': 'Kelas 704',
                              'x': 0.5,
                              'y': 0.4,
                              'angle': 22,
                            },
                            {
                              'tool': 'pin',
                              'label': 'Toilet Timur',
                              'x': 0.2,
                              'y': 0.2,
                            },
                          ],
                        }),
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
      final standardizer = PlanAiStandardizer(keyPool: pool);

      final result = await standardizer.standardize(
        imageBytes: Uint8List.fromList([1, 2, 3, 4]),
      );
      expect(result.source, startsWith('pool_key_1'));
      expect(result.suggestedFloorName, 'Lantai 7 Tower 2');
      expect(result.elements.length, 3);
      expect(result.elements[0]['tool'], 'room_rect');
      expect(result.elements[0]['x'], 0.96);
      expect(result.elements[0]['y'], 0.04);
      expect(result.elements[0]['angle'], 90.0);
      expect(result.elements[1]['roomKind'], 'classroom');
      expect(result.elements[1]['angle'], 15.0);
      expect(result.elements[2]['roomKind'], 'toilet');

      final missingKey = PlanAiStandardizer(
        keyPool: GeminiKeyPoolRouter(keys: const []),
      );
      await expectLater(
        () => missingKey.standardize(imageBytes: Uint8List.fromList([1, 2])),
        throwsA(isA<PlanAiException>()),
      );
    },
  );

  testWidgets(
    'Owner places a wall, uses multi-select & template, renders named PNG, and publishes aligned geometry',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.binding.setSurfaceSize(const Size(480, 1080));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final pin = BuildingPin.fromJson({
        'id': 'hall',
        'name': 'Gedung uji',
        'latitude': -7.28,
        'longitude': 112.79,
      });
      Map<String, dynamic>? saved;
      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://example.test',
          'test',
          httpClient: MockClient((req) async {
            if (req.method == 'POST' && req.url.path.endsWith('indoor_plans')) {
              // Plain INSERT must never send PostgREST upsert headers/params
              // because column-level UPDATE grants exclude PK columns.
              expect(req.url.queryParameters.containsKey('on_conflict'), isFalse);
              expect(
                req.headers['Prefer']?.contains('merge-duplicates') ?? false,
                isFalse,
              );
              saved = jsonDecode(req.body);
            }
            return http.Response('', 201, request: req);
          }),
        ),
      ))!;
      Uint8List? exported;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('id.arahin.campus/export'),
        (call) async {
          expect(call.arguments['name'], 'Menara.png');
          exported = call.arguments['bytes'];
          return true;
        },
      );
      final mockFootprint = BuildingFootprintService(
        httpClient: MockClient((_) async => http.Response('', 503)),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              child: const Text('Studio'),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => PlanEditor(
                    client: client,
                    pin: pin,
                    footprintService: mockFootprint,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Studio'));
      await tester.pumpAndSettle();

      // Edit floor title via top bar info dialog
      await tester.tap(find.textContaining('ketuk ubah info'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Nama berkas denah'),
        'Menara',
      );
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();

      // Switch to Tambah mode and place a wall on canvas
      await tester.tap(find.text('Tambah'));
      await tester.pump();
      final canvas = find.byType(DragTarget<String>);
      await tester.tap(canvas);
      await tester.pump();

      // Contextual bar & wide resize handles appear for placed wall
      expect(find.byTooltip('Hapus terpilih'), findsOneWidget);
      expect(find.byTooltip('Tarik untuk perpanjang'), findsOneWidget);

      // Duplicate then delete both via multi-select, then undo once
      await tester.tap(find.byTooltip('Duplikat'));
      await tester.pump();
      await tester.tap(find.text('Edit (1)'));
      await tester.pump();
      await tester.tap(find.text('Pilih semua'));
      await tester.pump();
      expect(find.text('2 objek dipilih'), findsOneWidget);
      await tester.tap(find.byTooltip('Hapus terpilih'));
      await tester.pump();
      expect(find.text('2 objek dipilih'), findsNothing);
      await tester.tap(find.byTooltip('Urungkan'));
      await tester.pump();
      // Undo once more so 1 wall remains cleanly
      await tester.tap(find.byTooltip('Urungkan'));
      await tester.pump();

      // Render preview and export named PNG
      await tester.tap(find.text('Pratinjau'));
      for (
        int i = 0;
        i < 40 && find.text('Pasang ke peta & terbitkan').evaluate().isEmpty;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
      }
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Ekspor gambar PNG ke perangkat (opsional)'),
        200,
      );
      await tester.tap(find.text('Ekspor gambar PNG ke perangkat (opsional)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Unduh berkas PNG'));
      await tester.pump();
      expect(exported!.take(4), [137, 80, 78, 71]);

      await tester.ensureVisible(find.text('Pasang ke peta & terbitkan'));
      await tester.tap(find.text('Pasang ke peta & terbitkan'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      await tester.tap(find.text('Gunakan posisi ini'));
      for (int i = 0; i < 40 && saved == null; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
      }
      expect(saved?['floor_number'], 1);
      final floor = publishedFloor(saved!);
      expect(floor.alignment, isNotNull);
      expect(floor.width, closeTo(34.0, 2.0));
      expect(saved!['document']['elements'].single['tool'], 'wall');
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(client.dispose);
    },
  );

  testWidgets(
    'Publishing Gedung Kuliah (Lorong) falls back from 23505 INSERT to column-scoped PATCH (name, document only)',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.binding.setSurfaceSize(const Size(480, 1080));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final pin = BuildingPin.fromJson({
        'id': 'its-tower-2',
        'name': 'Tower 2 ITS',
        'latitude': -7.28524,
        'longitude': 112.79535,
      });
      var postCount = 0;
      Map<String, dynamic>? patchedBody;
      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://example.test',
          'test',
          httpClient: MockClient((req) async {
            if (req.method == 'POST' && req.url.path.endsWith('indoor_plans')) {
              postCount++;
              expect(req.url.queryParameters.containsKey('on_conflict'), isFalse);
              return http.Response(
                jsonEncode({
                  'code': '23505',
                  'message': 'duplicate key value violates unique constraint',
                  'details': 'Key (building_id, floor_number)=(its-tower-2, 1) already exists.',
                }),
                409,
                request: req,
                headers: {'content-type': 'application/json'},
              );
            }
            if (req.method == 'PATCH' && req.url.path.endsWith('indoor_plans')) {
              patchedBody = jsonDecode(req.body) as Map<String, dynamic>;
              return http.Response('', 204, request: req);
            }
            return http.Response('[]', 200, request: req);
          }),
        ),
      ))!;
      final mockFootprint = BuildingFootprintService(
        httpClient: MockClient((_) async => http.Response('', 503)),
      );
      bool? popResult;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              child: const Text('Buka Editor'),
              onPressed: () async {
                popResult = await Navigator.push<bool>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => PlanEditor(
                      client: client,
                      pin: pin,
                      canPublish: true,
                      openRecommendOnStart: true,
                      footprintService: mockFootprint,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );

      await tester.tap(find.text('Buka Editor'));
      await tester.pumpAndSettle();

      // Apply template Gedung Kuliah (Lorong)
      await tester.ensureVisible(find.text('Kampus & Kantor'));
      await tester.tap(find.text('Kampus & Kantor'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Gedung Kuliah (Lorong)'));
      await tester.tap(find.text('Gedung Kuliah (Lorong)'));
      for (int i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }

      // Preview -> Pasang ke peta & terbitkan -> Gunakan posisi ini
      await tester.tap(find.text('Pratinjau'));
      for (
        int i = 0;
        i < 40 && find.text('Pasang ke peta & terbitkan').evaluate().isEmpty;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
      }
      await tester.pumpAndSettle();
      expect(find.text('Pasang ke peta & simpan sebagai draf'), findsOneWidget);

      await tester.ensureVisible(find.text('Pasang ke peta & terbitkan'));
      await tester.tap(find.text('Pasang ke peta & terbitkan'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      await tester.tap(find.text('Gunakan posisi ini'));
      for (int i = 0; i < 40 && patchedBody == null; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
      }
      await tester.pumpAndSettle();

      expect(postCount, 1);
      expect(patchedBody, isNotNull);
      expect(patchedBody!.keys.toSet(), {'name', 'document'});
      expect(popResult, isTrue);

      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(client.dispose);
    },
  );

  testWidgets(
    'Publish 42501 error shows clear message and 1-tap Simpan draf saves floor locally',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.binding.setSurfaceSize(const Size(480, 1080));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final pin = BuildingPin.fromJson({
        'id': 'its-tower-2',
        'name': 'Tower 2 ITS',
        'latitude': -7.28524,
        'longitude': 112.79535,
      });
      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://example.test',
          'test',
          httpClient: MockClient((req) async {
            if (req.method == 'POST' && req.url.path.endsWith('indoor_plans')) {
              return http.Response(
                jsonEncode({
                  'code': '42501',
                  'message': 'permission denied for table indoor_plans',
                }),
                403,
                request: req,
                headers: {'content-type': 'application/json'},
              );
            }
            return http.Response('[]', 200, request: req);
          }),
        ),
      ))!;
      final mockFootprint = BuildingFootprintService(
        httpClient: MockClient((_) async => http.Response('', 503)),
      );
      bool? popResult;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              child: const Text('Buka Editor'),
              onPressed: () async {
                popResult = await Navigator.push<bool>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => PlanEditor(
                      client: client,
                      pin: pin,
                      canPublish: true,
                      openRecommendOnStart: true,
                      footprintService: mockFootprint,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );

      await tester.tap(find.text('Buka Editor'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Kampus & Kantor'));
      await tester.tap(find.text('Kampus & Kantor'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Gedung Kuliah (Lorong)'));
      await tester.tap(find.text('Gedung Kuliah (Lorong)'));
      for (int i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }

      await tester.tap(find.text('101'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Ubah label'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(
          TextFormField,
          'Nama ruang (mis. Kelas 704, Kamar Tidur)',
        ),
        'Studio Musik',
      );
      await tester.tap(find.text('Gunakan'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('ketuk ubah info'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Nomor lantai (-20 s.d. 300)'),
        '5',
      );
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();
      expect(find.text('502'), findsOneWidget);
      expect(find.text('102'), findsNothing);
      expect(find.text('Studio Musik'), findsWidgets);

      await tester.tap(find.text('Pratinjau'));
      for (
        int i = 0;
        i < 40 && find.text('Pasang ke peta & terbitkan').evaluate().isEmpty;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
      }
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Pasang ke peta & terbitkan'));
      await tester.tap(find.text('Pasang ke peta & terbitkan'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      await tester.tap(find.text('Gunakan posisi ini'));
      for (int i = 0; i < 40 && find.text('Simpan draf').evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
      }
      await tester.pumpAndSettle();

      expect(find.textContaining('Izin penerbitan server ditolak'), findsOneWidget);
      expect(find.text('Simpan draf'), findsOneWidget);

      // Tap 1-tap fallback Simpan draf -> saves locally and pops with true
      await tester.tap(find.text('Simpan draf'));
      for (int i = 0; i < 40 && popResult == null; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
      }
      await tester.pumpAndSettle();

      expect(popResult, isTrue);
      final savedDraft = await PlanLocalDraftStore.loadDraft('its-tower-2', 5);
      expect(savedDraft, isNotNull);
      expect(savedDraft?['floor_number'], 5);
      final labels = publishedFloor(savedDraft!).places.map((p) => p.name);
      expect(labels, containsAll(['Studio Musik', 'Kelas 502', 'Kelas 506']));

      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(client.dispose);
    },
  );
}
