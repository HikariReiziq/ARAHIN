import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import 'campus.dart';

class RoutePoint {
  const RoutePoint(this.xM, this.yM);

  final double xM;
  final double yM;

  double distanceTo(RoutePoint other) {
    final dx = other.xM - xM;
    final dy = other.yM - yM;
    return math.sqrt(dx * dx + dy * dy);
  }

  @override
  bool operator ==(Object other) =>
      other is RoutePoint &&
      (other.xM - xM).abs() < 1e-4 &&
      (other.yM - yM).abs() < 1e-4;

  @override
  int get hashCode => Object.hash((xM * 100).round(), (yM * 100).round());
}

class IndoorStop {
  const IndoorStop({
    required this.floorNumber,
    required this.id,
    required this.name,
    required this.kind,
    required this.xM,
    required this.yM,
  });

  factory IndoorStop.fromPlace(CampusFloor floor, Place place) => IndoorStop(
    floorNumber: floor.number,
    id: place.id,
    name: place.name,
    kind: place.kind,
    xM: place.x,
    yM: place.y,
  );

  final int floorNumber;
  final String id;
  final String name;
  final String kind;
  final double xM;
  final double yM;

  RoutePoint get point => RoutePoint(xM, yM);
}

class RouteSegment {
  const RouteSegment({
    required this.floorNumber,
    required this.from,
    required this.to,
    required this.distanceM,
    required this.floorBearingDeg,
    required this.worldBearingDeg,
    required this.cardinalLabel,
    required this.instruction,
    this.isFloorTransition = false,
    this.toFloorNumber,
    this.connectorName,
    this.connectorKind,
  });

  final int floorNumber;
  final RoutePoint from;
  final RoutePoint to;
  final double distanceM;

  /// Bearing relative to the top of the floor plan (0° = up, 90° = right).
  final double floorBearingDeg;

  /// True compass bearing in world coordinates (0° = North, 90° = East) when
  /// the floor has a verified [FloorAlignment]; null otherwise.
  final double? worldBearingDeg;
  final String cardinalLabel;
  final String instruction;
  final bool isFloorTransition;
  final int? toFloorNumber;
  final String? connectorName;
  final String? connectorKind;

  double get effectiveBearingDeg => worldBearingDeg ?? floorBearingDeg;
}

class IndoorRoutePlan {
  const IndoorRoutePlan({
    required this.origin,
    required this.destination,
    required this.segments,
    required this.totalDistanceM,
    required this.floorsInvolved,
  });

  final IndoorStop origin;
  final IndoorStop destination;
  final List<RouteSegment> segments;
  final double totalDistanceM;
  final List<int> floorsInvolved;

  int get estimatedSteps =>
      totalDistanceM <= 0.1 ? 0 : (totalDistanceM / 0.7).round().clamp(1, 9999);

  List<RoutePoint> polylineForFloor(int floorNumber) {
    final pts = <RoutePoint>[];
    for (final s in segments) {
      if (s.isFloorTransition || s.floorNumber != floorNumber) continue;
      if (pts.isEmpty || pts.last != s.from) pts.add(s.from);
      if (pts.last != s.to) pts.add(s.to);
    }
    return pts;
  }
}

/// Shortest signed angular difference in degrees from [currentDeg] to
/// [targetDeg], normalized to [-180, 180]. Positive means turn clockwise/right.
double shortestAngleDeltaDeg(double targetDeg, double currentDeg) {
  var diff = (targetDeg - currentDeg) % 360.0;
  if (diff > 180.0) diff -= 360.0;
  if (diff < -180.0) diff += 360.0;
  return diff;
}

String relativeTurnGuidance(double deltaDeg) {
  final abs = deltaDeg.abs();
  if (abs <= 22.0) return 'Lurus ke depan';
  if (abs >= 145.0) return 'Putar balik';
  if (deltaDeg > 0) {
    return abs < 65.0 ? 'Serong kanan' : 'Belok kanan';
  }
  return abs < 65.0 ? 'Serong kiri' : 'Belok kiri';
}

