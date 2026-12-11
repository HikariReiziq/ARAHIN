import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/constants/app_tabs.dart';
import '../../core/permissions/permission_service.dart';
import '../../core/theme/app_theme.dart';
import '../../data/building_providers.dart';
import '../../data/models/building_data.dart';
import '../../positioning/positioning_providers.dart';
import '../../routing/routing_providers.dart';
import '../../scan/room_sign_parser.dart';
import '../../scan/scan_providers.dart';
import '../../scan/scan_service.dart';
import '../navigation/app_shell.dart';

/// Screen 3: Single-photo camera capture + on-device ML Kit OCR room sign scanner.
class ScanScreen extends ConsumerStatefulWidget {
  const ScanScreen({super.key});

  @override
  ConsumerState<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends ConsumerState<ScanScreen> {
  ScanCameraSession? _cameraSession;
  OcrTextRecognizer? _recognizer;

  int _sessionGeneration = 0;
  bool _isInitializingCamera = false;
  bool _isProcessingPhoto = false;
  String? _cameraError;
  String? _ocrError;

  OcrParseResult? _parseResult;
  BuildingNode? _selectedCandidate;

  @override
  void dispose() {
    _sessionGeneration++;
    unawaited(_releaseHardware());
    super.dispose();
  }

  void _syncBusyState() {
    final busy = _isProcessingPhoto || _parseResult != null || _ocrError != null;
    Future.microtask(() {
      if (!mounted) return;
      ref.read(scanBusyOrConfirmingProvider.notifier).setBusy(busy);
    });
  }

  Future<void> _ensureCameraInitialized() async {
    if (_cameraSession != null || _isInitializingCamera || _cameraError != null) {
      return;
    }

    final gen = ++_sessionGeneration;
    setState(() {
      _isInitializingCamera = true;
      _cameraError = null;
    });

    final adapter = ref.read(scanHardwareAdapterProvider);
    try {
      final session = await adapter.openBackCamera();
      final recognizer = adapter.createRecognizer();

      if (!mounted || gen != _sessionGeneration) {
        await session.dispose();
        await recognizer.close();
        return;
      }

      setState(() {
        _cameraSession = session;
        _recognizer = recognizer;
        _isInitializingCamera = false;
      });
    } catch (e) {
      if (!mounted || gen != _sessionGeneration) return;
      setState(() {
        _isInitializingCamera = false;
        _cameraError = '$e';
      });
    }
  }

  Future<void> _releaseHardware({bool updateUi = false}) async {
    final session = _cameraSession;
    final recognizer = _recognizer;
    _cameraSession = null;
    _recognizer = null;

    if (updateUi && mounted) {
      setState(() {
        _isInitializingCamera = false;
        _isProcessingPhoto = false;
      });
      _syncBusyState();
    }

    if (session != null) {
      try {
        await session.dispose();
      } catch (_) {}
    }
    if (recognizer != null) {
      try {
        await recognizer.close();
      } catch (_) {}
    }
  }

  Future<void> _retryCamera() async {
    _sessionGeneration++;
    await _releaseHardware(updateUi: false);
    if (!mounted) return;
    setState(() {
      _cameraError = null;
      _ocrError = null;
      _parseResult = null;
      _selectedCandidate = null;
    });
    _syncBusyState();
    await _ensureCameraInitialized();
  }

  Future<void> _captureAndRecognize(BuildingData building) async {
    final session = _cameraSession;
    final recognizer = _recognizer;
    if (session == null ||
        recognizer == null ||
        _isProcessingPhoto ||
        _parseResult != null) {
      return;
    }

    final gen = _sessionGeneration;
    // Freeze active floor at capture time so TOILET maps consistently.
    final int frozenFloor = ref.read(positioningProvider).position?.floor ??
        ref.read(selectedFloorProvider) ??
        7;

    setState(() {
      _isProcessingPhoto = true;
      _ocrError = null;
      _parseResult = null;
      _selectedCandidate = null;
    });
    _syncBusyState();

    final adapter = ref.read(scanHardwareAdapterProvider);
    String? tempPath;
    try {
      tempPath = await session.capturePhotoPath();
      if (!mounted || gen != _sessionGeneration) return;

      final rawText = await recognizer.recognizeTextFromFile(tempPath);
      if (!mounted || gen != _sessionGeneration) return;

      final parsed = RoomSignParser.parse(
        rawText: rawText,
        building: building,
        activeFloor: frozenFloor,
      );

      setState(() {
        _isProcessingPhoto = false;
        _parseResult = parsed;
        _selectedCandidate =
            parsed.isSingleMatch ? parsed.candidates.single : null;
      });
      _syncBusyState();
    } catch (e) {
      if (!mounted || gen != _sessionGeneration) return;
      setState(() {
        _isProcessingPhoto = false;
        _ocrError = 'Gagal memproses foto OCR: $e';
      });
      _syncBusyState();
    } finally {
      if (tempPath != null) {
        await adapter.deleteTempFile(tempPath);
      }
    }
  }

  void _dismissResult() {
    setState(() {
      _parseResult = null;
      _selectedCandidate = null;
      _ocrError = null;
    });
    _syncBusyState();
  }

  void _confirmAnchor(BuildingData building, BuildingNode node) {
    ref.read(positioningProvider.notifier).setPositionAnchor(
          x: node.x,
          y: node.y,
          floor: node.floor,
          corridor: building.building.corridor,
          label: node.name ?? node.id,
        );
    ref.read(selectedFloorProvider.notifier).selectFloor(node.floor);

    final launchSource = ref.read(scanLaunchSourceProvider);

    setState(() {
      _parseResult = null;
      _selectedCandidate = null;
      _ocrError = null;
    });
    _syncBusyState();

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Posisi dikoreksi ke ${node.name ?? node.id} (Lt. ${node.floor}).',
          ),
        ),
      );
    }

    if (launchSource != ScanLaunchSource.manualTab) {
      ref.read(selectedTabProvider.notifier).select(AppTab.finder);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isCameraActive = ref.watch(scanCameraActiveProvider);
    final permissions = ref.watch(permissionsProvider);
    final buildingAsync = ref.watch(buildingDataProvider);
    final launchSource = ref.watch(scanLaunchSourceProvider);
    final int activeFloor = ref.watch(positioningProvider).position?.floor ??
        ref.watch(selectedFloorProvider) ??
        7;

    final shouldRunCamera = isCameraActive && permissions.camera.isGranted;

    ref.listen<bool>(scanCameraActiveProvider, (prev, next) {
      if (!next) {
        _sessionGeneration++;
        unawaited(_releaseHardware(updateUi: true));
      }
    });

    if (shouldRunCamera) {
      if (_cameraSession == null &&
          !_isInitializingCamera &&
          _cameraError == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted &&
              ref.read(scanCameraActiveProvider) &&
              ref.read(permissionsProvider).camera.isGranted) {
            unawaited(_ensureCameraInitialized());
          }
        });
      }
    } else if (_cameraSession != null || _isInitializingCamera) {
      _sessionGeneration++;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_releaseHardware(updateUi: true));
      });
    }

    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: _ScanHeaderBar(
              activeFloor: activeFloor,
              openedFromFinder: launchSource != ScanLaunchSource.manualTab,
              onReturnToFinder: () {
                _dismissResult();
                ref.read(selectedTabProvider.notifier).select(AppTab.finder);
              },
            ),
          ),
          Expanded(
            child: buildingAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, _) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text('Gagal memuat data gedung: $err'),
                ),
              ),
              data: (building) {
                if (!permissions.camera.isGranted) {
                  return _CameraPermissionCard(
                    status: permissions.camera,
                    isRequesting: permissions.isRequesting,
                    onRequest: () {
                      final notifier = ref.read(permissionsProvider.notifier);
                      if (permissions.camera.isPermanentlyDenied) {
                        notifier.openSettings();
                      } else {
                        notifier.requestAll();
                      }
                    },
                  );
                }

                if (!isCameraActive) {
                  return const Center(
                    child: Text('Kamera nonaktif saat layar Scan tidak terbuka.'),
                  );
                }

                if (_cameraError != null) {
                  return _ScanErrorCard(
                    title: 'Kamera tidak dapat dibuka',
                    message: _cameraError!,
                    onRetry: _retryCamera,
                  );
                }

                if (_isInitializingCamera || _cameraSession == null) {
                  return const Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 12),
                        Text('Memuat kamera...'),
                      ],
                    ),
                  );
                }

                return Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 100),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(28),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        _cameraSession!.buildPreview(),
                        IgnorePointer(
                          child: Center(
                            child: Container(
                              width: 260,
                              height: 130,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.9),
                                  width: 2.5,
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (_isProcessingPhoto)
                          Container(
                            color: Colors.black.withValues(alpha: 0.55),
                            child: const Center(
                              child: GlassPill(
                                borderRadius: 24,
                                padding: EdgeInsets.symmetric(
                                  horizontal: 24,
                                  vertical: 18,
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    CircularProgressIndicator(),
                                    SizedBox(height: 12),
                                    Text(
                                      'Memproses foto OCR di perangkat...',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        if (_ocrError != null)
                          Align(
                            alignment: Alignment.bottomCenter,
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: _ScanOverlayCard(
                                title: 'Gagal membaca teks',
                                subtitle: _ocrError!,
                                primaryLabel: 'Coba Lagi',
                                onPrimary: _dismissResult,
                              ),
                            ),
                          )
                        else if (_parseResult != null)
                          Align(
                            alignment: Alignment.bottomCenter,
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: _OcrResultConfirmationCard(
                                result: _parseResult!,
                                selectedCandidate: _selectedCandidate,
                                onSelectCandidate: (node) =>
                                    setState(() => _selectedCandidate = node),
                                onConfirm: _selectedCandidate == null
                                    ? null
                                    : () => _confirmAnchor(
                                        building, _selectedCandidate!),
                                onCancel: _dismissResult,
                              ),
                            ),
                          )
                        else if (!_isProcessingPhoto)
                          Align(
                            alignment: Alignment.bottomCenter,
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  GlassPill(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 6,
                                    ),
                                    child: Text(
                                      'Arahkan ke papan 701–705, 902, 904, atau TOILET (Lt. $activeFloor)',
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelSmall
                                          ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  FilledButton.icon(
                                    style: FilledButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 28,
                                        vertical: 14,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius.circular(999),
                                      ),
                                    ),
                                    onPressed: () =>
                                        _captureAndRecognize(building),
                                    icon: const Icon(Icons.camera_alt_rounded),
                                    label: const Text(
                                      'Ambil Foto',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 16,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _ScanHeaderBar extends StatelessWidget {
  const _ScanHeaderBar({
    required this.activeFloor,
    required this.openedFromFinder,
    required this.onReturnToFinder,
  });

  final int activeFloor;
  final bool openedFromFinder;
  final VoidCallback onReturnToFinder;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: GlassPill(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                const Icon(
                  Icons.document_scanner_rounded,
                  size: 18,
                  color: AppTheme.seedColor,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    openedFromFinder
                        ? 'Scan Papan • Datarkan HP untuk Finder'
                        : 'Scan Papan Ruangan (Lt. $activeFloor)',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        GlassPill(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: TextButton.icon(
            onPressed: onReturnToFinder,
            icon: const Icon(Icons.explore_rounded, size: 18),
            label: const Text('Kembali ke Finder'),
          ),
        ),
      ],
    );
  }
}

class _CameraPermissionCard extends StatelessWidget {
  const _CameraPermissionCard({
    required this.status,
    required this.isRequesting,
    required this.onRequest,
  });

  final PermissionStatus status;
  final bool isRequesting;
  final VoidCallback onRequest;

  @override
  Widget build(BuildContext context) {
    final isPermanent = status.isPermanentlyDenied;
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 112),
        child: GlassPill(
          borderRadius: 28,
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.no_photography_rounded,
                size: 52,
                color: Colors.orange,
              ),
              const SizedBox(height: 12),
              Text(
                isPermanent
                    ? 'Izin kamera ditolak permanen'
                    : 'Izin kamera dibutuhkan',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 8),
              Text(
                isPermanent
                    ? 'Aktifkan izin CAMERA di pengaturan aplikasi agar fitur Scan papan ruangan dapat berjalan.'
                    : 'Izinkan akses kamera untuk memotret papan ruangan dan mengoreksi posisi secara lokal.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: isRequesting ? null : onRequest,
                child: Text(
                  isPermanent ? 'Buka Pengaturan Izin' : 'Minta Izin Kamera',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ScanErrorCard extends StatelessWidget {
  const _ScanErrorCard({
    required this.title,
    required this.message,
    required this.onRetry,
  });

  final String title;
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 112),
        child: GlassPill(
          borderRadius: 28,
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.error_outline_rounded,
                size: 52,
                color: Color(0xFFDC2626),
              ),
              const SizedBox(height: 12),
              Text(
                title,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 8),
              Text(message, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Coba Lagi'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ScanOverlayCard extends StatelessWidget {
  const _ScanOverlayCard({
    required this.title,
    required this.subtitle,
    required this.primaryLabel,
    required this.onPrimary,
  });

  final String title;
  final String subtitle;
  final String primaryLabel;
  final VoidCallback onPrimary;

  @override
  Widget build(BuildContext context) {
    return GlassPill(
      borderRadius: 24,
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 6),
          Text(subtitle),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: onPrimary,
            child: Text(primaryLabel),
          ),
        ],
      ),
    );
  }
}

class _OcrResultConfirmationCard extends StatelessWidget {
  const _OcrResultConfirmationCard({
    required this.result,
    required this.selectedCandidate,
    required this.onSelectCandidate,
    required this.onConfirm,
    required this.onCancel,
  });

  final OcrParseResult result;
  final BuildingNode? selectedCandidate;
  final ValueChanged<BuildingNode> onSelectCandidate;
  final VoidCallback? onConfirm;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    if (result.isEmpty) {
      return GlassPill(
        borderRadius: 24,
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Papan ruangan tidak dikenali',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFFDC2626),
                  ),
            ),
            const SizedBox(height: 6),
            Text(
              'Tidak ditemukan kode 701–705, 902, 904, atau TOILET pada foto.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: onCancel,
              icon: const Icon(Icons.camera_alt_rounded),
              label: const Text('Foto Ulang'),
            ),
          ],
        ),
      );
    }

    return GlassPill(
      borderRadius: 24,
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            result.isAmbiguous
                ? 'Beberapa tempat terdeteksi — pilih satu'
                : 'Konfirmasi Posisi Papan Ruangan',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 8),
          for (final candidate in result.candidates)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => onSelectCandidate(candidate),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    color: selectedCandidate?.id == candidate.id
                        ? AppTheme.seedColor.withValues(alpha: 0.16)
                        : Theme.of(context)
                            .colorScheme
                            .surfaceContainerHighest
                            .withValues(alpha: 0.65),
                    border: Border.all(
                      color: selectedCandidate?.id == candidate.id
                          ? AppTheme.seedColor
                          : Theme.of(context).colorScheme.outlineVariant,
                      width: selectedCandidate?.id == candidate.id ? 1.8 : 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        selectedCandidate?.id == candidate.id
                            ? Icons.radio_button_checked
                            : Icons.radio_button_off,
                        size: 20,
                        color: AppTheme.seedColor,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              candidate.name ?? candidate.id,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              'Lantai ${candidate.floor} • Koridor x=${candidate.x.toStringAsFixed(1)} m, y=0.0 m',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: onCancel,
                  child: const Text('Scan Ulang / Batal'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: onConfirm,
                  child: const Text('Konfirmasi Posisi'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
