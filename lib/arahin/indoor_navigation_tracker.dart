import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'campus.dart';
import 'indoor_routing.dart';

enum NavigationManeuver {
  straight,
  slightLeft,
  turnLeft,
  slightRight,
  turnRight,
  uTurn,
  floorUp,
  floorDown,
  arrived,
}

class TurnGuidanceSnapshot {
  const TurnGuidanceSnapshot({
    required this.maneuver,
    required this.primaryCommand,
    required this.nextCue,
    required this.arrowAngleRad,
    required this.isAlignedStraight,
    required this.remainingSegmentM,
    required this.remainingTotalM,
    required this.activeStepIndex,
    required this.arrived,
  });

  final NavigationManeuver maneuver;
  final String primaryCommand;
  final String nextCue;
  final double arrowAngleRad;
  final bool isAlignedStraight;
  final double remainingSegmentM;
  final double remainingTotalM;
  final int activeStepIndex;
  final bool arrived;
}

/// Real-time turn-by-turn indoor navigation state machine fusing compass
/// heading, step-detector pedestrian dead reckoning (PDR), and indoor GPS
/// projection. Automatically updates commands (`Belok kiri` -> `Lurus` ->
/// `Sebentar lagi belok kiri` -> advances segment -> `Anda tiba`) without
/// showing compass-cardinal jargon (`Utara/Timur/Barat/Selatan`).
class IndoorNavigationTracker extends ChangeNotifier {
  IndoorNavigationTracker({
    required this.route,
    required this.building,
    this.stepLengthM = 0.68,
  }) : _currentFloorNumber = route.origin.floorNumber,
       _userPosition = route.origin.point {
    _recompute();
  }

  final IndoorRoutePlan route;
  final CampusBuilding building;
  final double stepLengthM;

  int _activeStepIndex = 0;
  int _currentFloorNumber;
  RoutePoint _userPosition;
  RoutePoint? _gpsPoint;
  double? _gpsAccuracyM;
  double? _headingDeg;
  int _stepsTaken = 0;
  bool _arrived = false;
  late TurnGuidanceSnapshot _guidance;

  int get activeStepIndex => _activeStepIndex;
  int get currentFloorNumber => _currentFloorNumber;
  RoutePoint get userPosition => _userPosition;
  RoutePoint? get gpsPoint => _gpsPoint;
  double? get gpsAccuracyM => _gpsAccuracyM;
  double? get headingDeg => _headingDeg;
  int get stepsTaken => _stepsTaken;
  bool get arrived => _arrived;
  TurnGuidanceSnapshot get guidance => _guidance;

  RouteSegment? get activeSegment =>
      route.segments.isEmpty || _activeStepIndex >= route.segments.length
      ? null
      : route.segments[_activeStepIndex];

  RouteSegment? get nextSegment => _activeStepIndex + 1 < route.segments.length
      ? route.segments[_activeStepIndex + 1]
      : null;

  /// Updates the user's live compass heading (degrees, 0=North clockwise).
  /// Immediately flips `Belok kiri/kanan` to `Lurus` as soon as the user turns,
  /// and auto-advances at a junction if the user turns into the next segment.
  void updateHeading(double? headingDeg) {
    if (headingDeg == null || !headingDeg.isFinite) return;
    final norm = ((headingDeg % 360.0) + 360.0) % 360.0;
    if (_headingDeg != null && shortestAngleDeltaDeg(norm, _headingDeg!).abs() < 1.5) {
      return;
    }
    _headingDeg = norm;
    _maybeAdvanceAtJunction();
    _recompute();
    notifyListeners();
  }

