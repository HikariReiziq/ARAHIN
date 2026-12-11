import '../data/models/building_data.dart';
import '../positioning/positioning_math.dart';
import '../positioning/positioning_providers.dart';
import '../positioning/positioning_state.dart';
import '../routing/astar_router.dart';
import 'assistant_models.dart';

/// Outcome of executing a single local navigation tool call.
class ToolExecutionOutcome {
  const ToolExecutionOutcome({
    required this.response,
    this.routeProposal,
    this.stoppedNavigation = false,
  });

  final Map<String, dynamic> response;
  final RouteProposal? routeProposal;
  final bool stoppedNavigation;
}

/// Structured cross-floor travel intent parsed from user text or tool args.
class FloorTransferIntent {
  const FloorTransferIntent({
    required this.targetFloor,
    this.viaConnector,
  });

  final int targetFloor;
  final EdgeKind? viaConnector;
}

/// Executes the 5 PRD Section 10 navigation functions strictly against local
/// [BuildingData], [AStarRouter], and actual [UserPosition].
class NavigationToolExecutor {
  const NavigationToolExecutor({
    required this.building,
    required this.router,
    required this.getCurrentPosition,
    required this.onStopNavigation,
    this.userInput,
  });

  final BuildingData building;
  final AStarRouter router;
  final UserPosition? Function() getCurrentPosition;
  final void Function() onStopNavigation;

  /// Optional latest user text, used as a structural safeguard so cross-floor
  /// lift/stairs requests cannot accidentally terminate on the origin floor.
  final String? userInput;

  static final RegExp _floor7Regex = RegExp(r'\b(lt\.?\s*7|lantai\s*7)\b');
  static final RegExp _floor9Regex = RegExp(r'\b(lt\.?\s*9|lantai\s*9)\b');
  static final RegExp _viaLiftRegex = RegExp(
    r'\b(lewat|pakai|pake|naik|turun|via|dengan|menggunakan)\s+(lift|elevator)\b',
  );
  static final RegExp _viaStairsRegex = RegExp(
    r'\b(lewat|pakai|pake|naik|turun|via|dengan|menggunakan)\s+tangga(\s+darurat)?\b',
  );

  /// Extracts an explicit vertical connector preference (`lift` or `stairs`)
  /// from Indonesian user text, if present.
  static EdgeKind? parseConnectorPreference(String text) {
    final lower = text.trim().toLowerCase();
    if (_viaLiftRegex.hasMatch(lower)) return EdgeKind.lift;
    if (_viaStairsRegex.hasMatch(lower)) return EdgeKind.stairs;
    if (lower.contains('lift') || lower.contains('elevator')) {
      return EdgeKind.lift;
    }
    if (lower.contains('tangga')) {
      return EdgeKind.stairs;
    }
    return null;
  }

  /// Extracts a requested floor (7 or 9) and optional connector preference
  /// (`lift` or `stairs`) from user text, e.g. "ingin ke lantai 9 lewat lift".
  static FloorTransferIntent? parseFloorTransferIntent(String text) {
    final lower = text.trim().toLowerCase();
    int? targetFloor;
    if (_floor9Regex.hasMatch(lower) && !_floor7Regex.hasMatch(lower)) {
      targetFloor = 9;
    } else if (_floor7Regex.hasMatch(lower) && !_floor9Regex.hasMatch(lower)) {
      targetFloor = 7;
    }
    if (targetFloor == null) return null;
    return FloorTransferIntent(
      targetFloor: targetFloor,
      viaConnector: parseConnectorPreference(lower),
    );
  }

  static const Set<String> supportedTypes = {
    'class',
    'lab',
    'toilet',
    'lift',
    'stairs',
  };

