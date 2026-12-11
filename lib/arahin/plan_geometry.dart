import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import 'campus.dart';
import 'plan_symbols.dart';

final planTools = <String, (String, IconData)>{
  for (final s in planSymbols) s.id: (s.label, s.icon),
};

CampusFloor publishedFloor(Json row) {
  final doc = row['document'] as Json;
  return CampusFloor.fromJson({
    'number': row['floor_number'],
    'image': 'data:${doc['preview']}',
    'widthM': 100.0,
    'lengthM': 75.0,
    'alignment': doc['alignment'],
    'places': [
      for (final e in doc['elements'])
        if (e['tool'] == 'pin')
          {
            'id': e['id'],
            'name': e['label'],
            'kind': (e['roomKind'] as String?) ?? 'checkpoint',
            'xM': (e['x'] as num).toDouble() * 100,
            'yM': (e['y'] as num).toDouble() * 75,
          },
    ],
  });
}

ImageProvider planImage(String source) => source.startsWith('data:')
    ? MemoryImage(base64Decode(source.substring(5)))
    : AssetImage(source);