  /// Advances user position along the route by [steps] detected walking steps
  /// using corridor map-matching and heading alignment.
  void recordSteps(int steps) {
    if (steps <= 0 || _arrived) return;
    final seg = activeSegment;
    if (seg == null || seg.isFloorTransition) return;

    _stepsTaken += steps;
    final deltaDist = steps * stepLengthM;

    // Check if the user is facing reasonably along the active segment (or if
    // compass is unavailable, move forward along the route polyline).
    final head = _headingDeg;
    final forwardFactor = head == null
        ? 1.0
        : math.cos(
            shortestAngleDeltaDeg(seg.effectiveBearingDeg, head) *
                math.pi /
                180.0,
          );

    if (forwardFactor >= 0.25) {
      _advanceAlongActiveSegment(deltaDist * forwardFactor.clamp(0.5, 1.0));
    } else if (nextSegment != null &&
        !nextSegment!.isFloorTransition &&
        nextSegment!.floorNumber == seg.floorNumber &&
        _userPosition.distanceTo(seg.to) <= 3.0) {
      // User already turned into the next leg near the corner!
      final nextDelta = head == null
          ? 0.0
          : shortestAngleDeltaDeg(nextSegment!.effectiveBearingDeg, head).abs();
      if (nextDelta <= 55.0) {
        _advanceStepInternal();
        _advanceAlongActiveSegment(deltaDist * 0.85);
      }
    }

    _maybeAdvanceAtJunction();
    _recompute();
    notifyListeners();
  }

  /// Projects a live GPS fix onto the active floor and gently blends position
  /// along the corridor when indoor GPS accuracy is reliable (`<= 14 m`).
  void updateGps({
    required double latitude,
    required double longitude,
    required double accuracyM,
  }) {
    final floor = building.floors
        .where((f) => f.number == _currentFloorNumber)
        .firstOrNull;
    final align = floor?.alignment;
    if (floor == null || align == null) return;
    final frac = align.fractions(latitude, longitude);
    if (frac == null) {
      if (_gpsPoint != null) {
        _gpsPoint = null;
        _gpsAccuracyM = null;
        notifyListeners();
      }
      return;
    }

    final pt = RoutePoint(frac.x * floor.width, frac.y * floor.length);
    _gpsPoint = pt;
    _gpsAccuracyM = accuracyM;

    final seg = activeSegment;
    if (!_arrived &&
        seg != null &&
        !seg.isFloorTransition &&
        accuracyM <= 14.0) {
      final projected = _projectOnSegment(pt, seg.from, seg.to);
      final distToRoute = pt.distanceTo(projected);
      if (distToRoute <= 8.0) {
        // Blend smoothly toward GPS projection without jumping backwards.
        final curProg = _progressAlongSegment(_userPosition, seg);
        final gpsProg = _progressAlongSegment(projected, seg);
        if (gpsProg > curProg) {
          final weight = accuracyM <= 6.0 ? 0.45 : 0.25;
          final blendedProg = (curProg + (gpsProg - curProg) * weight).clamp(
            0.0,
            1.0,
          );
          _userPosition = RoutePoint(
            seg.from.xM + (seg.to.xM - seg.from.xM) * blendedProg,
            seg.from.yM + (seg.to.yM - seg.from.yM) * blendedProg,
          );
          _maybeAdvanceAtJunction();
        }
      }
    }
    _recompute();
    notifyListeners();
  }

  /// Manual fallback (e.g., stepping onto next floor after using lift/stairs
  /// or when device lacks step/compass sensors).
  void setStepIndex(int index) {
    if (route.segments.isEmpty) return;
    _activeStepIndex = index.clamp(0, route.segments.length - 1);
    final seg = route.segments[_activeStepIndex];
    _arrived = false;
    _currentFloorNumber = seg.isFloorTransition
        ? (seg.toFloorNumber ?? seg.floorNumber)
        : seg.floorNumber;
    _userPosition = seg.from;
    _recompute();
    notifyListeners();
  }

  void completeFloorTransition() {
    final seg = activeSegment;
    if (seg == null || !seg.isFloorTransition) return;
    if (_activeStepIndex + 1 < route.segments.length) {
      _advanceStepInternal();
    } else {
      _arrived = true;
    }
    _recompute();
    notifyListeners();
  }

  void _advanceAlongActiveSegment(double meters) {
    final seg = activeSegment;
    if (seg == null || seg.isFloorTransition) return;
    final len = math.max(0.05, seg.from.distanceTo(seg.to));
    final curProg = _progressAlongSegment(_userPosition, seg);
    final nextProg = (curProg + meters / len).clamp(0.0, 1.0);
    _userPosition = RoutePoint(
      seg.from.xM + (seg.to.xM - seg.from.xM) * nextProg,
      seg.from.yM + (seg.to.yM - seg.from.yM) * nextProg,
    );
  }

