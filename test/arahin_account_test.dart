import 'dart:convert';

import 'support/campus_platform.dart';

import 'package:geolocator/geolocator.dart';

import 'arahin_campus_test.dart' show TestLocation;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navbuilding/arahin/app.dart';
import 'package:navbuilding/arahin/campus.dart';
import 'package:navbuilding/arahin/management.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(mockCampusSensors);
  setUp(() {
    final original = GeolocatorPlatform.instance;
    GeolocatorPlatform.instance = TestLocation();
    addTearDown(() => GeolocatorPlatform.instance = original);
  });
  late CampusBuilding building;
  setUpAll(() async => building = await CampusBuilding.load());

  testWidgets(
    '3-stage onboarding requires sign-in for manager from startup and settings, even after old owner pref',
    (tester) async {
      SharedPreferences.setMockInitialValues({'arahin.managerMode': true});
      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://example.test',
          'test',
          httpClient: MockClient(
            (req) async => http.Response('[]', 200, request: req),
          ),
        ),
      ))!;
      await tester.pumpWidget(
        MaterialApp(
          home: CampusShell(building: building, client: client),
        ),
      );
      await tester.pumpAndSettle();

      // Stage 1: Salam pembuka
      expect(find.text('Selamat datang di ARAHIN'), findsOneWidget);
      await tester.ensureVisible(find.text('Lanjut pilih mode'));
      await tester.tap(find.text('Lanjut pilih mode'));
      await tester.pumpAndSettle();

      // Stage 2: Pilih mode -> Pengelola Gedung -> Stage 3 -> Login gate
      await tester.ensureVisible(find.text('Pengelola Gedung'));
      await tester.tap(find.text('Pengelola Gedung'));
      await tester.pumpAndSettle();
      expect(find.text('Ruang kerja pengelola'), findsOneWidget);
      await tester.ensureVisible(find.text('Masuk sebagai pengelola'));
      await tester.tap(find.text('Masuk sebagai pengelola'));
      await tester.pumpAndSettle();
      expect(find.text('Masuk sebagai pengelola'), findsOneWidget);
      expect(find.text('Ajukan klaim'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Back to Stage 2 -> Pengunjung -> Stage 3 -> SensorCheck -> Home
      await tester.tap(find.byTooltip('Kembali'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Pengunjung'));
      await tester.tap(find.text('Pengunjung'));
      await tester.pumpAndSettle();
      expect(find.text('Jelajahi kampus'), findsOneWidget);
      await tester.ensureVisible(find.text('Lanjut ke peta sekitar'));
      await tester.tap(find.text('Lanjut ke peta sekitar'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Lanjutkan'));
      await tester.tap(find.text('Lanjutkan'));
      await tester.pumpAndSettle();

      // Visitor navbar has 3 tabs: Jelajah, Direktori, Pengaturan
      expect(find.text('Jelajah'), findsOneWidget);
      expect(find.text('Direktori'), findsOneWidget);
      expect(find.text('Pengaturan'), findsOneWidget);

      await tester.tap(find.text('Pengaturan'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Mode pemilik gedung'));
      await tester.tap(find.text('Mode pemilik gedung'));
      await tester.pumpAndSettle();
      expect(find.text('Masuk sebagai pengelola'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Mode pemilik gedung'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(client.dispose);
    },
  );

  testWidgets(
    'Signup and resend request the same Android callback and grant no session',
    (tester) async {
      final redirects = <String, String?>{};
      SharedPreferences.setMockInitialValues({});
      final storage = SharedPreferencesGotrueAsyncStorage();
      await storage.getItem(key: 'initialization');
      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://example.test',
          'test',
          authOptions: AuthClientOptions(pkceAsyncStorage: storage),
          httpClient: MockClient((req) async {
            redirects[req.url.path] = req.url.queryParameters['redirect_to'];
            expect(jsonDecode(req.body)['code_challenge_method'], 's256');
            return http.Response(
              jsonEncode({'id': 'pending-user'}),
              200,
              request: req,
            );
          }),
        ),
      ))!;
      await tester.pumpWidget(
        MaterialApp(
          home: ManagementPage(
            client: client,
            buildingId: 'its-tower-2',
            building: building,
            loginOnly: true,
          ),
        ),
      );
      await tester.ensureVisible(find.text('Daftar akun pengelola'));
      await tester.tap(find.text('Daftar akun pengelola'));
      await tester.pump();
      await tester.enterText(find.byType(TextField).first, 'test@example.test');
      await tester.enterText(find.byType(TextField).last, 'test-password');
      await tester.tap(find.byTooltip('Lihat kata sandi'));
      await tester.pump();
      expect(
        tester.widget<TextField>(find.byType(TextField).last).obscureText,
        isFalse,
      );
      await tester.ensureVisible(find.text('Daftar'));
      await tester.tap(find.text('Daftar'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Kirim ulang email konfirmasi'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Kirim ulang email konfirmasi'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kirim ulang email konfirmasi'));
      await tester.pumpAndSettle();
      expect(redirects, {
        '/auth/v1/signup': confirmationRedirect,
        '/auth/v1/resend': confirmationRedirect,
      });
      expect(client.auth.currentSession, isNull);
      expect(find.text('Ajukan klaim'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(client.dispose);
    },
  );
}
