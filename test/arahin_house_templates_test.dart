import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navbuilding/arahin/manual_building_picker.dart';
import 'package:navbuilding/arahin/plan_intro_sheet.dart';
import 'package:navbuilding/arahin/plan_templates.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('House templates generate residential rooms inside small house footprint', () {
    final houseFp = footprintFromCenterBox(
      center: const LatLng(-7.3377398, 112.7888014),
      widthM: 6.0,
      lengthM: 10.0,
      buildingName: 'Rumah Hikari',
    );

    expect(
      PlanTemplateGenerator.recommendTemplateId(
        houseFp,
        category: 'house',
        floorNumber: 1,
      ),
      'house_floor1',
    );
    expect(
      PlanTemplateGenerator.recommendTemplateId(
        houseFp,
        category: 'house',
        floorNumber: 2,
      ),
      'house_upper',
    );

    final fl1 = PlanTemplateGenerator.generate(
      templateId: 'house_floor1',
      footprint: houseFp,
      floorNumber: 1,
      buildingName: 'Rumah Hikari',
    );
    final pinKinds1 = fl1.elements
        .where((e) => e['tool'] == 'pin')
        .map((e) => e['roomKind'])
        .toSet();
    expect(pinKinds1, containsAll(['kitchen', 'bedroom', 'living', 'garage', 'toilet', 'stairs']));
    expect(fl1.corridors, isNotEmpty);

    final fl2 = PlanTemplateGenerator.generate(
      templateId: 'house_upper',
      footprint: houseFp,
      floorNumber: 2,
      buildingName: 'Rumah Hikari',
    );
    final pinKinds2 = fl2.elements
        .where((e) => e['tool'] == 'pin')
        .map((e) => e['roomKind'])
        .toSet();
    expect(pinKinds2, containsAll(['bedroom', 'living', 'balcony', 'stairs']));

    final kost = PlanTemplateGenerator.generate(
      templateId: 'boarding_house',
      footprint: houseFp,
      floorNumber: 1,
      buildingName: 'Kost Melati',
    );
    expect(
      kost.elements.where((e) => e['tool'] == 'pin' && e['roomKind'] == 'bedroom').length,
      6,
    );
  });

  testWidgets('PlanIntroSheet explains mandatory North orientation & manual overlay honestly', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final fp = footprintFromCenterBox(
      center: const LatLng(-7.3377, 112.7888),
      widthM: 8.0,
      lengthM: 12.0,
    );
    FloorIntroAction? chosen;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              onPressed: () async {
                chosen = await PlanIntroSheet.showIfNeeded(
                  ctx,
                  buildingName: 'Rumah Uji',
                  footprint: fp,
                );
              },
              child: const Text('Buka'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Buka'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Wajib tentukan arah Utara'), findsOneWidget);
    expect(find.textContaining('tidak dipasang otomatis'), findsOneWidget);
    expect(find.text('Mulai dari Template / Rekomendasi AI'), findsOneWidget);
    expect(find.text('Gambar Manual di Kanvas'), findsOneWidget);

    await tester.ensureVisible(
      find.text('Mulai dari Template / Rekomendasi AI'),
    );
    await tester.tap(find.text('Mulai dari Template / Rekomendasi AI'));
    await tester.pumpAndSettle();
    expect(chosen, FloorIntroAction.templateOrAi);
  });
}
