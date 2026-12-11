import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import 'campus.dart';

class CampusLocation extends ChangeNotifier {
  CampusLocation(this.center, this.onNearby);
  final LatLng center;
  final VoidCallback onNearby;
  VisitGate gate = VisitGate();
  Map<String, LatLng> targets = {};
  final _gates = <String, VisitGate>{};
  String? nearestId;
  bool autoOpen = true, eligible = true, precise = false, enabled = false;
  bool _active = true, _requesting = false;
  bool serviceOff = false, permissionBlocked = false;
  int _generation = 0;
  StreamSubscription<Position>? _subscription;
  Timer? _clock;
  Position? last;
  double? declination;
  String status = 'Lokasi belum diaktifkan';
  bool get requesting => _requesting;
  DateTime get now => DateTime.now();
  bool get fresh =>
      last != null &&
      !now.isBefore(last!.timestamp) &&
      now.difference(last!.timestamp) <= const Duration(seconds: 10);
  String get summary {
    final p = last;
    if (p == null) return status;
    final age = now.difference(p.timestamp).inSeconds.clamp(0, 99999);
    final quality = !precise
        ? 'Perkiraan'
        : p.accuracy <= 10
        ? 'Baik'
        : p.accuracy <= 30
        ? 'Sedang'
        : 'Rendah';
    return '${fresh ? "Posisi" : "Posisi terakhir"} · ±${p.accuracy.round()} m · $quality · $age dtk';
  }

  Future<void> enableFromUser() async {
    try {
      if (serviceOff) {
        await Geolocator.openLocationSettings();
        return;
      }
      if (permissionBlocked || (enabled && !precise)) {
        await Geolocator.openAppSettings();
        return;
      }
      await start(ask: true);
      if (permissionBlocked && _active) await Geolocator.openAppSettings();
    } on PlatformException {
      status = 'Pengaturan lokasi tidak tersedia';
      if (_active) notifyListeners();
    }
  }

  Future<void> start({bool ask = false}) async {
    if (!_active || _requesting) return;
    final token = ++_generation;
    _requesting = true;
    notifyListeners();
    try {
      await _subscription?.cancel();
      if (token != _generation) return;
      _subscription = null;
      serviceOff = permissionBlocked = false;
      enabled = false;
      precise = false;
      _clock?.cancel();
      gate.resetSequence();
      last = null;
      declination = null;
      if (!await Geolocator.isLocationServiceEnabled()) {
        if (token != _generation) return;
        serviceOff = true;
        status = 'Layanan lokasi mati';
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied &&
          ask &&
          token == _generation) {
        permission = await Geolocator.requestPermission();
      }
      if (token != _generation) return;
      if (permission != LocationPermission.always &&
          permission != LocationPermission.whileInUse) {
        permissionBlocked = permission == LocationPermission.deniedForever;
        status = permissionBlocked
            ? 'Izin diblokir · buka pengaturan izin'
            : 'Izin lokasi belum diberikan';
        return;
      }
      final accuracy = await Geolocator.getLocationAccuracy();
      if (token != _generation || !_active) return;
      precise = accuracy == LocationAccuracyStatus.precise;
      enabled = true;
      status = precise ? 'Menunggu posisi' : 'Lokasi perkiraan';
      _subscription =
          Geolocator.getPositionStream(
            locationSettings: AndroidSettings(
              accuracy: LocationAccuracy.high,
              distanceFilter: 0,
              intervalDuration: const Duration(seconds: 2),
            ),
          ).listen(
            (p) => _receive(token, p),
            onError: (_) {
              if (token != _generation) return;
              enabled = false;
              precise = false;
              last = null;
              status = 'Lokasi terputus · coba lagi';
              gate.resetSequence();
              notifyListeners();
            },
          );
      _clock = Timer.periodic(
        const Duration(seconds: 1),
        (_) => notifyListeners(),
      );
    } catch (_) {
      if (token == _generation) status = 'Layanan lokasi tidak tersedia';
    } finally {
      if (token == _generation) {
        _requesting = false;
        notifyListeners();
      }
    }
  }

  Future<void> _receive(int token, Position p) async {
    if (token != _generation ||
        !p.accuracy.isFinite ||
        p.accuracy <= 0 ||
        p.timestamp.isAfter(now) ||
        (last != null && !p.timestamp.isAfter(last!.timestamp))) {
      return;
    }
    last = p;
    double distanceTo(LatLng target) => Geolocator.distanceBetween(
      p.latitude,
      p.longitude,
      target.latitude,
      target.longitude,
    );
    final points = {'its-tower-2': center, ...targets};
    final nearest = points.entries.reduce(
      (a, b) => distanceTo(a.value) <= distanceTo(b.value) ? a : b,
    );
    if (nearestId != nearest.key) {
      gate.resetSequence();
      nearestId = nearest.key;
      gate = _gates.putIfAbsent(nearest.key, VisitGate.new);
    }
    for (final entry in _gates.entries) {
      if (entry.key != nearest.key && points.containsKey(entry.key)) {
        entry.value.observe(
          now: now,
          stamp: p.timestamp,
          distance: distanceTo(points[entry.key]!),
          accuracy: p.accuracy,
          precise: precise,
        );
      }
    }
    final distance = Geolocator.distanceBetween(
      p.latitude,
      p.longitude,
      nearest.value.latitude,
      nearest.value.longitude,
    );
    if (eligible &&
        autoOpen &&
        gate.observe(
          now: now,
          stamp: p.timestamp,
          distance: distance,
          accuracy: p.accuracy,
          precise: precise,
        )) {
      onNearby();
    }
    notifyListeners();
    try {
      final d =
          await const MethodChannel('com.fauzan.navbuilding/sensors/control')
              .invokeMethod<double>('declination', {
                'latitude': p.latitude,
                'longitude': p.longitude,
                'altitude': p.altitude,
              });
      if (token == _generation && identical(last, p)) {
        declination = d;
        notifyListeners();
      }
    } on PlatformException {
      /* Magnetic heading remains available in diagnostics. */
    } on MissingPluginException {
      /* Platform has no declination provider. */
    }
  }

  void setEligible(bool value) {
    if (eligible == value) return;
    eligible = value;
    gate.resetSequence();
  }

  void setActive(bool value) {
    if (_active == value) return;
    _active = value;
    if (value) {
      unawaited(start());
      return;
    }
    ++_generation;
    _requesting = false;
    _subscription?.cancel();
    _subscription = null;
    _clock?.cancel();
    enabled = false;
    precise = false;
    declination = null;
    last = null;
    gate.resetSequence();
  }

  @override
  void dispose() {
    setActive(false);
    super.dispose();
  }
}
