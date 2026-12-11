import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../../data/models/building_data.dart';

/// Converts between local building coordinates (meters) and WGS84 [LatLng]
/// using both [BuildingOrigin] and [BuildingAxis] (`x_bearing_deg`, `y_bearing_deg`).
///
/// Local `+X` points along `x_bearing_deg` (clockwise from true North) and
/// local `+Y` points along `y_bearing_deg` (clockwise from true North):
/// - `east_m = x * sin(xBearing) + y * sin(yBearing)`
/// - `north_m = x * cos(xBearing) + y * cos(yBearing)`
/// - `lat = lat0 + north_m / 111320`
/// - `lon = lon0 + east_m / (111320 * cos(lat0))`
///
/// [toLocalMeters] computes the exact 2x2 linear inverse of [toLatLng].
class CoordinateConverter {
  CoordinateConverter(this.building)
      : _metersPerDegLon =
            _metersPerDegLat * math.cos(building.origin.lat * math.pi / 180.0),
        _sinX = math.sin(building.axis.xBearingDeg * math.pi / 180.0),
        _cosX = math.cos(building.axis.xBearingDeg * math.pi / 180.0),
        _sinY = math.sin(building.axis.yBearingDeg * math.pi / 180.0),
        _cosY = math.cos(building.axis.yBearingDeg * math.pi / 180.0) {
    final det = _sinX * _cosY - _sinY * _cosX;
    if (det.abs() < 1e-9) {
      throw ArgumentError(
        'Building axis bearings (${building.axis.xBearingDeg}°, '
        '${building.axis.yBearingDeg}°) are collinear.',
      );
    }
    _det = det;
  }

  static const double _metersPerDegLat = 111320.0;

  final BuildingInfo building;
  final double _metersPerDegLon;
  final double _sinX;
  final double _cosX;
  final double _sinY;
  final double _cosY;
  late final double _det;

  /// Converts local meters `(x, y)` into geographic [LatLng].
  LatLng toLatLng(double x, double y) {
    final eastM = x * _sinX + y * _sinY;
    final northM = x * _cosX + y * _cosY;
    final lat = building.origin.lat + (northM / _metersPerDegLat);
    final lon = building.origin.lon + (eastM / _metersPerDegLon);
    return LatLng(lat, lon);
  }

  /// Converts a [BuildingNode]'s `(x, y)` coordinates into [LatLng].
  LatLng nodeToLatLng(BuildingNode node) => toLatLng(node.x, node.y);

  /// Exact inverse of [toLatLng]: converts geographic [LatLng] into local meters `(x, y)`.
  ({double x, double y}) toLocalMeters(LatLng point) {
    final northM = (point.latitude - building.origin.lat) * _metersPerDegLat;
    final eastM = (point.longitude - building.origin.lon) * _metersPerDegLon;
    final x = (eastM * _cosY - northM * _sinY) / _det;
    final y = (-eastM * _cosX + northM * _sinX) / _det;
    return (x: x, y: y);
  }

  /// Converts a local heading (0° = local +Y, 90° = local +X) into a North-up
  /// geographic map bearing in `[0.0, 360.0)`.
  double localHeadingToMapBearingDeg(double localHeadingDeg) {
    final bearing = (localHeadingDeg + building.axis.yBearingDeg) % 360.0;
    final normalized = bearing < 0 ? bearing + 360.0 : bearing;
    return normalized == 0.0 ? 0.0 : normalized;
  }

  /// Geographic center of the building footprint.
  LatLng get buildingCenter {
    final c = building.corridor;
    return toLatLng((c.xMin + c.xMax) / 2.0, (c.yMin + c.yMax) / 2.0);
  }

  /// Corner points of the outer building footprint (`y = yMin - roomDepth` to `yMax + roomDepth`).
  List<LatLng> get buildingBoundsPolygon {
    final c = building.corridor;
    final yMin = c.yMin - building.roomDepthM;
    final yMax = c.yMax + building.roomDepthM;
    return [
      toLatLng(c.xMin, yMin),
      toLatLng(c.xMax, yMin),
      toLatLng(c.xMax, yMax),
      toLatLng(c.xMin, yMax),
    ];
  }

  /// Corner points of the walkable corridor (`y = yMin` to `yMax`).
  List<LatLng> get corridorPolygon {
    final c = building.corridor;
    return [
      toLatLng(c.xMin, c.yMin),
      toLatLng(c.xMax, c.yMin),
      toLatLng(c.xMax, c.yMax),
      toLatLng(c.xMin, c.yMax),
    ];
  }
}