  /// Official Gemini REST `generateContent` `functionDeclarations` schema.
  static List<Map<String, dynamic>> get functionDeclarations => [
        {
          'name': 'get_current_location',
          'description':
              'Mendapatkan lantai saat ini dan titik ruangan terdekat dari posisi aktual pengguna.',
          'parameters': {
            'type': 'OBJECT',
            'properties': <String, dynamic>{},
          },
        },
        {
          'name': 'list_places',
          'description':
              'Menampilkan daftar tempat nyata di Tower 2 ITS berdasarkan lantai dan/atau jenis tempat.',
          'parameters': {
            'type': 'OBJECT',
            'properties': {
              'floor': {
                'type': 'INTEGER',
                'description': 'Nomor lantai opsional (7 atau 9).',
              },
              'type': {
                'type': 'STRING',
                'description':
                    'Jenis tempat opsional: class, lab, toilet, lift, atau stairs.',
                'enum': ['class', 'lab', 'toilet', 'lift', 'stairs'],
              },
            },
          },
        },
        {
          'name': 'find_nearest',
          'description':
              'Mencari tempat terdekat berdasarkan jenis menggunakan rute A* dari posisi aktual pengguna.',
          'parameters': {
            'type': 'OBJECT',
            'properties': {
              'type': {
                'type': 'STRING',
                'description':
                    'Jenis tempat: class, lab, toilet, lift, atau stairs.',
                'enum': ['class', 'lab', 'toilet', 'lift', 'stairs'],
              },
            },
            'required': ['type'],
          },
        },
        {
          'name': 'start_navigation',
          'description':
              'Menyiapkan rute navigasi ke place_id tertentu atau ke target_floor lintas lantai (mis. "ke lantai 9 lewat lift") dan menampilkan kartu Mulai rute.',
          'parameters': {
            'type': 'OBJECT',
            'properties': {
              'place_id': {
                'type': 'STRING',
                'description':
                    'ID node tujuan yang valid dari building.json (mis. L9_904, L7_WC). Opsional jika target_floor diisi.',
              },
              'target_floor': {
                'type': 'INTEGER',
                'description':
                    'Nomor lantai tujuan (7 atau 9) untuk perjalanan pindah lantai tanpa ruangan spesifik (mis. "ke lantai 9 lewat lift").',
              },
              'via_connector': {
                'type': 'STRING',
                'description':
                    'Jenis konektor vertikal yang diminta pengguna: lift atau stairs.',
                'enum': ['lift', 'stairs'],
              },
            },
          },
        },
        {
          'name': 'stop_navigation',
          'description': 'Menghentikan rute navigasi aktif saat ini.',
          'parameters': {
            'type': 'OBJECT',
            'properties': <String, dynamic>{},
          },
        },
      ];

  /// Validates and executes [functionName] with [args].
  ToolExecutionOutcome execute(
    String functionName,
    Map<String, dynamic> args,
  ) {
    return switch (functionName) {
      'get_current_location' => _getCurrentLocation(),
      'list_places' => _listPlaces(args),
      'find_nearest' => _findNearest(args),
      'start_navigation' => _startNavigation(args),
      'stop_navigation' => _stopNavigation(),
      _ => ToolExecutionOutcome(
          response: {
            'ok': false,
            'error': 'Fungsi "$functionName" tidak didukung.',
          },
        ),
    };
  }

  ToolExecutionOutcome _getCurrentLocation() {
    final pos = getCurrentPosition();
    if (pos == null) {
      return const ToolExecutionOutcome(
        response: {
          'ok': true,
          'has_position': false,
          'message':
              'Posisi pengguna belum diketahui. Minta pengguna menentukan posisi lewat Peta atau Scan papan ruangan.',
        },
      );
    }

    final floorPlaces = building
        .destinationNodes()
        .where((n) => n.floor == pos.floor)
        .toList(growable: false);

    BuildingNode? nearest;
    var bestDist = double.infinity;
    for (final node in floorPlaces) {
      final d = PositioningMath.distance2D(pos.x, pos.y, node.x, node.y);
      if (d < bestDist) {
        bestDist = d;
        nearest = node;
      }
    }

    return ToolExecutionOutcome(
      response: {
        'ok': true,
        'has_position': true,
        'floor': pos.floor,
        'x': double.parse(pos.x.toStringAsFixed(2)),
        'y': double.parse(pos.y.toStringAsFixed(2)),
        if (nearest != null) 'nearest_place_id': nearest.id,
        if (nearest != null) 'nearest_place_name': nearest.name ?? nearest.id,
        if (nearest != null)
          'distance_to_nearest_m': double.parse(bestDist.toStringAsFixed(1)),
      },
    );
  }

