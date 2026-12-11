import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'assistant_models.dart';
import 'gemini_config.dart';
import 'navigation_tool_executor.dart';

/// Categories of Gemini REST failures for clear UI reporting & offline fallback.
enum GeminiErrorKind {
  missingApiKey,
  unauthorized,
  modelUnavailable,
  rateLimited,
  serverError,
  timeout,
  network,
  invalidResponse,
  toolRoundLimitReached,
}

class GeminiApiException implements Exception {
  const GeminiApiException({
    required this.kind,
    required this.userMessage,
    this.statusCode,
  });

  final GeminiErrorKind kind;
  final String userMessage;
  final int? statusCode;

  /// True when falling back to offline keyword search is appropriate.
  bool get shouldTriggerOfflineFallback => switch (kind) {
        GeminiErrorKind.network ||
        GeminiErrorKind.timeout ||
        GeminiErrorKind.serverError ||
        GeminiErrorKind.rateLimited ||
        GeminiErrorKind.modelUnavailable ||
        GeminiErrorKind.unauthorized ||
        GeminiErrorKind.missingApiKey =>
          true,
        GeminiErrorKind.invalidResponse ||
        GeminiErrorKind.toolRoundLimitReached =>
          false,
      };

  @override
  String toString() => userMessage;
}

/// Output of a completed Gemini conversation turn (potentially across multiple tool rounds).
class GeminiTurnResult {
  const GeminiTurnResult({
    required this.replyText,
    required this.updatedHistory,
    this.routeProposal,
    this.stoppedNavigation = false,
    this.toolRoundsUsed = 0,
  });

  final String replyText;
  final List<Map<String, dynamic>> updatedHistory;
  final RouteProposal? routeProposal;
  final bool stoppedNavigation;
  final int toolRoundsUsed;
}

/// REST client for Gemini `generateContent` with full function-calling support,
/// verbatim `Content` / `thoughtSignature` preservation, 20-second timeout, and
/// a strict 5-round tool execution cap (PRD Section 10 & Prompt 6).
class GeminiRestClient {
  GeminiRestClient({
    required this.apiKey,
    http.Client? httpClient,
    this.timeout = requestTimeout,
    this.maxToolRounds = defaultMaxToolRounds,
  }) : _httpClient = httpClient ?? http.Client();

  /// Active Gemini model constant from centralized [GeminiConfig].
  static const String modelName = GeminiConfig.defaultModelName;

