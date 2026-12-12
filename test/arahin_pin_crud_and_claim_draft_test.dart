import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navbuilding/arahin/brand.dart';
import 'package:navbuilding/arahin/building_plans.dart';
import 'package:navbuilding/arahin/manual_building_picker.dart';
import 'package:navbuilding/arahin/plan_drafts.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _samplePngB64 = base64Encode(
  Uint8List.fromList([
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
    0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
    0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
    0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
    0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
    0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
  ]),
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test(
    'PlanDraftRepository indexes drafts globally across buildings and deletes cleanly',
    () async {
      final fp = footprintFromCenterBox(
        center: const LatLng(-7.33785, 112.78880),
        widthM: 7,
        lengthM: 10,
      );
      final doc = {
        'elements': const [
          {
            'id': 'p1',
            'tool': 'pin',
            'label': 'Ruang Tamu',
            'x': 0.5,
            'y': 0.5,
            'roomKind': 'living',
          },
        ],
        'preview': _samplePngB64,
        'alignment': fp.toAlignmentJson(),
      };

      await PlanDraftRepository.saveDraft(
        client: null,
        buildingId: 'custom-rumah-a',
        buildingName: 'Rumah Tetangga',
        floorNumber: 1,
        name: 'Rumah Tetangga · Lantai 1',
        document: doc,
      );
      await PlanDraftRepository.saveDraft(
        client: null,
        buildingId: 'custom-rumah-b',
        buildingName: 'Rumah Depan',
        floorNumber: 2,
        name: 'Rumah Depan · Lantai 2',
        document: doc,
      );

      final all = await PlanDraftRepository.listAllUserDrafts(null);
      expect(all.length, 2);
      expect(
        all.map((d) => d['building_id']).toSet(),
        containsAll(['custom-rumah-a', 'custom-rumah-b']),
      );

      await PlanDraftRepository.deleteAllForBuilding(
        client: null,
        buildingId: 'custom-rumah-a',
      );
      final remaining = await PlanDraftRepository.listAllUserDrafts(null);
      expect(remaining.length, 1);
      expect(remaining.first['building_id'], 'custom-rumah-b');
    },
  );

  testWidgets(
    'BuildingPlans provides direct Rename/Edit & Delete CRUD for manual typo pins',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);

      final fp = footprintFromCenterBox(
        center: const LatLng(-7.33785, 112.78880),
        widthM: 6,
        lengthM: 8,
      );
      final typoRecord = CustomBuildingRecord(
        id: 'custom-rumah-tentangga-1234',
        name: 'Rumah tentangga',
        category: 'house',
        address: 'Jalan Ubud III',
        center: const LatLng(-7.33785, 112.78880),
        alignmentJson: fp.toAlignmentJson(),
      );
      await CustomBuildingStore.save(typoRecord);
      var changedCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          theme: arahinTheme(),
          home: Builder(
            builder: (ctx) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () {
                    Navigator.push<void>(
                      ctx,
                      MaterialPageRoute(
                        builder: (_) => BuildingPlans(
                          pin: typoRecord.toPin(),
                          client: null,
                          owner: true,
                          canPublish: false,
                          onBuildingChanged: () => changedCount++,
                        ),
                      ),
                    );
                  },
                  child: const Text('Buka Pin'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Buka Pin'));
      await tester.pumpAndSettle();

      // Verify both direct CRUD icons are immediately visible on BuildingPlans
      expect(find.text('Rumah tentangga'), findsOneWidget);
      expect(find.byTooltip('Ubah nama, titik, & kotak peta'), findsOneWidget);
      expect(find.byTooltip('Hapus bangunan'), findsOneWidget);

      // Test direct Delete CRUD
      await tester.tap(find.byTooltip('Hapus bangunan'));
      await tester.pumpAndSettle();
      expect(find.text('Hapus bangunan "Rumah tentangga"?'), findsOneWidget);

      await tester.tap(find.text('Hapus'));
      await tester.pumpAndSettle();

      final listAfter = await CustomBuildingStore.list();
      expect(listAfter, isEmpty);
      expect(changedCount, greaterThanOrEqualTo(1));
      expect(find.text('Buka Pin'), findsOneWidget);
    },
  );
}