  ToolExecutionOutcome _listPlaces(Map<String, dynamic> args) {
    int? floorFilter;
    if (args.containsKey('floor') && args['floor'] != null) {
      final rawFloor = args['floor'];
      if (rawFloor is! num || rawFloor != rawFloor.roundToDouble()) {
        return const ToolExecutionOutcome(
          response: {
            'ok': false,
            'error': 'Argumen "floor" harus berupa angka lantai bulat (7 atau 9).',
          },
        );
      }
      floorFilter = rawFloor.toInt();
      if (!building.floors.contains(floorFilter)) {
        return ToolExecutionOutcome(
          response: {
            'ok': false,
            'error':
                'Lantai $floorFilter tidak tersedia. Lantai yang didukung: ${building.floors.join(", ")}.',
          },
        );
      }
    }

    NodeType? typeFilter;
    if (args.containsKey('type') && args['type'] != null) {
      final rawType = args['type'];
      if (rawType is! String ||
          !supportedTypes.contains(rawType.toLowerCase())) {
        return const ToolExecutionOutcome(
          response: {
            'ok': false,
            'error':
                'Argumen "type" tidak valid. Gunakan: class, lab, toilet, lift, atau stairs.',
          },
        );
      }
      typeFilter = _nodeTypeFromApiString(rawType.toLowerCase());
    }

    final places = building.destinationNodes().where((node) {
      if (floorFilter != null && node.floor != floorFilter) return false;
      if (typeFilter != null && node.type != typeFilter) return false;
      return true;
    }).map((node) {
      return {
        'id': node.id,
        'name': node.name ?? node.id,
        'floor': node.floor,
        'type': _apiStringFromNodeType(node.type),
      };
    }).toList(growable: false);

    return ToolExecutionOutcome(
      response: {
        'ok': true,
        'count': places.length,
        'places': places,
      },
    );
  }

  ToolExecutionOutcome _findNearest(Map<String, dynamic> args) {
    final rawType = args['type'];
    if (rawType is! String || !supportedTypes.contains(rawType.toLowerCase())) {
      return const ToolExecutionOutcome(
        response: {
          'ok': false,
          'error':
              'Argumen "type" wajib dan harus salah satu dari: class, lab, toilet, lift, stairs.',
        },
      );
    }

    final pos = getCurrentPosition();
    if (pos == null) {
      return const ToolExecutionOutcome(
        response: {
          'ok': false,
          'needs_position': true,
          'error':
              'Posisi pengguna belum diketahui. Minta pengguna set posisi lewat Peta atau Scan terlebih dahulu.',
        },
      );
    }

    final targetType = _nodeTypeFromApiString(rawType.toLowerCase());
    final candidates = building
        .destinationNodes()
        .where((n) => n.type == targetType)
        .toList(growable: false);

    if (candidates.isEmpty) {
      return ToolExecutionOutcome(
        response: {
          'ok': false,
          'error': 'Tidak ada tempat dengan jenis "$rawType" di data gedung.',
        },
      );
    }

    BuildingNode? bestNode;
    FinderGuidance? bestGuidance;
    var bestScore = double.infinity;

    for (final candidate in candidates) {
      final guidance = computeFinderGuidance(
        building: building,
        router: router,
        position: pos,
        headingDeg: 90.0,
        destination: candidate,
      );
      if (guidance == null) continue;
      // Compare using A* totalCost (respects lift/stairs preference) while
      // reporting walking distance without lift/stairs weights.
      final score = guidance.route.totalCost;
      if (score < bestScore) {
        bestScore = score;
        bestNode = candidate;
        bestGuidance = guidance;
      }
    }

    if (bestNode == null || bestGuidance == null) {
      return const ToolExecutionOutcome(
        response: {
          'ok': false,
          'error': 'Tidak ditemukan rute A* ke tempat tersebut.',
        },
      );
    }

    final via = bestGuidance.activeTransition?.from.name ??
        bestGuidance.activeTransition?.from.id;

    return ToolExecutionOutcome(
      response: {
        'ok': true,
        'place_id': bestNode.id,
        'name': bestNode.name ?? bestNode.id,
        'floor': bestNode.floor,
        'walking_distance_m':
            double.parse(bestGuidance.remainingWalkDistanceM.toStringAsFixed(1)),
        'via': ?via,
      },
    );
  }