  void _maybeAdvanceAtJunction() {
    if (_arrived || route.segments.isEmpty) return;
    final seg = activeSegment;
    if (seg == null || seg.isFloorTransition) return;

    final remSeg = _userPosition.distanceTo(seg.to);
    final next = nextSegment;

    // Last segment arrival check
    if (next == null) {
      if (remSeg <= 1.8) {
        _userPosition = seg.to;
        _arrived = true;
      }
      return;
    }

    // Auto-advance into floor transition when reaching lift/stairs
    if (next.isFloorTransition) {
      if (remSeg <= 1.6) {
        _advanceStepInternal();
      }
      return;
    }

    // Same-floor corner turn detection:
    // 1. User walked right onto the corner (<= 1.2 m), OR
    // 2. User is within 2.5 m of the corner AND has physically turned to face the next leg.
    final head = _headingDeg;
    final turnedIntoNext =
        head != null &&
        remSeg <= 2.6 &&
        shortestAngleDeltaDeg(next.effectiveBearingDeg, head).abs() <= 35.0 &&
        shortestAngleDeltaDeg(next.effectiveBearingDeg, head).abs() + 12.0 <
            shortestAngleDeltaDeg(seg.effectiveBearingDeg, head).abs();

    if (remSeg <= 1.2 || turnedIntoNext) {
      _advanceStepInternal();
    }
  }

  void _advanceStepInternal() {
    if (_activeStepIndex + 1 >= route.segments.length) return;
    _activeStepIndex++;
    final seg = route.segments[_activeStepIndex];
    _currentFloorNumber = seg.isFloorTransition
        ? (seg.toFloorNumber ?? seg.floorNumber)
        : seg.floorNumber;
    _userPosition = seg.from;
  }

  double _remainingTotalMeters() {
    if (_arrived || route.segments.isEmpty) return 0.0;
    final seg = activeSegment;
    if (seg == null) return 0.0;
    var sum = seg.isFloorTransition ? 0.0 : _userPosition.distanceTo(seg.to);
    for (var i = _activeStepIndex + 1; i < route.segments.length; i++) {
      sum += route.segments[i].distanceM;
    }
    return sum;
  }

