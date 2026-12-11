import 'dart:convert';

import 'package:flutter/services.dart';

import 'models/building_data.dart';

/// Loads and parses the building graph definition from Flutter assets.
class BuildingLoader {
  const BuildingLoader({this.assetPath = defaultAssetPath});

  static const String defaultAssetPath = 'assets/building.json';

  final String assetPath;

  /// Loads [assetPath] from [bundle] (defaults to [rootBundle]).
  Future<BuildingData> load({AssetBundle? bundle}) async {
    final targetBundle = bundle ?? rootBundle;
    final rawJson = await targetBundle.loadString(assetPath);
    return parse(rawJson);
  }

  /// Parses raw JSON text into a [BuildingData] instance.
  BuildingData parse(String rawJson) {
    final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
    return BuildingData.fromJson(decoded);
  }
}