  static Uri get endpointUri => Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/$modelName:generateContent',
      );

  static const Duration requestTimeout = Duration(seconds: 20);
  static const int defaultMaxToolRounds = 5;

  static const String systemInstructionText =
      'Kamu adalah asisten navigasi dalam gedung NavBuilding untuk Tower 2 ITS '
      '(lantai 7: kelas 701–705, toilet; lantai 9: lab 902, 904, toilet; Lift 1, Lift 2, Tangga Darurat 1, Tangga Darurat 2). '
      'Jawab singkat dan jelas dalam Bahasa Indonesia. '
      'Selalu gunakan fungsi (tool) yang tersedia untuk cek posisi, daftar tempat, cari terdekat, memulai rute, atau menghentikan rute. '
      'Jika pengguna ingin pindah lantai tanpa menyebut ruangan spesifik (mis. "ke lantai 9 lewat lift" atau "turun ke lantai 7 lewat tangga"), '
      'panggil start_navigation dengan target_floor dan via_connector ("lift" atau "stairs") — JANGAN memakai lift di lantai asal sebagai tujuan. '
      'Jika pengguna meminta lewat lift atau lewat tangga ke suatu ruangan, sertakan via_connector pada start_navigation. '
      'Jangan pernah mengarang ruangan, posisi, jarak, atau status sensor. '
      'Jika posisi belum diketahui, minta pengguna mengatur posisi lewat Peta atau Scan papan ruangan. '
      'Jika tujuan ambigu, tanyakan klarifikasi singkat. '
      'Jika pertanyaan di luar navigasi gedung Tower 2 ITS, tolak dengan sopan.';

  final String apiKey;
  final http.Client _httpClient;
  final Duration timeout;
  final int maxToolRounds;

  bool get hasApiKey => apiKey.trim().isNotEmpty;

  /// Sends a single minimal text request (`"Balas singkat: OK"`) to verify
  /// that [apiKey] and [modelName] are accepted by the Gemini API.
  ///
  /// Throws [GeminiApiException] with a sanitized, categorized error on failure.
  Future<void> testConnection() async {
    if (!hasApiKey) {
      throw const GeminiApiException(
        kind: GeminiErrorKind.missingApiKey,
        userMessage: 'Atur API key di Debug & Kalibrasi.',
      );
    }

    final payload = <String, dynamic>{
      'contents': [
        {
          'role': 'user',
          'parts': [
            {'text': 'Balas singkat satu kata: OK'},
          ],
        },
      ],
    };

    http.Response response;
    try {
      response = await _httpClient
          .post(
            endpointUri,
            headers: {
              'Content-Type': 'application/json',
              'x-goog-api-key': apiKey,
            },
            body: jsonEncode(payload),
          )
          .timeout(timeout);
    } on TimeoutException {
      throw const GeminiApiException(
        kind: GeminiErrorKind.timeout,
        userMessage: 'Koneksi ke Gemini timeout (20 detik).',
      );
    } on SocketException {
      throw const GeminiApiException(
        kind: GeminiErrorKind.network,
        userMessage: 'Tidak ada koneksi internet untuk menguji Gemini.',
      );
    } on http.ClientException {
      throw const GeminiApiException(
        kind: GeminiErrorKind.network,
        userMessage: 'Gagal terhubung ke server Gemini.',
      );
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw _mapHttpError(response.statusCode, response.body);
    }

    try {
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Root JSON bukan objek');
      }
      _extractModelContent(decoded);
    } on GeminiApiException {
      rethrow;
    } catch (_) {
      throw const GeminiApiException(
        kind: GeminiErrorKind.invalidResponse,
        userMessage: 'Respons JSON dari server Gemini tidak valid.',
      );
    }
  }

  /// Sends [userMessage] along with prior [history] and runs up to [maxToolRounds]
  /// function-calling turns using [executor].
  Future<GeminiTurnResult> sendMessage({
    required String userMessage,
    required List<Map<String, dynamic>> history,
    required NavigationToolExecutor executor,
  }) async {
    if (!hasApiKey) {
      throw const GeminiApiException(
        kind: GeminiErrorKind.missingApiKey,
        userMessage: 'Atur API key di Debug & Kalibrasi.',
      );
    }

    // Work on a deep copy so failed turns never corrupt saved conversation history.
    final workingHistory = history.map(_deepCopyMap).toList();
    workingHistory.add({
      'role': 'user',
      'parts': [
        {'text': userMessage},
      ],
    });

    RouteProposal? latestProposal;
    var stoppedNavigation = false;
    var toolRounds = 0;

    while (true) {
      final responseJson = await _postGenerateContent(workingHistory);
      final modelContent = _extractModelContent(responseJson);

      // Preserve model Content verbatim (including all parts, ordering, and thoughtSignature).
      final preservedModelContent = _deepCopyMap(modelContent);
      preservedModelContent.putIfAbsent('role', () => 'model');
      workingHistory.add(preservedModelContent);

      final parts = preservedModelContent['parts'];
      final partsList = parts is List ? parts : const <dynamic>[];

      final functionCalls = _extractFunctionCalls(partsList);
      if (functionCalls.isEmpty) {
        final replyText = _extractVisibleText(partsList);
        if (replyText.isEmpty && latestProposal == null && !stoppedNavigation) {
          throw const GeminiApiException(
            kind: GeminiErrorKind.invalidResponse,
            userMessage: 'Respons Gemini kosong atau tidak berisi teks.',
          );
        }
        return GeminiTurnResult(
          replyText: replyText.isNotEmpty
              ? replyText
              : _defaultReplyFromSideEffects(latestProposal, stoppedNavigation),
          updatedHistory: workingHistory,
          routeProposal: stoppedNavigation ? null : latestProposal,
          stoppedNavigation: stoppedNavigation,
          toolRoundsUsed: toolRounds,
        );
      }

      toolRounds++;
      if (toolRounds > maxToolRounds) {
        throw const GeminiApiException(
          kind: GeminiErrorKind.toolRoundLimitReached,
          userMessage:
              'Batas maksimal 5 putaran eksekusi fungsi tercapai. Silakan ulangi pertanyaan lebih spesifik.',
        );
      }

      // Execute ALL functionCalls in order and return ALL functionResponses in one user turn.
      final functionResponseParts = <Map<String, dynamic>>[];
      for (final call in functionCalls) {
        final outcome = executor.execute(call.name, call.args);
        if (outcome.stoppedNavigation) {
          stoppedNavigation = true;
          latestProposal = null;
        }
        if (outcome.routeProposal != null) {
          stoppedNavigation = false;
          latestProposal = outcome.routeProposal;
        }

        final functionResponseObj = <String, dynamic>{
          'name': call.name,
          if (call.id != null && call.id!.isNotEmpty) 'id': call.id,
          'response': outcome.response,
        };
        functionResponseParts.add({'functionResponse': functionResponseObj});
      }

      workingHistory.add({
        'role': 'user',
        'parts': functionResponseParts,
      });
    }
  }

  Future<Map<String, dynamic>> _postGenerateContent(
    List<Map<String, dynamic>> contents,
  ) async {
    final payload = <String, dynamic>{
      'systemInstruction': {
        'parts': [
          {'text': systemInstructionText},
        ],
      },
      'contents': contents,
      'tools': [
        {
          'functionDeclarations': NavigationToolExecutor.functionDeclarations,
        },
      ],
    };

    http.Response response;
    try {
      response = await _httpClient
          .post(
            endpointUri,
            headers: {
              'Content-Type': 'application/json',
              'x-goog-api-key': apiKey,
            },
            body: jsonEncode(payload),
          )
          .timeout(timeout);
    } on TimeoutException {
      throw const GeminiApiException(
        kind: GeminiErrorKind.timeout,
        userMessage: 'Gemini sementara tidak tersedia. Pencarian lokal aktif.',
      );
    } on SocketException {
      throw const GeminiApiException(
        kind: GeminiErrorKind.network,
        userMessage: 'Tidak ada koneksi internet. Menggunakan pencarian lokal.',
      );
    } on http.ClientException {
      throw const GeminiApiException(
        kind: GeminiErrorKind.network,
        userMessage:
            'Koneksi ke server Gemini gagal. Menggunakan pencarian lokal.',
      );
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw _mapHttpError(response.statusCode, response.body);
    }

    try {
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Root JSON bukan objek');
      }
      return decoded;
    } catch (_) {
      throw const GeminiApiException(
        kind: GeminiErrorKind.invalidResponse,
        userMessage: 'Respons JSON dari server Gemini tidak valid.',
      );
    }
  }

  GeminiApiException _mapHttpError(int statusCode, String body) {
    String? apiErrorMsg;
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final err = decoded['error'];
        if (err is Map<String, dynamic> && err['message'] is String) {
          apiErrorMsg = (err['message'] as String).trim();
        }
      }
    } catch (_) {
      // Ignore malformed error body.
    }

    // Never include API key in error output.
    final sanitizedDetail = apiErrorMsg == null || apiErrorMsg.isEmpty
        ? ''
        : ' ($apiErrorMsg)';

    if (statusCode == 401 || statusCode == 403) {
      return GeminiApiException(
        kind: GeminiErrorKind.unauthorized,
        statusCode: statusCode,
        userMessage:
            'Autentikasi Gemini gagal (HTTP $statusCode). Periksa API key di Debug & Kalibrasi. Pencarian lokal aktif.',
      );
    }
    if (statusCode == 404) {
      return GeminiApiException(
        kind: GeminiErrorKind.modelUnavailable,
        statusCode: statusCode,
        userMessage:
            'Model $modelName tidak tersedia untuk API key ini (HTTP 404)$sanitizedDetail.',
      );
    }
    if (statusCode == 429) {
      return GeminiApiException(
        kind: GeminiErrorKind.rateLimited,
        statusCode: statusCode,
        userMessage:
            'Kuota Gemini tercapai (HTTP 429). Pencarian lokal aktif sementara.',
      );
    }
    if (statusCode >= 500) {
      return GeminiApiException(
        kind: GeminiErrorKind.serverError,
        statusCode: statusCode,
        userMessage: 'Gemini sementara tidak tersedia. Pencarian lokal aktif.',
      );
    }
    return GeminiApiException(
      kind: GeminiErrorKind.invalidResponse,
      statusCode: statusCode,
      userMessage: 'Permintaan Gemini gagal (HTTP $statusCode)$sanitizedDetail.',
    );
  }

  Map<String, dynamic> _extractModelContent(Map<String, dynamic> responseJson) {
    final candidates = responseJson['candidates'];
    if (candidates is! List || candidates.isEmpty) {
      throw const GeminiApiException(
        kind: GeminiErrorKind.invalidResponse,
        userMessage: 'Gemini tidak mengembalikan kandidat jawaban.',
      );
    }
    final first = candidates.first;
    if (first is! Map<String, dynamic>) {
      throw const GeminiApiException(
        kind: GeminiErrorKind.invalidResponse,
        userMessage: 'Format kandidat respons Gemini tidak valid.',
      );
    }
    final content = first['content'];
    if (content is! Map<String, dynamic>) {
      throw const GeminiApiException(
        kind: GeminiErrorKind.invalidResponse,
        userMessage: 'Kandidat respons Gemini tidak memiliki content.',
      );
    }
    return content;
  }

  List<_ParsedFunctionCall> _extractFunctionCalls(List<dynamic> parts) {
    final calls = <_ParsedFunctionCall>[];
    for (final part in parts) {
      if (part is! Map<String, dynamic>) continue;
      final fc = part['functionCall'];
      if (fc is! Map<String, dynamic>) continue;
      final name = fc['name'];
      if (name is! String || name.isEmpty) continue;
      final rawArgs = fc['args'];
      final args = rawArgs is Map<String, dynamic>
          ? Map<String, dynamic>.from(rawArgs)
          : <String, dynamic>{};
      final rawId = fc['id'];
      final id = rawId is String && rawId.isNotEmpty ? rawId : null;
      calls.add(_ParsedFunctionCall(name: name, args: args, id: id));
    }
    return calls;
  }

  String _extractVisibleText(List<dynamic> parts) {
    final buffer = StringBuffer();
    for (final part in parts) {
      if (part is! Map<String, dynamic>) continue;
      if (part['thought'] == true) continue;
      final text = part['text'];
      if (text is String && text.isNotEmpty) {
        if (buffer.isNotEmpty) buffer.writeln();
        buffer.write(text.trim());
      }
    }
    return buffer.toString().trim();
  }

  String _defaultReplyFromSideEffects(
    RouteProposal? proposal,
    bool stoppedNavigation,
  ) {
    if (stoppedNavigation) {
      return 'Navigasi aktif telah dihentikan.';
    }
    if (proposal != null) {
      return 'Rute ke ${proposal.placeName} (Lt. ${proposal.destinationFloor}) siap.';
    }
    return '';
  }

  static Map<String, dynamic> _deepCopyMap(Map<String, dynamic> source) {
    return jsonDecode(jsonEncode(source)) as Map<String, dynamic>;
  }
}

class _ParsedFunctionCall {
  const _ParsedFunctionCall({
    required this.name,
    required this.args,
    this.id,
  });

  final String name;
  final Map<String, dynamic> args;
  final String? id;
}
