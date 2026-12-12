import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';

typedef Json = Map<String, dynamic>;

class CampusBuilding {
  CampusBuilding({
    required this.name,
    required this.center,
    required this.floors,
  });
  CampusBuilding.fromJson(Json data)
    : name = data['name'] as String,
      center = LatLng(data['latitude'], data['longitude']),
      floors = [for (final item in data['floors']) CampusFloor.fromJson(item)] {
    if (floors.isEmpty ||
        floors.map((f) => f.number).toSet().length != floors.length) {
      throw const FormatException('Nomor lantai tidak valid');
    }
  }

  static Future<CampusBuilding> load() async => CampusBuilding.fromJson(
    jsonDecode(await rootBundle.loadString('assets/arahin/tower2.json')),
  );

  /// Loads additional bundled buildings (such as residential test floor plans).
  static Future<Map<String, CampusBuilding>> loadBundledExtras() async {
    final extras = <String, CampusBuilding>{};
    for (final path in const ['assets/arahin/rumah_hikari.json']) {
      try {
        final raw = jsonDecode(await rootBundle.loadString(path)) as Json;
        final id = (raw['id'] as String?) ?? 'rumah-hikari';
        extras[id] = CampusBuilding.fromJson(raw);
      } catch (_) {}
    }
    return extras;
  }

  final String name;
  final LatLng center;
  final List<CampusFloor> floors;
}

class CorridorSegment {
  const CorridorSegment({
    required this.x1,
    required this.y1,
    required this.x2,
    required this.y2,
  });

  final double x1, y1, x2, y2;

  static List<CorridorSegment> parseList(dynamic raw) {
    if (raw is! List) return const [];
    final out = <CorridorSegment>[];
    for (final item in raw) {
      if (item is List && item.length >= 2) {
        final a = item[0];
        final b = item[1];
        if (a is List && b is List && a.length >= 2 && b.length >= 2) {
          out.add(
            CorridorSegment(
              x1: (a[0] as num).toDouble(),
              y1: (a[1] as num).toDouble(),
              x2: (b[0] as num).toDouble(),
              y2: (b[1] as num).toDouble(),
            ),
          );
        }
      } else if (item is Map) {
        final x1 = item['x1'], y1 = item['y1'], x2 = item['x2'], y2 = item['y2'];
        if (x1 is num && y1 is num && x2 is num && y2 is num) {
          out.add(
            CorridorSegment(
              x1: x1.toDouble(),
              y1: y1.toDouble(),
              x2: x2.toDouble(),
              y2: y2.toDouble(),
            ),
          );
        }
      }
    }
    return out;
  }

  List<List<double>> toJson() => [
    [x1, y1],
    [x2, y2],
  ];
}

class CampusFloor {
  CampusFloor({
    required this.number,
    required this.image,
    required this.width,
    required this.length,
    required this.alignment,
    required this.places,
    this.corridors = const [],
  });

  CampusFloor.fromJson(Json data)
    : number = data['number'],
      image = data['image'],
      width = (data['widthM'] as num).toDouble(),
      length = (data['lengthM'] as num).toDouble(),
      alignment = FloorAlignment.verified(data['alignment']),
      places = [for (final item in data['places']) Place.fromJson(item)],
      corridors = CorridorSegment.parseList(data['corridors']) {
    if (width <= 0 ||
        length <= 0 ||
        places.any((p) => p.x < 0 || p.x > width || p.y < 0 || p.y > length) ||
        places.map((p) => p.id).toSet().length != places.length) {
      throw const FormatException('Geometri lantai tidak valid');
    }
  }

  CampusFloor copyWith({
    int? number,
    String? image,
    double? width,
    double? length,
    FloorAlignment? alignment,
    List<Place>? places,
    List<CorridorSegment>? corridors,
  }) => CampusFloor(
    number: number ?? this.number,
    image: image ?? this.image,
    width: width ?? this.width,
    length: length ?? this.length,
    alignment: alignment ?? this.alignment,
    places: places ?? this.places,
    corridors: corridors ?? this.corridors,
  );

