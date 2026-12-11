import 'dart:math' as math;

import '../data/models/building_data.dart';
import 'route_result.dart';

class _NeighborEdge {
  const _NeighborEdge({
    required this.targetId,
    required this.kind,
    required this.walkDistanceM,
    required this.routingCost,
  });

  final String targetId;
  final EdgeKind kind;
  final double walkDistanceM;
  final double routingCost;
}

/// A* pathfinder operating on [BuildingData] graph according to PRD Section 9.
///
/// - `walk` edges use horizontal Euclidean distance as both routing cost and
///   walking distance.
/// - `lift` (default 20) and `stairs` (default 35) edges use their configured
///   weight for routing decisions while contributing `0` meters to
///   [RouteResult.walkingDistanceM].
/// - Heuristic is the horizontal Euclidean distance to the goal node.
class AStarRouter {
  AStarRouter(this.data) : _adjacency = _buildAdjacency(data);

  static const String virtualOriginId = '__USER_POSITION__';
  static const String _virtualProjectionId = '__USER_PROJECTION__';
  static const double _defaultLiftCost = 20.0;
  static const double _defaultStairsCost = 35.0;
  static const double _epsilon = 1e-6;

  final BuildingData data;
  final Map<String, List<_NeighborEdge>> _adjacency;

  static Map<String, List<_NeighborEdge>> _buildAdjacency(BuildingData data) {
    final adj = <String, List<_NeighborEdge>>{
      for (final node in data.nodes) node.id: <_NeighborEdge>[],
    };

    for (final edge in data.edges) {
      final fromNode = data.nodeById(edge.from);
      final toNode = data.nodeById(edge.to);
      if (fromNode == null || toNode == null) {
        continue;
      }

      final double walkDist;
      final double cost;
      switch (edge.kind) {
        case EdgeKind.walk:
          walkDist = _horizontalDistance(fromNode, toNode);
          cost = walkDist;
        case EdgeKind.lift:
          walkDist = 0.0;
          cost = edge.cost ?? _defaultLiftCost;
        case EdgeKind.stairs:
          walkDist = 0.0;
          cost = edge.cost ?? _defaultStairsCost;
      }

      adj[edge.from]!.add(
        _NeighborEdge(
          targetId: edge.to,
          kind: edge.kind,
          walkDistanceM: walkDist,
          routingCost: cost,
        ),
      );
      adj[edge.to]!.add(
        _NeighborEdge(
          targetId: edge.from,
          kind: edge.kind,
          walkDistanceM: walkDist,
          routingCost: cost,
        ),
      );
    }

    return adj;
  }

  static double _horizontalDistance(BuildingNode a, BuildingNode b) {
    final dx = a.x - b.x;
    final dy = a.y - b.y;
    return math.sqrt(dx * dx + dy * dy);
  }

  /// Finds the lowest-cost route from [originId] to [destinationId], or `null`
  /// if either node does not exist or no path connects them.
  ///
  /// When [requiredTransitionKind] is specified (e.g. [EdgeKind.lift]),
  /// vertical floor-change edges of other kinds are excluded.
  RouteResult? findRoute(
    String originId,
    String destinationId, {
    EdgeKind? requiredTransitionKind,
  }) {
    final origin = data.nodeById(originId);
    final goal = data.nodeById(destinationId);
    if (origin == null || goal == null) {
      return null;
    }
    return _runAStar(
      origin: origin,
      goal: goal,
      requiredTransitionKind: requiredTransitionKind,
    );
  }