double floorBearingDeg(RoutePoint from, RoutePoint to) {
  final dx = to.xM - from.xM;
  final dy = to.yM - from.yM;
  // Floor canvas: +x is right (90°), -y is up (0°).
  final rad = math.atan2(dx, -dy);
  return ((rad * 180.0 / math.pi) + 360.0) % 360.0;
}

double? worldBearingForPoints(
  RoutePoint from,
  RoutePoint to,
  CampusFloor floor,
) {
  final align = floor.alignment;
  if (align == null) return null;
  final a = align.at(from.xM / floor.width, from.yM / floor.length);
  final b = align.at(to.xM / floor.width, to.yM / floor.length);
  if ((a.latitude - b.latitude).abs() < 1e-9 &&
      (a.longitude - b.longitude).abs() < 1e-9) {
    return null;
  }
  final raw = const Distance().bearing(a, b);
  return ((raw % 360.0) + 360.0) % 360.0;
}

class IndoorRouter {
  const IndoorRouter._();

  static IndoorRoutePlan? findRoute({
    required CampusBuilding building,
    required IndoorStop origin,
    required IndoorStop destination,
    bool preferLift = true,
  }) {
    final floorByNum = {for (final f in building.floors) f.number: f};
    final startFloor = floorByNum[origin.floorNumber];
    final endFloor = floorByNum[destination.floorNumber];
    if (startFloor == null || endFloor == null) return null;

    if (origin.floorNumber == destination.floorNumber) {
      if (origin.id == destination.id &&
          origin.point.distanceTo(destination.point) < 0.2) {
        return IndoorRoutePlan(
          origin: origin,
          destination: destination,
          segments: const [],
          totalDistanceM: 0,
          floorsInvolved: [startFloor.number],
        );
      }
      final pts = _pathOnFloor(startFloor, origin.point, destination.point);
      final segs = _segmentsFromPoints(
        startFloor,
        pts,
        destinationName: destination.name,
      );
      final dist = segs.fold<double>(0, (sum, s) => sum + s.distanceM);
      return IndoorRoutePlan(
        origin: origin,
        destination: destination,
        segments: segs,
        totalDistanceM: dist,
        floorsInvolved: [startFloor.number],
      );
    }

    // Multi-floor: find vertical connector pair (lift or stairs).
    final startConnectors = startFloor.places
        .where((p) => p.kind == 'lift' || p.kind == 'stairs')
        .toList();
    final endConnectors = endFloor.places
        .where((p) => p.kind == 'lift' || p.kind == 'stairs')
        .toList();
    if (startConnectors.isEmpty || endConnectors.isEmpty) return null;

    ({
      Place startConn,
      Place endConn,
      List<RoutePoint> leg1,
      List<RoutePoint> leg2,
      double cost,
      double walkDist,
    })?
    best;

    for (final sc in startConnectors) {
      for (final ec in endConnectors) {
        if (sc.kind != ec.kind) continue;
        // Prefer connectors located at the same shaft (x, y close on plan).
        final shaftGap = math.sqrt(
          (sc.x - ec.x) * (sc.x - ec.x) + (sc.y - ec.y) * (sc.y - ec.y),
        );
        if (shaftGap > 6.5 && startConnectors.length > 1) continue;
        final leg1 = _pathOnFloor(startFloor, origin.point, RoutePoint(sc.x, sc.y));
        final leg2 = _pathOnFloor(endFloor, RoutePoint(ec.x, ec.y), destination.point);
        final walk1 = _polylineLength(leg1);
        final walk2 = _polylineLength(leg2);
        final prefPenalty = (preferLift && sc.kind != 'lift') ||
                (!preferLift && sc.kind != 'stairs')
            ? 14.0
            : 0.0;
        final cost = walk1 + walk2 + shaftGap * 0.5 + prefPenalty;
        if (best == null || cost < best.cost) {
          best = (
            startConn: sc,
            endConn: ec,
            leg1: leg1,
            leg2: leg2,
            cost: cost,
            walkDist: walk1 + walk2,
          );
        }
      }
    }

    // Fallback: match any connector if shaft positions differ widely across floors.
    if (best == null) {
      final sc = startConnectors.first;
      final ec = endConnectors.first;
      final leg1 = _pathOnFloor(startFloor, origin.point, RoutePoint(sc.x, sc.y));
      final leg2 = _pathOnFloor(endFloor, RoutePoint(ec.x, ec.y), destination.point);
      best = (
        startConn: sc,
        endConn: ec,
        leg1: leg1,
        leg2: leg2,
        cost: 0,
        walkDist: _polylineLength(leg1) + _polylineLength(leg2),
      );
    }

    final seg1 = _segmentsFromPoints(
      startFloor,
      best.leg1,
      destinationName: best.startConn.name,
    );
    final verb = destination.floorNumber > origin.floorNumber ? 'Naik' : 'Turun';
    final transition = RouteSegment(
      floorNumber: startFloor.number,
      from: RoutePoint(best.startConn.x, best.startConn.y),
      to: RoutePoint(best.endConn.x, best.endConn.y),
      distanceM: 0,
      floorBearingDeg: 0,
      worldBearingDeg: null,
      cardinalLabel: verb,
      instruction:
          '$verb ${best.startConn.name} ke Lantai ${destination.floorNumber}',
      isFloorTransition: true,
      toFloorNumber: destination.floorNumber,
      connectorName: best.startConn.name,
      connectorKind: best.startConn.kind,
    );
    final seg2 = _segmentsFromPoints(
      endFloor,
      best.leg2,
      destinationName: destination.name,
    );

    return IndoorRoutePlan(
      origin: origin,
      destination: destination,
      segments: [...seg1, transition, ...seg2],
      totalDistanceM: best.walkDist,
      floorsInvolved: [startFloor.number, destination.floorNumber],
    );
  }

