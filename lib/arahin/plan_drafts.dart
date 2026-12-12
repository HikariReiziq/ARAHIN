import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'building_footprint.dart';
import 'campus.dart';

/// Persists local device floor plan drafts per `(buildingId, floorNumber)` so
/// managers can edit implemented floors or compose initial claim drafts even
/// before a claim is approved or while offline.
class PlanLocalDraftStore {
  const PlanLocalDraftStore._();

  static String _key(String buildingId, int floorNumber) =>
      'arahin.draft.v1.$buildingId.$floorNumber';

  static String _indexKey(String buildingId) =>
      'arahin.draft.index.v1.$buildingId';

  static Future<void> saveDraft({
    required String buildingId,
    required int floorNumber,
    required String name,
    required Json document,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final payload = {
      'building_id': buildingId,
      'floor_number': floorNumber,
      'name': name,
      'document': document,
      'local_draft': true,
      'saved_at': DateTime.now().toUtc().toIso8601String(),
    };
    await prefs.setString(_key(buildingId, floorNumber), jsonEncode(payload));
    final existing = prefs.getStringList(_indexKey(buildingId)) ?? <String>[];
    final numStr = floorNumber.toString();
    if (!existing.contains(numStr)) {
      existing.add(numStr);
      await prefs.setStringList(_indexKey(buildingId), existing);
    }
  }

  static Future<Json?> loadDraft(String buildingId, int floorNumber) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key(buildingId, floorNumber));
      if (raw == null) return null;
      return jsonDecode(raw) as Json;
    } catch (_) {
      return null;
    }
  }

  static Future<List<Json>> listDrafts(String buildingId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final nums = prefs.getStringList(_indexKey(buildingId)) ?? const [];
      final out = <Json>[];
      for (final s in nums) {
        final n = int.tryParse(s);
        if (n == null) continue;
        final d = await loadDraft(buildingId, n);
        if (d != null) out.add(d);
      }
      out.sort(
        (a, b) =>
            (a['floor_number'] as int).compareTo(b['floor_number'] as int),
      );
      return out;
    } catch (_) {
      return const [];
    }
  }

  static Future<void> deleteDraft(String buildingId, int floorNumber) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_key(buildingId, floorNumber));
      final existing = prefs.getStringList(_indexKey(buildingId)) ?? <String>[];
      existing.remove(floorNumber.toString());
      await prefs.setStringList(_indexKey(buildingId), existing);
    } catch (_) {}
  }

  /// Converts an already-implemented [CampusFloor] (such as bundled Tower 2
  /// Lantai 7 or Lantai 10) into an editable `PlanEditor` row, preserving its
  /// background plan image, every room pin, corridors, and OSM alignment.
  static Future<Json> rowFromImplementedFloor({
    required String buildingId,
    required String buildingName,
    required CampusFloor floor,
  }) async {
    String? baseB64;
    try {
      if (floor.image.startsWith('data:')) {
        baseB64 = floor.image.substring(5);
      } else {
        final data = await rootBundle.load(floor.image);
        baseB64 = base64Encode(data.buffer.asUint8List());
      }
    } catch (_) {
      baseB64 = null;
    }

    final align = floor.alignment;
    final alignJson = align == null
        ? null
        : {
            'verified': true,
            'radiusM': align.radiusM,
            'topLeft': [align.topLeft.latitude, align.topLeft.longitude],
            'topRight': [align.topRight.latitude, align.topRight.longitude],
            'bottomLeft': [
              align.bottomLeft.latitude,
              align.bottomLeft.longitude,
            ],
          };
    final fp = align == null ? null : BuildingFootprint.fromAlignment(align);

    final elements = <Map<String, dynamic>>[
      for (final p in floor.places)
        {
          'id': p.id,
          'tool': 'pin',
          'label': p.name,
          'x': double.parse((p.x / floor.width).clamp(0.02, 0.98).toStringAsFixed(4)),
          'y': double.parse((p.y / floor.length).clamp(0.02, 0.98).toStringAsFixed(4)),
          'scale': 1.0,
          'wScale': 1.0,
          'hScale': 1.0,
          'angle': 0.0,
          'roomKind': p.kind,
          if (p.description != null && p.description!.trim().isNotEmpty)
            'description': p.description!.trim(),
        },
    ];

    return {
      'building_id': buildingId,
      'floor_number': floor.number,
      'name': '$buildingName · Lantai ${floor.number}',
      'from_implemented': true,
      'document': {
        'elements': elements,
        'base': baseB64,
        'preview': baseB64,
        'alignment': alignJson,
        'widthM': floor.width,
        'lengthM': floor.length,
        if (fp != null) 'footprint': fp.toDocumentMeta(),
        if (floor.corridors.isNotEmpty)
          'corridors': [for (final c in floor.corridors) c.toJson()],
      },
    };
  }
}