  /// Finds the lowest-cost route from an arbitrary actual user position
  /// `(x, y, floor)` to [destinationId] by projecting the position onto the
  /// nearest valid walkable edge on [floor].
  ///
  /// The returned [RouteResult] always starts at a virtual origin node at the
  /// exact `(x, y, floor)` coordinates (`id == virtualOriginId`,
  /// `name == 'Posisi saya'`), avoiding unnecessary backtracking to the nearest
  /// discrete graph node and avoiding cutting through rooms.
  RouteResult? findRouteFromPosition({
    required double x,
    required double y,
    required int floor,
    required String destinationId,
    EdgeKind? requiredTransitionKind,
  }) {
    final goal = data.nodeById(destinationId);
    if (goal == null) {
      return null;
    }

    final virtualOrigin = BuildingNode(
      id: virtualOriginId,
      name: 'Posisi saya',
      type: NodeType.corridor,
      floor: floor,
      x: x,
      y: y,
    );

    if (goal.floor == floor &&
        _distance2D(x, y, goal.x, goal.y) <= _epsilon) {
      return RouteResult(
        origin: virtualOrigin,
        destination: goal,
        nodes: [virtualOrigin],
        steps: const [],
        walkingDistanceM: 0.0,
        totalCost: 0.0,
      );
    }

    final extraNodes = <String, BuildingNode>{virtualOriginId: virtualOrigin};
    final extraAdj = <String, List<_NeighborEdge>>{
      virtualOriginId: <_NeighborEdge>[],
    };

    final projection = _projectOntoNearestWalkEdge(x: x, y: y, floor: floor);
    if (projection != null) {
      if (projection.distanceM <= _epsilon) {
        final distA = _distance2D(x, y, projection.from.x, projection.from.y);
        final distB = _distance2D(x, y, projection.to.x, projection.to.y);
        extraAdj[virtualOriginId]!.add(
          _NeighborEdge(
            targetId: projection.from.id,
            kind: EdgeKind.walk,
            walkDistanceM: distA,
            routingCost: distA,
          ),
        );
        extraAdj[virtualOriginId]!.add(
          _NeighborEdge(
            targetId: projection.to.id,
            kind: EdgeKind.walk,
            walkDistanceM: distB,
            routingCost: distB,
          ),
        );
      } else {
        final projNode = BuildingNode(
          id: _virtualProjectionId,
          type: NodeType.corridor,
          floor: floor,
          x: projection.projX,
          y: projection.projY,
        );
        extraNodes[_virtualProjectionId] = projNode;
        extraAdj[virtualOriginId]!.add(
          _NeighborEdge(
            targetId: _virtualProjectionId,
            kind: EdgeKind.walk,
            walkDistanceM: projection.distanceM,
            routingCost: projection.distanceM,
          ),
        );
        final distA = _distance2D(
          projection.projX,
          projection.projY,
          projection.from.x,
          projection.from.y,
        );
        final distB = _distance2D(
          projection.projX,
          projection.projY,
          projection.to.x,
          projection.to.y,
        );
        extraAdj[_virtualProjectionId] = [
          _NeighborEdge(
            targetId: projection.from.id,
            kind: EdgeKind.walk,
            walkDistanceM: distA,
            routingCost: distA,
          ),
          _NeighborEdge(
            targetId: projection.to.id,
            kind: EdgeKind.walk,
            walkDistanceM: distB,
            routingCost: distB,
          ),
        ];
      }
    } else {
      // Fallback if the floor has no walk edges at all: connect to nearest node on floor.
      final floorNodes = data.nodesOnFloor(floor);
      if (floorNodes.isEmpty) return null;
      var best = floorNodes.first;
      var bestDist = _distance2D(x, y, best.x, best.y);
      for (var i = 1; i < floorNodes.length; i++) {
        final n = floorNodes[i];
        final d = _distance2D(x, y, n.x, n.y);
        if (d < bestDist) {
          bestDist = d;
          best = n;
        }
      }
      extraAdj[virtualOriginId]!.add(
        _NeighborEdge(
          targetId: best.id,
          kind: EdgeKind.walk,
          walkDistanceM: bestDist,
          routingCost: bestDist,
        ),
      );
    }

    return _runAStar(
      origin: virtualOrigin,
      goal: goal,
      requiredTransitionKind: requiredTransitionKind,
      extraNodes: extraNodes,
      extraAdjacency: extraAdj,
    );
  }