  ToolExecutionOutcome _startNavigation(Map<String, dynamic> args) {
    final rawPlaceId = args['place_id'];
    final hasPlaceId = rawPlaceId is String && rawPlaceId.trim().isNotEmpty;

    int? argTargetFloor;
    if (args.containsKey('target_floor') && args['target_floor'] != null) {
      final rawFloor = args['target_floor'];
      if (rawFloor is! num || rawFloor != rawFloor.roundToDouble()) {
        return const ToolExecutionOutcome(
          response: {
            'ok': false,
            'error':
                'Argumen "target_floor" harus berupa angka lantai bulat (7 atau 9).',
          },
        );
      }
      argTargetFloor = rawFloor.toInt();
      if (!building.floors.contains(argTargetFloor)) {
        return ToolExecutionOutcome(
          response: {
            'ok': false,
            'error':
                'Lantai $argTargetFloor tidak tersedia. Lantai yang didukung: ${building.floors.join(", ")}.',
          },
        );
      }
    }

    EdgeKind? requiredTransitionKind;
    if (args.containsKey('via_connector') && args['via_connector'] != null) {
      final rawVia = args['via_connector'];
      if (rawVia is! String) {
        return const ToolExecutionOutcome(
          response: {
            'ok': false,
            'error': 'Argumen "via_connector" harus berupa "lift" atau "stairs".',
          },
        );
      }
      requiredTransitionKind = switch (rawVia.trim().toLowerCase()) {
        'lift' || 'elevator' => EdgeKind.lift,
        'stairs' || 'tangga' => EdgeKind.stairs,
        _ => null,
      };
      if (requiredTransitionKind == null) {
        return const ToolExecutionOutcome(
          response: {
            'ok': false,
            'error': 'Argumen "via_connector" harus berupa "lift" atau "stairs".',
          },
        );
      }
    }

    final parsedFromInput =
        userInput != null ? parseFloorTransferIntent(userInput!) : null;
    final connectorFromInput =
        userInput != null ? parseConnectorPreference(userInput!) : null;
    // Preserve explicit connector preference from user input if tool omitted it.
    requiredTransitionKind ??= connectorFromInput;

    // Pure floor-transfer navigation ("ke lantai 9 lewat lift").
    if (!hasPlaceId) {
      if (argTargetFloor != null) {
        return _startFloorTransferNavigation(
          targetFloor: argTargetFloor,
          requiredTransitionKind: requiredTransitionKind,
        );
      }
      return const ToolExecutionOutcome(
        response: {
          'ok': false,
          'error':
              'Argumen "place_id" atau "target_floor" wajib diisi dengan tujuan yang valid.',
        },
      );
    }

    final target = building.nodeById(rawPlaceId.trim());
    if (target == null || target.type == NodeType.corridor) {
      return ToolExecutionOutcome(
        response: {
          'ok': false,
          'error':
              'Tempat dengan place_id "$rawPlaceId" tidak ditemukan di data gedung.',
        },
      );
    }

    final pos = getCurrentPosition();

    // Structural safeguard: if the model passed a lift/stairs connector on the
    // origin floor while the user or tool requested a different target floor
    // (e.g. "ke lantai 9 lewat lift" -> model called L7_LIFT1), promote it to
    // the proper cross-floor connector on the requested target floor.
    final explicitTargetFloor = argTargetFloor ?? parsedFromInput?.targetFloor;
    final isOriginFloorConnector =
        (target.type == NodeType.lift || target.type == NodeType.stairs) &&
        explicitTargetFloor != null &&
        target.floor != explicitTargetFloor;
    if (isOriginFloorConnector) {
      final kind =
          requiredTransitionKind ??
          (target.type == NodeType.lift ? EdgeKind.lift : EdgeKind.stairs);
      return _startFloorTransferNavigation(
        targetFloor: explicitTargetFloor,
        requiredTransitionKind: kind,
      );
    }

    if (pos == null) {
      final proposal = RouteProposal(
        placeId: target.id,
        placeName: target.name ?? target.id,
        destinationFloor: target.floor,
        requiresPosition: true,
        requiredTransitionKind: requiredTransitionKind,
      );
      return ToolExecutionOutcome(
        routeProposal: proposal,
        response: {
          'ok': true,
          'place_id': target.id,
          'name': target.name ?? target.id,
          'floor': target.floor,
          'has_position': false,
          'message':
              'Tujuan valid, tetapi posisi pengguna belum diketahui. Minta pengguna set posisi lewat Peta atau Scan sebelum memulai navigasi.',
        },
      );
    }

    final guidance = computeFinderGuidance(
      building: building,
      router: router,
      position: pos,
      headingDeg: 90.0,
      destination: target,
      requiredTransitionKind: requiredTransitionKind,
    );
    if (guidance == null) {
      return const ToolExecutionOutcome(
        response: {
          'ok': false,
          'error': 'Rute A* ke tujuan tersebut tidak ditemukan.',
        },
      );
    }

    final walkDist =
        double.parse(guidance.remainingWalkDistanceM.toStringAsFixed(1));
    final via = guidance.activeTransition?.from.name ??
        guidance.activeTransition?.from.id;

    final proposal = RouteProposal(
      placeId: target.id,
      placeName: target.name ?? target.id,
      destinationFloor: target.floor,
      walkingDistanceM: walkDist,
      viaConnectorName: via,
      originFloor: pos.floor,
      requiresPosition: false,
      requiredTransitionKind: requiredTransitionKind,
    );

    return ToolExecutionOutcome(
      routeProposal: proposal,
      response: {
        'ok': true,
        'place_id': target.id,
        'name': target.name ?? target.id,
        'floor': target.floor,
        'origin_floor': pos.floor,
        'has_position': true,
        'walking_distance_m': walkDist,
        'via': ?via,
      },
    );
  }

