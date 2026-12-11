import '../data/models/building_data.dart';
import 'assistant_models.dart';
import 'navigation_tool_executor.dart';

/// Result produced by the offline keyword/alias fallback engine.
class OfflineFallbackResult {
  const OfflineFallbackResult({
    required this.text,
    this.routeProposal,
    this.clarificationOptions = const [],
    this.stoppedNavigation = false,
  });

  final String text;
  final RouteProposal? routeProposal;
  final List<BuildingNode> clarificationOptions;
  final bool stoppedNavigation;
}

/// Deterministic offline Indonesian navigation assistant backed by
/// `building.json` `aliases` and [NavigationToolExecutor] (A* routing).
class OfflineNavigationFallback {
  const OfflineNavigationFallback({
    required this.building,
    required this.executor,
  });

  final BuildingData building;
  final NavigationToolExecutor executor;

  static final RegExp _roomCodeRegex = RegExp(r'(?<!\d)(70[1-5]|90[24])(?!\d)');
  static final RegExp _anyNumberRegex = RegExp(r'(?<!\d)(\d{3,5})(?!\d)');
  static final RegExp _floor7Regex = RegExp(r'\b(lt\.?\s*7|lantai\s*7)\b');
  static final RegExp _floor9Regex = RegExp(r'\b(lt\.?\s*9|lantai\s*9)\b');

  OfflineFallbackResult handle(String input) {
    final normalized = input.trim().toLowerCase();
    if (normalized.isEmpty) {
      return const OfflineFallbackResult(
        text: 'Tulis tujuan ruangan yang ingin Anda cari di Tower 2 ITS.',
      );
    }

    // 1. Stop navigation intent.
    if (_isStopCommand(normalized)) {
      final outcome = executor.execute('stop_navigation', const {});
      return OfflineFallbackResult(
        text: outcome.response['message'] as String? ??
            'Navigasi telah dihentikan.',
        stoppedNavigation: outcome.stoppedNavigation,
      );
    }

    // 2. Current location query.
    if (_isLocationQuery(normalized)) {
      final outcome = executor.execute('get_current_location', const {});
      final hasPos = outcome.response['has_position'] == true;
      if (!hasPos) {
        return const OfflineFallbackResult(
          text:
              'Posisi Anda belum diketahui. Silakan atur posisi terlebih dahulu lewat layar Peta atau Scan papan ruangan.',
        );
      }
      final floor = outcome.response['floor'];
      final nearest = outcome.response['nearest_place_name'];
      return OfflineFallbackResult(
        text: 'Anda berada di Lantai $floor, dekat $nearest.',
      );
    }

    // 3. List places query (checked before floor-transfer so "daftar ruangan lantai 9" lists places).
    if (normalized.contains('daftar') ||
        normalized.contains('ruangan apa') ||
        normalized.contains('tempat apa')) {
      final floor = _extractFloor(normalized);
      final outcome = executor.execute(
        'list_places',
        {'floor': ?floor},
      );
      final places = (outcome.response['places'] as List<dynamic>? ?? const []);
      final names = places
          .map((p) => '${(p as Map)['name']} (Lt. ${p['floor']})')
          .join(', ');
      return OfflineFallbackResult(
        text: 'Daftar tempat tersedia: $names.',
      );
    }

    final viaConnector =
        NavigationToolExecutor.parseConnectorPreference(normalized);

    // 4. Explicit room code with strict digit boundaries (rejects 1701 / 7010).
    final codeMatches = _roomCodeRegex
        .allMatches(normalized)
        .map((m) => m.group(1)!)
        .toSet()
        .toList();
    if (codeMatches.length == 1) {
      final code = codeMatches.single;
      final node = building.destinationNodes().firstWhere(
            (n) => n.ocr?.toUpperCase() == code.toUpperCase(),
          );
      return _buildNavigationReply(node, viaConnector: viaConnector);
    } else if (codeMatches.length > 1) {
      final nodes = codeMatches
          .map(
            (c) => building.destinationNodes().firstWhere(
                  (n) => n.ocr?.toUpperCase() == c.toUpperCase(),
                ),
          )
          .toList(growable: false);
      return OfflineFallbackResult(
        text: 'Ada beberapa ruangan yang disebut. Tujuan mana yang Anda maksud?',
        clarificationOptions: nodes,
      );
    }

    // Guard against longer/unknown room numbers (e.g. 1701, 7010, 801).
    if (_anyNumberRegex.hasMatch(normalized) &&
        !_floor7Regex.hasMatch(normalized) &&
        !_floor9Regex.hasMatch(normalized)) {
      return const OfflineFallbackResult(
        text:
            'Nomor ruangan tersebut tidak tersedia. Ruangan yang didukung: 701–705 (Lt. 7), 902 dan 904 (Lt. 9), serta Toilet.',
      );
    }

    // 5. Toilet intent ("aku kebelet kencing", "toilet terdekat", "wc", etc.).
    if (_isToiletIntent(normalized)) {
      return _handleCategoryIntent(
        normalized: normalized,
        apiType: 'toilet',
        label: 'toilet',
        preferNearest: true,
        viaConnector: viaConnector,
      );
    }

    // 6. Explicit alias match (specific places like "lift 1", "tangga darurat 2").
    final specificMatches = _matchSpecificPlacesByAliases(normalized);
    if (specificMatches.length == 1) {
      return _buildNavigationReply(
        specificMatches.single,
        viaConnector: viaConnector,
      );
    }
    if (specificMatches.length > 1) {
      if (normalized.contains('terdekat')) {
        final firstType = _typeString(specificMatches.first.type);
        if (firstType != null) {
          return _handleCategoryIntent(
            normalized: normalized,
            apiType: firstType,
            label: firstType,
            preferNearest: true,
            viaConnector: viaConnector,
          );
        }
      }
      return OfflineFallbackResult(
        text:
            'Ada beberapa tempat yang cocok. Silakan pilih tujuan yang Anda maksud:',
        clarificationOptions: specificMatches,
      );
    }

    // 7. Cross-floor transfer intent ("ingin ke lantai 9 lewat lift", "ke lantai 7 lewat tangga", "naik ke lantai 9").
    final requestedFloor = _extractFloor(normalized);
    final mentionsRoomCategory = normalized.contains('lab') ||
        normalized.contains('laboratorium') ||
        normalized.contains('kelas');
    if (requestedFloor != null && !mentionsRoomCategory) {
      return _buildFloorTransferReply(
        targetFloor: requestedFloor,
        viaConnector: viaConnector,
      );
    }

    // 8. Category queries ("lab", "kelas", "lift", "tangga").
    if (normalized.contains('lab') || normalized.contains('laboratorium')) {
      return _handleCategoryIntent(
        normalized: normalized,
        apiType: 'lab',
        label: 'lab',
        preferNearest: normalized.contains('terdekat'),
        viaConnector: viaConnector,
      );
    }
    if (normalized.contains('kelas')) {
      return _handleCategoryIntent(
        normalized: normalized,
        apiType: 'class',
        label: 'kelas',
        preferNearest: normalized.contains('terdekat'),
        viaConnector: viaConnector,
      );
    }
    if (normalized.contains('lift') || normalized.contains('elevator')) {
      return _handleCategoryIntent(
        normalized: normalized,
        apiType: 'lift',
        label: 'lift',
        preferNearest: normalized.contains('terdekat'),
      );
    }
    if (normalized.contains('tangga')) {
      return _handleCategoryIntent(
        normalized: normalized,
        apiType: 'stairs',
        label: 'tangga darurat',
        preferNearest: normalized.contains('terdekat'),
      );
    }

    // 9. Polite refusal for out-of-scope questions.
    return const OfflineFallbackResult(
      text:
          'Maaf, saya hanya dapat membantu navigasi dalam gedung Tower 2 ITS (lantai 7 dan 9). Coba sebutkan ruangan seperti "antar ke 904" atau "toilet terdekat".',
    );
  }