  final int number;
  final String image;
  final double width, length;
  final FloorAlignment? alignment;
  final List<Place> places;
  final List<CorridorSegment> corridors;
}

class FloorAlignment {
  const FloorAlignment(
    this.topLeft,
    this.topRight,
    this.bottomLeft, {
    this.radiusM = defaultRadiusM,
  });

  static const double defaultRadiusM = 25.0;
  static const double minRadiusM = 5.0;
  static const double maxRadiusM = 300.0;

  final LatLng topLeft, topRight, bottomLeft;
  final double radiusM;

  static FloorAlignment? verified(Json? data) {
    if (data == null || data['verified'] != true) return null;
    LatLng point(String name) {
      final pair = data[name] as List;
      return LatLng((pair[0] as num).toDouble(), (pair[1] as num).toDouble());
    }

    final rawRadius = data['radiusM'];
    final radius = rawRadius is num && rawRadius.isFinite
        ? rawRadius.toDouble().clamp(minRadiusM, maxRadiusM)
        : defaultRadiusM;

    return FloorAlignment(
      point('topLeft'),
      point('topRight'),
      point('bottomLeft'),
      radiusM: radius,
    );
  }

  // Fractions along the image axes. Linear approximation for a single building.
  LatLng at(double x, double y) => LatLng(
    topLeft.latitude +
        x * (topRight.latitude - topLeft.latitude) +
        y * (bottomLeft.latitude - topLeft.latitude),
    topLeft.longitude +
        x * (topRight.longitude - topLeft.longitude) +
        y * (bottomLeft.longitude - topLeft.longitude),
  );
  ({double x, double y})? fractions(double latitude, double longitude) {
    final ax = topRight.longitude - topLeft.longitude,
        ay = topRight.latitude - topLeft.latitude;
    final bx = bottomLeft.longitude - topLeft.longitude,
        by = bottomLeft.latitude - topLeft.latitude;
    final det = ax * by - ay * bx;
    if (det.abs() < 1e-12) return null;
    final dx = longitude - topLeft.longitude, dy = latitude - topLeft.latitude;
    final x = (dx * by - dy * bx) / det, y = (ax * dy - ay * dx) / det;
    return x >= 0 && x <= 1 && y >= 0 && y <= 1 ? (x: x, y: y) : null;
  }

  double get upBearing => const Distance().bearing(bottomLeft, topLeft);
}

/// Hysteresis gate controlling whether a building's indoor plan merges into the
/// outdoor map. Outside [radiusM] only the building pin appears; once inside,
/// an extra [hysteresisM] exit buffer prevents flicker from GPS jitter.
class IndoorRadiusGate {
  bool _inside = false;
  bool get inside => _inside;

  bool evaluate({
    required double? distanceM,
    required double radiusM,
    double hysteresisM = 5.0,
  }) {
    if (distanceM == null || !distanceM.isFinite || distanceM < 0) {
      _inside = false;
      return false;
    }
    final clamped = radiusM.clamp(
      FloorAlignment.minRadiusM,
      FloorAlignment.maxRadiusM,
    );
    if (!_inside) {
      if (distanceM <= clamped) _inside = true;
    } else if (distanceM > clamped + hysteresisM) {
      _inside = false;
    }
    return _inside;
  }

  void reset() => _inside = false;
}

final _roomCode = RegExp(r'^\d{3,4}[A-Za-z]?$');
final _roomCodeInName = RegExp(r'\b\d{3,4}[A-Za-z]?\b');
final _internalPinId = RegExp(r'\btpl_\w+|\b\d{13,}\b', caseSensitive: false);

String? roomNumber(String id, String name) =>
    _roomCode.hasMatch(id) ? id : _roomCodeInName.firstMatch(name)?.group(0);