  ToolExecutionOutcome _startFloorTransferNavigation({
    required int targetFloor,
    EdgeKind? requiredTransitionKind,
  }) {
    final pos = getCurrentPosition();
    final targetNodeType = requiredTransitionKind == EdgeKind.stairs
        ? NodeType.stairs
        : NodeType.lift;

    if (pos == null) {
      final fallbackTarget = building.destinationNodes().firstWhere(
        (n) => n.floor == targetFloor && n.type == targetNodeType,
        orElse: () => building.destinationNodes().firstWhere(
          (n) =>
              n.floor == targetFloor &&
              (n.type == NodeType.lift || n.type == NodeType.stairs),
        ),
      );
      final proposal = RouteProposal(
        placeId: fallbackTarget.id,
        placeName: fallbackTarget.name ?? fallbackTarget.id,
        destinationFloor: targetFloor,
        requiresPosition: true,
        requiredTransitionKind: requiredTransitionKind,
      );
      return ToolExecutionOutcome(
        routeProposal: proposal,
        response: {
          'ok': true,
          'place_id': fallbackTarget.id,
          'name': fallbackTarget.name ?? fallbackTarget.id,
          'floor': targetFloor,
          'has_position': false,
          if (requiredTransitionKind != null)
            'via_connector': requiredTransitionKind.name,
          'message':
              'Tujuan ke Lantai $targetFloor siap, tetapi posisi pengguna belum diketahui. Minta pengguna set posisi lewat Peta atau Scan sebelum memulai navigasi.',
        },
      );
    }

    if (pos.floor == targetFloor) {
      return ToolExecutionOutcome(
        response: {
          'ok': true,
          'already_on_floor': true,
          'floor': targetFloor,
          'message': 'Anda sudah berada di Lantai $targetFloor.',
        },
      );
    }

    final route = router.findBestFloorRouteFromPosition(
      x: pos.x,
      y: pos.y,
      floor: pos.floor,
      targetFloor: targetFloor,
      requiredTransitionKind: requiredTransitionKind,
    );
    if (route == null) {
      final connectorLabel = switch (requiredTransitionKind) {
        EdgeKind.lift => 'lift',
        EdgeKind.stairs => 'tangga',
        _ => 'konektor lantai',
      };
      return ToolExecutionOutcome(
        response: {
          'ok': false,
          'error':
              'Tidak ditemukan rute ke Lantai $targetFloor lewat $connectorLabel.',
        },
      );
    }

    final target = route.destination;
    final walkDist = double.parse(route.walkingDistanceM.toStringAsFixed(1));
    final transition =
        route.floorTransitions.isNotEmpty ? route.floorTransitions.first : null;
    final via = transition?.from.name ?? transition?.from.id;

    final proposal = RouteProposal(
      placeId: target.id,
      placeName: target.name ?? target.id,
      destinationFloor: target.floor,
      walkingDistanceM: walkDist,
      viaConnectorName: via,
      originFloor: pos.floor,
      requiresPosition: false,
      requiredTransitionKind: requiredTransitionKind,
    );

    return ToolExecutionOutcome(
      routeProposal: proposal,
      response: {
        'ok': true,
        'place_id': target.id,
        'name': target.name ?? target.id,
        'floor': target.floor,
        'origin_floor': pos.floor,
        'has_position': true,
        'walking_distance_m': walkDist,
        'via': ?via,
        if (requiredTransitionKind != null)
          'via_connector': requiredTransitionKind.name,
      },
    );
  }

  ToolExecutionOutcome _stopNavigation() {
    onStopNavigation();
    return const ToolExecutionOutcome(
      stoppedNavigation: true,
      response: {
        'ok': true,
        'message': 'Navigasi aktif telah dihentikan.',
      },
    );
  }

  static NodeType _nodeTypeFromApiString(String type) {
    return switch (type) {
      'class' => NodeType.classRoom,
      'lab' => NodeType.lab,
      'toilet' => NodeType.toilet,
      'lift' => NodeType.lift,
      'stairs' => NodeType.stairs,
      _ => throw ArgumentError.value(type, 'type'),
    };
  }

  static String _apiStringFromNodeType(NodeType type) {
    return switch (type) {
      NodeType.classRoom => 'class',
      NodeType.lab => 'lab',
      NodeType.toilet => 'toilet',
      NodeType.lift => 'lift',
      NodeType.stairs => 'stairs',
      NodeType.corridor => 'corridor',
    };
  }
}
