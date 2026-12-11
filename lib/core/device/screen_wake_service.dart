import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../positioning/positioning_providers.dart';
import '../../scan/scan_providers.dart';
import '../../sensors/sensor_providers.dart';
import '../../ui/navigation/app_shell.dart';
import '../constants/app_tabs.dart';

/// Platform abstraction for keeping the Android screen awake during active navigation.
abstract class ScreenWakeClient {
  const ScreenWakeClient();

  Future<void> setKeepScreenOn(bool enabled);
}

class MethodChannelScreenWakeClient extends ScreenWakeClient {
  const MethodChannelScreenWakeClient();

  static const MethodChannel _channel =
      MethodChannel('com.fauzan.navbuilding/screen_wake');

  @override
  Future<void> setKeepScreenOn(bool enabled) async {
    try {
      await _channel.invokeMethod<void>('setKeepScreenOn', {
        'enabled': enabled,
      });
    } catch (_) {
      // Ignore on unsupported platforms or headless tests.
    }
  }
}

final screenWakeClientProvider = Provider<ScreenWakeClient>(
  (ref) => const MethodChannelScreenWakeClient(),
);

/// True ONLY while active navigation is running in the foreground (not on a
/// passive map route preview, not in background, and not after stopping).
final keepScreenOnActiveProvider = Provider<bool>((ref) {
  final isResumed = ref.watch(isAppResumedProvider);
  if (!isResumed) return false;

  final guidance = ref.watch(finderGuidanceProvider);
  if (guidance == null) return false;

  final tab = ref.watch(selectedTabProvider);
  if (tab == AppTab.finder) return true;
  if (tab == AppTab.scan &&
      ref.watch(scanLaunchSourceProvider) != ScanLaunchSource.manualTab) {
    return true;
  }
  return false;
});

/// Synchronizes [keepScreenOnActiveProvider] with native `FLAG_KEEP_SCREEN_ON`.
final screenWakeBridgeProvider = Provider.autoDispose<void>((ref) {
  final client = ref.watch(screenWakeClientProvider);
  final shouldKeepOn = ref.watch(keepScreenOnActiveProvider);

  client.setKeepScreenOn(shouldKeepOn);
  ref.onDispose(() {
    client.setKeepScreenOn(false);
  });
});
