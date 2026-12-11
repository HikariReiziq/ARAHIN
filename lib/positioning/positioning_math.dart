import 'dart:math' as math;

import '../data/models/building_data.dart';

/// Relative side of a room door with respect to the user's facing direction.
enum DoorSide {
  left,
  right,
  ahead,
}

/// Pure mathematical functions for heading calibration, dead reckoning,
/// map matching, waypoint simplification, and Finder guidance (PRD Section 8).
abstract final class PositioningMath {
  static const double defaultStepLengthM = 0.65;
  static const double minValidStepLengthM = 0.20;
  static const double maxValidStepLengthM = 2.00;
  static const double calibrationDistanceM = 8.0;
  static const double eastBearingDeg = 90.0;
  static const double alignmentThresholdDeg = 15.0;
  static const double alignmentResetThresholdDeg = 20.0;
  static const double waypointReachRadiusM = 1.5;
  static const double arrivalCorridorDistanceM = 2.0;

  /// Normalizes any angle in degrees into `[0.0, 360.0)`.
  static double normalizeAngle360(double deg) {
    final mod = deg % 360.0;
    final normalized = mod < 0 ? mod + 360.0 : mod;
    return normalized == 0.0 ? 0.0 : normalized;
  }

  /// Normalizes any angle in degrees into `[-180.0, 180.0)`.
  ///
  /// Examples:
  /// - `normalizeAngleSigned(359 - 0) == -1.0`
  /// - `normalizeAngleSigned(0 - 359) == 1.0`
  /// - `normalizeAngleSigned(180) == -180.0`
  static double normalizeAngleSigned(double deg) {
    var normalized = (deg + 180.0) % 360.0;
    if (normalized < 0) {
      normalized += 360.0;
    }
    normalized -= 180.0;
    return normalized == 0.0 ? 0.0 : normalized;
  }

  /// Computes calibration offset when the phone is held flat facing Tangga 1 (+X, 90°).
  ///
  /// PRD Section 8: `offset = 90 - yawGame`.
  static double computeHeadingOffset(double yawGameDeg) {
    return normalizeAngleSigned(eastBearingDeg - yawGameDeg);
  }

  /// Computes calibrated heading in `[0.0, 360.0)`.
  ///
  /// PRD Section 8: `heading = normalize(yawGame + offset)`.
  static double computeHeading(double yawGameDeg, double offsetDeg) {
    return normalizeAngle360(yawGameDeg + offsetDeg);
  }

  /// Returns whether a persisted or computed step length is finite and plausible.
  static bool isValidStepLength(double? value) {
    return value != null &&
        value.isFinite &&
        value >= minValidStepLengthM &&
        value <= maxValidStepLengthM;
  }

  /// Computes step length `L = distanceM / steps` (default 8 m / steps).
  ///
  /// Returns `null` when [steps] <= 0 or the resulting length is out of valid bounds.
  static double? computeStepLength(
    int steps, {
    double distanceM = calibrationDistanceM,
  }) {
    if (steps <= 0 || !distanceM.isFinite || distanceM <= 0) {
      return null;
    }
    final length = distanceM / steps;
    return isValidStepLength(length) ? length : null;
  }

  /// Applies map matching per PRD Section 8: `y` locked to `0`, `x` clamped to `[xMin, xMax]`.
  static ({double x, double y}) mapMatch({
    required double x,
    required double y,
    required CorridorBounds corridor,
  }) {
    final clampedX = x.clamp(corridor.xMin, corridor.xMax).toDouble();
    return (x: clampedX, y: 0.0);
  }

  /// Advances position by one step using dead reckoning, then optionally map-matches.
  ///
  /// PRD Section 8:
  /// - `x += L * sin(heading)`
  /// - `y += L * cos(heading)`
  /// - Map matching: `y = 0`, `x` clamped to `0..49.6`.
  static ({double x, double y}) applyDeadReckoningStep({
    required double x,
    required double y,
    required double headingDeg,
    required double stepLengthM,
    required CorridorBounds corridor,
    bool applyMapMatching = true,
  }) {
    final rad = headingDeg * math.pi / 180.0;
    final nextX = x + stepLengthM * math.sin(rad);
    final nextY = y + stepLengthM * math.cos(rad);
    if (!applyMapMatching) {
      return (x: nextX, y: nextY);
    }
    return mapMatch(x: nextX, y: nextY, corridor: corridor);
  }