  static List<RoutePoint> _pathOnFloor(
    CampusFloor floor,
    RoutePoint start,
    RoutePoint goal,
  ) {
    if (start.distanceTo(goal) < 0.25) return [start, goal];

    final corridors = floor.corridors.isNotEmpty
        ? floor.corridors
        : _defaultCorridorsFor(floor);

    // 1. Collect corridor segment endpoints + segment intersections + start/goal projections.
    final segPoints = <int, List<RoutePoint>>{
      for (var i = 0; i < corridors.length; i++)
        i: [
          RoutePoint(corridors[i].x1, corridors[i].y1),
          RoutePoint(corridors[i].x2, corridors[i].y2),
        ],
    };

    for (var i = 0; i < corridors.length; i++) {
      for (var j = i + 1; j < corridors.length; j++) {
        final hit = _segmentIntersection(corridors[i], corridors[j]);
        if (hit != null) {
          segPoints[i]!.add(hit);
          segPoints[j]!.add(hit);
        }
      }
    }

    final startProj = _nearestCorridorPoint(corridors, start);
    final goalProj = _nearestCorridorPoint(corridors, goal);
    segPoints[startProj.segIndex]!.add(startProj.point);
    segPoints[goalProj.segIndex]!.add(goalProj.point);

    // 2. Build undirected graph of unique nodes.
    final nodes = <RoutePoint>[];
    int intern(RoutePoint p) {
      for (var i = 0; i < nodes.length; i++) {
        if (nodes[i].distanceTo(p) < 0.08) return i;
      }
      nodes.add(p);
      return nodes.length - 1;
    }

    final adj = <int, List<(int, double)>>{};
    void link(int a, int b) {
      if (a == b) return;
      final d = nodes[a].distanceTo(nodes[b]);
      if (d < 1e-4) return;
      adj.putIfAbsent(a, () => []).add((b, d));
      adj.putIfAbsent(b, () => []).add((a, d));
    }

    for (var i = 0; i < corridors.length; i++) {
      final s = corridors[i];
      final originPt = RoutePoint(s.x1, s.y1);
      final pts = segPoints[i]!
        ..sort((a, b) => a.distanceTo(originPt).compareTo(b.distanceTo(originPt)));
      for (var k = 0; k + 1 < pts.length; k++) {
        link(intern(pts[k]), intern(pts[k + 1]));
      }
    }

    final startNode = intern(start);
    final goalNode = intern(goal);
    final startProjNode = intern(startProj.point);
    final goalProjNode = intern(goalProj.point);
    link(startNode, startProjNode);
    link(goalNode, goalProjNode);

    // If start and goal are immediately adjacent on the same corridor side and
    // very close, allow direct link only if shorter than detours via corridor.
    if (start.distanceTo(goal) < 3.0) {
      link(startNode, goalNode);
    }

    // 3. A* search from startNode to goalNode.
    final open = <int>{startNode};
    final cameFrom = <int, int>{};
    final gScore = <int, double>{startNode: 0.0};
    final fScore = <int, double>{
      startNode: nodes[startNode].distanceTo(nodes[goalNode]),
    };

    while (open.isNotEmpty) {
      var current = open.first;
      var bestF = fScore[current] ?? double.infinity;
      for (final n in open) {
        final f = fScore[n] ?? double.infinity;
        if (f < bestF) {
          bestF = f;
          current = n;
        }
      }
      if (current == goalNode) {
        final path = <RoutePoint>[nodes[current]];
        while (cameFrom.containsKey(current)) {
          current = cameFrom[current]!;
          path.add(nodes[current]);
        }
        return _simplifyPath(path.reversed.toList());
      }
      open.remove(current);
      for (final (neighbor, weight) in adj[current] ?? const <(int, double)>[]) {
        final tentativeG = (gScore[current] ?? double.infinity) + weight;
        if (tentativeG < (gScore[neighbor] ?? double.infinity)) {
          cameFrom[neighbor] = current;
          gScore[neighbor] = tentativeG;
          fScore[neighbor] =
              tentativeG + nodes[neighbor].distanceTo(nodes[goalNode]);
          open.add(neighbor);
        }
      }
    }

    // Fallback if corridor graph is disconnected: orthogonal spine via midline.
    return _simplifyPath([start, startProj.point, goalProj.point, goal]);
  }

