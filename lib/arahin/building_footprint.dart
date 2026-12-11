import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import 'campus.dart';

typedef UvPoint = ({double u, double v});

class BuildingFootprint {
  const BuildingFootprint({
    required this.widthM,
    required this.lengthM,
    required this.upBearingDeg,
    required this.topLeft,
    required this.topRight,
    required this.bottomLeft,
    required this.bottomRight,
    required this.radiusM,
    required this.polygonLatLng,
    required this.uvPolygon,
    required this.source,
    this.buildingName,
  });

  final double widthM;
  final double lengthM;
  final double upBearingDeg;
  final LatLng topLeft;
  final LatLng topRight;
  final LatLng bottomLeft;
  final LatLng bottomRight;
  final double radiusM;
  final List<LatLng> polygonLatLng;
  final List<UvPoint> uvPolygon;
  final String source;
  final String? buildingName;

  double get aspectRatio => (widthM / lengthM).clamp(0.32, 3.15);

  /// Area fill ratio of [uvPolygon] relative to its oriented bounding box.
  /// Rectangles are ~0.92..1.0; L/U/T buildings are noticeably < 0.86.
  double get fillRatio {
    if (uvPolygon.length < 3) return 1.0;
    var area2 = 0.0;
    for (var i = 0; i < uvPolygon.length; i++) {
      final a = uvPolygon[i];
      final b = uvPolygon[(i + 1) % uvPolygon.length];
      area2 += a.u * b.v - b.u * a.v;
    }
    return (area2.abs() * 0.5).clamp(0.05, 1.0);
  }

  bool get isNonRectangular => uvPolygon.length > 4 && fillRatio < 0.88;

  String get shapeLabel {
    if (!isNonRectangular) {
      final r = math.max(widthM, lengthM) / math.min(widthM, lengthM);
      return r > 1.65 ? 'Memanjang' : 'Persegi';
    }
    if (uvPolygon.length >= 8 && fillRatio < 0.72) return 'Bentuk U / Sayap';
    return 'Bentuk L / Poligon';
  }

  FloorAlignment toFloorAlignment({double? overrideRadiusM}) => FloorAlignment(
    topLeft,
    topRight,
    bottomLeft,
    radiusM: (overrideRadiusM ?? radiusM).clamp(
      FloorAlignment.minRadiusM,
      FloorAlignment.maxRadiusM,
    ),
  );

  Json toAlignmentJson({double? overrideRadiusM}) => {
    'verified': true,
    'radiusM': (overrideRadiusM ?? radiusM).roundToDouble(),
    'topLeft': [topLeft.latitude, topLeft.longitude],
    'topRight': [topRight.latitude, topRight.longitude],
    'bottomLeft': [bottomLeft.latitude, bottomLeft.longitude],
  };

  Json toDocumentMeta() => {
    'widthM': double.parse(widthM.toStringAsFixed(2)),
    'lengthM': double.parse(lengthM.toStringAsFixed(2)),
    'upBearingDeg': double.parse(upBearingDeg.toStringAsFixed(2)),
    'uvPolygon': [
      for (final p in uvPolygon)
        [
          double.parse(p.u.toStringAsFixed(4)),
          double.parse(p.v.toStringAsFixed(4)),
        ],
    ],
    'source': source,
  };

  static BuildingFootprint? fromDocumentMeta(Json? doc) {
    if (doc == null) return null;
    final align = FloorAlignment.verified(doc['alignment'] as Json?);
    if (align == null) return null;
    final fp = doc['footprint'] as Json?;
    final rawPoly = fp?['uvPolygon'] as List?;
    final uv = rawPoly == null
        ? null
        : [
            for (final pt in rawPoly)
              if (pt is List && pt.length >= 2)
                (u: (pt[0] as num).toDouble(), v: (pt[1] as num).toDouble()),
          ];
    return BuildingFootprint.fromAlignment(
      align,
      uvPolygon: uv != null && uv.length >= 3 ? uv : null,
      source: (fp?['source'] as String?) ?? 'saved',
    );
  }

