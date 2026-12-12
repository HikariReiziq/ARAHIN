import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navbuilding/arahin/campus.dart';
import 'package:navbuilding/arahin/catalog.dart';
import 'package:navbuilding/arahin/management.dart';
import 'package:navbuilding/arahin/plan_editor.dart';
import 'package:navbuilding/arahin/survey.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Survey median and range use only measured runs', () {
    expect(surveyStats([]), isNull);
    expect(surveyStats([10, 11, 9]), (median: 10.0, min: 9.0, max: 11.0));
    expect(surveyStats([12, 9]), (median: 10.5, min: 9.0, max: 12.0));
  });

  testWidgets(
    'A survey without sensor permission persists a manual arrival without a fabricated distance',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('flutter.baseflow.com/permissions/methods'),
        (call) async => {
          for (final permission in call.arguments as List) permission: 0,
        },
      );
      final building = CampusBuilding.fromJson({
        'name': 'Tower 2 ITS',
        'latitude': 0.0,
        'longitude': 0.0,
        'floors': [
          {
            'number': 7,
            'image': 'unused',
            'widthM': 20,
            'lengthM': 40,
            'places': [
              {
                'id': 'lift',
                'name': 'Lift Statistika',
                'kind': 'lift',
                'xM': 1,
                'yM': 1,
              },
              {
                'id': '704',
                'name': 'Kelas 704',
                'kind': 'classroom',
                'xM': 2,
                'yM': 2,
              },
            ],
          },
        ],
      });
      await tester.pumpWidget(
        MaterialApp(
          home: SurveyPage(building: building, userId: 'test-user'),
        ),
      );
      await tester.pumpAndSettle();
      for (final (index, place) in [(0, 'Lift Statistika'), (1, 'Kelas 704')]) {
        await tester.tap(
          find.byType(DropdownButtonFormField<String>).at(index),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(place).last);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Saya di checkpoint awal · mulai'));
      await tester.pumpAndSettle();
      expect(find.text('Kedatangan dapat dicatat manual.'), findsOneWidget);
      await tester.tap(find.text('Saya sampai di Kelas 704'));
      await tester.pumpAndSettle();
      final data = (await SharedPreferences.getInstance()).getStringList(
        'arahin.survey.test-user.its-tower-2',
      )!;
      final log = jsonDecode(data.single);
      expect(log['from'], 'lift');
      expect(log['to'], '704');
      expect(log['floor'], 7);
      expect(log['meters'], isNull);
      expect(log['steps'], isNull);
    },
  );

  testWidgets(
    'Review displays draft indicator and submits the displayed building and applicant after confirmation',
    (tester) async {
      String? decision;
      late SupabaseClient client;
      await tester.runAsync(() async {
        client = SupabaseClient(
          'https://example.test',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            final rows = [
              {
                'building_id': towerId,
                'building_name': 'Tower 2 ITS',
                'applicant_email': 'manager@example.test',
                'applicant_id': 'owner-id',
                'created_at': '2026-12-11T08:00:00Z',
                'has_draft': true,
                'draft_floor_number': 1,
                'draft_plan_name': 'Lobi Lantai 1',
              },
            ];
            if (request.url.path.endsWith('/arahin_review_claim')) {
              final data = jsonDecode(request.body);
              expect(data['target_building'], towerId);
              expect(data['applicant'], 'owner-id');
              decision = data['decision'];
              return http.Response('', 204, request: request);
            }
            return http.Response(
              jsonEncode(decision == null ? rows : []),
              200,
              request: request,
            );
          }),
        );
      });
      await tester.pumpWidget(
        MaterialApp(home: ClaimReviewPage(client: client)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Perbarui'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('manager@example.test'), findsOneWidget);
      expect(find.textContaining('Pratinjau denah awal · L1'), findsOneWidget);
      await tester.tap(find.text('Setujui'));
      await tester.pumpAndSettle();
      expect(decision, isNull);
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Setujui'),
        ),
      );
      await tester.pumpAndSettle();
      expect(decision, 'approved');
      expect(find.text('Belum ada klaim untuk ditinjau.'), findsOneWidget);
      await tester.runAsync(client.dispose);
    },
  );

  testWidgets(
    'Review shows explicit conflict message when building already has an approved owner (23505)',
    (tester) async {
      late SupabaseClient client;
      await tester.runAsync(() async {
        client = SupabaseClient(
          'https://example.test',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            if (request.url.path.endsWith('/arahin_review_claim')) {
              return http.Response(
                jsonEncode({
                  'code': '23505',
                  'message': 'duplicate key value violates unique constraint',
                }),
                409,
                request: request,
                headers: {'content-type': 'application/json'},
              );
            }
            return http.Response(
              jsonEncode([
                {
                  'building_id': towerId,
                  'building_name': 'Tower 2 ITS',
                  'applicant_email': 'manager2@example.test',
                  'applicant_id': 'owner-2',
                  'created_at': '2026-12-11T08:00:00Z',
                },
              ]),
              200,
              request: request,
            );
          }),
        );
      });
      await tester.pumpWidget(
        MaterialApp(home: ClaimReviewPage(client: client)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Setujui'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Setujui'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Gedung ini sudah memiliki pengelola disetujui.'),
        findsOneWidget,
      );
      await tester.runAsync(client.dispose);
    },
  );

  test(
    'A guest receives cloud coordinates and can reopen the cached catalog offline',
    () async {
      SharedPreferences.setMockInitialValues({});
      var online = true;
      final httpClient = MockClient((request) async {
        if (!online) throw http.ClientException('offline');
        final data = switch (request.url.path) {
          '/rest/v1/buildings' => [
            {
              'id': towerId,
              'name': 'Tower 2 ITS',
              'latitude': -7.2852,
              'longitude': 112.7953,
            },
          ],
          '/rest/v1/rpc/arahin_managed_buildings' => [
            {'building_id': towerId},
          ],
          _ => throw StateError('Unexpected request ${request.url.path}'),
        };
        return http.Response(
          jsonEncode(data),
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      });
      final client = SupabaseClient(
        'https://example.test',
        'sb_publishable_test',
        httpClient: httpClient,
      );
      final live = CampusCatalog(client);
      await live.refresh();
      expect(
        live.pins.firstWhere((p) => p.id == towerId).center.latitude,
        -7.2852,
      );
      expect(live.pins.length, greaterThan(1));
      expect(live.managed, contains(towerId));
      live.dispose();
      online = false;
      final cached = CampusCatalog(client);
      await cached.refresh();
      expect(cached.hasCatalog, isTrue);
      expect(cached.pins.any((p) => p.id == towerId), isTrue);
      expect(cached.status, contains('offline'));
      expect(cached.managed, isNull);
      cached.dispose();
      await client.dispose();
    },
  );

  testWidgets(
    'Building claim requires an initial floor plan draft and calls arahin_submit_claim_with_plan',
    (tester) async {
      final png1x1 = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAYAAABytg0kAAAAFElEQVR4nGOUCHP4z8DAwMDEAAUAGOABsUmk4y8AAAAASUVORK5CYII=',
      );
      Map<String, dynamic>? submittedPayload;
      String? claimStatus;
      final sessionJson = jsonEncode({
        'access_token': 'header.payload.sig',
        'token_type': 'bearer',
        'expires_in': 3600,
        'expires_at':
            DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/
            1000,
        'refresh_token': 'refresh',
        'user': {
          'id': 'owner-1',
          'aud': 'authenticated',
          'role': 'authenticated',
          'email': 'owner@example.test',
          'app_metadata': {'provider': 'email'},
          'user_metadata': <String, dynamic>{},
          'created_at': '2026-12-11T00:00:00Z',
        },
      });
      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://example.test',
          'sb_publishable_test',
          httpClient: MockClient((req) async {
            if (req.url.path.endsWith('/building_claims')) {
              return http.Response(
                claimStatus == null ? '' : jsonEncode({'status': claimStatus}),
                200,
                request: req,
                headers: {'content-type': 'application/json'},
              );
            }
            if (req.url.path.endsWith('/arahin_is_superadmin')) {
              return http.Response('false', 200, request: req);
            }
            if (req.url.path.endsWith('/arahin_submit_claim_with_plan')) {
              submittedPayload = jsonDecode(req.body);
              claimStatus = 'pending';
              return http.Response('', 204, request: req);
            }
            return http.Response('[]', 200, request: req);
          }),
        ),
      ))!;
      await tester.runAsync(() => client.auth.recoverSession(sessionJson));
      final building = await CampusBuilding.load();
      final pin = BuildingPin.fromJson({
        'id': 'its-uji-klaim',
        'name': 'Gedung Uji ARAHIN',
        'latitude': -7.2856,
        'longitude': 112.7957,
      });

      // Without draft: Ajukan klaim button must be disabled, and real building name shown.
      await tester.pumpWidget(
        MaterialApp(
          home: ManagementPage(
            client: client,
            buildingId: pin.id,
            building: building,
            pin: pin,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Gedung Uji ARAHIN'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Gedung Uji ARAHIN'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.widgetWithText(FilledButton, 'Ajukan klaim'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      final disabledBtn = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Ajukan klaim'),
      );
      expect(disabledBtn.onPressed, isNull);

      // With initial floor plan draft: Ajukan klaim submits atomic RPC with floor payload.
      final draft = PlanDraftBundle(
        floorNumber: 1,
        name: 'Lantai 1 Uji',
        document: {
          'elements': [
            {
              'id': '1',
              'tool': 'wall',
              'label': 'Dinding',
              'x': 0.5,
              'y': 0.5,
              'scale': 1.0,
              'angle': 0.0,
            },
          ],
          'preview': base64Encode(png1x1),
          'alignment': {
            'verified': true,
            'radiusM': 30.0,
            'topLeft': [-7.2855, 112.7956],
            'topRight': [-7.2855, 112.7958],
            'bottomLeft': [-7.2857, 112.7956],
          },
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          home: ManagementPage(
            key: const ValueKey('with-draft'),
            client: client,
            buildingId: pin.id,
            building: building,
            pin: pin,
            initialDraft: draft,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Ajukan klaim'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Ajukan klaim'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ajukan klaim'));
      await tester.pumpAndSettle();
      expect(submittedPayload?['target_building'], 'its-uji-klaim');
      expect(submittedPayload?['target_floor'], 1);
      expect(submittedPayload?['plan_name'], 'Lantai 1 Uji');
      expect(
        submittedPayload?['plan_document']?['alignment']?['radiusM'],
        30.0,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(client.dispose);
    },
  );
}
