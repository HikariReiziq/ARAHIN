import 'dart:io';

import 'package:camera/camera.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:material_ui/material_ui.dart';

/// Abstraction over on-device OCR so ScanScreen is testable without ML Kit platform channels.
abstract class OcrTextRecognizer {
  Future<String> recognizeTextFromFile(String filePath);
  Future<void> close();
}

/// On-device ML Kit text recognizer (Latin script). Runs 100% locally.
class MlKitOcrTextRecognizer implements OcrTextRecognizer {
  MlKitOcrTextRecognizer()
      : _recognizer = TextRecognizer(script: TextRecognitionScript.latin);

  final TextRecognizer _recognizer;
  bool _closed = false;

  @override
  Future<String> recognizeTextFromFile(String filePath) async {
    if (_closed) {
      throw StateError('TextRecognizer sudah ditutup.');
    }
    final inputImage = InputImage.fromFilePath(filePath);
    final recognized = await _recognizer.processImage(inputImage);
    return recognized.text;
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _recognizer.close();
  }
}

/// Abstraction over a live camera session for preview & single-photo capture.
abstract class ScanCameraSession {
  Widget buildPreview();
  Future<String> capturePhotoPath();
  Future<void> dispose();
}

/// Factory creating camera and OCR sessions (overridable in widget tests).
abstract class ScanHardwareAdapter {
  const ScanHardwareAdapter();

  Future<ScanCameraSession> openBackCamera();
  OcrTextRecognizer createRecognizer();

  Future<void> deleteTempFile(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // Best-effort cleanup of temporary captured image.
    }
  }
}

/// Exception thrown when no usable camera hardware is found.
class CameraUnavailableException implements Exception {
  const CameraUnavailableException(this.message);
  final String message;

  @override
  String toString() => message;
}

class _FlutterCameraSession implements ScanCameraSession {
  _FlutterCameraSession(this._controller);

  final CameraController _controller;
  bool _disposed = false;

  @override
  Widget buildPreview() {
    if (_disposed || !_controller.value.isInitialized) {
      return const SizedBox.shrink();
    }
    return CameraPreview(_controller);
  }

  @override
  Future<String> capturePhotoPath() async {
    if (_disposed || !_controller.value.isInitialized) {
      throw StateError('Kamera belum siap atau sudah ditutup.');
    }
    final file = await _controller.takePicture();
    return file.path;
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _controller.dispose();
  }
}

/// Production [ScanHardwareAdapter] using Flutter `camera` and on-device ML Kit.
class DefaultScanHardwareAdapter extends ScanHardwareAdapter {
  const DefaultScanHardwareAdapter();

  @override
  Future<ScanCameraSession> openBackCamera() async {
    final cameras = await availableCameras();
    if (cameras.isEmpty) {
      throw const CameraUnavailableException(
        'Kamera tidak tersedia di perangkat ini.',
      );
    }

    final selected = cameras.firstWhere(
      (c) => c.lensDirection == CameraLensDirection.back,
      orElse: () => cameras.first,
    );

    final controller = CameraController(
      selected,
      ResolutionPreset.high,
      enableAudio: false,
    );

    try {
      await controller.initialize();
    } catch (e) {
      await controller.dispose();
      rethrow;
    }

    return _FlutterCameraSession(controller);
  }

  @override
  OcrTextRecognizer createRecognizer() => MlKitOcrTextRecognizer();
}