  void _recompute() {
    final seg = activeSegment;
    if (_arrived || seg == null) {
      _guidance = TurnGuidanceSnapshot(
        maneuver: NavigationManeuver.arrived,
        primaryCommand: 'Anda tiba di ${route.destination.name}',
        nextCue: 'Navigasi selesai',
        arrowAngleRad: 0.0,
        isAlignedStraight: true,
        remainingSegmentM: 0.0,
        remainingTotalM: 0.0,
        activeStepIndex: _activeStepIndex,
        arrived: true,
      );
      return;
    }

    final remTotal = _remainingTotalMeters();
    if (seg.isFloorTransition) {
      final goingUp = (seg.toFloorNumber ?? seg.floorNumber) > seg.floorNumber;
      _guidance = TurnGuidanceSnapshot(
        maneuver: goingUp
            ? NavigationManeuver.floorUp
            : NavigationManeuver.floorDown,
        primaryCommand: seg.instruction,
        nextCue: 'Ketuk Lanjut setelah tiba di Lantai ${seg.toFloorNumber}',
        arrowAngleRad: 0.0,
        isAlignedStraight: false,
        remainingSegmentM: 0.0,
        remainingTotalM: remTotal,
        activeStepIndex: _activeStepIndex,
        arrived: false,
      );
      return;
    }

    final remSeg = _userPosition.distanceTo(seg.to);
    final next = nextSegment;
    final head = _headingDeg;
    final relDelta = head == null
        ? null
        : shortestAngleDeltaDeg(seg.effectiveBearingDeg, head);

    // Compute upcoming turn preview at the end of current segment
    double? upcomingTurnDeg;
    String nextCue;
    if (next == null) {
      nextCue =
          'Menuju ${route.destination.name} · sisa ${remTotal.round().clamp(1, 999)} m';
    } else if (next.isFloorTransition) {
      nextCue = 'Berikutnya: ${next.instruction}';
    } else {
      upcomingTurnDeg = shortestAngleDeltaDeg(
        next.effectiveBearingDeg,
        seg.effectiveBearingDeg,
      );
      final turnLabel = _turnWord(upcomingTurnDeg);
      nextCue = next == route.segments.last
          ? 'Berikutnya: $turnLabel ke ${route.destination.name}'
          : 'Berikutnya: $turnLabel (${next.distanceM.round().clamp(1, 999)} m)';
    }

    // 1. User is NOT yet facing the current segment -> show immediate turn command
    if (relDelta != null && relDelta.abs() > 28.0) {
      final man = _maneuverFromDelta(relDelta);
      _guidance = TurnGuidanceSnapshot(
        maneuver: man,
        primaryCommand: _turnWord(relDelta),
        nextCue: nextCue,
        arrowAngleRad: relDelta * math.pi / 180.0,
        isAlignedStraight: false,
        remainingSegmentM: remSeg,
        remainingTotalM: remTotal,
        activeStepIndex: _activeStepIndex,
        arrived: false,
      );
      return;
    }

    // 2. User IS facing the corridor -> check if approaching an upcoming turn!
    if (upcomingTurnDeg != null &&
        upcomingTurnDeg.abs() >= 28.0 &&
        remSeg <= 3.5) {
      final upcomingMan = _maneuverFromDelta(upcomingTurnDeg);
      final turnWord = _turnWord(upcomingTurnDeg).toLowerCase();
      final cmd = remSeg <= 1.8
          ? '${_turnWord(upcomingTurnDeg)} sekarang'
          : 'Sebentar lagi $turnWord (${remSeg.round().clamp(1, 99)} m)';
      final angleRad = head != null
          ? shortestAngleDeltaDeg(next!.effectiveBearingDeg, head) *
                math.pi /
                180.0
          : upcomingTurnDeg * math.pi / 180.0;
      _guidance = TurnGuidanceSnapshot(
        maneuver: upcomingMan,
        primaryCommand: cmd,
        nextCue: nextCue,
        arrowAngleRad: angleRad,
        isAlignedStraight: false,
        remainingSegmentM: remSeg,
        remainingTotalM: remTotal,
        activeStepIndex: _activeStepIndex,
        arrived: false,
      );
      return;
    }

    // 3. Walking straight along corridor (or heading unavailable yet)
    final distLabel = remSeg.round().clamp(1, 999);
    _guidance = TurnGuidanceSnapshot(
      maneuver: NavigationManeuver.straight,
      primaryCommand: 'Lurus · $distLabel m',
      nextCue: nextCue,
      arrowAngleRad: relDelta != null ? relDelta * math.pi / 180.0 : 0.0,
      isAlignedStraight: true,
      remainingSegmentM: remSeg,
      remainingTotalM: remTotal,
      activeStepIndex: _activeStepIndex,
      arrived: false,
    );
  }

  static NavigationManeuver _maneuverFromDelta(double deltaDeg) {
    final abs = deltaDeg.abs();
    if (abs <= 28.0) return NavigationManeuver.straight;
    if (abs >= 145.0) return NavigationManeuver.uTurn;
    if (deltaDeg > 0) {
      return abs < 60.0
          ? NavigationManeuver.slightRight
          : NavigationManeuver.turnRight;
    }
    return abs < 60.0
        ? NavigationManeuver.slightLeft
        : NavigationManeuver.turnLeft;
  }

  static String _turnWord(double deltaDeg) {
    final abs = deltaDeg.abs();
    if (abs <= 28.0) return 'Lurus';
    if (abs >= 145.0) return 'Putar balik';
    if (deltaDeg > 0) return abs < 60.0 ? 'Serong kanan' : 'Belok kanan';
    return abs < 60.0 ? 'Serong kiri' : 'Belok kiri';
  }

  static RoutePoint _projectOnSegment(
    RoutePoint p,
    RoutePoint a,
    RoutePoint b,
  ) {
    final dx = b.xM - a.xM;
    final dy = b.yM - a.yM;
    final len2 = dx * dx + dy * dy;
    if (len2 < 1e-9) return a;
    final t = (((p.xM - a.xM) * dx + (p.yM - a.yM) * dy) / len2).clamp(
      0.0,
      1.0,
    );
    return RoutePoint(a.xM + t * dx, a.yM + t * dy);
  }

  static double _progressAlongSegment(RoutePoint p, RouteSegment seg) {
    final dx = seg.to.xM - seg.from.xM;
    final dy = seg.to.yM - seg.from.yM;
    final len2 = dx * dx + dy * dy;
    if (len2 < 1e-9) return 1.0;
    return (((p.xM - seg.from.xM) * dx + (p.yM - seg.from.yM) * dy) / len2)
        .clamp(0.0, 1.0);
  }
}
