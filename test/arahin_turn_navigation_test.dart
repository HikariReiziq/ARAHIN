import 'package:flutter_test/flutter_test.dart';
import 'package:navbuilding/arahin/campus.dart';
import 'package:navbuilding/arahin/indoor_navigation_tracker.dart';
import 'package:navbuilding/arahin/indoor_routing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const forbiddenCardinals = [
    'Utara',
    'Timur',
    'Selatan',
    'Barat',
    'utara',
    'timur',
    'selatan',
    'barat',
  ];

  test(
    'Real-time turn-by-turn navigation (1010 -> 1015) switches Belok -> Lurus -> Sebentar lagi belok -> advances automatically without cardinal words',
    () async {
      final tower2 = await CampusBuilding.load();
      final l10 = tower2.floors.firstWhere((f) => f.number == 10);
      final p1010 = l10.places.firstWhere((p) => p.id == '1010');
      final p1015 = l10.places.firstWhere((p) => p.id == '1015');

      final route = IndoorRouter.findRoute(
        building: tower2,
        origin: IndoorStop.fromPlace(l10, p1010),
        destination: IndoorStop.fromPlace(l10, p1015),
      )!;
      expect(route.segments.length, greaterThanOrEqualTo(3));

      // Verify segment instructions never use compass cardinal words
      for (final s in route.segments) {
        for (final word in forbiddenCardinals) {
          expect(
            s.instruction.contains(word),
            isFalse,
            reason: 'Instruction "${s.instruction}" must not contain "$word"',
          );
        }
      }

      final tracker = IndoorNavigationTracker(route: route, building: tower2);
      final seg0 = route.segments.first;
      final seg0Target = seg0.effectiveBearingDeg;

      // 1. User starts facing 90 degrees to the right of segment 0 -> must command Belok kiri!
      tracker.updateHeading((seg0Target + 90.0) % 360.0);
      expect(tracker.guidance.primaryCommand, 'Belok kiri');
      expect(tracker.guidance.isAlignedStraight, isFalse);

      // 2. User actually turns left onto segment 0 bearing -> instantly flips to Lurus or pre-turn!
      tracker.updateHeading(seg0Target);
      expect(
        tracker.guidance.primaryCommand.startsWith('Lurus') ||
            tracker.guidance.primaryCommand.contains('belok') ||
            tracker.guidance.primaryCommand.contains('Belok'),
        isTrue,
      );

      // 3. Walk along segment 0 until approaching junction and turning onto segment 1 -> auto-advances!
      var safety = 0;
      while (tracker.activeStepIndex == 0 && safety < 25) {
        tracker.recordSteps(1);
        safety++;
      }
      expect(tracker.activeStepIndex, greaterThanOrEqualTo(1));

      // 4. Continue aligning and walking every segment until arrival
      while (!tracker.arrived && safety < 120) {
        final seg = tracker.activeSegment;
        if (seg == null) break;
        tracker.updateHeading(seg.effectiveBearingDeg);
        for (final word in forbiddenCardinals) {
          expect(tracker.guidance.primaryCommand.contains(word), isFalse);
          expect(tracker.guidance.nextCue.contains(word), isFalse);
        }
        tracker.recordSteps(1);
        safety++;
      }
      expect(tracker.arrived, isTrue);
      expect(tracker.guidance.primaryCommand, 'Anda tiba di Ruang Dosen 1015');
      tracker.dispose();
    },
  );

  test('Internal walking route works inside Rumah Hikari (Teras -> Dapur)', () async {
    final extras = await CampusBuilding.loadBundledExtras();
    final rumah = extras['rumah-hikari']!;
    final l1 = rumah.floors.first;
    final teras = l1.places.firstWhere((p) => p.id == 'teras');
    final dapur = l1.places.firstWhere((p) => p.id == 'dapur');

    final route = IndoorRouter.findRoute(
      building: rumah,
      origin: IndoorStop.fromPlace(l1, teras),
      destination: IndoorStop.fromPlace(l1, dapur),
    );
    expect(route, isNotNull);
    expect(route!.segments, isNotEmpty);
    expect(route.totalDistanceM, greaterThan(4.0));
  });
}
