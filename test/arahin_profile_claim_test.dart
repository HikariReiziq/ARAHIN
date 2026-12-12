import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navbuilding/arahin/campus.dart';
import 'package:navbuilding/arahin/management.dart';
import 'package:navbuilding/arahin/user_profile.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('UserVerificationProfile validates NIK, masks middle digits, and computes exact age', () async {
    SharedPreferences.setMockInitialValues({});
    final incomplete = const UserVerificationProfile(
      fullName: 'Hikari',
      ktpNumber: '12345',
    );
    expect(incomplete.hasValidKtp, isFalse);
    expect(incomplete.isCompleteForClaim, isFalse);
    expect(incomplete.missingFields, contains('Nomor KTP (16 digit)'));

    final complete = UserVerificationProfile(
      fullName: 'Hikari Reiziq',
      homeAddress: 'Jalan Ubud III, Surabaya',
      phoneNumber: '081234567890',
      ktpNumber: '3578123456789012',
      socialMedia: '@hikarireiziq',
      birthPlace: 'Surabaya',
      birthDate: DateTime(2004, 10, 20),
    );
    expect(complete.hasValidKtp, isTrue);
    expect(complete.hasValidPhone, isTrue);
    expect(complete.isCompleteForClaim, isTrue);
    expect(complete.maskedKtp, '3578••••••••9012');
    expect(complete.ageYears(DateTime(2026, 12, 12)), 22);
    expect(complete.ageYears(DateTime(2026, 10, 19)), 21);

    await UserProfileRepository.save(null, 'u-1', complete);
    final loaded = await UserProfileRepository.load(null, 'u-1');
    expect(loaded.fullName, 'Hikari Reiziq');
    expect(loaded.ktpNumber, '3578123456789012');

    await UserProfileRepository.clear(null, 'u-1');
    final cleared = await UserProfileRepository.load(null, 'u-1');
    expect(cleared.fullName, isEmpty);
  });

  testWidgets('Signup verification prioritizes email confirmation link over OTP code input', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final storage = SharedPreferencesGotrueAsyncStorage();
    await storage.getItem(key: 'initialization');
    final client = (await tester.runAsync(
      () async => SupabaseClient(
        'https://example.test',
        'sb_publishable_test',
        authOptions: AuthClientOptions(pkceAsyncStorage: storage),
        httpClient: MockClient((req) async {
          return http.Response(
            jsonEncode({'id': 'new-user'}),
            200,
            request: req,
          );
        }),
      ),
    ))!;
    final building = await CampusBuilding.load();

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
    await tester.tap(find.text('Daftar akun pengelola'));
    await tester.pump();
    await tester.enterText(find.byType(TextField).first, 'baru@example.test');
    await tester.enterText(find.byType(TextField).last, 'rahasia123');
    await tester.tap(find.text('Daftar'));
    await tester.pumpAndSettle();

    expect(find.text('Konfirmasi lewat tautan email'), findsOneWidget);
    expect(find.text('Saya sudah klik tautan · Masuk'), findsOneWidget);
    // Optional code field is collapsed until user explicitly expands it
    expect(find.text('Kode verifikasi (opsional)'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(client.dispose);
  });

  testWidgets('Superadmin ClaimReviewDetailPage shows full verification profile, masked NIK toggle, and proof', (tester) async {
    late SupabaseClient client;
    await tester.runAsync(() async {
      client = SupabaseClient(
        'https://example.test',
        'sb_publishable_test',
        httpClient: MockClient((req) async {
          if (req.url.path.endsWith('/arahin_claim_review_detail')) {
            return http.Response(
              jsonEncode({
                'building_id': 'custom-rumah-1',
                'building_name': 'Rumah Jalan Ubud III',
                'building_category': 'house',
                'building_address': 'Surabaya',
                'latitude': -7.3377,
                'longitude': 112.7888,
                'status': 'pending',
                'proof_type': 'Bukti Kepemilikan Rumah / PBB / SHM',
                'proof_note': 'Pemilik rumah 2 lantai',
                'proof_storage_path': null,
                'applicant_id': 'u-99',
                'applicant_email': 'pemilik@example.test',
                'profile': {
                  'full_name': 'Budi Santoso',
                  'home_address': 'Jalan Ubud III No 10',
                  'phone_number': '081234567890',
                  'ktp_number': '3578000011112222',
                  'social_media': '@budisantoso',
                  'birth_place': 'Surabaya',
                  'birth_date': '1998-05-12',
                },
              }),
              200,
              request: req,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response('', 404, request: req);
        }),
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        home: ClaimReviewDetailPage(
          client: client,
          summary: const {
            'building_id': 'custom-rumah-1',
            'building_name': 'Rumah Jalan Ubud III',
            'applicant_id': 'u-99',
            'applicant_email': 'pemilik@example.test',
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Budi Santoso'), findsOneWidget);
    expect(find.text('Jalan Ubud III No 10'), findsOneWidget);
    expect(find.text('3578••••••••2222'), findsOneWidget);
    expect(find.text('@budisantoso'), findsOneWidget);
    expect(find.text('Bukti Kepemilikan Rumah / PBB / SHM'), findsOneWidget);

    await tester.tap(find.text('Lihat'));
    await tester.pump();
    expect(find.text('3578000011112222'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(client.dispose);
  });
}