  static List<CorridorSegment> _defaultCorridorsFor(CampusFloor floor) {
    if (floor.length >= floor.width) {
      final midX = floor.width * 0.5;
      return [
        CorridorSegment(
          x1: midX,
          y1: floor.length * 0.05,
          x2: midX,
          y2: floor.length * 0.95,
        ),
      ];
    }
    final midY = floor.length * 0.5;
    return [
      CorridorSegment(
        x1: floor.width * 0.05,
        y1: midY,
        x2: floor.width * 0.95,
        y2: midY,
      ),
    ];
  }

  static ({int segIndex, RoutePoint point, double dist}) _nearestCorridorPoint(
    List<CorridorSegment> corridors,
    RoutePoint p,
  ) {
    var bestIndex = 0;
    var bestPt = RoutePoint(corridors.first.x1, corridors.first.y1);
    var bestDist = double.infinity;
    for (var i = 0; i < corridors.length; i++) {
      final c = corridors[i];
      final dx = c.x2 - c.x1;
      final dy = c.y2 - c.y1;
      final len2 = dx * dx + dy * dy;
      final t = len2 < 1e-9
          ? 0.0
          : (((p.xM - c.x1) * dx + (p.yM - c.y1) * dy) / len2).clamp(0.0, 1.0);
      final proj = RoutePoint(c.x1 + t * dx, c.y1 + t * dy);
      final d = p.distanceTo(proj);
      if (d < bestDist) {
        bestDist = d;
        bestIndex = i;
        bestPt = proj;
      }
    }
    return (segIndex: bestIndex, point: bestPt, dist: bestDist);
  }