  static BuildingFootprint fromAlignment(
    FloorAlignment align, {
    List<UvPoint>? uvPolygon,
    String source = 'alignment',
    String? buildingName,
  }) {
    const dist = Distance();
    final widthM = math.max(
      4.0,
      dist.as(LengthUnit.Meter, align.topLeft, align.topRight),
    );
    final lengthM = math.max(
      4.0,
      dist.as(LengthUnit.Meter, align.topLeft, align.bottomLeft),
    );
    final br = align.at(1, 1);
    final uv =
        uvPolygon ??
        const <UvPoint>[
          (u: 0.0, v: 0.0),
          (u: 1.0, v: 0.0),
          (u: 1.0, v: 1.0),
          (u: 0.0, v: 1.0),
        ];
    final polyLatLng = [for (final p in uv) align.at(p.u, p.v)];
    return BuildingFootprint(
      widthM: widthM,
      lengthM: lengthM,
      upBearingDeg: ((align.upBearing % 360) + 360) % 360,
      topLeft: align.topLeft,
      topRight: align.topRight,
      bottomLeft: align.bottomLeft,
      bottomRight: br,
      radiusM: align.radiusM,
      polygonLatLng: polyLatLng,
      uvPolygon: uv,
      source: source,
      buildingName: buildingName,
    );
  }

  /// Synthesizes a clean rectangular fallback footprint around [center].
  static BuildingFootprint fallback(
    LatLng center, {
    double widthM = 34.0,
    double lengthM = 24.0,
    String? buildingName,
  }) {
    const m = Distance();
    final north = m.offset(center, lengthM / 2, 0);
    final south = m.offset(center, lengthM / 2, 180);
    final tl = m.offset(north, widthM / 2, 270);
    final tr = m.offset(north, widthM / 2, 90);
    final bl = m.offset(south, widthM / 2, 270);
    final align = FloorAlignment(
      tl,
      tr,
      bl,
      radiusM: (math.max(widthM, lengthM) * 0.85 + 12).clamp(25.0, 90.0),
    );
    return fromAlignment(
      align,
      source: 'fallback',
      buildingName: buildingName,
    );
  }

