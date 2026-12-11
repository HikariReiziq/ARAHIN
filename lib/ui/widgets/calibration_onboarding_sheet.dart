import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_tabs.dart';
import '../../core/theme/app_theme.dart';
import '../../positioning/onboarding_storage.dart';
import '../../positioning/positioning_providers.dart';
import '../../sensors/sensor_providers.dart';
import '../navigation/app_shell.dart';

/// Concise first-run calibration onboarding overlay using the existing
/// [positioningProvider] calibration functions. Skippable at any time;
/// skipping never marks calibration as done or overwrites saved calibration.
class CalibrationOnboardingOverlay extends ConsumerStatefulWidget {
  const CalibrationOnboardingOverlay({super.key});

  @override
  ConsumerState<CalibrationOnboardingOverlay> createState() =>
      _CalibrationOnboardingOverlayState();
}

class _CalibrationOnboardingOverlayState
    extends ConsumerState<CalibrationOnboardingOverlay> {
  int _step = 0;
  String? _feedback;

  @override
  Widget build(BuildContext context) {
    final positioning = ref.watch(positioningProvider);
    final stepCount = ref.watch(stepCountProvider);
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Material(
      color: Colors.black.withValues(alpha: isDark ? 0.68 : 0.45),
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: GlassPill(
                borderRadius: 28,
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.explore_rounded,
                          color: AppTheme.seedColor,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Panduan Awal NavBuilding (${_step + 1}/3)',
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                        TextButton(
                          onPressed: () =>
                              ref.read(onboardingProvider.notifier).dismiss(),
                          child: const Text('Lewati'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (_step == 0) ...[
                      Text(
                        '1. Cara Memegang HP & Estimasi Posisi',
                        style: Theme.of(context)
                            .textTheme
                            .titleSmall
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        '• Pegang HP datar saat mengikuti panah di layar Finder.\n'
                        '• Tegakkan HP (±1 detik) atau tekan tombol Scan untuk memotret papan ruangan.\n'
                        '• Posisi dan jarak merupakan estimasi sensor langkah & arah — scan ulang papan ruangan kapan saja untuk mengoreksi posisi.',
                      ),
                    ] else if (_step == 1) ...[
                      Text(
                        '2. Kalibrasi Arah & Panjang Langkah (Opsional)',
                        style: Theme.of(context)
                            .textTheme
                            .titleSmall
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '• Arah: pegang HP datar menghadap Tangga 1 (+X, 90°), lalu tekan Kalibrasi Arah.\n'
                        '• Langkah: jalan 8 m (10 ubin) untuk menghitung panjang langkah. Default: 0.65 m.\n'
                        '• Status tersimpan saat ini: Arah ${positioning.hasHeadingCalibration ? 'terkalibrasi (${positioning.headingOffsetDeg.toStringAsFixed(1)}°)' : 'belum dikalibrasi'} • '
                        'Langkah ${positioning.stepLengthM.toStringAsFixed(2)} m (${positioning.hasStepCalibration ? 'terkalibrasi' : 'default'}).',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: scheme.onSurface,
                            ),
                      ),
                      const SizedBox(height: 12),
                      FilledButton.tonalIcon(
                        onPressed: () async {
                          final ok = await ref
                              .read(positioningProvider.notifier)
                              .calibrateHeadingFacingEast();
                          if (!mounted) return;
                          setState(() {
                            _feedback = ok
                                ? 'Kalibrasi arah tersimpan (hadap Tangga 1 / +X).'
                                : 'Sensor arah belum mengirim data. Anda bisa kalibrasi nanti di tab Debug & Kalibrasi.';
                          });
                        },
                        icon: const Icon(Icons.explore_rounded),
                        label: const Text('Kalibrasi Arah Sekarang'),
                      ),
                      const SizedBox(height: 8),
                      if (!positioning.stepCalibration.isActive)
                        OutlinedButton.icon(
                          onPressed: () {
                            ref
                                .read(positioningProvider.notifier)
                                .startStepCalibration(stepCount);
                            setState(() {
                              _feedback =
                                  'Mulai berjalan 8 m (10 ubin), lalu tekan Selesai 8 m.';
                            });
                          },
                          icon: const Icon(Icons.directions_walk_rounded),
                          label: const Text('Mulai Kalibrasi Langkah 8 m'),
                        )
                      else
                        Row(
                          children: [
                            Expanded(
                              child: FilledButton(
                                onPressed: () async {
                                  final res = await ref
                                      .read(positioningProvider.notifier)
                                      .finishStepCalibration(stepCount);
                                  if (!mounted) return;
                                  setState(() {
                                    _feedback = res.isSuccess
                                        ? 'Panjang langkah tersimpan: ${res.stepLengthM!.toStringAsFixed(2)} m.'
                                        : res.errorMessage;
                                  });
                                },
                                child: const Text('Selesai 8 m'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton(
                              onPressed: () {
                                ref
                                    .read(positioningProvider.notifier)
                                    .cancelStepCalibration();
                                setState(() => _feedback = null);
                              },
                              child: const Text('Batal'),
                            ),
                          ],
                        ),
                      if (_feedback != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          _feedback!,
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: AppTheme.seedColor,
                                    fontWeight: FontWeight.w600,
                                  ),
                        ),
                      ],
                    ] else ...[
                      Text(
                        '3. Set Posisi Awal & Mulai Navigasi',
                        style: Theme.of(context)
                            .textTheme
                            .titleSmall
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        '• Tentukan posisi awal lewat layar Peta (ketuk "Set posisi sekarang" atau penanda pintu) atau lewat layar Scan papan ruangan.\n'
                        '• Anda dapat melakukan atau mengulang kalibrasi kapan saja di tab Debug & Kalibrasi.',
                      ),
                    ],
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        if (_step > 0)
                          OutlinedButton(
                            onPressed: () => setState(() => _step--),
                            child: const Text('Kembali'),
                          ),
                        const Spacer(),
                        if (_step < 2)
                          FilledButton(
                            onPressed: () => setState(() => _step++),
                            child: const Text('Lanjut'),
                          )
                        else
                          Wrap(
                            spacing: 8,
                            children: [
                              OutlinedButton(
                                onPressed: () async {
                                  await ref
                                      .read(onboardingProvider.notifier)
                                      .dismiss();
                                  ref
                                      .read(selectedTabProvider.notifier)
                                      .select(AppTab.debug);
                                },
                                child: const Text('Ke Kalibrasi'),
                              ),
                              FilledButton(
                                onPressed: () => ref
                                    .read(onboardingProvider.notifier)
                                    .dismiss(),
                                child: const Text('Selesai'),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
