import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../ai/assistant_providers.dart';
import '../../ai/gemini_config.dart';
import '../../core/permissions/permission_service.dart';
import '../../core/theme/app_theme.dart';
import '../../data/building_providers.dart';
import '../../positioning/onboarding_storage.dart';
import '../../positioning/positioning_providers.dart';
import '../../positioning/positioning_state.dart';
import '../../sensors/models/sensor_readings.dart';
import '../../sensors/sensor_providers.dart';

/// Screen 5: Live sensor telemetry, availability, step counter, and magnetic warning.
class DebugScreen extends ConsumerWidget {
  const DebugScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isSensorsActive = ref.watch(debugSensorsActiveProvider);
    final buildingAsync = ref.watch(buildingDataProvider);
    final permissions = ref.watch(permissionsProvider);
    final availabilityAsync = ref.watch(sensorAvailabilityProvider);

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 112),
        children: [
          Text(
            'Debug & Kalibrasi',
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 4),
          Text(
            isSensorsActive
                ? 'Listener sensor aktif (otomatis mati saat pindah tab / background)'
                : 'Listener sensor nonaktif',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 12),
          _SystemStatusCard(
            buildingAsync: buildingAsync,
            permissions: permissions,
            onRequestPermissions: () {
              final notifier = ref.read(permissionsProvider.notifier);
              if (permissions.anyPermanentlyDenied) {
                notifier.openSettings();
              } else {
                notifier.requestAll();
              }
            },
          ),
          const SizedBox(height: 12),
          if (isSensorsActive)
            _LiveSensorsSection(
              availability: availabilityAsync.asData?.value,
              availabilityError: availabilityAsync.error,
              hasActivityPermission: permissions.activityRecognition.isGranted,
            )
          else
            const GlassPill(
              borderRadius: 20,
              padding: EdgeInsets.all(16),
              child: Text(
                'Listener dimatikan karena layar Debug tidak sedang dibuka.',
              ),
            ),
          const SizedBox(height: 12),
          const _CalibrationAndSimulationCard(),
          const SizedBox(height: 12),
          const _GeminiConfigCard(),
        ],
      ),
    );
  }
}

class _SystemStatusCard extends StatelessWidget {
  const _SystemStatusCard({
    required this.buildingAsync,
    required this.permissions,
    required this.onRequestPermissions,
  });

  final AsyncValue<dynamic> buildingAsync;
  final AppPermissionsState permissions;
  final VoidCallback onRequestPermissions;

  @override
  Widget build(BuildContext context) {
    return GlassPill(
      borderRadius: 24,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Status Sistem & Izin',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 6),
          buildingAsync.when(
            data: (data) => Text(
              'Data: ${data.building.name} • Lantai ${data.floors.join(", ")} '
              '• ${data.nodes.length} node • ${data.edges.length} edge',
            ),
            loading: () => const Text('Data: memuat building.json...'),
            error: (err, _) => Text('Data gagal dimuat: $err'),
          ),
          const SizedBox(height: 6),
          Text(
            'ACTIVITY_RECOGNITION: ${_labelStatus(permissions.activityRecognition)}',
          ),
          Text('CAMERA: ${_labelStatus(permissions.camera)}'),
          if (!permissions.allGranted) ...[
            const SizedBox(height: 10),
            FilledButton(
              onPressed: permissions.isRequesting ? null : onRequestPermissions,
              child: Text(
                permissions.anyPermanentlyDenied
                    ? 'Buka Pengaturan Izin'
                    : 'Minta Izin Android',
              ),
            ),
          ],
        ],
      ),
    );
  }

  static String _labelStatus(PermissionStatus status) {
    if (status.isGranted) return 'Diizinkan';
    if (status.isPermanentlyDenied) return 'Ditolak permanen';
    if (status.isDenied) return 'Belum diizinkan';
    if (status.isRestricted) return 'Dibatasi';
    if (status.isLimited) return 'Terbatas';
    return status.name;
  }
}

class _CalibrationAndSimulationCard extends ConsumerWidget {
  const _CalibrationAndSimulationCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final positioning = ref.watch(positioningProvider);
    final stepCount = ref.watch(stepCountProvider);
    final session = positioning.stepCalibration;
    final calibrationSteps =
        session.isActive ? (stepCount - session.startStepCount) : 0;

