import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'building_footprint.dart';

const towerId = 'its-tower-2';

class BuildingPin {
  BuildingPin({
    required this.id,
    required this.name,
    required this.center,
    this.category = 'campus',
    this.address = '',
    this.footprintJson,
  });

  BuildingPin.fromJson(Map<String, dynamic> data)
    : id = data['id'] as String,
      name = data['name'] as String,
      center = LatLng(
        (data['latitude'] as num).toDouble(),
        (data['longitude'] as num).toDouble(),
      ),
      category = (data['category'] as String?) ?? 'campus',
      address = (data['address'] as String?) ?? '',
      footprintJson = data['footprint_json'] is Map
          ? Map<String, dynamic>.from(data['footprint_json'] as Map)
          : null;

  final String id, name;
  final LatLng center;
  final String category;
  final String address;
  final Map<String, dynamic>? footprintJson;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'latitude': center.latitude,
    'longitude': center.longitude,
    'category': category,
    'address': address,
    if (footprintJson != null) 'footprint_json': footprintJson,
  };
}

class CampusCatalog extends ChangeNotifier {
  CampusCatalog(this.client) {
    unawaited(_loadBundledPresets());
  }

  final SupabaseClient client;
  List<BuildingPin> _cloudPins = [];
  List<BuildingPin> _bundledPins = [];
  List<BuildingPin> pins = [];
  String status = 'Memuat data bangunan…';
  Set<String>? managed;
  bool loading = false;
  bool hasCatalog = false;
  bool offline = false;
  bool _closed = false;

  Future<void> _loadBundledPresets() async {
    final presets = await BuildingFootprintService.loadBundledBuildings();
    if (_closed || presets.isEmpty) return;
    _bundledPins = [
      for (final p in presets)
        BuildingPin(id: p.id, name: p.name, center: p.center),
    ];
    _rebuildMergedPins();
    if (!hasCatalog) {
      hasCatalog = true;
      status = 'Data bangunan siap';
    }
    notifyListeners();
  }

  void _rebuildMergedPins() {
    final merged = <String, BuildingPin>{
      for (final p in _bundledPins) p.id: p,
      for (final p in _cloudPins) p.id: p,
    };
    pins = merged.values.toList()..sort((a, b) => a.name.compareTo(b.name));
  }

  Future<void> refresh() async {
    if (loading) return;
    loading = true;
    const key = 'arahin.catalog.v1';
    if (_bundledPins.isEmpty) {
      await _loadBundledPresets();
    }
    if (_cloudPins.isEmpty) {
      try {
        final json = (await SharedPreferences.getInstance()).getString(key);
        if (json != null && !_closed) {
          _cloudPins = (jsonDecode(json) as List)
              .cast<Map<String, dynamic>>()
              .map(BuildingPin.fromJson)
              .toList();
          _rebuildMergedPins();
          hasCatalog = true;
          status = 'Data tersimpan · memeriksa pembaruan';
          notifyListeners();
        }
      } catch (_) {
        /* Bundled campus buildings remain available. */
      }
    }
    try {
      final rows = await client
          .from('buildings')
          .select('id,name,latitude,longitude')
          .order('name')
          .timeout(const Duration(seconds: 8));
      _cloudPins = rows.map(BuildingPin.fromJson).toList();
      _rebuildMergedPins();
      hasCatalog = true;
      offline = false;
      status = 'Data peta terbaru';
      if (!_closed) notifyListeners();
      try {
        final managedRows = await client
            .rpc<List<dynamic>>('arahin_managed_buildings')
            .timeout(const Duration(seconds: 6));
        managed = managedRows.map((r) => r['building_id'] as String).toSet();
      } catch (_) {
        managed = null;
      }
      try {
        await (await SharedPreferences.getInstance()).setString(
          key,
          jsonEncode(rows),
        );
      } catch (_) {
        /* The current online result is still usable. */
      }
    } catch (_) {
      offline = true;
      status = pins.isEmpty
          ? 'Mode offline · denah lokal tersedia'
          : 'Data tersimpan · offline';
    } finally {
      loading = false;
      if (!_closed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}
