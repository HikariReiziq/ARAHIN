import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_tabs.dart';
import '../../core/permissions/permission_service.dart';
import '../../core/theme/app_theme.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../data/building_providers.dart';
import '../../positioning/positioning_math.dart';
import '../../positioning/positioning_providers.dart';
import '../../positioning/positioning_state.dart';
import '../../routing/routing_providers.dart';
import '../../scan/scan_providers.dart';
import '../../sensors/models/sensor_readings.dart';
import '../../sensors/sensor_providers.dart';
import '../navigation/app_shell.dart';

/// Screen 2: Precision Finding arrow, remaining distance, arrival side, and haptics.
class FinderScreen extends ConsumerStatefulWidget {
  const FinderScreen({super.key});

  @override
  ConsumerState<FinderScreen> createState() => _FinderScreenState();
}

class _FinderScreenState extends ConsumerState<FinderScreen> {
  static const Color _alignedGreen = Color(0xFF16A34A);

  /// Tracks unwrapped arrow angle in degrees so `TweenAnimationBuilder` always
  /// animates along the shortest arc (e.g., 179° -> -179° rotates +2°, not -358°).
  double _unwrappedAngleDeg = 0.0;
  double? _lastRawAngleDeg;

  /// Hysteresis latch so HapticFeedback fires once on alignment entry, not every event.
  bool _isHapticLatched = false;