  /// Finds the best cross-floor route from `(x, y, floor)` to a vertical
  /// connector on [targetFloor] (e.g. "ke lantai 9 lewat lift"), respecting
  /// [requiredTransitionKind] when specified.
  RouteResult? findBestFloorRouteFromPosition({
    required double x,
    required double y,
    required int floor,
    required int targetFloor,
    EdgeKind? requiredTransitionKind,
  }) {
    if (floor == targetFloor) return null;

    final candidateTargetIds = <String>{};
    for (final edge in data.edges) {
      if (edge.kind == EdgeKind.walk) continue;
      if (requiredTransitionKind != null &&
          edge.kind != requiredTransitionKind) {
        continue;
      }
      final from = data.nodeById(edge.from);
      final to = data.nodeById(edge.to);
      if (from == null || to == null) continue;
      if (from.floor == floor && to.floor == targetFloor) {
        candidateTargetIds.add(to.id);
      } else if (to.floor == floor && from.floor == targetFloor) {
        candidateTargetIds.add(from.id);
      }
    }

    RouteResult? bestRoute;
    for (final targetId in candidateTargetIds) {
      final candidate = findRouteFromPosition(
        x: x,
        y: y,
        floor: floor,
        destinationId: targetId,
        requiredTransitionKind: requiredTransitionKind,
      );
      if (candidate == null) continue;
      if (bestRoute == null ||
          candidate.totalCost < bestRoute.totalCost - _epsilon ||
          ((candidate.totalCost - bestRoute.totalCost).abs() <= _epsilon &&
              candidate.walkingDistanceM < bestRoute.walkingDistanceM)) {
        bestRoute = candidate;
      }
    }
    return bestRoute;
  }

  ({
    BuildingNode from,
    BuildingNode to,
    double projX,
    double projY,
    double distanceM,
  })? _projectOntoNearestWalkEdge({
    required double x,
    required double y,
    required int floor,
  }) {
    BuildingNode? bestFrom;
    BuildingNode? bestTo;
    var bestProjX = x;
    var bestProjY = y;
    var bestDist = double.infinity;
    var bestIsCorridorBackbone = false;

    for (final edge in data.edges) {
      if (edge.kind != EdgeKind.walk) continue;
      final a = data.nodeById(edge.from);
      final b = data.nodeById(edge.to);
      if (a == null || b == null) continue;
      if (a.floor != floor || b.floor != floor) continue;

      final abx = b.x - a.x;
      final aby = b.y - a.y;
      final lenSq = abx * abx + aby * aby;
      final double px;
      final double py;
      if (lenSq <= 1e-12) {
        px = a.x;
        py = a.y;
      } else {
        final t = (((x - a.x) * abx + (y - a.y) * aby) / lenSq).clamp(0.0, 1.0);
        px = a.x + t * abx;
        py = a.y + t * aby;
      }
      final dist = _distance2D(x, y, px, py);
      final isBackbone =
          (a.type == NodeType.corridor || a.type == NodeType.stairs) &&
          (b.type == NodeType.corridor || b.type == NodeType.stairs);

      final isBetter =
          dist < bestDist - _epsilon ||
          ((dist - bestDist).abs() <= _epsilon &&
              isBackbone &&
              !bestIsCorridorBackbone);
      if (isBetter) {
        bestDist = dist;
        bestFrom = a;
        bestTo = b;
        bestProjX = px;
        bestProjY = py;
        bestIsCorridorBackbone = isBackbone;
      }
    }

    if (bestFrom == null || bestTo == null) return null;
    return (
      from: bestFrom,
      to: bestTo,
      projX: bestProjX,
      projY: bestProjY,
      distanceM: bestDist,
    );
  }

  static double _distance2D(double x1, double y1, double x2, double y2) {
    final dx = x2 - x1;
    final dy = y2 - y1;
    return math.sqrt(dx * dx + dy * dy);
  }

