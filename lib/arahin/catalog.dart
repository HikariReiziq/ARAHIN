import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const towerId = 'its-tower-2';

class BuildingPin {
  BuildingPin.fromJson(Map<String, dynamic> data)
    : id = data['id'] as String,
      name = data['name'] as String,
      center = LatLng(
        (data['latitude'] as num).toDouble(),
        (data['longitude'] as num).toDouble(),
      );
  final String id, name;
  final LatLng center;
}

class CampusCatalog extends ChangeNotifier {
  CampusCatalog(this.client);
  final SupabaseClient client;
  List<BuildingPin> pins = [];
  String status = 'Memuat katalog kampus…';
  Set<String>? managed;
  bool loading = false;
  bool hasCatalog = false;
  bool _closed = false;

  Future<void> refresh() async {
    if (loading) return;
    loading = true;
    const key = 'arahin.catalog.v1';
    if (pins.isEmpty) {
      try {
        final json = (await SharedPreferences.getInstance()).getString(key);
        if (json != null && !_closed) {
          pins = (jsonDecode(json) as List)
              .cast<Map<String, dynamic>>()
              .map(BuildingPin.fromJson)
              .toList();
          hasCatalog = true;
          status = 'Katalog tersimpan · memeriksa pembaruan';
          notifyListeners();
        }
      } catch (_) {
        /* Bundled Tower 2 remains available. */
      }
    }
    try {
      final rows = await client
          .from('buildings')
          .select('id,name,latitude,longitude')
          .order('name')
          .timeout(const Duration(seconds: 8));
      pins = rows.map(BuildingPin.fromJson).toList();
      hasCatalog = true;
      status = 'Katalog Supabase · ${pins.length} gedung';
      if (!_closed) notifyListeners();
      try {
        final rows = await client
            .rpc<List<dynamic>>('arahin_managed_buildings')
            .timeout(const Duration(seconds: 6));
        managed = rows.map((r) => r['building_id'] as String).toSet();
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
      status = pins.isEmpty
          ? 'Katalog tidak terhubung · denah lokal tersedia'
          : 'Katalog tersimpan · offline';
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