  /// Projects a WGS84 building polygon to local East-North meters (ENU),
  /// computes its Minimum-Area Oriented Bounding Box (Rotating Calipers), and
  /// returns exact metric dimensions, right-handed alignment corners, and
  /// normalized [uvPolygon] silhouette in [0, 1]^2.
  static BuildingFootprint fromPolygon(
    List<LatLng> rawPoints, {
    String source = 'osm',
    String? buildingName,
  }) {
    final pts = _dedupeClosedPolygon(rawPoints);
    if (pts.length < 3) {
      return fallback(
        pts.isEmpty ? const LatLng(-7.2852456, 112.7953424) : pts.first,
        buildingName: buildingName,
      );
    }

    final lat0 = pts.fold<double>(0, (s, p) => s + p.latitude) / pts.length;
    final lon0 = pts.fold<double>(0, (s, p) => s + p.longitude) / pts.length;
    const earthR = 6378137.0;
    final cosLat = math.cos(lat0 * math.pi / 180.0);

    ({double e, double n}) toEnu(LatLng p) => (
      e: (p.longitude - lon0) * math.pi / 180.0 * earthR * cosLat,
      n: (p.latitude - lat0) * math.pi / 180.0 * earthR,
    );

    LatLng fromEnu(double e, double n) => LatLng(
      lat0 + (n / earthR) * 180.0 / math.pi,
      lon0 + (e / (earthR * cosLat)) * 180.0 / math.pi,
    );

    final enu = [for (final p in pts) toEnu(p)];
    final hull = _convexHull(enu);
    if (hull.length < 3) {
      return fallback(LatLng(lat0, lon0), buildingName: buildingName);
    }

    // Rotating Calipers over all convex hull edges to find minimum-area OBB.
    var bestArea = double.infinity;
    var bestAngle = 0.0;
    var bestMinX = 0.0, bestMaxX = 1.0, bestMinY = 0.0, bestMaxY = 1.0;

    for (var i = 0; i < hull.length; i++) {
      final a = hull[i];
      final b = hull[(i + 1) % hull.length];
      final angle = math.atan2(b.n - a.n, b.e - a.e);
      final ca = math.cos(-angle);
      final sa = math.sin(-angle);
      var minX = double.infinity, maxX = -double.infinity;
      var minY = double.infinity, maxY = -double.infinity;
      for (final p in hull) {
        final rx = p.e * ca - p.n * sa;
        final ry = p.e * sa + p.n * ca;
        if (rx < minX) minX = rx;
        if (rx > maxX) maxX = rx;
        if (ry < minY) minY = ry;
        if (ry > maxY) maxY = ry;
      }
      final area = (maxX - minX) * (maxY - minY);
      if (area < bestArea) {
        bestArea = area;
        bestAngle = angle;
        bestMinX = minX;
        bestMaxX = maxX;
        bestMinY = minY;
        bestMaxY = maxY;
      }
    }

    // Choose canvas orientation so "Canvas Up" (bottomLeft -> topLeft) points
    // as close to geographic North (positive N) as possible among the 4
    // orthogonal orientations of this OBB, ensuring intuitive editing & valid
    // right-handed winding for RotatedOverlayImage.
    final cosA = math.cos(bestAngle);
    final sinA = math.sin(bestAngle);
    ({double e, double n}) localToEnu(double lx, double ly) =>
        (e: lx * cosA - ly * sinA, n: lx * sinA + ly * cosA);

    final c0 = localToEnu(bestMinX, bestMaxY); // local TL
    final c1 = localToEnu(bestMaxX, bestMaxY); // local TR
    final c2 = localToEnu(bestMaxX, bestMinY); // local BR
    final c3 = localToEnu(bestMinX, bestMinY); // local BL
    final corners = [c0, c1, c2, c3]; // clockwise in ENU!

    // Pick rotation k in 0..3 maximizing North component of (BL -> TL) vector.
    var bestK = 0;
    var bestNorthDot = -double.infinity;
    for (var k = 0; k < 4; k++) {
      final tl = corners[k];
      final bl = corners[(k + 3) % 4];
      final upE = tl.e - bl.e;
      final upN = tl.n - bl.n;
      final len = math.sqrt(upE * upE + upN * upN);
      final northDot = len < 1e-6 ? 0.0 : upN / len;
      if (northDot > bestNorthDot) {
        bestNorthDot = northDot;
        bestK = k;
      }
    }

    final tlEnu = corners[bestK];
    final trEnu = corners[(bestK + 1) % 4];
    final brEnu = corners[(bestK + 2) % 4];
    final blEnu = corners[(bestK + 3) % 4];

    final uVecE = trEnu.e - tlEnu.e;
    final uVecN = trEnu.n - tlEnu.n;
    final vVecE = blEnu.e - tlEnu.e;
    final vVecN = blEnu.n - tlEnu.n;
    final widthM = math.max(4.0, math.sqrt(uVecE * uVecE + uVecN * uVecN));
    final lengthM = math.max(4.0, math.sqrt(vVecE * vVecE + vVecN * vVecN));
    final det = uVecE * vVecN - uVecN * vVecE;

    final uv = <UvPoint>[];
    if (det.abs() > 1e-6) {
      for (final p in enu) {
        final de = p.e - tlEnu.e;
        final dn = p.n - tlEnu.n;
        final u = ((de * vVecN - dn * vVecE) / det).clamp(0.0, 1.0);
        final v = ((uVecE * dn - uVecN * de) / det).clamp(0.0, 1.0);
        uv.add((u: u, v: v));
      }
    }

    final tl = fromEnu(tlEnu.e, tlEnu.n);
    final tr = fromEnu(trEnu.e, trEnu.n);
    final bl = fromEnu(blEnu.e, blEnu.n);
    final br = fromEnu(brEnu.e, brEnu.n);
    final upBearing = ((const Distance().bearing(bl, tl) % 360) + 360) % 360;
    final radiusM = (math.max(widthM, lengthM) * 0.85 + 12).clamp(25.0, 120.0);

    return BuildingFootprint(
      widthM: widthM,
      lengthM: lengthM,
      upBearingDeg: upBearing,
      topLeft: tl,
      topRight: tr,
      bottomLeft: bl,
      bottomRight: br,
      radiusM: radiusM,
      polygonLatLng: pts,
      uvPolygon: uv.length >= 3
          ? uv
          : const [
              (u: 0.0, v: 0.0),
              (u: 1.0, v: 0.0),
              (u: 1.0, v: 1.0),
              (u: 0.0, v: 1.0),
            ],
      source: source,
      buildingName: buildingName,
    );
  }