  OfflineFallbackResult _handleCategoryIntent({
    required String normalized,
    required String apiType,
    required String label,
    required bool preferNearest,
    EdgeKind? viaConnector,
  }) {
    final requestedFloor = _extractFloor(normalized);
    final matchingNodes = building.destinationNodes().where((n) {
      if (_typeString(n.type) != apiType) return false;
      if (requestedFloor != null && n.floor != requestedFloor) return false;
      return true;
    }).toList(growable: false);

    if (matchingNodes.length == 1) {
      return _buildNavigationReply(
        matchingNodes.single,
        viaConnector: viaConnector,
      );
    }

    if (preferNearest) {
      final nearestOutcome =
          executor.execute('find_nearest', {'type': apiType});
      if (nearestOutcome.response['ok'] == true) {
        final placeId = nearestOutcome.response['place_id'] as String;
        final node = building.nodeById(placeId)!;
        return _buildNavigationReply(node, viaConnector: viaConnector);
      }
      if (nearestOutcome.response['needs_position'] == true) {
        return OfflineFallbackResult(
          text:
              'Posisi Anda belum diketahui untuk menghitung $label terdekat. Silakan set posisi di Peta/Scan atau pilih langsung:',
          clarificationOptions: matchingNodes,
        );
      }
    }

    return OfflineFallbackResult(
      text: 'Ada beberapa $label di Tower 2 ITS. Mana yang ingin Anda tuju?',
      clarificationOptions: matchingNodes,
    );
  }

