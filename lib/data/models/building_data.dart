/// Immutable data models representing `assets/building.json`.
class BuildingData {
  BuildingData({
    required this.version,
    required this.building,
    required this.barometer,
    required List<int> floors,
    required List<BuildingNode> nodes,
    required List<BuildingEdge> edges,
  })  : floors = List.unmodifiable(floors),
        nodes = List.unmodifiable(nodes),
        edges = List.unmodifiable(edges),
        _nodesById = {for (final node in nodes) node.id: node};

  factory BuildingData.fromJson(Map<String, dynamic> json) {
    return BuildingData(
      version: (json['version'] as num).toInt(),
      building: BuildingInfo.fromJson(json['building'] as Map<String, dynamic>),
      barometer:
          BarometerConfig.fromJson(json['barometer'] as Map<String, dynamic>),
      floors: (json['floors'] as List<dynamic>)
          .map((e) => (e as num).toInt())
          .toList(),
      nodes: (json['nodes'] as List<dynamic>)
          .map((e) => BuildingNode.fromJson(e as Map<String, dynamic>))
          .toList(),
      edges: (json['edges'] as List<dynamic>)
          .map((e) => BuildingEdge.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  final int version;
  final BuildingInfo building;
  final BarometerConfig barometer;
  final List<int> floors;
  final List<BuildingNode> nodes;
  final List<BuildingEdge> edges;
  final Map<String, BuildingNode> _nodesById;

  /// Returns the node with [id], or `null` if not found.
  BuildingNode? nodeById(String id) => _nodesById[id];

  /// Returns all nodes belonging to [floor].
  List<BuildingNode> nodesOnFloor(int floor) =>
      nodes.where((node) => node.floor == floor).toList(growable: false);

  /// Returns named non-corridor nodes that can serve as navigation destinations.
  List<BuildingNode> destinationNodes() => nodes
      .where((node) => node.type != NodeType.corridor && node.name != null)
      .toList(growable: false);
}

/// Top-level metadata and physical dimensions of the mapped building.
class BuildingInfo {
  const BuildingInfo({
    required this.name,
    required this.origin,
    required this.axis,
    required this.corridor,
    required this.roomDepthM,
    required this.tileM,
  });

  factory BuildingInfo.fromJson(Map<String, dynamic> json) {
    return BuildingInfo(
      name: json['name'] as String,
      origin: BuildingOrigin.fromJson(json['origin'] as Map<String, dynamic>),
      axis: BuildingAxis.fromJson(json['axis'] as Map<String, dynamic>),
      corridor:
          CorridorBounds.fromJson(json['corridor'] as Map<String, dynamic>),
      roomDepthM: (json['room_depth_m'] as num).toDouble(),
      tileM: (json['tile_m'] as num).toDouble(),
    );
  }

  final String name;
  final BuildingOrigin origin;
  final BuildingAxis axis;
  final CorridorBounds corridor;
  final double roomDepthM;
  final double tileM;
}

/// Geographic anchor for local coordinate `(0, 0)`.
class BuildingOrigin {
  const BuildingOrigin({
    required this.lat,
    required this.lon,
    this.note,
  });

  factory BuildingOrigin.fromJson(Map<String, dynamic> json) {
    return BuildingOrigin(
      lat: (json['lat'] as num).toDouble(),
      lon: (json['lon'] as num).toDouble(),
      note: json['note'] as String?,
    );
  }

  final double lat;
  final double lon;
  final String? note;
}

/// Compass bearings (degrees) for local +X and +Y axes.
class BuildingAxis {
  const BuildingAxis({
    required this.xBearingDeg,
    required this.yBearingDeg,
  });

  factory BuildingAxis.fromJson(Map<String, dynamic> json) {
    return BuildingAxis(
      xBearingDeg: (json['x_bearing_deg'] as num).toDouble(),
      yBearingDeg: (json['y_bearing_deg'] as num).toDouble(),
    );
  }

  final double xBearingDeg;
  final double yBearingDeg;
}

/// Local-meter bounds of the main walkable corridor.
class CorridorBounds {
  const CorridorBounds({
    required this.xMin,
    required this.xMax,
    required this.yMin,
    required this.yMax,
  });

  factory CorridorBounds.fromJson(Map<String, dynamic> json) {
    return CorridorBounds(
      xMin: (json['x_min'] as num).toDouble(),
      xMax: (json['x_max'] as num).toDouble(),
      yMin: (json['y_min'] as num).toDouble(),
      yMax: (json['y_max'] as num).toDouble(),
    );
  }

  final double xMin;
  final double xMax;
  final double yMin;
  final double yMax;
}

/// Barometer calibration parameters for floor-change detection.
class BarometerConfig {
  const BarometerConfig({
    required this.floorHeightM,
    required this.deltaHpa7To9,
    this.survey,
  });

  factory BarometerConfig.fromJson(Map<String, dynamic> json) {
    final surveyJson = json['survey'] as Map<String, dynamic>?;
    return BarometerConfig(
      floorHeightM: (json['floor_height_m'] as num).toDouble(),
      deltaHpa7To9: (json['delta_hpa_7_to_9'] as num).toDouble(),
      survey:
          surveyJson == null ? null : BarometerSurvey.fromJson(surveyJson),
    );
  }

  final double floorHeightM;
  final double deltaHpa7To9;
  final BarometerSurvey? survey;
}

/// Reference survey snapshot documented in `building.json`.
class BarometerSurvey {
  const BarometerSurvey({
    required this.time,
    required this.l7Hpa,
    required this.l9Hpa,
    this.note,
  });

  factory BarometerSurvey.fromJson(Map<String, dynamic> json) {
    return BarometerSurvey(
      time: json['time'] as String,
      l7Hpa: (json['L7_hpa'] as num).toDouble(),
      l9Hpa: (json['L9_hpa'] as num).toDouble(),
      note: json['note'] as String?,
    );
  }

  final String time;
  final double l7Hpa;
  final double l9Hpa;
  final String? note;
}

/// Semantic category for a graph node inside the building.
enum NodeType {
  corridor,
  stairs,
  lift,
  classRoom,
  toilet,
  lab;

  static NodeType fromJson(String value) {
    return switch (value) {
      'corridor' => NodeType.corridor,
      'stairs' => NodeType.stairs,
      'lift' => NodeType.lift,
      'class' => NodeType.classRoom,
      'toilet' => NodeType.toilet,
      'lab' => NodeType.lab,
      _ => throw FormatException('Unknown node type: $value'),
    };
  }
}

/// Graph node representing a room entrance, lift, stairs, or corridor waypoint.
class BuildingNode {
  BuildingNode({
    required this.id,
    this.name,
    required this.type,
    required this.floor,
    required this.x,
    required this.y,
    List<String> aliases = const [],
    this.ocr,
  }) : aliases = List.unmodifiable(aliases);

  factory BuildingNode.fromJson(Map<String, dynamic> json) {
    final rawAliases = json['aliases'] as List<dynamic>?;
    return BuildingNode(
      id: json['id'] as String,
      name: json['name'] as String?,
      type: NodeType.fromJson(json['type'] as String),
      floor: (json['floor'] as num).toInt(),
      x: (json['x'] as num).toDouble(),
      y: (json['y'] as num).toDouble(),
      aliases: rawAliases == null
          ? const []
          : rawAliases.map((e) => e as String).toList(),
      ocr: json['ocr'] as String?,
    );
  }

  final String id;
  final String? name;
  final NodeType type;
  final int floor;
  final double x;
  final double y;
  final List<String> aliases;
  final String? ocr;
}

/// Traversal mode for a graph edge.
enum EdgeKind {
  walk,
  lift,
  stairs;

  static EdgeKind fromJson(String value) {
    return switch (value) {
      'walk' => EdgeKind.walk,
      'lift' => EdgeKind.lift,
      'stairs' => EdgeKind.stairs,
      _ => throw FormatException('Unknown edge kind: $value'),
    };
  }
}

/// Undirected connection between two building nodes.
class BuildingEdge {
  const BuildingEdge({
    required this.from,
    required this.to,
    required this.kind,
    this.cost,
  });

  factory BuildingEdge.fromJson(Map<String, dynamic> json) {
    return BuildingEdge(
      from: json['from'] as String,
      to: json['to'] as String,
      kind: EdgeKind.fromJson(json['kind'] as String),
      cost: (json['cost'] as num?)?.toDouble(),
    );
  }

  final String from;
  final String to;
  final EdgeKind kind;
  final double? cost;
}
