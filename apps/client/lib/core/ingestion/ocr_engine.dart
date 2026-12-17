import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class OcrResult {
  final String text;
  final bool performed;
  final String? warning;

  const OcrResult({
    required this.text,
    required this.performed,
    this.warning,
  });
}

/// Abstraction for on-device OCR so PDFs and image notes only invoke OCR when needed.
abstract class OcrEngine {
  Future<OcrResult> recognizeImage(String imagePath, {int pageNumber = 1});
}

/// Default OCR bridge delegating to an optional Android platform channel (`ocr`).
/// If no local OCR runtime plugin is installed on the host device yet, returns an
/// honest unavailable warning instead of failing ingestion or blocking imports.
class PlatformOcrEngine implements OcrEngine {
  static const MethodChannel _channel =
      MethodChannel('com.example.personal_learning_os_client/ocr');

  @override
  Future<OcrResult> recognizeImage(String imagePath, {int pageNumber = 1}) async {
    if (kIsWeb || !File(imagePath).existsSync()) {
      return const OcrResult(
        text: '',
        performed: false,
        warning: 'Image file unavailable for OCR.',
      );
    }

    if (!Platform.isAndroid) {
      return const OcrResult(
        text: '',
        performed: false,
        warning: 'Offline OCR runtime is only available on Android or when a local OCR component is installed.',
      );
    }

    try {
      final result = await _channel.invokeMapMethod<String, dynamic>(
        'recognizeText',
        {'imagePath': imagePath, 'pageNumber': pageNumber},
      );
      final text = result?['text']?.toString() ?? '';
      return OcrResult(
        text: text,
        performed: text.trim().isNotEmpty,
        warning: text.trim().isEmpty
            ? 'OCR produced no readable text for page $pageNumber.'
            : null,
      );
    } on MissingPluginException {
      return const OcrResult(
        text: '',
        performed: false,
        warning: 'Local OCR component not installed yet; image registered for metadata review.',
      );
    } catch (e) {
      return OcrResult(
        text: '',
        performed: false,
        warning: 'OCR skipped due to error: $e',
      );
    }
  }
}