  static RoutePoint? _segmentIntersection(
    CorridorSegment a,
    CorridorSegment b,
  ) {
    final dax = a.x2 - a.x1, day = a.y2 - a.y1;
    final dbx = b.x2 - b.x1, dby = b.y2 - b.y1;
    final denom = dax * dby - day * dbx;
    if (denom.abs() < 1e-9) return null;
    final t = ((b.x1 - a.x1) * dby - (b.y1 - a.y1) * dbx) / denom;
    final u = ((b.x1 - a.x1) * day - (b.y1 - a.y1) * dax) / denom;
    if (t >= -1e-4 && t <= 1.0 + 1e-4 && u >= -1e-4 && u <= 1.0 + 1e-4) {
      return RoutePoint(a.x1 + t.clamp(0.0, 1.0) * dax, a.y1 + t.clamp(0.0, 1.0) * day);
    }
    return null;
  }

  static List<RoutePoint> _simplifyPath(List<RoutePoint> pts) {
    if (pts.length <= 2) return pts;
    final cleaned = <RoutePoint>[pts.first];
    for (var i = 1; i < pts.length; i++) {
      if (pts[i].distanceTo(cleaned.last) >= 0.35) {
        cleaned.add(pts[i]);
      }
    }
    if (cleaned.last != pts.last) cleaned.add(pts.last);
    if (cleaned.length <= 2) return cleaned;

    final out = <RoutePoint>[cleaned.first];
    for (var i = 1; i < cleaned.length - 1; i++) {
      final b1 = floorBearingDeg(out.last, cleaned[i]);
      final b2 = floorBearingDeg(cleaned[i], cleaned[i + 1]);
      if (shortestAngleDeltaDeg(b2, b1).abs() > 10.0) {
        out.add(cleaned[i]);
      }
    }
    out.add(cleaned.last);
    return out;
  }

  static double _polylineLength(List<RoutePoint> pts) {
    var total = 0.0;
    for (var i = 0; i + 1 < pts.length; i++) {
      total += pts[i].distanceTo(pts[i + 1]);
    }
    return total;
  }

  static List<RouteSegment> _segmentsFromPoints(
    CampusFloor floor,
    List<RoutePoint> pts, {
    required String destinationName,
  }) {
    final segs = <RouteSegment>[];
    double? prevFloorBearing;
    for (var i = 0; i + 1 < pts.length; i++) {
      final a = pts[i];
      final b = pts[i + 1];
      final dist = a.distanceTo(b);
      if (dist < 0.2) continue;
      final fBearing = floorBearingDeg(a, b);
      final wBearing = worldBearingForPoints(a, b, floor);
      final dir = cardinal(wBearing ?? fBearing);
      final isFirst = segs.isEmpty;
      final isLast = i == pts.length - 2;
      final turnPhrase = prevFloorBearing == null
          ? null
          : _segmentTurnPhrase(
              shortestAngleDeltaDeg(fBearing, prevFloorBearing),
            );
      final distM = dist.round().clamp(1, 999);
      final String text;
      if (isLast) {
        text = turnPhrase != null && turnPhrase != 'Lurus'
            ? '$turnPhrase menuju $destinationName ($distM m)'
            : 'Lurus menuju $destinationName ($distM m)';
      } else if (isFirst) {
        text = 'Keluar menuju koridor ($distM m)';
      } else if (turnPhrase != null && turnPhrase != 'Lurus') {
        text = '$turnPhrase lalu lurus di koridor ($distM m)';
      } else {
        text = 'Lurus mengikuti koridor ($distM m)';
      }
      prevFloorBearing = fBearing;
      segs.add(
        RouteSegment(
          floorNumber: floor.number,
          from: a,
          to: b,
          distanceM: dist,
          floorBearingDeg: fBearing,
          worldBearingDeg: wBearing,
          cardinalLabel: dir,
          instruction: text,
        ),
      );
    }
    return segs;
  }

  static String _segmentTurnPhrase(double deltaDeg) {
    final abs = deltaDeg.abs();
    if (abs <= 25.0) return 'Lurus';
    if (abs >= 145.0) return 'Putar balik';
    if (deltaDeg > 0) return abs < 60.0 ? 'Serong kanan' : 'Belok kanan';
    return abs < 60.0 ? 'Serong kiri' : 'Belok kiri';
  }
}
