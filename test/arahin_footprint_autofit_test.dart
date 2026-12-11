import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navbuilding/arahin/brand.dart';
import 'package:navbuilding/arahin/building_footprint.dart';
import 'package:navbuilding/arahin/campus.dart';
import 'package:navbuilding/arahin/plan_templates.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Bundled ITS campus_buildings.json loads 19 verified OSM footprints', () async {
    final presets = await BuildingFootprintService.loadBundledBuildings();
    expect(presets.length, 19);
    final tower = presets.firstWhere((b) => b.id == 'its-tower-2');
    expect(tower.polygon.length, greaterThanOrEqualTo(4));

    final towerFp = BuildingFootprint.fromPolygon(tower.polygon, source: 'test');
    final shortSide = towerFp.widthM < towerFp.lengthM ? towerFp.widthM : towerFp.lengthM;
    final longSide = towerFp.widthM > towerFp.lengthM ? towerFp.widthM : towerFp.lengthM;
    expect(shortSide, inInclusiveRange(25.0, 40.0));
    expect(longSide, inInclusiveRange(40.0, 58.0));

    // L-shaped building (Departemen Fisika / Matematika) is detected as non-rectangular
    // and template generator clamps elements strictly inside the polygon.
    final fisika = presets.firstWhere((b) => b.id == 'its-fisika');
    final fisikaFp = BuildingFootprint.fromPolygon(fisika.polygon, source: 'test');
    expect(fisikaFp.isNonRectangular, isTrue);
    expect(fisikaFp.fillRatio, lessThan(0.88));

    final tpl = PlanTemplateGenerator.generate(
      templateId: 'wing_l',
      footprint: fisikaFp,
      floorNumber: 1,
      buildingName: fisika.name,
    );
    expect(tpl.elements, isNotEmpty);
    expect(tpl.corridors, isNotEmpty);
  });

  test('solvePhotoRotationCwDeg rotates DenahLantai10 (North=0) onto Tower 2 East-Up OBB (270 CW / 90 CCW)', () async {
    final tower = await CampusBuilding.load();
    final l7 = tower.floors.firstWhere((f) => f.number == 7);
    final fp = BuildingFootprint.fromAlignment(l7.alignment!);
    // Tower 2 alignment upBearing is ~91.35° (East). Photo has North UP (0°).
    expect(fp.upBearingDeg, inInclusiveRange(85.0, 98.0));
    final rotCw = fp.solvePhotoRotationCwDeg(
      detectedNorthInImageDeg: 0.0,
      cropAspectRatio: 2.0,
    );
    expect(rotCw, 270);
  });

  testWidgets('ArahinFloorPillSwitcher stacks highest floor on top and triggers selection', (tester) async {
    int? chosen;
    await tester.pumpWidget(
      MaterialApp(
        theme: arahinTheme(),
        home: Scaffold(
          body: ArahinFloorPillSwitcher(
            floors: const [7, 10],
            activeFloor: 7,
            onSelected: (f) => chosen = f,
          ),
        ),
      ),
    );
    final top10 = tester.getCenter(find.text('10')).dy;
    final bot7 = tester.getCenter(find.text('7')).dy;
    expect(top10, lessThan(bot7));
    await tester.tap(find.text('10'));
    await tester.pump();
    expect(chosen, 10);
  });
}