  /// Ray-casting point-in-polygon check in normalized UV space [0..1]^2.
  bool containsUv(double u, double v) {
    if (uvPolygon.length < 3) {
      return u >= 0 && u <= 1 && v >= 0 && v <= 1;
    }
    var inside = false;
    for (var i = 0, j = uvPolygon.length - 1; i < uvPolygon.length; j = i++) {
      final xi = uvPolygon[i].u, yi = uvPolygon[i].v;
      final xj = uvPolygon[j].u, yj = uvPolygon[j].v;
      final intersect =
          ((yi > v) != (yj > v)) &&
          (u < (xj - xi) * (v - yi) / ((yj - yi) + 1e-12) + xi);
      if (intersect) inside = !inside;
    }
    return inside;
  }

  /// Pulls any point outside [uvPolygon] onto the nearest interior point with
  /// [inset] margin so rooms/pins never spill outside an L/U/T building.
  UvPoint clampToFootprint(double u, double v, {double inset = 0.04}) {
    final cu = u.clamp(inset, 1.0 - inset);
    final cv = v.clamp(inset, 1.0 - inset);
    if (!isNonRectangular || containsUv(cu, cv)) {
      return (u: cu, v: cv);
    }
    // Find nearest point on polygon boundary, then nudge toward centroid.
    var bestU = cu, bestV = cv, bestDist2 = double.infinity;
    var cx = 0.0, cy = 0.0;
    for (final p in uvPolygon) {
      cx += p.u;
      cy += p.v;
    }
    cx /= uvPolygon.length;
    cy /= uvPolygon.length;

    for (var i = 0; i < uvPolygon.length; i++) {
      final a = uvPolygon[i];
      final b = uvPolygon[(i + 1) % uvPolygon.length];
      final dx = b.u - a.u, dy = b.v - a.v;
      final len2 = dx * dx + dy * dy;
      final t = len2 < 1e-9
          ? 0.0
          : (((cu - a.u) * dx + (cv - a.v) * dy) / len2).clamp(0.0, 1.0);
      final px = a.u + t * dx;
      final py = a.v + t * dy;
      final d2 = (cu - px) * (cu - px) + (cv - py) * (cv - py);
      if (d2 < bestDist2) {
        bestDist2 = d2;
        bestU = px;
        bestV = py;
      }
    }
    final toCx = cx - bestU;
    final toCy = cy - bestV;
    final norm = math.sqrt(toCx * toCx + toCy * toCy);
    if (norm < 1e-6) return (u: cx, v: cy);
    final nudgedU = (bestU + toCx / norm * inset).clamp(inset, 1.0 - inset);
    final nudgedV = (bestV + toCy / norm * inset).clamp(inset, 1.0 - inset);
    return (u: nudgedU, v: nudgedV);
  }

  /// Solves the deterministic clockwise rotation in {0, 90, 180, 270} degrees
  /// needed to align an uploaded floor plan crop with this OSM building OBB.
  ///
  /// [detectedNorthInImageDeg] is the clockwise angle of the photo's North
  /// arrow relative to image-up (0° = North points UP, 90° = North points RIGHT).
  /// Example: `DenahLantai10.png` has North UP (0°) and Tower 2 `upBearingDeg`
  /// is ~91.35° (East), yielding 270° CW (= 90° CCW) so photo-East aligns with
  /// canvas-Up automatically.
  int solvePhotoRotationCwDeg({
    double? detectedNorthInImageDeg,
    double? cropAspectRatio,
  }) {
    if (detectedNorthInImageDeg != null && detectedNorthInImageDeg.isFinite) {
      // To bring geographic bearing `upBearingDeg` in the image to image-up (0°):
      // image angle of `upBearingDeg` is `detectedNorthInImageDeg + upBearingDeg`.
      // Rotating CW by `-(detectedNorthInImageDeg + upBearingDeg)` moves it to 0°.
      final rawCw = (-(detectedNorthInImageDeg + upBearingDeg)) % 360.0;
      final norm = (rawCw + 360.0) % 360.0;
      return (((norm / 90.0).round()) * 90) % 360;
    }

    if (cropAspectRatio != null &&
        cropAspectRatio.isFinite &&
        cropAspectRatio > 0.1) {
      final targetAspect = widthM / lengthM;
      final noRotateErr = (math.log(cropAspectRatio / targetAspect)).abs();
      final rot90Err = (math.log((1.0 / cropAspectRatio) / targetAspect)).abs();
      return rot90Err + 0.12 < noRotateErr ? 270 : 0;
    }
    return 0;
  }

