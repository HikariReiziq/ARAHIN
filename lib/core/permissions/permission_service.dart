import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

/// Snapshot of Android runtime permissions required by NavBuilding.
class AppPermissionsState {
  const AppPermissionsState({
    required this.camera,
    required this.activityRecognition,
    this.isRequesting = false,
  });

  const AppPermissionsState.unknown()
      : camera = PermissionStatus.denied,
        activityRecognition = PermissionStatus.denied,
        isRequesting = false;

  final PermissionStatus camera;
  final PermissionStatus activityRecognition;
  final bool isRequesting;

  bool get allGranted => camera.isGranted && activityRecognition.isGranted;

  bool get anyPermanentlyDenied =>
      camera.isPermanentlyDenied || activityRecognition.isPermanentlyDenied;

  AppPermissionsState copyWith({
    PermissionStatus? camera,
    PermissionStatus? activityRecognition,
    bool? isRequesting,
  }) {
    return AppPermissionsState(
      camera: camera ?? this.camera,
      activityRecognition: activityRecognition ?? this.activityRecognition,
      isRequesting: isRequesting ?? this.isRequesting,
    );
  }
}

/// Abstraction over platform permission checks for testability.
class PermissionGateway {
  const PermissionGateway();

  Future<PermissionStatus> status(Permission permission) => permission.status;

  Future<Map<Permission, PermissionStatus>> requestAll(
    List<Permission> permissions,
  ) =>
      permissions.request();

  Future<bool> openSettings() => openAppSettings();
}

final permissionGatewayProvider = Provider<PermissionGateway>(
  (ref) => const PermissionGateway(),
);

/// Manages runtime Android permissions (`CAMERA`, `ACTIVITY_RECOGNITION`).
class PermissionsNotifier extends Notifier<AppPermissionsState> {
  static const List<Permission> _runtimePermissions = [
    Permission.camera,
    Permission.activityRecognition,
  ];

  @override
  AppPermissionsState build() => const AppPermissionsState.unknown();

  /// Refreshes current permission statuses without prompting the user.
  Future<void> refresh() async {
    try {
      final gateway = ref.read(permissionGatewayProvider);
      final camera = await gateway.status(Permission.camera);
      final activity = await gateway.status(Permission.activityRecognition);
      state = state.copyWith(
        camera: camera,
        activityRecognition: activity,
      );
    } catch (_) {
      // Ignore platform channel errors outside Android/iOS runtimes.
    }
  }

  /// Requests `CAMERA` and `ACTIVITY_RECOGNITION` permissions from Android.
  Future<void> requestAll() async {
    if (state.isRequesting) return;
    state = state.copyWith(isRequesting: true);
    try {
      final gateway = ref.read(permissionGatewayProvider);
      final results = await gateway.requestAll(_runtimePermissions);
      state = AppPermissionsState(
        camera: results[Permission.camera] ?? state.camera,
        activityRecognition:
            results[Permission.activityRecognition] ?? state.activityRecognition,
        isRequesting: false,
      );
    } catch (_) {
      state = state.copyWith(isRequesting: false);
    }
  }

  /// Opens Android application settings when a permission is permanently denied.
  Future<bool> openSettings() {
    return ref.read(permissionGatewayProvider).openSettings();
  }
}

final permissionsProvider =
    NotifierProvider<PermissionsNotifier, AppPermissionsState>(
  PermissionsNotifier.new,
);