    return GlassPill(
      borderRadius: 24,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Kalibrasi Arah & Panjang Langkah',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
              TextButton(
                onPressed: () async {
                  await ref
                      .read(positioningProvider.notifier)
                      .resetCalibration();
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Kalibrasi direset ke nilai default.'),
                    ),
                  );
                },
                child: const Text('Reset Kalibrasi'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          _PositionSummaryText(positioning: positioning),
          const SizedBox(height: 10),
          FilledButton.tonalIcon(
            onPressed: () async {
              final ok = await ref
                  .read(positioningProvider.notifier)
                  .calibrateHeadingFacingEast();
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    ok
                        ? 'Arah dikalibrasi (hadap Tangga 1 / +X = 90°).'
                        : 'Menunggu pembacaan Game Rotation Vector untuk kalibrasi arah.',
                  ),
                ),
              );
            },
            icon: const Icon(Icons.explore_rounded),
            label: const Text('Kalibrasi Arah (Hadap Tangga 1 / +X)'),
          ),
          const SizedBox(height: 8),
          if (!session.isActive)
            OutlinedButton.icon(
              onPressed: () {
                ref
                    .read(positioningProvider.notifier)
                    .startStepCalibration(stepCount);
              },
              icon: const Icon(Icons.directions_walk_rounded),
              label: const Text('Mulai Kalibrasi Langkah (Jalan 8 m)'),
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Sedang kalibrasi 8 m (10 ubin) • Langkah tercatat: $calibrationSteps',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: AppTheme.seedColor,
                      ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        onPressed: () async {
                          final result = await ref
                              .read(positioningProvider.notifier)
                              .finishStepCalibration(stepCount);
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                result.isSuccess
                                    ? 'Panjang langkah tersimpan: '
                                        '${result.stepLengthM!.toStringAsFixed(2)} m '
                                        '(${result.steps} langkah)'
                                    : result.errorMessage ??
                                        'Gagal menyimpan kalibrasi langkah.',
                              ),
                            ),
                          );
                        },
                        child: const Text('Selesai 8 m & Simpan'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: () => ref
                          .read(positioningProvider.notifier)
                          .cancelStepCalibration(),
                      child: const Text('Batal'),
                    ),
                  ],
                ),
              ],
            ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => ref.read(onboardingProvider.notifier).reopen(),
            icon: const Icon(Icons.menu_book_rounded),
            label: const Text('Buka Panduan Kalibrasi'),
          ),
          if (kDebugMode) ...[
            const Divider(height: 20),
            Text(
              'Simulasi Langkah (Mode Debug)',
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonal(
                  onPressed: () =>
                      ref.read(positioningProvider.notifier).simulateSteps(1),
                  child: const Text('+1 Langkah'),
                ),
                FilledButton.tonal(
                  onPressed: () =>
                      ref.read(positioningProvider.notifier).simulateSteps(5),
                  child: const Text('+5 Langkah'),
                ),
                FilledButton.tonal(
                  onPressed: () =>
                      ref.read(positioningProvider.notifier).simulateSteps(10),
                  child: const Text('+10 Langkah'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _PositionSummaryText extends StatelessWidget {
  const _PositionSummaryText({required this.positioning});

  final PositioningState positioning;

  @override
  Widget build(BuildContext context) {
    final pos = positioning.position;
    final posText = pos == null
        ? 'Belum diset (ketuk peta / pintu di layar Peta)'
        : 'Lt. ${pos.floor} • x=${pos.x.toStringAsFixed(2)} m, '
            'y=${pos.y.toStringAsFixed(2)} m'
            '${pos.anchorLabel != null ? ' (${pos.anchorLabel})' : ''}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          positioning.headingDeg == null
              ? 'Heading: belum tersedia (menunggu Game Rotation Vector)'
              : positioning.hasHeadingCalibration
                  ? 'Heading lokal: ${positioning.headingDeg!.toStringAsFixed(1)}° '
                      '(offset ${positioning.headingOffsetDeg.toStringAsFixed(1)}° • terkalibrasi)'
                  : 'Heading mentah: ${positioning.headingDeg!.toStringAsFixed(1)}° '
                      '(belum dikalibrasi'
                      '${positioning.headingCalibrationRequiresRecalibration ? ' • perlu kalibrasi ulang sesi baru' : ''})',
        ),
        Text(
          'Panjang langkah: ${positioning.stepLengthM.toStringAsFixed(2)} m '
          '(${positioning.hasStepCalibration ? 'terkalibrasi' : 'default 0.65 m'})',
        ),
        Text('Posisi: $posText'),
        Text(
          'Barometer acuan: '
          '${pos?.referencePressureHpa != null ? '${pos!.referencePressureHpa!.toStringAsFixed(2)} hPa' : 'belum ada'}'
          '${positioning.barometerDeltaHpa != null ? ' • dp ${positioning.barometerDeltaHpa! >= 0 ? '+' : ''}${positioning.barometerDeltaHpa!.toStringAsFixed(2)} hPa' : ''}',
        ),
      ],
    );
  }
}

class _GeminiConfigCard extends ConsumerStatefulWidget {
  const _GeminiConfigCard();

  @override
  ConsumerState<_GeminiConfigCard> createState() => _GeminiConfigCardState();
}

class _GeminiConfigCardState extends ConsumerState<_GeminiConfigCard> {
  final TextEditingController _controller = TextEditingController();
  bool _obscureKey = true;
  bool _syncedInitial = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final keyState = ref.watch(geminiKeyProvider);
    final isTesting = keyState.status == GeminiKeyStatus.testing;

    if (keyState.loaded && !_syncedInitial) {
      _syncedInitial = true;
      if (keyState.hasKey && _controller.text.isEmpty) {
        _controller.text = keyState.apiKey;
      }
    }

    final (statusLabel, statusColor) = switch (keyState.status) {
      GeminiKeyStatus.unset => ('Belum diatur', Colors.orange.shade800),
      GeminiKeyStatus.savedUnverified => ('Tersimpan', AppTheme.seedColor),
      GeminiKeyStatus.testing => ('Sedang diuji...', AppTheme.seedColor),
      GeminiKeyStatus.verified => ('Berhasil', Colors.green.shade700),
      GeminiKeyStatus.failed => ('Gagal', Theme.of(context).colorScheme.error),
    };

    return GlassPill(
      borderRadius: 24,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.key_rounded,
                size: 18,
                color: AppTheme.seedColor,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Konfigurasi Gemini',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  color: statusColor.withValues(alpha: 0.14),
                ),
                child: Text(
                  statusLabel,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: statusColor,
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Model aktif: ${GeminiConfig.defaultModelName}. Key disimpan secara aman di perangkat ini.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _controller,
            enabled: !isTesting,
            obscureText: _obscureKey,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: 'Gemini API Key',
              hintText: 'Masukkan API key Gemini...',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              isDense: true,
              suffixIcon: IconButton(
                tooltip: _obscureKey ? 'Tampilkan key' : 'Sembunyikan key',
                icon: Icon(
                  _obscureKey
                      ? Icons.visibility_rounded
                      : Icons.visibility_off_rounded,
                ),
                onPressed: () => setState(() => _obscureKey = !_obscureKey),
              ),
            ),
          ),
          if (keyState.statusMessage != null) ...[
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (isTesting)
                  const Padding(
                    padding: EdgeInsets.only(top: 2, right: 8),
                    child: SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                Expanded(
                  child: Text(
                    keyState.statusMessage!,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: statusColor,
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: isTesting
                      ? null
                      : () async {
                          await ref
                              .read(geminiKeyProvider.notifier)
                              .saveAndTestKey(_controller.text);
                        },
                  icon: const Icon(Icons.verified_user_rounded, size: 18),
                  label: const Text('Simpan & Uji Koneksi'),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: isTesting
                    ? null
                    : () async {
                        _controller.clear();
                        await ref.read(geminiKeyProvider.notifier).deleteKey();
                      },
                child: const Text('Hapus Key'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LiveSensorsSection extends ConsumerWidget {
  const _LiveSensorsSection({
    required this.availability,
    required this.availabilityError,
    required this.hasActivityPermission,
  });

  final SensorAvailability? availability;
  final Object? availabilityError;
  final bool hasActivityPermission;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stepCount = ref.watch(stepCountProvider);
    final stepAsync = ref.watch(stepDetectorStreamProvider);
    final gameRotAsync = ref.watch(gameRotationStreamProvider);
    final rotVecAsync = ref.watch(rotationVectorStreamProvider);
    final pressureAsync = ref.watch(pressureStreamProvider);
    final accelAsync = ref.watch(accelerometerStreamProvider);
    final magAsync = ref.watch(magneticFieldStreamProvider);

    final magReading = magAsync.asData?.value;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (availabilityError != null) ...[
          _WarningBanner(
            title: 'Status sensor tidak dapat dibaca',
            message: '$availabilityError',
            isError: true,
          ),
          const SizedBox(height: 12),
        ],
        if (magReading != null && magReading.isDisturbed) ...[
          _WarningBanner(
            title: 'Gangguan Medan Magnet Terdeteksi',
            message:
                'Kuat medan ${magReading.magnitudeUt.toStringAsFixed(1)} µT '
                'berada di luar rentang normal 25–65 µT. '
                'Pembacaan kompas dapat melenceng.',
            isError: true,
          ),
          const SizedBox(height: 12),
        ] else if (magReading != null) ...[
          _WarningBanner(
            title: 'Medan Magnet Normal',
            message:
                'Kuat medan ${magReading.magnitudeUt.toStringAsFixed(1)} µT '
                '(dalam rentang 25–65 µT).',
            isError: false,
          ),
          const SizedBox(height: 12),
        ],
        _SensorTile(
          title: 'Step Detector (TYPE_STEP_DETECTOR)',
          available: availability?.stepDetector,
          trailing: TextButton(
            onPressed: () => ref.read(stepCountProvider.notifier).reset(),
            child: const Text('Reset'),
          ),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Langkah terhitung: $stepCount',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 4),
              if (!hasActivityPermission)
                const Text(
                  'Menunggu izin ACTIVITY_RECOGNITION agar penghitung langkah aktif.',
                )
              else
                _AsyncReadingText(
                  asyncValue: stepAsync,
                  loadingText: 'Menunggu langkah pertama...',
                  builder: (e) =>
                      'Event terakhir: ${e.value.toStringAsFixed(0)} (ts ${e.timestampNs})',
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _SensorTile(
          title: 'Game Rotation Vector (Yaw Searah Jarum Jam)',
          available: availability?.gameRotationVector,
          body: _AsyncReadingText(
            asyncValue: gameRotAsync,
            builder: (r) =>
                'Yaw: ${r.yawDeg.toStringAsFixed(1)}°\n'
                'Pitch: ${r.pitchDeg.toStringAsFixed(1)}°  •  '
                'Roll: ${r.rollDeg.toStringAsFixed(1)}°',
          ),
        ),
        const SizedBox(height: 10),
        _SensorTile(
          title: 'Rotation Vector (Azimuth Kompas)',
          available: availability?.rotationVector,
          body: _AsyncReadingText(
            asyncValue: rotVecAsync,
            builder: (r) =>
                'Azimuth: ${r.azimuthDeg.toStringAsFixed(1)}°  •  '
                'Akurasi: ${r.accuracy}',
          ),
        ),
        const SizedBox(height: 10),
        _SensorTile(
          title: 'Barometer (TYPE_PRESSURE)',
          available: availability?.pressure,
          body: _AsyncReadingText(
            asyncValue: pressureAsync,
            builder: (r) => 'Tekanan: ${r.hpa.toStringAsFixed(2)} hPa',
          ),
        ),
        const SizedBox(height: 10),
        _SensorTile(
          title: 'Accelerometer (TYPE_ACCELEROMETER)',
          available: availability?.accelerometer,
          body: _AsyncReadingText(
            asyncValue: accelAsync,
            builder: (r) =>
                'X: ${r.x.toStringAsFixed(2)}  Y: ${r.y.toStringAsFixed(2)}  '
                'Z: ${r.z.toStringAsFixed(2)} m/s²\n'
                'Magnitudo: ${r.magnitude.toStringAsFixed(2)} m/s²',
          ),
        ),
        const SizedBox(height: 10),
        _SensorTile(
          title: 'Magnetometer (TYPE_MAGNETIC_FIELD)',
          available: availability?.magneticField,
          body: _AsyncReadingText(
            asyncValue: magAsync,
            builder: (r) =>
                'X: ${r.x.toStringAsFixed(1)}  Y: ${r.y.toStringAsFixed(1)}  '
                'Z: ${r.z.toStringAsFixed(1)} µT\n'
                'Kuat medan |B|: ${r.magnitudeUt.toStringAsFixed(1)} µT  '
                '(Akurasi: ${r.accuracy})',
          ),
        ),
      ],
    );
  }
}

class _SensorTile extends StatelessWidget {
  const _SensorTile({
    required this.title,
    required this.available,
    required this.body,
    this.trailing,
  });

  final String title;
  final bool? available;
  final Widget body;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final statusLabel = switch (available) {
      true => 'Tersedia',
      false => 'Tidak tersedia',
      null => 'Memeriksa...',
    };
    final statusColor = switch (available) {
      true => Colors.green.shade700,
      false => Colors.red.shade700,
      null => Theme.of(context).colorScheme.onSurfaceVariant,
    };

    return GlassPill(
      borderRadius: 20,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
              ?trailing,
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  color: statusColor.withValues(alpha: 0.12),
                ),
                child: Text(
                  statusLabel,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: statusColor,
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (available == false)
            const Text('Sensor perangkat keras tidak tersedia di HP ini.')
          else
            body,
        ],
      ),
    );
  }
}

class _AsyncReadingText<T> extends StatelessWidget {
  const _AsyncReadingText({
    required this.asyncValue,
    required this.builder,
    this.loadingText = 'Menunggu data sensor...',
  });

  final AsyncValue<T> asyncValue;
  final String Function(T value) builder;
  final String loadingText;

  @override
  Widget build(BuildContext context) {
    return asyncValue.when(
      data: (value) => Text(builder(value)),
      loading: () => Text(loadingText),
      error: (err, _) => Text(
        'Error sensor: $err',
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
    );
  }
}

class _WarningBanner extends StatelessWidget {
  const _WarningBanner({
    required this.title,
    required this.message,
    required this.isError,
  });

  final String title;
  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final accent = isError ? Colors.orange.shade800 : Colors.green.shade700;
    final icon = isError ? Icons.warning_amber_rounded : Icons.check_circle;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: accent.withValues(alpha: 0.12),
        border: Border.all(color: accent.withValues(alpha: 0.45)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: accent),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: accent,
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 2),
                Text(message),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
