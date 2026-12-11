import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/constants/app_tabs.dart';
import '../sensors/sensor_providers.dart';
import '../ui/navigation/app_shell.dart';
import 'phone_posture_detector.dart';
import 'scan_service.dart';

/// How the Scan screen was opened, determining whether flattening the phone
/// automatically returns to Finder.
enum ScanLaunchSource {
  manualTab,
  finderAuto,
  finderManual,
}

class ScanLaunchSourceNotifier extends Notifier<ScanLaunchSource> {
  @override
  ScanLaunchSource build() => ScanLaunchSource.manualTab;

  void setSource(ScanLaunchSource source) {
    state = source;
  }
}

final scanLaunchSourceProvider =
    NotifierProvider<ScanLaunchSourceNotifier, ScanLaunchSource>(
  ScanLaunchSourceNotifier.new,
);

/// True while Scan is capturing a photo, running OCR, or awaiting user
/// confirmation/candidate selection. Blocks orientation-based auto-switching.
class ScanBusyNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void setBusy(bool busy) {
    if (state != busy) {
      state = busy;
    }
  }
}

final scanBusyOrConfirmingProvider = NotifierProvider<ScanBusyNotifier, bool>(
  ScanBusyNotifier.new,
);

/// Provides camera and on-device OCR implementations (overridable in tests).
final scanHardwareAdapterProvider = Provider<ScanHardwareAdapter>(
  (ref) => const DefaultScanHardwareAdapter(),
);

/// True only when the Scan tab is currently visible and the app is foregrounded.
final scanCameraActiveProvider = Provider<bool>((ref) {
  final isScanTab = ref.watch(selectedTabProvider) == AppTab.scan;
  final isResumed = ref.watch(isAppResumedProvider);
  return isScanTab && isResumed;
});

/// True when accelerometer orientation switching should be active:
/// - On Finder tab (to auto-open Scan when upright for 1 s), OR
/// - On Scan tab opened from Finder while not capturing/OCR/confirming
///   (to auto-return to Finder when flat for 1 s).
/// Never active on manual Scan tab, Peta, Asisten, Debug, or background.
final orientationSwitchActiveProvider = Provider<bool>((ref) {
  final isResumed = ref.watch(isAppResumedProvider);
  if (!isResumed) return false;

  final tab = ref.watch(selectedTabProvider);
  if (tab == AppTab.finder) return true;

  if (tab == AppTab.scan) {
    final source = ref.watch(scanLaunchSourceProvider);
    final busy = ref.watch(scanBusyOrConfirmingProvider);
    return source != ScanLaunchSource.manualTab && !busy;
  }

  return false;
});

/// Bridges shared [accelerometerStreamProvider] into [PhonePostureDetector]
/// to switch between Finder and Scan on sustained upright/flat tilt.
final orientationNavigationBridgeProvider = Provider.autoDispose<void>((ref) {
  final active = ref.watch(orientationSwitchActiveProvider);
  if (!active) return;

  final currentTab = ref.watch(selectedTabProvider);
  final detector = PhonePostureDetector(
    initialPosture: currentTab == AppTab.scan
        ? PhonePosture.upright
        : PhonePosture.flat,
  );

  ref.onDispose(detector.reset);

  ref.listen<AsyncValue<dynamic>>(accelerometerStreamProvider, (_, next) {
    next.whenData((reading) {
      final int tsNs = reading.timestampNs as int;
      final timestamp = tsNs > 0
          ? DateTime.fromMicrosecondsSinceEpoch(tsNs ~/ 1000, isUtc: true)
          : DateTime.now();
      final update = detector.addSample(
        x: (reading.x as num).toDouble(),
        y: (reading.y as num).toDouble(),
        z: (reading.z as num).toDouble(),
        timestamp: timestamp,
      );

      if (update.transition == PostureTransition.toUpright &&
          ref.read(selectedTabProvider) == AppTab.finder) {
        ref
            .read(scanLaunchSourceProvider.notifier)
            .setSource(ScanLaunchSource.finderAuto);
        ref.read(selectedTabProvider.notifier).select(AppTab.scan);
      } else if (update.transition == PostureTransition.toFlat &&
          ref.read(selectedTabProvider) == AppTab.scan &&
          ref.read(scanLaunchSourceProvider) != ScanLaunchSource.manualTab &&
          !ref.read(scanBusyOrConfirmingProvider)) {
        ref.read(selectedTabProvider.notifier).select(AppTab.finder);
      }
    });
  });
});