  void _syncAngleAndHaptics(FinderGuidance? guidance) {
    if (guidance == null) {
      _lastRawAngleDeg = null;
      _isHapticLatched = false;
      return;
    }

    if (!guidance.isHeadingValid || guidance.arrowAngleDeg == null) {
      _lastRawAngleDeg = null;
      if (guidance.hasArrived) {
        if (!_isHapticLatched) {
          _isHapticLatched = true;
          HapticFeedback.mediumImpact();
        }
      } else {
        _isHapticLatched = false;
      }
      return;
    }

    final raw = guidance.arrowAngleDeg!;
    if (_lastRawAngleDeg == null) {
      _unwrappedAngleDeg = raw;
    } else {
      final delta = PositioningMath.normalizeAngleSigned(raw - _lastRawAngleDeg!);
      _unwrappedAngleDeg += delta;
    }
    _lastRawAngleDeg = raw;

    final absAngle = raw.abs();
    if (!_isHapticLatched &&
        (guidance.isAligned || guidance.hasArrived)) {
      _isHapticLatched = true;
      HapticFeedback.mediumImpact();
    } else if (_isHapticLatched &&
        !guidance.hasArrived &&
        absAngle >= PositioningMath.alignmentResetThresholdDeg) {
      _isHapticLatched = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final buildingAsync = ref.watch(buildingDataProvider);
    final positioning = ref.watch(positioningProvider);
    final selection = ref.watch(routeSelectionProvider);
    final guidance = ref.watch(finderGuidanceProvider);
    final availability = ref.watch(sensorAvailabilityProvider).asData?.value;
    final permissions = ref.watch(permissionsProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    _syncAngleAndHaptics(guidance);

    return buildingAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Gagal memuat data gedung: $err'),
        ),
      ),
      data: (building) {
        final pos = positioning.position;
        final destId = selection.destinationId;

        if (pos == null || destId == null || guidance == null) {
          return _FinderEmptyState(
            hasPosition: pos != null,
            hasDestination: destId != null,
            onOpenMap: () =>
                ref.read(selectedTabProvider.notifier).select(AppTab.map),
            onOpenScan: () {
              ref
                  .read(scanLaunchSourceProvider.notifier)
                  .setSource(ScanLaunchSource.finderManual);
              ref.read(selectedTabProvider.notifier).select(AppTab.scan);
            },
          );
        }

        final isGreen =
            (guidance.isHeadingValid && guidance.isAligned) ||
            guidance.hasArrived;
        final needsHeadingCalibration =
            !guidance.hasArrived &&
            !guidance.isWaitingForFloorChange &&
            !guidance.isHeadingValid;
        final accentColor = (guidance.isWaitingForFloorChange ||
                needsHeadingCalibration)
            ? const Color(0xFFD97706)
            : isGreen
                ? _alignedGreen
                : AppTheme.seedColor;

        return AnimatedContainer(
          duration: const Duration(milliseconds: 280),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: isGreen
                  ? (isDark
                      ? const [Color(0xFF0A2618), Color(0xFF0E3522)]
                      : const [Color(0xFFE7F9EE), Color(0xFFD2F4DF)])
                  : AppTheme.backgroundGradientColors(
                      Theme.of(context).brightness,
                    ),
            ),
          ),
          child: SafeArea(
            bottom: false,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 112),
              children: [
                _DestinationHeaderPill(
                  guidance: guidance,
                  position: pos,
                  hasHeadingCalibration: positioning.hasHeadingCalibration,
                  onTapCalibrate: () => ref
                      .read(selectedTabProvider.notifier)
                      .select(AppTab.debug),
                ),
                _SensorLimitationNotices(
                  availability: availability,
                  permissions: permissions,
                  onRequestActivityPermission: () {
                    final notifier = ref.read(permissionsProvider.notifier);
                    if (permissions.activityRecognition.isPermanentlyDenied) {
                      notifier.openSettings();
                    } else {
                      notifier.requestAll();
                    }
                  },
                ),
                const SizedBox(height: 16),
                _PrecisionArrowDial(
                  targetAngleDeg: _unwrappedAngleDeg,
                  accentColor: accentColor,
                  hasArrived: guidance.hasArrived,
                  isWaitingForFloorChange: guidance.isWaitingForFloorChange,
                  isHeadingValid: guidance.isHeadingValid,
                  isAligned: guidance.isAligned,
                  doorSide: guidance.doorSide,
                ),
                const SizedBox(height: 18),
                _DistanceAndInstructionCard(
                  guidance: guidance,
                  accentColor: accentColor,
                  requiresRecalibration:
                      positioning.headingCalibrationRequiresRecalibration,
                  isHeadingSensorUnavailable:
                      availability?.gameRotationVector == false,
                  onConfirmFloorChange: guidance.isWaitingForFloorChange
                      ? () => ref
                          .read(positioningProvider.notifier)
                          .applyManualFloorChange(guidance.destination.floor)
                      : null,
                  onCalibrateNow: (!guidance.isHeadingValid &&
                          guidance.hasLiveYaw)
                      ? () async {
                          final ok = await ref
                              .read(positioningProvider.notifier)
                              .calibrateHeadingFacingEast();
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                ok
                                    ? 'Arah dikalibrasi (hadap Tangga 1 / +X = 90°).'
                                    : 'Menunggu pembacaan Game Rotation Vector.',
                              ),
                            ),
                          );
                        }
                      : null,
                  onOpenDebugCalibration: !guidance.isHeadingValid
                      ? () => ref
                          .read(selectedTabProvider.notifier)
                          .select(AppTab.debug)
                      : null,
                ),
                const SizedBox(height: 12),
                _FloorAndBarometerCard(
                  floors: building.floors,
                  currentFloor: pos.floor,
                  positioning: positioning,
                  availability: availability,
                  onSelectManualFloor: (floor) => ref
                      .read(positioningProvider.notifier)
                      .applyManualFloorChange(floor),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                        onPressed: () {
                          ref
                              .read(scanLaunchSourceProvider.notifier)
                              .setSource(ScanLaunchSource.finderManual);
                          ref
                              .read(selectedTabProvider.notifier)
                              .select(AppTab.scan);
                        },
                        icon: const Icon(Icons.document_scanner_rounded),
                        label: const Text(
                          'Buka Scan',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: accentColor,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                        onPressed: () {
                          ref.read(routeSelectionProvider.notifier).clear();
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Navigasi ke ${guidance.destination.name ?? guidance.destination.id} selesai.',
                              ),
                            ),
                          );
                        },
                        icon: const Icon(Icons.check_circle_rounded),
                        label: const Text(
                          'Sudah sampai',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                if (kDebugMode) ...[
                  const SizedBox(height: 14),
                  _FinderDebugSimBar(
                    positioning: positioning,
                    guidance: guidance,
                    onSimulate: (steps) => ref
                        .read(positioningProvider.notifier)
                        .simulateSteps(steps),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _FinderEmptyState extends StatelessWidget {
  const _FinderEmptyState({
    required this.hasPosition,
    required this.hasDestination,
    required this.onOpenMap,
    required this.onOpenScan,
  });

  final bool hasPosition;
  final bool hasDestination;
  final VoidCallback onOpenMap;
  final VoidCallback onOpenScan;

  @override
  Widget build(BuildContext context) {
    final String title;
    final String message;
    final String buttonLabel;

    if (!hasPosition && !hasDestination) {
      title = 'Posisi & tujuan belum diatur';
      message =
          'Buka layar Peta untuk menentukan posisi sekarang dan memilih ruangan tujuan.';
      buttonLabel = 'Buka Peta';
    } else if (!hasPosition) {
      title = 'Posisi sekarang belum diset';
      message =
          'Ketuk "Set posisi sekarang" atau pilih penanda pintu di layar Peta agar Finder dapat memandu Anda.';
      buttonLabel = 'Set Posisi di Peta';
    } else {
      title = 'Tujuan belum dipilih';
      message =
          'Pilih ruangan tujuan di layar Peta untuk memulai panduan arah dan jarak.';
      buttonLabel = 'Pilih Tujuan di Peta';
    }

    return SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 112),
          child: GlassPill(
            borderRadius: 28,
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.explore_outlined,
                  size: 56,
                  color: AppTheme.seedColor,
                ),
                const SizedBox(height: 14),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 8),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: const Color(0xFF475569),
                      ),
                ),
                const SizedBox(height: 18),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    FilledButton.icon(
                      onPressed: onOpenMap,
                      icon: const Icon(Icons.map_rounded),
                      label: Text(buttonLabel),
                    ),
                    OutlinedButton.icon(
                      onPressed: onOpenScan,
                      icon: const Icon(Icons.document_scanner_rounded),
                      label: const Text('Buka Scan'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DestinationHeaderPill extends StatelessWidget {
  const _DestinationHeaderPill({
    required this.guidance,
    required this.position,
    required this.hasHeadingCalibration,
    required this.onTapCalibrate,
  });

  final FinderGuidance guidance;
  final UserPosition position;
  final bool hasHeadingCalibration;
  final VoidCallback onTapCalibrate;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GlassPill(
          borderRadius: 24,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              const Icon(Icons.flag_rounded, color: Color(0xFFDC2626)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      guidance.destination.name ?? guidance.destination.id,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    Text(
                      'Posisi Anda: Lt. ${position.floor} (x=${position.x.toStringAsFixed(1)} m) '
                      '→ Tujuan Lt. ${guidance.destination.floor}',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: const Color(0xFF475569),
                          ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (!hasHeadingCalibration) ...[
          const SizedBox(height: 8),
          GestureDetector(
            onTap: onTapCalibrate,
            child: GlassPill(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    size: 16,
                    color: Colors.orange.shade800,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      'Arah belum dikalibrasi • Ketuk untuk kalibrasi di Debug',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: Colors.orange.shade900,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _PrecisionArrowDial extends StatelessWidget {
  const _PrecisionArrowDial({
    required this.targetAngleDeg,
    required this.accentColor,
    required this.hasArrived,
    required this.isWaitingForFloorChange,
    required this.isHeadingValid,
    required this.isAligned,
    required this.doorSide,
  });

  final double targetAngleDeg;
  final Color accentColor;
  final bool hasArrived;
  final bool isWaitingForFloorChange;
  final bool isHeadingValid;
  final bool isAligned;
  final DoorSide? doorSide;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 240),
        width: 230,
        height: 230,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Theme.of(context).brightness == Brightness.dark
              ? const Color(0xFF1E293B).withValues(alpha: 0.85)
              : Colors.white.withValues(alpha: 0.85),
          border: Border.all(
            color: accentColor.withValues(
              alpha: isAligned || hasArrived || isWaitingForFloorChange
                  ? 0.9
                  : 0.4,
            ),
            width: isAligned || hasArrived || isWaitingForFloorChange ? 4 : 2.5,
          ),
          boxShadow: [
            BoxShadow(
              color: accentColor.withValues(alpha: 0.22),
              blurRadius: 32,
              spreadRadius: 2,
            ),
          ],
        ),
        child: Center(
          child: isWaitingForFloorChange
              ? Icon(
                  Icons.elevator_rounded,
                  size: 108,
                  color: accentColor,
                )
              : hasArrived
                  ? Icon(
                      switch (doorSide) {
                        DoorSide.left => Icons.turn_left_rounded,
                        DoorSide.right => Icons.turn_right_rounded,
                        _ => Icons.check_circle_rounded,
                      },
                      size: 112,
                      color: accentColor,
                    )
                  : !isHeadingValid
                      ? Icon(
                          Icons.explore_off_rounded,
                          size: 104,
                          color: accentColor,
                        )
                      : TweenAnimationBuilder<double>(
                          tween: Tween<double>(end: targetAngleDeg),
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          builder: (context, angleDeg, child) {
                            return Transform.rotate(
                              key: const ValueKey<String>('finder_arrow_transform'),
                              angle: angleDeg * math.pi / 180.0,
                              child: child,
                            );
                          },
                          child: Icon(
                            Icons.arrow_upward_rounded,
                            size: 120,
                            color: accentColor,
                          ),
                        ),
        ),
      ),
    );
  }
}

class _DistanceAndInstructionCard extends StatelessWidget {
  const _DistanceAndInstructionCard({
    required this.guidance,
    required this.accentColor,
    required this.requiresRecalibration,
    required this.isHeadingSensorUnavailable,
    this.onConfirmFloorChange,
    this.onCalibrateNow,
    this.onOpenDebugCalibration,
  });

  final FinderGuidance guidance;
  final Color accentColor;
  final bool requiresRecalibration;
  final bool isHeadingSensorUnavailable;
  final VoidCallback? onConfirmFloorChange;
  final VoidCallback? onCalibrateNow;
  final VoidCallback? onOpenDebugCalibration;

  @override
  Widget build(BuildContext context) {
    final distText = '${guidance.remainingWalkDistanceM.toStringAsFixed(1)} m';

    final String headline;
    final String subtitle;

    if (guidance.hasArrived) {
      headline =
          'Tiba di depan ${guidance.destination.name ?? guidance.destination.id}';
      subtitle = switch (guidance.doorSide) {
        DoorSide.left => 'Pintu berada di sebelah KIRI Anda',
        DoorSide.right => 'Pintu berada di sebelah KANAN Anda',
        DoorSide.ahead => 'Tujuan berada tepat di DEPAN Anda',
        null => guidance.isHeadingValid
            ? 'Tujuan berada tepat di DEPAN Anda'
            : 'Anda tiba di area tujuan. Kalibrasi arah untuk petunjuk sisi pintu.',
      };
    } else if (guidance.isWaitingForFloorChange &&
        guidance.floorChangeInstruction != null) {
      headline = guidance.floorChangeInstruction!;
      subtitle =
          'Menunggu deteksi barometer atau konfirmasi manual pindah lantai.';
    } else if (!guidance.isHeadingValid) {
      if (isHeadingSensorUnavailable) {
        headline = 'Sensor arah tidak tersedia';
        subtitle =
            'Perangkat tidak memiliki Game Rotation Vector — panah arah tidak aktif.';
      } else {
        headline = 'Kalibrasi arah diperlukan';
        subtitle = requiresRecalibration
            ? 'Acuan arah sesi sebelumnya tidak dipakai ulang. Hadapkan tepi atas HP datar (layar ke atas) ke Tangga 1 (+X), lalu kalibrasi ulang.'
            : !guidance.hasLiveYaw
                ? 'Menunggu pembacaan sensor arah. Hadapkan tepi atas HP datar (layar ke atas) ke Tangga 1 (+X) lalu kalibrasi di Debug.'
                : 'Hadapkan tepi atas HP datar (layar ke atas) ke Tangga 1 (+X), lalu tekan Kalibrasi Arah Sekarang.';
      }
    } else if (guidance.floorChangeInstruction != null) {
      headline = guidance.floorChangeInstruction!;
      subtitle = _turnInstruction(guidance.arrowAngleDeg!);
    } else {
      headline = _turnInstruction(guidance.arrowAngleDeg!);
      final wpLabel = guidance.nextWaypoint.name ??
          'Koridor Lt. ${guidance.nextWaypoint.floor}';
      subtitle = 'Titik berikutnya: $wpLabel';
    }

    return GlassPill(
      borderRadius: 28,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
      child: Column(
        children: [
          Text(
            distText,
            style: Theme.of(context).textTheme.displaySmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: accentColor,
                ),
          ),
          Text(
            'perkiraan jarak jalan tersisa',
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: const Color(0xFF64748B),
                ),
          ),
          const SizedBox(height: 12),
          Text(
            headline,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontWeight:
                      guidance.hasArrived ? FontWeight.w700 : FontWeight.w500,
                  color: guidance.hasArrived
                      ? accentColor
                      : Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
          if (!guidance.hasArrived &&
              !guidance.isWaitingForFloorChange &&
              !guidance.isHeadingValid &&
              !isHeadingSensorUnavailable) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                if (onCalibrateNow != null)
                  FilledButton.icon(
                    onPressed: onCalibrateNow,
                    icon: const Icon(Icons.explore_rounded),
                    label: const Text(
                      'Kalibrasi Arah (+X)',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                if (onOpenDebugCalibration != null)
                  OutlinedButton.icon(
                    onPressed: onOpenDebugCalibration,
                    icon: const Icon(Icons.tune_rounded),
                    label: const Text('Buka Kalibrasi'),
                  ),
              ],
            ),
          ],
          if (onConfirmFloorChange != null) ...[
            const SizedBox(height: 12),
            FilledButton.tonalIcon(
              onPressed: onConfirmFloorChange,
              icon: const Icon(Icons.layers_rounded),
              label: Text(
                'Sudah di Lantai ${guidance.destination.floor}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ],
      ),
    );
  }

  static String _turnInstruction(double angleDeg) {
    final absAngle = angleDeg.abs();
    if (absAngle < PositioningMath.alignmentThresholdDeg) {
      return 'Arah pas — jalan lurus';
    }
    if (absAngle >= 150) {
      return 'Putar balik (${absAngle.round()}°)';
    }
    if (angleDeg > 0) {
      return 'Belok kanan ${absAngle.round()}°';
    }
    return 'Belok kiri ${absAngle.round()}°';
  }
}

class _FloorAndBarometerCard extends StatelessWidget {
  const _FloorAndBarometerCard({
    required this.floors,
    required this.currentFloor,
    required this.positioning,
    required this.availability,
    required this.onSelectManualFloor,
  });

  final List<int> floors;
  final int currentFloor;
  final PositioningState positioning;
  final SensorAvailability? availability;
  final ValueChanged<int> onSelectManualFloor;

  @override
  Widget build(BuildContext context) {
    final hasBarometer = availability?.pressure;
    final refPressure = positioning.position?.referencePressureHpa;
    final delta = positioning.barometerDeltaHpa;
    final holdSec = positioning.floorHoldDuration.inMilliseconds / 1000.0;

    final String statusText;
    final Color statusColor;
    if (hasBarometer == false) {
      statusText =
          'Barometer tidak tersedia di perangkat ini — gunakan koreksi lantai manual.';
      statusColor = Colors.orange.shade800;
    } else if (refPressure == null) {
      statusText = 'Barometer menunggu tekanan acuan aktual.';
      statusColor = const Color(0xFF475569);
    } else if (delta == null) {
      statusText =
          'Barometer aktif • Acuan ${refPressure.toStringAsFixed(2)} hPa';
      statusColor = const Color(0xFF0F766E);
    } else {
      final sign = delta >= 0 ? '+' : '';
      final holdInfo = holdSec > 0
          ? ' • tahan ${holdSec.toStringAsFixed(1)}/3.0 dtk'
          : '';
      statusText =
          'Barometer aktif • dp $sign${delta.toStringAsFixed(2)} hPa$holdInfo';
      statusColor = const Color(0xFF0F766E);
    }

    return GlassPill(
      borderRadius: 22,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.layers_rounded, size: 18, color: AppTheme.seedColor),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Koreksi Lantai Manual',
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
              for (final floor in floors)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: ChoiceChip(
                    label: Text('Lt. $floor'),
                    selected: floor == currentFloor,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => onSelectManualFloor(floor),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            statusText,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: statusColor,
                  fontWeight: FontWeight.w600,
                ),
          ),
        ],
      ),
    );
  }
}

class _FinderDebugSimBar extends StatelessWidget {
  const _FinderDebugSimBar({
    required this.positioning,
    required this.guidance,
    required this.onSimulate,
  });

  final PositioningState positioning;
  final FinderGuidance guidance;
  final ValueChanged<int> onSimulate;

  @override
  Widget build(BuildContext context) {
    return GlassPill(
      borderRadius: 20,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Debug Finder • Heading '
            '${positioning.headingDeg != null ? '${positioning.headingDeg!.toStringAsFixed(1)}°' : '--'} '
            '• Sudut '
            '${guidance.arrowAngleDeg != null ? '${guidance.arrowAngleDeg!.toStringAsFixed(1)}°' : '--'} '
            '• Koridor ${guidance.remainingCorridorDistanceM.toStringAsFixed(1)} m',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => onSimulate(1),
                  child: const Text('+1 Langkah'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  onPressed: () => onSimulate(5),
                  child: const Text('+5 Langkah'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SensorLimitationNotices extends StatelessWidget {
  const _SensorLimitationNotices({
    required this.availability,
    required this.permissions,
    required this.onRequestActivityPermission,
  });

  final SensorAvailability? availability;
  final AppPermissionsState permissions;
  final VoidCallback onRequestActivityPermission;

  @override
  Widget build(BuildContext context) {
    final notices = <String>[];
    final missingActivityPerm = !permissions.activityRecognition.isGranted;

    if (availability?.stepDetector == false) {
      notices.add(
        'Step detector tidak tersedia — posisi tidak otomatis maju saat berjalan; gunakan Scan/Peta untuk pembaruan posisi.',
      );
    } else if (missingActivityPerm) {
      notices.add(
        'Izin ACTIVITY_RECOGNITION belum aktif — langkah tidak dihitung otomatis.',
      );
    }

    if (availability?.gameRotationVector == false) {
      notices.add(
        'Sensor arah (Game Rotation Vector) tidak tersedia — panah tidak mengikuti putaran HP secara otomatis.',
      );
    }

    if (notices.isEmpty) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: GlassPill(
        borderRadius: 20,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final msg in notices)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      size: 16,
                      color: Colors.orange.shade800,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        msg,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ),
                  ],
                ),
              ),
            if (missingActivityPerm && availability?.stepDetector != false)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: onRequestActivityPermission,
                  child: Text(
                    permissions.activityRecognition.isPermanentlyDenied
                        ? 'Buka Pengaturan'
                        : 'Izinkan Langkah',
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
