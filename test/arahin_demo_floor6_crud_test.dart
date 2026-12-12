import 'package:flutter_test/flutter_test.dart';
import 'package:navbuilding/arahin/campus.dart';
import 'package:navbuilding/arahin/indoor_routing.dart';
import 'package:navbuilding/arahin/plan_drafts.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Tower 2 ITS bundles Lantai 6 (601..605), Lantai 7 (701 description only), and Lantai 10', () async {
    final tower2 = await CampusBuilding.load();
    final numbers = tower2.floors.map((f) => f.number).toList();
    expect(numbers, containsAll([6, 7, 10]));
    // Lantai 7 stays first for backward-compatible default offline experience
    expect(tower2.floors.first.number, 7);

    final l6 = tower2.floors.firstWhere((f) => f.number == 6);
    final l6Ids = l6.places.map((p) => p.id).toSet();
    expect(l6Ids, containsAll(['601', '602', '603', '604', '605']));
    for (final p in l6.places) {
      expect(p.description, isNull, reason: 'Floor 6 room ${p.id} should be empty by default');
    }

    final l7 = tower2.floors.firstWhere((f) => f.number == 7);
    final r701 = l7.places.firstWhere((p) => p.id == '701');
    expect(r701.description, 'Ruang co-working space dosen');
    for (final p in l7.places.where((p) => p.id != '701')) {
      expect(p.description, isNull, reason: 'Floor 7 room ${p.id} should be empty by default');
    }

    final l10 = tower2.floors.firstWhere((f) => f.number == 10);
    for (final p in l10.places) {
      expect(p.description, isNull, reason: 'Floor 10 room ${p.id} should be empty by default');
    }

    // Multi-floor routing from 601 -> 701 works seamlessly
    final route6to7 = IndoorRouter.findRoute(
      building: tower2,
      origin: IndoorStop.fromPlace(l6, l6.places.firstWhere((p) => p.id == '601')),
      destination: IndoorStop.fromPlace(l7, r701),
    );
    expect(route6to7, isNotNull);
    expect(route6to7!.floorsInvolved, [6, 7]);
  });

  test('Rumah Hikari Lantai 1 bundles all 7 rooms with valid non-inverted map alignment', () async {
    final extras = await CampusBuilding.loadBundledExtras();
    expect(extras.containsKey('rumah-hikari'), isTrue);
    final rumah = extras['rumah-hikari']!;
    expect(rumah.name, 'Rumah Hikari');
    final l1 = rumah.floors.single;
    expect(l1.number, 1);
    expect(l1.alignment, isNotNull);
    expect(l1.alignment!.radiusM, 20.0);

    final align = l1.alignment!;
    final area =
        (align.topRight.longitude - align.topLeft.longitude) *
            (align.bottomLeft.latitude - align.topLeft.latitude) -
        (align.topRight.latitude - align.topLeft.latitude) *
            (align.bottomLeft.longitude - align.topLeft.longitude);
    expect(area, lessThan(0));

    final ids = l1.places.map((p) => p.id).toSet();
    expect(
      ids,
      containsAll([
        'dapur',
        'kamar-mandi',
        'kamar-tidur-1',
        'ruang-tamu',
        'tangga-l1',
        'carport',
        'teras',
      ]),
    );
    for (final p in l1.places) {
      expect(p.description, isNull);
    }
  });

  test('PlaceMetadataOverrideStore supports persistent Update and Delete CRUD for rooms and floors', () async {
    SharedPreferences.setMockInitialValues({});
    final tower2 = await CampusBuilding.load();
    final l10 = tower2.floors.firstWhere((f) => f.number == 10);

    await PlaceMetadataOverrideStore.saveOverride(
      buildingId: 'its-tower-2',
      floorNumber: 10,
      placeId: '1020',
      name: 'Ruang Dosen 1020 (Lab AI)',
      kind: 'office',
      description: 'Ruang konsultasi tugas akhir',
    );
    await PlaceMetadataOverrideStore.saveOverride(
      buildingId: 'its-tower-2',
      floorNumber: 10,
      placeId: 'pantry-stat-l10',
      deleted: true,
    );

    final applied = await PlaceMetadataOverrideStore.applyToFloor('its-tower-2', l10);
    final r1020 = applied.places.firstWhere((p) => p.id == '1020');
    expect(r1020.name, 'Ruang Dosen 1020 (Lab AI)');
    expect(r1020.description, 'Ruang konsultasi tugas akhir');
    expect(applied.places.any((p) => p.id == 'pantry-stat-l10'), isFalse);

    // Bundled floor hide/unhide CRUD
    await PlaceMetadataOverrideStore.hideBundledFloor('its-tower-2', 6);
    expect(await PlaceMetadataOverrideStore.hiddenBundledFloors('its-tower-2'), contains(6));
    await PlaceMetadataOverrideStore.unhideBundledFloor('its-tower-2', 6);
    expect(await PlaceMetadataOverrideStore.hiddenBundledFloors('its-tower-2'), isEmpty);
  });
}
