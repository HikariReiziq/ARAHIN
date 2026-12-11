import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:navbuilding/arahin/gemini_key_pool.dart';

void main() {
  test('Auto-detects Vertex AI Express (AQ.) vs Gemini Developer API (AIza) endpoints', () {
    final vertexUri = GeminiKeyPoolRouter.endpointForKey(
      'AQ.mockVertexKey',
      'gemini-2.5-flash',
    );
    expect(vertexUri.host, 'aiplatform.googleapis.com');
    expect(
      vertexUri.path,
      '/v1/publishers/google/models/gemini-2.5-flash:generateContent',
    );

    final studioUri = GeminiKeyPoolRouter.endpointForKey(
      'AIzaMockStudioKey',
      'gemini-2.5-flash',
    );
    expect(studioUri.host, 'generativelanguage.googleapis.com');
    expect(studioUri.path, '/v1beta/models/gemini-2.5-flash:generateContent');
  });

  test('Balances load across multiple keys and fails over seamlessly on HTTP 429', () async {
    final usedKeys = <String>[];
    var now = DateTime.utc(2026, 12, 11, 10, 0, 0);
    var failFirstKeyWith429 = false;

    final router = GeminiKeyPoolRouter(
      keys: const ['AQ.primary-test', 'AQ.backup-test'],
      clock: () => now,
      maxRpmPerKey: 2,
      httpClient: MockClient((req) async {
        final key = req.headers['x-goog-api-key'] ?? '';
        usedKeys.add(key);
        if (failFirstKeyWith429 && key == 'AQ.primary-test') {
          return http.Response(
            '{"error":{"message":"rate limit"}}',
            429,
            headers: const {'retry-after': '45'},
          );
        }
        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {'text': '{"ok":true}'},
                  ],
                },
              },
            ],
            'usageMetadata': {'totalTokenCount': 1200},
          }),
          200,
        );
      }),
    );

    // Call 1 -> key 0, Call 2 -> key 1 (least-loaded round-robin!)
    final r1 = await router.generateContent(requestBody: const {});
    final r2 = await router.generateContent(requestBody: const {});
    expect(r1.keyIndex, 0);
    expect(r2.keyIndex, 1);

    // Advance 65s so sliding minute window resets, then trigger 429 on primary.
    now = now.add(const Duration(seconds: 65));
    failFirstKeyWith429 = true;
    final r3 = await router.generateContent(requestBody: const {});
    expect(r3.keyIndex, 1);
    expect(usedKeys.last, 'AQ.backup-test');

    // Primary key should now be marked coolingDown.
    final snap = router.usageSnapshots();
    expect(snap[0].coolingDown, isTrue);
    expect(snap[1].coolingDown, isFalse);
  });

  test('Enforces local RPM ceiling and avoids calling exhausted key', () async {
    final now = DateTime.utc(2026, 12, 11, 11, 0, 0);
    final router = GeminiKeyPoolRouter(
      keys: const ['AQ.k1', 'AQ.k2'],
      clock: () => now,
      maxRpmPerKey: 1,
      httpClient: MockClient(
        (_) async => http.Response(
          jsonEncode({'candidates': [], 'usageMetadata': {'totalTokenCount': 500}}),
          200,
        ),
      ),
    );

    final a = await router.generateContent(requestBody: const {});
    final b = await router.generateContent(requestBody: const {});
    expect({a.keyIndex, b.keyIndex}, {0, 1});

    // 3rd call within the same minute hits local RPM guard without spamming API.
    await expectLater(
      () => router.generateContent(requestBody: const {}),
      throwsA(isA<GeminiPoolException>()),
    );
  });
}
