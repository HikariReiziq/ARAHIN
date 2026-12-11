import '../data/models/building_data.dart';

/// A single directed traversal along a graph edge in a computed route.
class RouteStep {
  const RouteStep({
    required this.from,
    required this.to,
    required this.kind,
    required this.walkDistanceM,
    required this.routingCost,
  });

  final BuildingNode from;
  final BuildingNode to;
  final EdgeKind kind;

  /// Physical walking distance in meters (`0.0` for lift/stairs transitions).
  final double walkDistanceM;

  /// A* routing cost (walking meters or vertical transition weight).
  final double routingCost;

  bool get isFloorTransition => kind != EdgeKind.walk;
}

/// Output of A* shortest-path search between two building nodes.
class RouteResult {
  RouteResult({
    required this.origin,
    required this.destination,
    required List<BuildingNode> nodes,
    required List<RouteStep> steps,
    required this.walkingDistanceM,
    required this.totalCost,
  }) : nodes = List.unmodifiable(nodes),
       steps = List.unmodifiable(steps);

  final BuildingNode origin;
  final BuildingNode destination;
  final List<BuildingNode> nodes;
  final List<RouteStep> steps;

  /// Total horizontal walking distance in meters, excluding lift/stairs weights.
  final double walkingDistanceM;

  /// Total A* objective cost including lift/stairs weights.
  final double totalCost;

  /// Floor-change steps (lifts or stairs) traversed in this route.
  List<RouteStep> get floorTransitions =>
      steps.where((s) => s.isFloorTransition).toList(growable: false);

  /// Ordered distinct floors visited along this route.
  List<int> get floorsInvolved {
    final seen = <int>{};
    final result = <int>[];
    for (final node in nodes) {
      if (seen.add(node.floor)) {
        result.add(node.floor);
      }
    }
    return result;
  }

  /// Returns contiguous node polylines for the given [floor].
  List<List<BuildingNode>> floorSegments(int floor) {
    final segments = <List<BuildingNode>>[];
    var current = <BuildingNode>[];
    for (final node in nodes) {
      if (node.floor == floor) {
        current.add(node);
      } else if (current.isNotEmpty) {
        segments.add(List.unmodifiable(current));
        current = <BuildingNode>[];
      }
    }
    if (current.isNotEmpty) {
      segments.add(List.unmodifiable(current));
    }
    return segments;
  }

  /// Whether the path contains a node with the given [nodeId].
  bool containsNode(String nodeId) => nodes.any((n) => n.id == nodeId);
}
