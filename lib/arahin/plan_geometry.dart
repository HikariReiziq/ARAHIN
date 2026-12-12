import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import 'building_footprint.dart';
import 'campus.dart';
import 'plan_symbols.dart';

final planTools = <String, (String, IconData)>{
  for (final s in planSymbols) s.id: (s.label, s.icon),
};

CampusFloor publishedFloor(Json row) {
  final doc = row['document'] as Json;
  final align = FloorAlignment.verified(doc['alignment'] as Json?);
  final fp = doc['footprint'] as Json?;
  final derived = align == null ? null : BuildingFootprint.fromAlignment(align);
  final widthM =
      (doc['widthM'] as num?)?.toDouble() ??
      (fp?['widthM'] as num?)?.toDouble() ??
      derived?.widthM ??
      100.0;
  final lengthM =
      (doc['lengthM'] as num?)?.toDouble() ??
      (fp?['lengthM'] as num?)?.toDouble() ??
      derived?.lengthM ??
      75.0;

  return CampusFloor.fromJson({
    'number': row['floor_number'],
    'image': 'data:${doc['preview']}',
    'widthM': widthM,
    'lengthM': lengthM,
    'alignment': doc['alignment'],
    'corridors': doc['corridors'],
    'places': [
      for (final e in doc['elements'])
        if (e['tool'] == 'pin')
          {
            'id': e['id'],
            'name': e['label'],
            'kind': (e['roomKind'] as String?) ?? 'checkpoint',
            if (e['description'] is String &&
                (e['description'] as String).trim().isNotEmpty)
              'description': (e['description'] as String).trim(),
            'xM': (e['x'] as num).toDouble().clamp(0.0, 1.0) * widthM,
            'yM': (e['y'] as num).toDouble().clamp(0.0, 1.0) * lengthM,
          },
    ],
  });
}

ImageProvider planImage(String source) => source.startsWith('data:')
    ? MemoryImage(base64Decode(source.substring(5)))
    : AssetImage(source);
