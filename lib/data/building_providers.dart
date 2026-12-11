import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'building_loader.dart';
import 'models/building_data.dart';

/// Provides the [BuildingLoader] responsible for reading `assets/building.json`.
final buildingLoaderProvider = Provider<BuildingLoader>(
  (ref) => const BuildingLoader(),
);

/// Asynchronously loads and caches the parsed [BuildingData].
final buildingDataProvider = FutureProvider<BuildingData>((ref) {
  final loader = ref.watch(buildingLoaderProvider);
  return loader.load();
});
