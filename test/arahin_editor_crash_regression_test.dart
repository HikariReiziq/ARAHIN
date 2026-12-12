import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navbuilding/arahin/brand.dart';
import 'package:navbuilding/arahin/catalog.dart';
import 'package:navbuilding/arahin/manual_building_picker.dart';
import 'package:navbuilding/arahin/plan_alignment.dart';
import 'package:navbuilding/arahin/plan_drafts.dart';
import 'package:navbuilding/arahin/plan_editor.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _tinyPng = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
    'PlanAlignmentPage has zero overflow at 360dp phone width and survives orientation & invert toggles cleanly',
    (tester) async {
      // Exact Galaxy A54 logical viewport (360 x 780)
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);

      final center = const LatLng(-7.33785, 112.78880);
      final fp = footprintFromCenterBox(
        center: center,
        widthM: 6,
        lengthM: 8,
        rotationDeg: 0,
      );
      Map<String, dynamic>? result;

      await tester.pumpWidget(
        MaterialApp(
          theme: arahinTheme(),
          home: Builder(
            builder: (ctx) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () async {
                    result = await Navigator.push<Map<String, dynamic>>(
                      ctx,
                      MaterialPageRoute(
                        builder: (_) => PlanAlignmentPage(
                          center: center,
                          preview: _tinyPng,
                          footprint: fp,
                        ),
                      ),
                    );
                  },
                  child: const Text('Buka Arah'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Buka Arah'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Arah & posisi peta'), findsOneWidget);
      expect(find.textContaining('Radius menyatu:'), findsOneWidget);

      // Toggle North heading & mode
      await tester.tap(find.text('Atas = Timur'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.ensureVisible(find.text('Atur 3 sudut'));
      await tester.tap(find.text('Atur 3 sudut'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Geser & skala'));
      await tester.pump(const Duration(milliseconds: 100));

      // Confirm and pop cleanly without _dependents.isEmpty
      await tester.tap(find.text('Gunakan posisi ini'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(result, isNotNull);
      expect(result!['orientationConfirmed'], isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'PlanAlignmentPage handles inverted & degenerate corners without crashing',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);

      final center = const LatLng(-7.33785, 112.78880);
      final fp = footprintFromCenterBox(
        center: center,
        widthM: 6,
        lengthM: 8,
        rotationDeg: 0,
      );
      final inverted = <String, dynamic>{
        'topLeft': [fp.topLeft.latitude, fp.topLeft.longitude],
        'topRight': [fp.bottomLeft.latitude, fp.bottomLeft.longitude],
        'bottomLeft': [fp.topRight.latitude, fp.topRight.longitude],
        'radiusM': 20.0,
      };

      await tester.pumpWidget(
        MaterialApp(
          theme: arahinTheme(),
          home: PlanAlignmentPage(
            center: center,
            preview: _tinyPng,
            initial: inverted,
            footprint: fp,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Perbaiki'), findsOneWidget);

      await tester.tap(find.text('Perbaiki'));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Perbaiki'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'PlanEditor recommend dock renders with zero overflow at 360dp phone width',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);

      final center = const LatLng(-7.33785, 112.78880);
      final fp = footprintFromCenterBox(
        center: center,
        widthM: 6,
        lengthM: 8,
        rotationDeg: 0,
      );
      final pin = BuildingPin(
        id: 'custom-rumah-uji',
        name: 'Rumah Tetangga',
        center: center,
        category: 'house',
        footprintJson: fp.toAlignmentJson(),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: arahinTheme(),
          home: PlanEditor(
            client: null,
            pin: pin,
            canPublish: false,
            initialFootprint: fp,
            openRecommendOnStart: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Rekomendasi AI Sesuai Gedung'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'PlanEditor saves draft cleanly after Pratinjau -> Arah & posisi peta pop without debugNeedsPaint crash',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);

      final center = const LatLng(-7.33785, 112.78880);
      final fp = footprintFromCenterBox(
        center: center,
        widthM: 6,
        lengthM: 8,
        rotationDeg: 0,
      );
      final pin = BuildingPin(
        id: 'custom-rumah-save-uji',
        name: 'Rumah Tetangga',
        center: center,
        category: 'house',
        footprintJson: fp.toAlignmentJson(),
      );
      Object? popResult;

      await tester.pumpWidget(
        MaterialApp(
          theme: arahinTheme(),
          home: Builder(
            builder: (ctx) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () async {
                    popResult = await Navigator.push<Object?>(
                      ctx,
                      MaterialPageRoute(
                        builder: (_) => PlanEditor(
                          client: null,
                          pin: pin,
                          canPublish: false,
                          initialFootprint: fp,
                          openRecommendOnStart: true,
                        ),
                      ),
                    );
                  },
                  child: const Text('Buka Studio'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Buka Studio'));
      await tester.pumpAndSettle();

      // Apply template offline (no client, no Gemini keys)
      await tester.tap(find.text('Rekomendasi AI Sesuai Gedung'));
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 80));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        if (find.text('Dapur').evaluate().isNotEmpty) break;
      }
      await tester.pump(const Duration(milliseconds: 100));

      // Open Pratinjau -> Pasang ke peta & simpan denah -> Gunakan posisi ini
      await tester.tap(find.text('Pratinjau'));
      for (
        var i = 0;
        i < 40 &&
            find.text('Pasang ke peta & simpan denah').evaluate().isEmpty;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
      }
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Pasang ke peta & simpan denah'));
      await tester.tap(find.text('Pasang ke peta & simpan denah'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text('Gunakan posisi ini'));
      for (var i = 0; i < 40 && popResult == null; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
      }

      expect(popResult, isTrue);
      final saved = await PlanLocalDraftStore.listDrafts(pin.id);
      expect(saved.length, 1);
      expect(saved.first['floor_number'], 1);
      expect(tester.takeException(), isNull);
    },
  );
}