  static double distance2D(double x1, double y1, double x2, double y2) {
    final dx = x2 - x1;
    final dy = y2 - y1;
    return math.sqrt(dx * dx + dy * dy);
  }

  /// Bearing in `[0.0, 360.0)` from `(fromX, fromY)` to `(toX, toY)` where
  /// `+Y` is 0° (North) and `+X` is 90° (East).
  static double computeBearingDeg({
    required double fromX,
    required double fromY,
    required double toX,
    required double toY,
  }) {
    final dx = toX - fromX;
    final dy = toY - fromY;
    final rad = math.atan2(dx, dy);
    return normalizeAngle360(rad * 180.0 / math.pi);
  }

  /// Relative turn angle in `[-180.0, 180.0)` for the Finder arrow.
  ///
  /// PRD Section 8: `sudut = atan2(dx, dy) - heading`.
  /// Positive = turn clockwise (right), negative = turn counter-clockwise (left).
  static double computeArrowAngleDeg({
    required double fromX,
    required double fromY,
    required double toX,
    required double toY,
    required double headingDeg,
  }) {
    final bearing = computeBearingDeg(
      fromX: fromX,
      fromY: fromY,
      toX: toX,
      toY: toY,
    );
    return normalizeAngleSigned(bearing - headingDeg);
  }

  /// Determines whether a door at [doorY] is on the left or right side of the user.
  ///
  /// PRD Section 8:
  /// "Saat menghadap +X, pintu di +Y ada di kiri; saat menghadap -X, di kanan."
  static DoorSide determineDoorSide({
    required double doorY,
    required double headingDeg,
    double? fallbackTravelDirX,
  }) {
    if (doorY.abs() < 1e-6) {
      return DoorSide.ahead;
    }
    final rad = normalizeAngle360(headingDeg) * math.pi / 180.0;
    final sinH = math.sin(rad);

    final double dirX;
    if (sinH.abs() >= 1e-3) {
      dirX = sinH;
    } else if (fallbackTravelDirX != null && fallbackTravelDirX.abs() >= 1e-3) {
      dirX = fallbackTravelDirX;
    } else {
      return DoorSide.ahead;
    }

    if (dirX > 0) {
      // Facing +X: +Y is left, -Y is right.
      return doorY > 0 ? DoorSide.left : DoorSide.right;
    } else {
      // Facing -X: +Y is right, -Y is left.
      return doorY > 0 ? DoorSide.right : DoorSide.left;
    }
  }

  /// Merges intermediate collinear nodes along a single-floor path segment.
  ///
  /// PRD Section 8: "Finder: simpul segaris digabung".
  static List<BuildingNode> mergeCollinearWaypoints(
    List<BuildingNode> nodes, {
    double epsilon = 1e-3,
  }) {
    if (nodes.length <= 2) {
      return List<BuildingNode>.unmodifiable(nodes);
    }
    final result = <BuildingNode>[nodes.first];
    for (var i = 1; i < nodes.length - 1; i++) {
      final prev = result.last;
      final curr = nodes[i];
      final next = nodes[i + 1];

      final v1x = curr.x - prev.x;
      final v1y = curr.y - prev.y;
      final v2x = next.x - curr.x;
      final v2y = next.y - curr.y;

      final cross = (v1x * v2y - v1y * v2x).abs();
      final dot = v1x * v2x + v1y * v2y;
      if (cross <= epsilon && dot >= 0) {
        continue;
      }
      result.add(curr);
    }
    result.add(nodes.last);
    return List<BuildingNode>.unmodifiable(result);
  }
}