  /// Transforms normalized `(x, y)` and element `angle`/`wScale`/`hScale` by
  /// [cwDeg] in {0, 90, 180, 270}.
  static UvPoint rotateUvCw(double u, double v, int cwDeg) =>
      switch (((cwDeg % 360) + 360) % 360) {
        90 => (u: 1.0 - v, v: u),
        180 => (u: 1.0 - u, v: 1.0 - v),
        270 => (u: v, v: 1.0 - u),
        _ => (u: u, v: v),
      };

  static List<LatLng> _dedupeClosedPolygon(List<LatLng> raw) {
    final out = <LatLng>[];
    for (final p in raw) {
      if (out.isEmpty ||
          (out.last.latitude - p.latitude).abs() > 1e-8 ||
          (out.last.longitude - p.longitude).abs() > 1e-8) {
        out.add(p);
      }
    }
    if (out.length >= 2 &&
        (out.first.latitude - out.last.latitude).abs() < 1e-8 &&
        (out.first.longitude - out.last.longitude).abs() < 1e-8) {
      out.removeLast();
    }
    return out;
  }

  static List<({double e, double n})> _convexHull(
    List<({double e, double n})> pts,
  ) {
    final sorted = [...pts]
      ..sort((a, b) => a.e != b.e ? a.e.compareTo(b.e) : a.n.compareTo(b.n));
    double cross(
      ({double e, double n}) o,
      ({double e, double n}) a,
      ({double e, double n}) b,
    ) => (a.e - o.e) * (b.n - o.n) - (a.n - o.n) * (b.e - o.e);

    final lower = <({double e, double n})>[];
    for (final p in sorted) {
      while (lower.length >= 2 &&
          cross(lower[lower.length - 2], lower.last, p) <= 0) {
        lower.removeLast();
      }
      lower.add(p);
    }
    final upper = <({double e, double n})>[];
    for (final p in sorted.reversed) {
      while (upper.length >= 2 &&
          cross(upper[upper.length - 2], upper.last, p) <= 0) {
        upper.removeLast();
      }
      upper.add(p);
    }
    lower.removeLast();
    upper.removeLast();
    return [...lower, ...upper];
  }
}

class CampusBuildingPreset {
  const CampusBuildingPreset({
    required this.id,
    required this.name,
    required this.center,
    required this.polygon,
    this.osmWay,
  });

  factory CampusBuildingPreset.fromJson(Json data) => CampusBuildingPreset(
    id: data['id'] as String,
    name: data['name'] as String,
    osmWay: data['osmWay'] as String?,
    center: LatLng(
      (data['latitude'] as num).toDouble(),
      (data['longitude'] as num).toDouble(),
    ),
    polygon: [
      for (final p in (data['polygon'] as List? ?? const []))
        if (p is List && p.length >= 2)
          LatLng((p[0] as num).toDouble(), (p[1] as num).toDouble()),
    ],
  );

  final String id;
  final String name;
  final String? osmWay;
  final LatLng center;
  final List<LatLng> polygon;
}

class BuildingFootprintService {
  BuildingFootprintService({http.Client? httpClient})
    : _http = httpClient ?? http.Client();

  final http.Client _http;
  static List<CampusBuildingPreset>? _bundledCache;
  static final Map<String, BuildingFootprint> _sessionCache = {};

  static Future<List<CampusBuildingPreset>> loadBundledBuildings() async {
    if (_bundledCache != null) return _bundledCache!;
    try {
      final raw = await rootBundle.loadString(
        'assets/arahin/campus_buildings.json',
      );
      final list = (jsonDecode(raw) as List).cast<Json>();
      _bundledCache = list.map(CampusBuildingPreset.fromJson).toList();
      return _bundledCache!;
    } catch (_) {
      return const [];
    }
  }