  OfflineFallbackResult _buildFloorTransferReply({
    required int targetFloor,
    EdgeKind? viaConnector,
  }) {
    final navOutcome = executor.execute('start_navigation', {
      'target_floor': targetFloor,
      if (viaConnector != null) 'via_connector': viaConnector.name,
    });
    if (navOutcome.response['already_on_floor'] == true) {
      return OfflineFallbackResult(
        text: navOutcome.response['message'] as String? ??
            'Anda sudah berada di Lantai $targetFloor.',
      );
    }
    final proposal = navOutcome.routeProposal;
    if (proposal == null) {
      return OfflineFallbackResult(
        text: navOutcome.response['error'] as String? ??
            'Rute ke Lantai $targetFloor tidak tersedia.',
      );
    }
    if (proposal.requiresPosition) {
      return OfflineFallbackResult(
        text:
            'Tujuan ke Lantai $targetFloor siap, tetapi posisi Anda belum diketahui. Set posisi dulu lewat Peta atau Scan papan ruangan.',
        routeProposal: proposal,
      );
    }
    final distStr = '${proposal.walkingDistanceM!.toStringAsFixed(1)} m';
    final viaPart = proposal.viaConnectorName != null
        ? ' lewat ${proposal.viaConnectorName}'
        : '';
    return OfflineFallbackResult(
      text:
          'Rute ke Lantai ${proposal.destinationFloor}$viaPart siap, perkiraan jarak jalan $distStr. Ketuk "Mulai rute" untuk membuka Finder.',
      routeProposal: proposal,
    );
  }

  OfflineFallbackResult _buildNavigationReply(
    BuildingNode node, {
    EdgeKind? viaConnector,
  }) {
    final navOutcome = executor.execute('start_navigation', {
      'place_id': node.id,
      if (viaConnector != null) 'via_connector': viaConnector.name,
    });
    final proposal = navOutcome.routeProposal;
    if (proposal == null) {
      return OfflineFallbackResult(
        text: navOutcome.response['error'] as String? ??
            'Rute ke ${node.name ?? node.id} tidak tersedia.',
      );
    }

    if (proposal.requiresPosition) {
      return OfflineFallbackResult(
        text:
            'Tujuan ${proposal.placeName} (Lt. ${proposal.destinationFloor}) siap, tetapi posisi Anda belum diketahui. Set posisi dulu lewat Peta atau Scan papan ruangan.',
        routeProposal: proposal,
      );
    }

    final distStr = '${proposal.walkingDistanceM!.toStringAsFixed(1)} m';
    final viaPart = proposal.viaConnectorName != null
        ? ' lewat ${proposal.viaConnectorName}'
        : '';
    return OfflineFallbackResult(
      text:
          'Rute ke ${proposal.placeName} (Lt. ${proposal.destinationFloor})$viaPart siap, perkiraan jarak jalan $distStr. Ketuk "Mulai rute" untuk membuka Finder.',
      routeProposal: proposal,
    );
  }

  List<BuildingNode> _matchSpecificPlacesByAliases(String normalized) {
    final requestedFloor = _extractFloor(normalized);
    final matches = <BuildingNode>[];

    for (final node in building.destinationNodes()) {
      if (requestedFloor != null && node.floor != requestedFloor) continue;
      final nameLower = (node.name ?? '').toLowerCase();
      if (nameLower.isNotEmpty && _containsPhrase(normalized, nameLower)) {
        matches.add(node);
        continue;
      }
      // Check specific aliases (those with a digit or >= 2 words, avoiding generic "kelas"/"lab").
      for (final alias in node.aliases) {
        final a = alias.toLowerCase().trim();
        final isSpecific = RegExp(r'\d').hasMatch(a);
        if (isSpecific && _containsPhrase(normalized, a)) {
          matches.add(node);
          break;
        }
      }
    }

    return matches;
  }

  static bool _containsPhrase(String text, String phrase) {
    final escaped = RegExp.escape(phrase);
    return RegExp('(?<![a-z0-9])$escaped(?![a-z0-9])').hasMatch(text);
  }

  static int? _extractFloor(String text) {
    if (_floor7Regex.hasMatch(text)) return 7;
    if (_floor9Regex.hasMatch(text)) return 9;
    return null;
  }

  static bool _isStopCommand(String text) {
    return text.contains('hentikan navigasi') ||
        text.contains('stop navigasi') ||
        text.contains('batalkan rute') ||
        text.contains('batal navigasi') ||
        text == 'berhenti' ||
        text == 'stop';
  }

  static bool _isLocationQuery(String text) {
    return text.contains('posisi saya') ||
        text.contains('posisi aku') ||
        text.contains('lokasi sekarang') ||
        text.contains('di mana saya') ||
        text.contains('dimana saya') ||
        text.contains('di mana aku') ||
        text.contains('dimana aku');
  }

  static bool _isToiletIntent(String text) {
    return text.contains('kebelet') ||
        text.contains('kencing') ||
        text.contains('pipis') ||
        text.contains('buang air') ||
        text.contains('toilet') ||
        RegExp(r'\bwc\b').hasMatch(text) ||
        text.contains('kamar mandi');
  }

  static String? _typeString(NodeType type) {
    return switch (type) {
      NodeType.classRoom => 'class',
      NodeType.lab => 'lab',
      NodeType.toilet => 'toilet',
      NodeType.lift => 'lift',
      NodeType.stairs => 'stairs',
      NodeType.corridor => null,
    };
  }
}
