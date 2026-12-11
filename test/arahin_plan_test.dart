import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navbuilding/ai/gemini_key_storage.dart';
import 'package:navbuilding/arahin/catalog.dart';
import 'package:navbuilding/arahin/plan_ai_standardizer.dart';
import 'package:navbuilding/arahin/plan_editor.dart';
import 'package:navbuilding/arahin/plan_geometry.dart';
import 'package:navbuilding/arahin/plan_symbols.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _MemKeyStorage extends GeminiKeyStorage {
  _MemKeyStorage(this.value);
  String? value;
  @override
  Future<String?> readKey() async => value;
  @override
  Future<void> writeKey(String apiKey) async => value = apiKey;
  @override
  Future<void> deleteKey() async => value = null;
}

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

  test('Graphic library covers all 10 ProcessOn-inspired categories', () {
    expect(SymbolCategory.values.length, 10);
    for (final cat in SymbolCategory.values) {
      expect(
        symbolsForCategory(cat),
        isNotEmpty,
        reason: 'Missing symbols in ${cat.label}',
      );
    }
  });

  test(
    'PlanAiStandardizer normalizes Gemini JSON, snaps angles, clamps bounds, and infers room kinds',
    () async {
      final standardizer = PlanAiStandardizer(
        keyStorage: _MemKeyStorage('mock-key'),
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

      final result = await standardizer.standardize(
        imageBytes: Uint8List.fromList([1, 2, 3, 4]),
      );
      expect(result.source, 'device_key');
      expect(result.suggestedFloorName, 'Lantai 7 Tower 2');
      expect(result.elements.length, 3);
      expect(result.elements[0]['tool'], 'room_rect');
      expect(result.elements[0]['x'], 0.96);
      expect(result.elements[0]['y'], 0.04);
      expect(result.elements[0]['angle'], 90.0);
      expect(result.elements[1]['roomKind'], 'classroom');
      expect(result.elements[1]['angle'], 15.0);
      expect(result.elements[2]['roomKind'], 'toilet');

      final missingKey = PlanAiStandardizer(keyStorage: _MemKeyStorage(null));
      await expectLater(
        () => missingKey.standardize(imageBytes: Uint8List.fromList([1, 2])),
        throwsA(isA<PlanAiException>()),
      );
    },
  );

  testWidgets(
    'Owner places a wall, renders a named PNG and publishes aligned geometry with radiusM',
    (tester) async {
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
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              child: const Text('Studio'),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => PlanEditor(client: client, pin: pin),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Studio'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Nama berkas denah'),
        'Menara',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Nomor lantai'),
        '1',
      );
      final canvas = find.byType(DragTarget<String>);
      await tester.ensureVisible(canvas);
      await tester.tap(canvas);
      await tester.pump();
      expect(find.byTooltip('Hapus elemen'), findsOneWidget);
      await tester.ensureVisible(find.text('Render dan pratinjau'));
      await tester.tap(find.text('Render dan pratinjau'));
      for (
        int i = 0;
        i < 40 && find.text('Simpan berkas PNG').evaluate().isEmpty;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
      }
      await tester.pumpAndSettle();
      await tester.tap(find.text('Simpan berkas PNG'));
      await tester.pump();
      expect(exported!.take(4), [137, 80, 78, 71]);
      await tester.tap(find.text('Pasang ke peta dan terbitkan'));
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
      expect(floor.alignment!.radiusM, 25.0);
      expect(saved!['document']['elements'].single['tool'], 'wall');
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(client.dispose);
    },
  );
}
