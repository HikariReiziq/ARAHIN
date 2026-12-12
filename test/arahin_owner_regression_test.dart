import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navbuilding/arahin/app.dart';
import 'package:navbuilding/arahin/brand.dart';
import 'package:navbuilding/arahin/campus.dart';
import 'package:navbuilding/arahin/floor_view.dart';
import 'package:navbuilding/arahin/instruments.dart';
import 'package:navbuilding/arahin/location.dart';
import 'package:navbuilding/arahin/plan_drafts.dart';
import 'package:navbuilding/arahin/plan_geometry.dart';
import 'package:navbuilding/arahin/voice_search.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/campus_platform.dart';

const _id = 'tpl_corridor_straight_3';
const _pin = Place(id: _id, name: 'Kelas 501', kind: 'classroom', x: 12, y: 9);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late CampusBuilding tower;
  late CampusFloor floor;
  setUpAll(() async {
    tower = await CampusBuilding.load();
    floor = tower.floors.first.copyWith(number: 5, places: [_pin]);
  });
  setUp(() {
    mockCampusSensors();
    SharedPreferences.setMockInitialValues({});
  });

  test('Nomor pin berasal dari kode ruang atau nama, tanpa ID internal', () {
    String label(String id, String name) => compactPlaceLabel(
      Place(id: id, name: name, kind: 'classroom', x: 0, y: 0),
    );
    expect(compactPlaceLabel(_pin), '501');
    expect(label('1797058743882000', 'Ruang Dosen 1019'), '1019');
    expect(label('1797058743882000', 'Kelas 502B'), '502B');
    expect(label('704', 'Kelas 701'), '704');
    expect(label('1001A', 'Studio'), '1001A');
    expect(label(_id, 'Studio Musik'), 'Studio Musik');
    expect(label(_id, _id), 'Ruang');
    expect(label(_id, '1797058743882000'), 'Ruang');
  });

  Future<void> openRoom(
    WidgetTester tester, {
    required ValueChanged<CampusFloor> onUpdate,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 780);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final sensors = Instruments();
    final location = CampusLocation(tower.center, () {});
    addTearDown(sensors.dispose);
    addTearDown(location.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: FloorPage(
          building: CampusBuilding(
            name: tower.name,
            center: tower.center,
            floors: [floor],
          ),
          buildingId: 'its-tower-2',
          floor: floor,
          canEditPlaces: true,
          confirmed: (floor: 5, id: _pin.id, name: _pin.name),
          onConfirm: (_) {},
          onFloor: (_) {},
          onFloorUpdated: onUpdate,
          sensors: sensors,
          location: location,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Kelas 501'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tambah deskripsi / edit ruang'));
    await tester.pumpAndSettle();
    final fields = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(fields.last, 'Studio rekaman');
    await tester.enterText(fields.first, 'Kelas 501A');
    await tester.pump();
  }

  for (final action in ['Simpan', 'Batal', 'Kembali']) {
    testWidgets(
      'Edit ruang dengan keyboard aktif lalu $action melewati animasi dialog',
      (tester) async {
        CampusFloor? updated;
        await openRoom(tester, onUpdate: (value) => updated = value);
        if (action == 'Kembali') {
          await tester.binding.handlePopRoute();
        } else {
          await tester.tap(find.text(action));
        }
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(AlertDialog), findsNothing);
        final saved = await PlaceMetadataOverrideStore.applyToFloor(
          'its-tower-2',
          floor,
        );
        if (action != 'Simpan') {
          expect(updated, isNull);
          expect(saved.places.single.name, _pin.name);
          return;
        }
        expect(updated!.places.single.name, 'Kelas 501A');
        expect(saved.places.single.description, 'Studio rekaman');
        expect(saved.places.single.name, 'Kelas 501A');
        expect(find.text('501A'), findsOneWidget);
        expect(
          find.textContaining('Posisi pilihanmu · Kelas 501A'),
          findsOneWidget,
        );
        final catalog = ArahinVoiceSearchService.buildCatalog({
          'its-tower-2': CampusBuilding(
            name: tower.name,
            center: tower.center,
            floors: [saved],
          ),
        });
        expect(
          ArahinVoiceSearchService.resolveOffline(
            query: '501A',
            catalog: catalog,
          ).destination?.place.id,
          _id,
        );
      },
    );
  }

  test(
    'Studio menerima edit lokal tanpa mengubah dokumen terbit, ID, dan posisi',
    () async {
      const wall = {'tool': 'wall', 'id': 'wall1', 'x': 0.7, 'y': 0.2};
      const pin = {
        'tool': 'pin',
        'id': _id,
        'label': 'Kelas 101',
        'roomKind': 'classroom',
        'description': 'Lama',
        'x': 0.3,
        'y': 0.2,
        'angle': 35,
        'scale': 1.2,
      };
      final row = {
        'floor_number': 5,
        'revision': 'v1',
        'document': {
          'elements': [
            wall,
            pin,
            {...pin, 'id': 'old'},
          ],
          'widthM': 40,
          'lengthM': 60,
          'preview': 'preview',
        },
      };
      await PlaceMetadataOverrideStore.saveOverride(
        buildingId: 'tower',
        floorNumber: 5,
        placeId: _id,
        name: 'Kantor 501',
        kind: 'office',
        description: '',
      );
      await PlaceMetadataOverrideStore.saveOverride(
        buildingId: 'tower',
        floorNumber: 5,
        placeId: 'old',
        deleted: true,
      );
      final edited = await PlaceMetadataOverrideStore.applyToEditorRow(
        'tower',
        row,
      );
      expect(edited['revision'], 'v1');
      expect(edited['document']['elements'], [
        wall,
        {
          ...pin,
          'label': 'Kantor 501',
          'roomKind': 'office',
          'description': '',
        },
      ]);
      expect(publishedFloor(edited).places.single.description, isNull);
      expect(publishedFloor(row).places.first.name, 'Kelas 101');
      expect(publishedFloor(row).places.length, 2);
      expect(
        await PlaceMetadataOverrideStore.applyToEditorRow('other', row),
        same(row),
      );
      await PlaceMetadataOverrideStore.finishEditorSave('tower', 6, edited);
      expect(
        (await PlaceMetadataOverrideStore.loadForFloor('tower', 5)).length,
        2,
      );
      await PlaceMetadataOverrideStore.saveOverride(
        buildingId: 'tower',
        floorNumber: 5,
        placeId: 'old',
        name: 'Perubahan baru',
      );
      await PlaceMetadataOverrideStore.finishEditorSave('tower', 5, edited);
      final remaining = await PlaceMetadataOverrideStore.loadForFloor(
        'tower',
        5,
      );
      expect(remaining.containsKey(_id), isFalse);
      expect(remaining['old']?['name'], 'Perubahan baru');
    },
  );

  testWidgets(
    'Pemilih lantai dan pin fasilitas tidak menutupi nomor Lantai 10 pada 360 dp',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 780);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final sensors = Instruments();
      final location = CampusLocation(tower.center, () {});
      addTearDown(sensors.dispose);
      addTearDown(location.dispose);
      final tenth = tower.floors.singleWhere((f) => f.number == 10);
      await tester.pumpWidget(
        MaterialApp(
          home: FloorPage(
            building: tower,
            floor: tenth,
            canEditPlaces: true,
            confirmed: null,
            onConfirm: (_) {},
            onFloor: (_) {},
            sensors: sensors,
            location: location,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final switcher = tester.getRect(find.byType(ArahinFloorPillSwitcher));
      final rects = <Rect>[];
      for (final p in tenth.places) {
        final pin = find.bySemanticsLabel(p.name);
        final bounds = tester.getRect(pin);
        expect(bounds.overlaps(switcher), isFalse, reason: p.name);
        expect(rects.any(bounds.overlaps), isFalse, reason: p.name);
        rects.add(bounds);
      }
      await tester.tap(find.text('1014'));
      await tester.pumpAndSettle();
      expect(find.text('Ruang Dosen 1014'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Coba lagi memuat denah tanpa mengembalikan Future ke setState', (
    tester,
  ) async {
    const asset = 'assets/arahin/tower2.json';
    rootBundle.evict(asset);
    final messenger = tester.binding.defaultBinaryMessenger;
    final splash = await rootBundle.load('assets/arahin/splash.webp');
    final towerData = await rootBundle.load(asset);
    var attempts = 0;
    messenger.setMockMessageHandler('flutter/assets', (message) async {
      final key = const StringCodec().decodeMessage(message);
      if (key == asset) return ++attempts == 1 ? null : towerData;
      return key == 'assets/arahin/splash.webp' ? splash : null;
    });
    await tester.pumpWidget(const ArahinApp());
    await tester.pumpAndSettle();
    final retry = find.text('Denah gagal dibaca · coba lagi');
    expect(retry, findsOneWidget);
    rootBundle.evict(asset);
    await tester.tap(retry);
    messenger.setMockMessageHandler('flutter/assets', null);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(attempts, 2);
    expect(find.byType(CampusShell), findsOneWidget);
  });
}