/// Persistent local CRUD store for room metadata overrides (name, kind,
/// manual description, and deleted room pins) as well as hidden/deleted
/// bundled floor flags so managers can immediately edit or delete room info
/// even on offline bundled floors.
class PlaceMetadataOverrideStore {
  const PlaceMetadataOverrideStore._();

  static String _placeKey(String buildingId, int floorNumber) =>
      'arahin.place_meta.v1.$buildingId.$floorNumber';

  static String _hiddenFloorsKey(String buildingId) =>
      'arahin.hidden_floors.v1.$buildingId';

  static Future<Map<String, Json>> loadForFloor(
    String buildingId,
    int floorNumber,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_placeKey(buildingId, floorNumber));
      if (raw == null) return const {};
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return {
        for (final entry in decoded.entries)
          if (entry.value is Map)
            entry.key: Map<String, dynamic>.from(entry.value as Map),
      };
    } catch (_) {
      return const {};
    }
  }

  static Future<void> saveOverride({
    required String buildingId,
    required int floorNumber,
    required String placeId,
    String? name,
    String? kind,
    String? description,
    bool deleted = false,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final current = Map<String, Json>.from(
      await loadForFloor(buildingId, floorNumber),
    );
    current[placeId] = {
      if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
      if (kind != null && kind.trim().isNotEmpty) 'kind': kind.trim(),
      'description': (description ?? '').trim(),
      if (deleted) 'deleted': true,
    };
    await prefs.setString(_placeKey(buildingId, floorNumber), jsonEncode(current));
  }

  static Future<void> clearForFloor(String buildingId, int floorNumber) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_placeKey(buildingId, floorNumber));
    } catch (_) {}
  }

  static Future<CampusFloor> applyToFloor(
    String buildingId,
    CampusFloor floor,
  ) async {
    final map = await loadForFloor(buildingId, floor.number);
    if (map.isEmpty) return floor;
    final updated = <Place>[];
    for (final p in floor.places) {
      final ov = map[p.id];
      if (ov == null) {
        updated.add(p);
        continue;
      }
      if (ov['deleted'] == true) continue;
      final desc = (ov['description'] as String?)?.trim();
      updated.add(
        p.copyWith(
          name: (ov['name'] as String?)?.trim().isNotEmpty == true
              ? (ov['name'] as String).trim()
              : p.name,
          kind: (ov['kind'] as String?)?.trim().isNotEmpty == true
              ? (ov['kind'] as String).trim()
              : p.kind,
          description: desc != null && desc.isNotEmpty ? desc : null,
          clearDescription: desc == null || desc.isEmpty,
        ),
      );
    }
    return floor.copyWith(places: updated);
  }

  static Future<Set<int>> hiddenBundledFloors(String buildingId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_hiddenFloorsKey(buildingId)) ?? const [];
      return {for (final s in list) if (int.tryParse(s) != null) int.parse(s)};
    } catch (_) {
      return const {};
    }
  }

  static Future<void> hideBundledFloor(String buildingId, int floorNumber) async {
    final prefs = await SharedPreferences.getInstance();
    final set = await hiddenBundledFloors(buildingId);
    set.add(floorNumber);
    await prefs.setStringList(
      _hiddenFloorsKey(buildingId),
      [for (final n in set) n.toString()],
    );
  }

  static Future<void> unhideBundledFloor(
    String buildingId,
    int floorNumber,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final set = await hiddenBundledFloors(buildingId);
    if (set.remove(floorNumber)) {
      await prefs.setStringList(
        _hiddenFloorsKey(buildingId),
        [for (final n in set) n.toString()],
      );
    }
  }
}
