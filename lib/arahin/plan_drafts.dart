import 'dart:convert';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'building_footprint.dart';
import 'campus.dart';
import 'management.dart';

/// Persists local device floor plan drafts per `(buildingId, floorNumber)` so
/// managers can edit implemented floors or compose initial claim drafts even
/// before a claim is approved or while offline.
class PlanLocalDraftStore {
  const PlanLocalDraftStore._();

  static String _key(String buildingId, int floorNumber) =>
      'arahin.draft.v1.$buildingId.$floorNumber';

  static String _indexKey(String buildingId) =>
      'arahin.draft.index.v1.$buildingId';

  static const _globalBuildingsKey = 'arahin.draft.buildings.v1';

  static Future<void> saveDraft({
    required String buildingId,
    required int floorNumber,
    required String name,
    required Json document,
    String? buildingName,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final payload = {
      'building_id': buildingId,
      if (buildingName != null && buildingName.trim().isNotEmpty)
        'building_name': buildingName.trim(),
      'floor_number': floorNumber,
      'name': name,
      'document': document,
      'local_draft': true,
      'saved_at': DateTime.now().toUtc().toIso8601String(),
    };
    if (!await prefs.setString(
      _key(buildingId, floorNumber),
      jsonEncode(payload),
    )) {
      throw const FormatException('Draf belum tersimpan di perangkat.');
    }
    final existing = prefs.getStringList(_indexKey(buildingId)) ?? <String>[];
    final numStr = floorNumber.toString();
    if (!existing.contains(numStr)) {
      existing.add(numStr);
      await prefs.setStringList(_indexKey(buildingId), existing);
    }
    final allBuildings =
        prefs.getStringList(_globalBuildingsKey) ?? <String>[];
    if (!allBuildings.contains(buildingId)) {
      allBuildings.add(buildingId);
      await prefs.setStringList(_globalBuildingsKey, allBuildings);
    }
  }

  static Future<List<Json>> listAllDrafts() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final buildingIds =
          prefs.getStringList(_globalBuildingsKey) ?? const <String>[];
      final out = <Json>[];
      for (final bid in buildingIds) {
        out.addAll(await listDrafts(bid));
      }
      out.sort((a, b) {
        final sa = (a['saved_at'] as String?) ?? '';
        final sb = (b['saved_at'] as String?) ?? '';
        return sb.compareTo(sa);
      });
      return out;
    } catch (_) {
      return const [];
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
      if (existing.isEmpty) {
        final allBuildings =
            prefs.getStringList(_globalBuildingsKey) ?? <String>[];
        if (allBuildings.remove(buildingId)) {
          await prefs.setStringList(_globalBuildingsKey, allBuildings);
        }
      }
    } catch (_) {}
  }

  static Future<void> deleteAllForBuilding(String buildingId) async {
    final drafts = await listDrafts(buildingId);
    for (final d in drafts) {
      final n = d['floor_number'];
      if (n is int) await deleteDraft(buildingId, n);
    }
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

/// Unified cloud + local draft repository backed by Supabase
/// `public.user_floor_drafts` (migration `202612120007_user_floor_drafts.sql`)
/// and [PlanLocalDraftStore]. Guarantees floor plans saved in Studio are
/// immediately available in the database AND selectable 1-tap on
/// `ClaimBuildingPage`, with seamless offline fallback.
class PlanDraftRepository {
  const PlanDraftRepository._();

  static Future<bool> saveDraft({
    required SupabaseClient? client,
    required String buildingId,
    required String buildingName,
    required int floorNumber,
    required String name,
    required Json document,
  }) async {
    await PlanLocalDraftStore.saveDraft(
      buildingId: buildingId,
      buildingName: buildingName,
      floorNumber: floorNumber,
      name: name,
      document: document,
    );
    final user = signedInUser(client);
    if (client == null || user == null) return false;
    try {
      await client
          .from('user_floor_drafts')
          .upsert({
            'user_id': user.id,
            'building_id': buildingId,
            'building_name': buildingName,
            'floor_number': floorNumber,
            'name': name,
            'document': document,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          }, onConflict: 'user_id,building_id,floor_number')
          .timeout(const Duration(seconds: 8));
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<List<Json>> listDraftsForBuilding(
    SupabaseClient? client,
    String buildingId,
  ) async {
    final byFloor = <int, Json>{};
    final user = signedInUser(client);
    if (client != null && user != null) {
      try {
        final rows = await client
            .from('user_floor_drafts')
            .select('building_id,building_name,floor_number,name,document,updated_at')
            .eq('user_id', user.id)
            .eq('building_id', buildingId)
            .order('floor_number')
            .timeout(const Duration(seconds: 6));
        for (final raw in rows) {
          final r = Map<String, dynamic>.from(raw);
          r['cloud_draft'] = true;
          r['local_draft'] = true;
          r['saved_at'] = r['updated_at'];
          final n = r['floor_number'];
          if (n is int) byFloor[n] = r;
        }
      } catch (_) {}
    }
    for (final local in await PlanLocalDraftStore.listDrafts(buildingId)) {
      final n = local['floor_number'];
      if (n is int) {
        final existing = byFloor[n];
        if (existing == null ||
            ((local['saved_at'] as String?) ?? '').compareTo(
                  (existing['saved_at'] as String?) ?? '',
                ) >=
                0) {
          byFloor[n] = {
            ...local,
            if (existing != null) 'cloud_draft': true,
          };
        }
      }
    }
    final list = byFloor.values.toList()
      ..sort(
        (a, b) => (a['floor_number'] as int).compareTo(b['floor_number'] as int),
      );
    return list;
  }

  static Future<List<Json>> listAllUserDrafts(SupabaseClient? client) async {
    final byKey = <String, Json>{};
    final user = signedInUser(client);
    if (client != null && user != null) {
      try {
        final rows = await client
            .from('user_floor_drafts')
            .select('building_id,building_name,floor_number,name,document,updated_at')
            .eq('user_id', user.id)
            .order('updated_at', ascending: false)
            .timeout(const Duration(seconds: 6));
        for (final raw in rows) {
          final r = Map<String, dynamic>.from(raw);
          r['cloud_draft'] = true;
          r['local_draft'] = true;
          r['saved_at'] = r['updated_at'];
          final k = '${r['building_id']}::${r['floor_number']}';
          byKey[k] = r;
        }
      } catch (_) {}
    }
    for (final local in await PlanLocalDraftStore.listAllDrafts()) {
      final k = '${local['building_id']}::${local['floor_number']}';
      final existing = byKey[k];
      if (existing == null ||
          ((local['saved_at'] as String?) ?? '').compareTo(
                (existing['saved_at'] as String?) ?? '',
              ) >=
              0) {
        byKey[k] = {
          ...local,
          if (existing != null) 'cloud_draft': true,
        };
      }
    }
    final out = byKey.values.toList()
      ..sort((a, b) {
        final sa = (a['saved_at'] as String?) ?? '';
        final sb = (b['saved_at'] as String?) ?? '';
        return sb.compareTo(sa);
      });
    return out;
  }

  static Future<void> deleteDraft({
    required SupabaseClient? client,
    required String buildingId,
    required int floorNumber,
  }) async {
    await PlanLocalDraftStore.deleteDraft(buildingId, floorNumber);
    final user = signedInUser(client);
    if (client == null || user == null) return;
    try {
      await client
          .from('user_floor_drafts')
          .delete()
          .eq('user_id', user.id)
          .eq('building_id', buildingId)
          .eq('floor_number', floorNumber)
          .timeout(const Duration(seconds: 6));
    } catch (_) {}
  }

  static Future<void> deleteAllForBuilding({
    required SupabaseClient? client,
    required String buildingId,
  }) async {
    await PlanLocalDraftStore.deleteAllForBuilding(buildingId);
    final user = signedInUser(client);
    if (client == null || user == null) return;
    try {
      await client
          .from('user_floor_drafts')
          .delete()
          .eq('user_id', user.id)
          .eq('building_id', buildingId)
          .timeout(const Duration(seconds: 6));
    } catch (_) {}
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
    if (!await prefs.setString(
      _placeKey(buildingId, floorNumber),
      jsonEncode(current),
    )) {
      throw const FormatException(
        'Perubahan ruang belum tersimpan di perangkat.',
      );
    }
  }

  /// Terapkan perubahan lokal pada pin tanpa membangun ulang geometri Studio.
  static Future<Json> applyToEditorRow(String buildingId, Json row) async {
    final overrides = await loadForFloor(
      buildingId,
      row['floor_number'] as int,
    );
    if (overrides.isEmpty) return row;
    final doc = row['document'] as Json;
    final elements = <Json>[];
    final applied = <String, Json>{};
    for (final element in (doc['elements'] as List).cast<Json>()) {
      final change = element['tool'] == 'pin' ? overrides[element['id']] : null;
      if (change == null) {
        elements.add(element);
        continue;
      }
      applied[element['id'] as String] = change;
      if (change['deleted'] != true) {
        elements.add({
          ...element,
          if (change['name'] != null) 'label': change['name'],
          if (change['kind'] != null) 'roomKind': change['kind'],
          'description': change['description'] ?? '',
        });
      }
    }
    return {
      ...row,
      'applied_room_edits': applied,
      'document': {...doc, 'elements': elements},
    };
  }

  // Setelah simpan sukses, pertahankan edit yang lebih baru atau belum digabung.
  static Future<void> finishEditorSave(
    String buildingId,
    int number,
    Json? row,
  ) async {
    final applied = row?['applied_room_edits'] as Map<String, Json>?;
    if (row?['floor_number'] != number || applied == null || applied.isEmpty) {
      return;
    }
    final current = Map.of(await loadForFloor(buildingId, number));
    final count = current.length;
    current.removeWhere((id, value) => mapEquals(value, applied[id]));
    if (current.length == count) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_placeKey(buildingId, number), jsonEncode(current));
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