String compactRoomLabel(String id, String name) {
  final number = roomNumber(id, name);
  if (number != null) return number;
  final label = name.replaceAll(_internalPinId, '').trim();
  if (label.isEmpty) return 'Ruang';
  return label
      .replaceFirst('Toilet perempuan', 'WC P')
      .replaceFirst('Toilet laki-laki', 'WC L')
      .replaceFirst('Teras Depan', 'Teras')
      .replaceFirst('Dapur & Ruang Makan', 'Dapur')
      .replaceFirst('Carport / Garasi', 'Carport')
      .replaceFirst('Kamar Tidur Utama', 'K. Utama')
      .replaceFirst('Kamar Tidur ', 'Kamar ')
      .replaceFirst('Kamar Mandi Atas', 'KM Atas')
      .replaceFirst('Kamar Mandi', 'KM')
      .replaceFirst('Ruang Keluarga Atas', 'R. Kel.')
      .replaceFirst('Ruang Tamu', 'R. Tamu')
      .replaceFirst('Tangga ke Lantai 2', 'Tangga')
      .replaceFirst('Ruang Dosen ', '')
      .replaceFirst('Kelas ', '')
      .replaceFirst('Toilet Wanita', 'WC W')
      .replaceFirst('Toilet Pria', 'WC P')
      .replaceFirst('Toilet Difabel', 'WC Dif.')
      .replaceFirst('Toilet ', 'WC ')
      .replaceFirst('Tangga ', 'Tg. ')
      .replaceFirst('Lift Elektro (1-2)', 'Lift 1-2')
      .replaceFirst('Lift Statistika (3-4)', 'Lift 3-4')
      .replaceFirst('Pantry Timur', 'Pantry T')
      .replaceFirst('Pantry Barat', 'Pantry B')
      .replaceFirst('Mushola Pria', 'Musala')
      .replaceFirst('Mushola ', 'Mus. ');
}

class Place {
  const Place({
    required this.id,
    required this.name,
    required this.kind,
    required this.x,
    required this.y,
    this.description,
  });

  Place.fromJson(Json data)
    : id = data['id'],
      name = data['name'],
      kind = data['kind'],
      x = (data['xM'] as num).toDouble(),
      y = (data['yM'] as num).toDouble(),
      description = _cleanDescription(data['description']);

  static String? _cleanDescription(dynamic raw) {
    if (raw is! String) return null;
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  Place copyWith({
    String? name,
    String? kind,
    double? x,
    double? y,
    String? description,
    bool clearDescription = false,
  }) => Place(
    id: id,
    name: name ?? this.name,
    kind: kind ?? this.kind,
    x: x ?? this.x,
    y: y ?? this.y,
    description: clearDescription ? null : (description ?? this.description),
  );

  final String id, name, kind;
  final double x, y;
  final String? description;
}

String cardinal(double degrees) => const [
  'Utara',
  'Timur laut',
  'Timur',
  'Tenggara',
  'Selatan',
  'Barat daya',
  'Barat',
  'Barat laut',
][((degrees % 360) / 45).round() % 8];

class VisitGate {
  bool _opened = false;
  int _count = 0;
  DateTime? _previous;
  void resetSequence() => _count = 0;
  void markOpened() {
    _opened = true;
    resetSequence();
  }

  bool observe({
    required DateTime now,
    required DateTime stamp,
    required double distance,
    required double accuracy,
    required bool precise,
  }) {
    final age = now.difference(stamp);
    if (!precise ||
        age.isNegative ||
        age > const Duration(seconds: 10) ||
        !distance.isFinite ||
        !accuracy.isFinite ||
        accuracy <= 0) {
      resetSequence();
      return false;
    }
    if (_previous != null) {
      if (!stamp.isAfter(_previous!)) return false;
      if (stamp.difference(_previous!) > const Duration(seconds: 10)) {
        resetSequence();
      }
    }
    _previous = stamp;
    final qualifies = _opened
        ? distance - accuracy > 45
        : distance + accuracy <= 30;
    _count = qualifies ? _count + 1 : 0;
    if (_count < 2) return false;
    _opened = !_opened;
    resetSequence();
    return _opened;
  }
}
