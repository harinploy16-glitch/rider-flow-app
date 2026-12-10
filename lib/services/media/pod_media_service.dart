import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../../core/utils/formatters.dart';

class PodMediaService {
  static Future<Directory> _mediaDir() async {
    final root = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(root.path, 'pod_media'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Copies the temporary camera photo into permanent storage and burns
  /// a readable delivery timestamp + GPS + customer watermark onto the bottom.
  static Future<String> saveWatermarkedPhoto({
    required String sourcePath,
    required String stopId,
    required String customerLabel,
    double? lat,
    double? lng,
    double codCollected = 0,
  }) async {
    final dir = await _mediaDir();
    final outPath = p.join(
      dir.path,
      'pod_${stopId}_${DateTime.now().millisecondsSinceEpoch}.png',
    );
    final rawBytes = await File(sourcePath).readAsBytes();

    try {
      final codec = await ui.instantiateImageCodec(
        rawBytes,
        targetWidth: 1280,
      );
      final frame = await codec.getNextFrame();
      final srcImage = frame.image;
      final width = srcImage.width.toDouble();
      final height = srcImage.height.toDouble();

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawImage(srcImage, Offset.zero, Paint());

      final barHeight = (height * 0.14).clamp(72.0, 140.0);
      final rect = Rect.fromLTWH(0, height - barHeight, width, barHeight);
      canvas.drawRect(
        rect,
        Paint()..color = const Color(0xCC0D1117),
      );

      final nowStr = Formatters.thaiDateTime(DateTime.now());
      final gpsStr = (lat != null && lng != null)
          ? '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}'
          : 'ไม่มีพิกัด GPS';
      final codStr = codCollected > 0
          ? ' • เก็บยอด ฿${Formatters.money(codCollected)}'
          : '';
      final text =
          'RiderFlow POD • $nowStr\n$customerLabel$codStr\nGPS: $gpsStr';

      final fontSize = (width * 0.025).clamp(16.0, 26.0);
      final pb = ui.ParagraphBuilder(
        ui.ParagraphStyle(
          fontSize: fontSize,
          height: 1.35,
          textAlign: TextAlign.left,
        ),
      )
        ..pushStyle(
          ui.TextStyle(
            color: const Color(0xFFFFFFFF),
            fontWeight: ui.FontWeight.w600,
          ),
        )
        ..addText(text);

      final paragraph = pb.build()
        ..layout(ui.ParagraphConstraints(width: width - 32));
      canvas.drawParagraph(
        paragraph,
        Offset(16, height - barHeight + ((barHeight - paragraph.height) / 2)),
      );

      final picture = recorder.endRecording();
      final composed = await picture.toImage(srcImage.width, srcImage.height);
      final byteData = await composed.toByteData(format: ui.ImageByteFormat.png);
      srcImage.dispose();
      composed.dispose();

      if (byteData != null) {
        await File(outPath).writeAsBytes(
          byteData.buffer.asUint8List(),
          flush: true,
        );
        return outPath;
      }
    } catch (_) {
      // Fallback: copy original bytes if codec fails
    }

    final fallbackPath = p.join(
      dir.path,
      'pod_${stopId}_${DateTime.now().millisecondsSinceEpoch}.jpg',
    );
    await File(fallbackPath).writeAsBytes(rawBytes, flush: true);
    return fallbackPath;
  }

  /// Renders finger signature strokes onto a clean white PNG in permanent storage.
  static Future<String?> saveSignatureStrokes({
    required List<List<Offset>> strokes,
    required Size canvasSize,
    required String stopId,
  }) async {
    final hasPoints = strokes.any((s) => s.length >= 2);
    if (!hasPoints) return null;

    final width = canvasSize.width.clamp(320.0, 900.0);
    final height = canvasSize.height.clamp(160.0, 480.0);

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(
      Rect.fromLTWH(0, 0, width, height),
      Paint()..color = Colors.white,
    );

    final strokePaint = Paint()
      ..color = const Color(0xFF0D1B2A)
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    for (final stroke in strokes) {
      if (stroke.length < 2) continue;
      final path = Path()..moveTo(stroke.first.dx, stroke.first.dy);
      for (var i = 1; i < stroke.length; i++) {
        path.lineTo(stroke[i].dx, stroke[i].dy);
      }
      canvas.drawPath(path, strokePaint);
    }

    final picture = recorder.endRecording();
    final img = await picture.toImage(width.round(), height.round());
    final ByteData? byteData =
        await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    if (byteData == null) return null;

    final dir = await _mediaDir();
    final outPath = p.join(
      dir.path,
      'sig_${stopId}_${DateTime.now().millisecondsSinceEpoch}.png',
    );
    await File(outPath).writeAsBytes(
      byteData.buffer.asUint8List(),
      flush: true,
    );
    return outPath;
  }
}
