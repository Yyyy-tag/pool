import 'dart:io';

import 'package:flutter/material.dart';

/// Minimalist fullscreen pinch-to-zoom image viewer used by both
/// 学校校历 (school calendars) and 四六级电子成绩报告单 images.
class ZoomImageViewer extends StatefulWidget {
  final String title;
  final String filePath;

  const ZoomImageViewer({
    super.key,
    required this.title,
    required this.filePath,
  });

  static Future<void> open(
    BuildContext context, {
    required String title,
    required String filePath,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ZoomImageViewer(title: title, filePath: filePath),
      ),
    );
  }

  @override
  State<ZoomImageViewer> createState() => _ZoomImageViewerState();
}

class _ZoomImageViewerState extends State<ZoomImageViewer> {
  final TransformationController _transformCtrl = TransformationController();

  @override
  void dispose() {
    _transformCtrl.dispose();
    super.dispose();
  }

  void _toggleZoom() {
    if (_transformCtrl.value != Matrix4.identity()) {
      _transformCtrl.value = Matrix4.identity();
    } else {
      _transformCtrl.value = Matrix4.diagonal3Values(2.2, 2.2, 1.0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final file = File(widget.filePath);
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(
          widget.title,
          style: const TextStyle(fontSize: 16, color: Colors.white),
        ),
      ),
      body: Center(
        child: file.existsSync()
            ? GestureDetector(
                onDoubleTap: _toggleZoom,
                child: InteractiveViewer(
                  transformationController: _transformCtrl,
                  minScale: 0.8,
                  maxScale: 5.0,
                  child: Image.file(file, fit: BoxFit.contain),
                ),
              )
            : const Text(
                '图片未找到',
                style: TextStyle(color: Colors.white70),
              ),
      ),
    );
  }
}