  /// Resolves the building's real-world footprint in priority order:
  /// 1. Bundled verified OSM polygons (`campus_buildings.json`, 0ms offline)
  /// 2. Live OpenStreetMap Overpass API (with mirror fallback)
  /// 3. Clean rectangular fallback centered on [center]
  Future<BuildingFootprint> resolve({
    String? buildingId,
    required LatLng center,
    String? buildingName,
  }) async {
    final cacheKey =
        '${buildingId ?? ""}@${center.latitude.toStringAsFixed(5)},${center.longitude.toStringAsFixed(5)}';
    final cached = _sessionCache[cacheKey];
    if (cached != null) return cached;

    final presets = await loadBundledBuildings();
    CampusBuildingPreset? match;
    if (buildingId != null) {
      match = presets.where((b) => b.id == buildingId).firstOrNull;
    }
    match ??= _nearestPreset(presets, center, maxMeters: 42);
    if (match != null && match.polygon.length >= 3) {
      final fp = BuildingFootprint.fromPolygon(
        match.polygon,
        source: 'osm_bundled',
        buildingName: buildingName ?? match.name,
      );
      _sessionCache[cacheKey] = fp;
      return fp;
    }

    final live = await _fetchFromOverpass(center, buildingName: buildingName);
    if (live != null) {
      _sessionCache[cacheKey] = live;
      return live;
    }

    return BuildingFootprint.fallback(center, buildingName: buildingName);
  }

  Future<BuildingFootprint?> _fetchFromOverpass(
    LatLng center, {
    String? buildingName,
  }) async {
    final query =
        '[out:json][timeout:8];'
        '(way(around:55,${center.latitude},${center.longitude})["building"];);'
        'out geom;';
    const mirrors = [
      'https://overpass-api.de/api/interpreter',
      'https://overpass.kumi.systems/api/interpreter',
    ];
    for (final url in mirrors) {
      try {
        final res = await _http
            .post(
              Uri.parse(url),
              headers: const {
                'Content-Type': 'application/x-www-form-urlencoded',
                'User-Agent': 'ARAHIN-Campus/1.0 (id.arahin.campus)',
              },
              body: {'data': query},
            )
            .timeout(const Duration(seconds: 7));
        if (res.statusCode != 200) continue;
        final decoded = jsonDecode(res.body) as Map<String, dynamic>;
        final elements = (decoded['elements'] as List?) ?? const [];
        BuildingFootprint? best;
        var bestDist = double.infinity;
        const meter = Distance();

        for (final el in elements) {
          if (el is! Map) continue;
          final geom = el['geometry'] as List?;
          if (geom == null || geom.length < 4) continue;
          final pts = [
            for (final g in geom)
              if (g is Map && g['lat'] is num && g['lon'] is num)
                LatLng(
                  (g['lat'] as num).toDouble(),
                  (g['lon'] as num).toDouble(),
                ),
          ];
          if (pts.length < 4) continue;
          final fp = BuildingFootprint.fromPolygon(
            pts,
            source: 'osm_live',
            buildingName:
                (el['tags'] as Map?)?['name'] as String? ?? buildingName,
          );
          // Skip tiny sheds under 5m x 5m.
          if (fp.widthM * fp.lengthM < 25) continue;
          final centroid = fp.toFloorAlignment().at(0.5, 0.5);
          final d = meter.as(LengthUnit.Meter, center, centroid);
          if (d < bestDist) {
            bestDist = d;
            best = fp;
          }
        }
        if (best != null) return best;
      } catch (_) {
        continue;
      }
    }
    return null;
  }

  static CampusBuildingPreset? _nearestPreset(
    List<CampusBuildingPreset> presets,
    LatLng target, {
    required double maxMeters,
  }) {
    const meter = Distance();
    CampusBuildingPreset? best;
    var bestD = maxMeters;
    for (final p in presets) {
      final d = meter.as(LengthUnit.Meter, target, p.center);
      if (d < bestD) {
        bestD = d;
        best = p;
      }
    }
    return best;
  }
}
