import 'package:flutter/services.dart';

/// Bridges to native Android `PdfRenderer`, `FileProvider`, and `MediaStore.Downloads`
/// (zero third-party dependencies) for rendering & opening offline CET score reports.
class NativeFileHelper {
  static const MethodChannel _channel =
      MethodChannel('cn.edu.hbwe.shuichi/pdf');

  /// Renders page 1 of a local PDF file to a crisp PNG at [outputImagePath].
  static Future<bool> renderPdfToImage({
    required String pdfPath,
    required String outputImagePath,
    int maxWidth = 1600,
  }) async {
    try {
      final res = await _channel.invokeMethod<bool>('renderPdfToImage', {
        'pdfPath': pdfPath,
        'outputImagePath': outputImagePath,
        'maxWidth': maxWidth,
      });
      return res == true;
    } catch (_) {
      return false;
    }
  }

  /// Opens a local file (e.g. official CET PDF) with Android's system viewer.
  static Future<bool> openLocalFile({
    required String filePath,
    required String mimeType,
  }) async {
    try {
      final res = await _channel.invokeMethod<bool>('openLocalFile', {
        'filePath': filePath,
        'mimeType': mimeType,
      });
      return res == true;
    } catch (_) {
      return false;
    }
  }

  /// Exports a local report PDF or image to `Downloads/水池/`.
  static Future<bool> saveToDownloads({
    required String filePath,
    required String displayName,
    required String mimeType,
  }) async {
    try {
      final res = await _channel.invokeMethod<bool>('saveToDownloads', {
        'filePath': filePath,
        'displayName': displayName,
        'mimeType': mimeType,
      });
      return res == true;
    } catch (_) {
      return false;
    }
  }
}