  RouteResult? _runAStar({
    required BuildingNode origin,
    required BuildingNode goal,
    EdgeKind? requiredTransitionKind,
    Map<String, BuildingNode> extraNodes = const {},
    Map<String, List<_NeighborEdge>> extraAdjacency = const {},
  }) {
    BuildingNode? resolveNode(String id) => extraNodes[id] ?? data.nodeById(id);

    if (origin.id == goal.id) {
      return RouteResult(
        origin: origin,
        destination: goal,
        nodes: [origin],
        steps: const [],
        walkingDistanceM: 0.0,
        totalCost: 0.0,
      );
    }

    final openSet = <String>{origin.id};
    final closedSet = <String>{};
    final cameFromNode = <String, String>{};
    final cameFromEdge = <String, _NeighborEdge>{};
    final gScore = <String, double>{origin.id: 0.0};
    final fScore = <String, double>{
      origin.id: _horizontalDistance(origin, goal),
    };

    while (openSet.isNotEmpty) {
      final currentId = _lowestFScore(openSet, fScore);
      if (currentId == goal.id) {
        return _reconstruct(
          origin: origin,
          goal: goal,
          cameFromNode: cameFromNode,
          cameFromEdge: cameFromEdge,
          resolveNode: resolveNode,
        );
      }

      openSet.remove(currentId);
      closedSet.add(currentId);

      final currentG = gScore[currentId] ?? double.infinity;
      final neighbors =
          extraAdjacency[currentId] ?? _adjacency[currentId] ?? const <_NeighborEdge>[];
      for (final edge in neighbors) {
        if (closedSet.contains(edge.targetId)) {
          continue;
        }
        if (requiredTransitionKind != null &&
            edge.kind != EdgeKind.walk &&
            edge.kind != requiredTransitionKind) {
          continue;
        }
        final tentativeG = currentG + edge.routingCost;
        final existingG = gScore[edge.targetId] ?? double.infinity;
        if (tentativeG < existingG) {
          cameFromNode[edge.targetId] = currentId;
          cameFromEdge[edge.targetId] = edge;
          gScore[edge.targetId] = tentativeG;
          final neighborNode = resolveNode(edge.targetId)!;
          fScore[edge.targetId] =
              tentativeG + _horizontalDistance(neighborNode, goal);
          openSet.add(edge.targetId);
        }
      }
    }

    return null;
  }

  String _lowestFScore(Set<String> openSet, Map<String, double> fScore) {
    late String bestId;
    var bestF = double.infinity;
    for (final id in openSet) {
      final f = fScore[id] ?? double.infinity;
      if (f < bestF) {
        bestF = f;
        bestId = id;
      }
    }
    return bestId;
  }

  RouteResult _reconstruct({
    required BuildingNode origin,
    required BuildingNode goal,
    required Map<String, String> cameFromNode,
    required Map<String, _NeighborEdge> cameFromEdge,
    required BuildingNode? Function(String id) resolveNode,
  }) {
    final reversedNodes = <BuildingNode>[goal];
    final reversedSteps = <RouteStep>[];

    var currentId = goal.id;
    while (cameFromNode.containsKey(currentId)) {
      final prevId = cameFromNode[currentId]!;
      final edge = cameFromEdge[currentId]!;
      final prevNode = resolveNode(prevId)!;
      final currNode = resolveNode(currentId)!;
      reversedNodes.add(prevNode);
      reversedSteps.add(
        RouteStep(
          from: prevNode,
          to: currNode,
          kind: edge.kind,
          walkDistanceM: edge.walkDistanceM,
          routingCost: edge.routingCost,
        ),
      );
      currentId = prevId;
    }

    final nodes = reversedNodes.reversed.toList(growable: false);
    final steps = reversedSteps.reversed.toList(growable: false);
    final walkingDistanceM = steps.fold<double>(
      0.0,
      (sum, step) => sum + step.walkDistanceM,
    );
    final totalCost = steps.fold<double>(
      0.0,
      (sum, step) => sum + step.routingCost,
    );

    return RouteResult(
      origin: origin,
      destination: goal,
      nodes: nodes,
      steps: steps,
      walkingDistanceM: walkingDistanceM,
      totalCost: totalCost,
    );
  }
}
