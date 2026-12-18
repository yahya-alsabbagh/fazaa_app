import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import 'package:flutter/services.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

class MarkerGenerator {
  static Future<BitmapDescriptor> createBlueDotMarker() async {
    // 60x60 blue dot perfectly recreating Google Maps location indicator
    const String base64Image =
        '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';
    final Uint8List uint8List = base64Decode(base64Image);
    return BitmapDescriptor.fromBytes(uint8List);
  }

  /// علامة موقع اللاعب: دائرة زيتونية بإطار فاتح وظل خفيف، بالطابع العسكري
  /// الدافئ. مرسومة بضعف الحجم (52 بكسل) لتبقى حادة على شاشات الهاتف.
  static Future<Uint8List> createPlayerDot() async {
    const size = 52.0;
    const center = Offset(size / 2, size / 2);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawCircle(center.translate(0, 1.5), 19,
        Paint()..color = AppTheme.shadow..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3));
    canvas.drawCircle(center, 19, Paint()..color = AppTheme.textPrimary);
    canvas.drawCircle(center, 13, Paint()..color = AppTheme.successFill);
    canvas.drawCircle(center, 5, Paint()..color = AppTheme.textPrimary);
    final image = await recorder.endRecording().toImage(size.toInt(), size.toInt());
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  }

  /// علامة جيش يسير على الخريطة: دائرة بلون الطرف ([fill]: لوني أو لون
  /// العدو) وبداخلها سهمان متتاليان يشيران للأعلى. تُدار بـMarker.rotation
  /// نحو الوجهة، فالسهم يشير إلى اتجاه السير.
  static Future<Uint8List> createArmyMarker(Color fill) async {
    const size = 56.0;
    const center = Offset(size / 2, size / 2);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawCircle(center.translate(0, 1.5), 22,
        Paint()..color = AppTheme.shadow..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3));
    canvas.drawCircle(center, 22, Paint()..color = AppTheme.textPrimary);
    canvas.drawCircle(center, 18, Paint()..color = fill);
    final chevron = Paint()
      ..color = AppTheme.textPrimary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final dy in [-4.0, 5.0]) {
      canvas.drawPath(
        Path()
          ..moveTo(center.dx - 8, center.dy + dy + 4)
          ..lineTo(center.dx, center.dy + dy - 4)
          ..lineTo(center.dx + 8, center.dy + dy + 4),
        chevron,
      );
    }
    final image = await recorder.endRecording().toImage(size.toInt(), size.toInt());
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  }

  static Future<ui.Image?> loadUiImage(String assetPath) async {
    try {
      final data = await rootBundle.load(assetPath);
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      final frame = await codec.getNextFrame();
      return frame.image;
    } catch (e) {
      return null;
    }
  }

  static Future<BitmapDescriptor> createTowerMarkerWithStars(
      ui.Image image, double targetSize, int level) async {
    final ui.PictureRecorder recorder = ui.PictureRecorder();
    final Canvas canvas = Canvas(recorder);

    // We allocate extra height and width at the top to draw stars above the tower
    final double starRadius = math.max(4.0, targetSize * 0.12);
    final double spacing = starRadius * 2.1;
    final double totalWidth = (level - 1) * spacing;
    final double width = math.max(targetSize * 1.3, totalWidth + (starRadius * 4));
    final double height = targetSize * 1.35;

    // Draw tower image at the bottom center of the canvas
    final Rect destRect = Rect.fromLTWH(
        (width - targetSize) / 2, height - targetSize, targetSize, targetSize);
    canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        destRect,
        Paint());

    // Draw golden stars above the tower
    final Paint goldPaint = Paint()..color = AppTheme.gold;
    final Paint borderPaint = Paint()
      ..color = Colors.black
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.0, targetSize * 0.04);

    final double startX = (width - totalWidth) / 2;
    final double starY = starRadius * 1.3;

    for (int i = 0; i < level; i++) {
      final Offset center = Offset(startX + (i * spacing), starY);
      _drawStarPath(canvas, center, starRadius, goldPaint, borderPaint);
    }

    final ui.Picture picture = recorder.endRecording();
    final ui.Image finalImage =
        await picture.toImage(width.toInt(), height.toInt());
    final ByteData? byteData =
        await finalImage.toByteData(format: ui.ImageByteFormat.png);
    final Uint8List uint8List = byteData!.buffer.asUint8List();

    return BitmapDescriptor.fromBytes(uint8List);
  }

  static void _drawStarPath(Canvas canvas, Offset center, double radius,
      Paint fillPaint, Paint borderPaint) {
    final Path path = Path();
    const int points = 5;
    final double innerRadius = radius * 0.42;
    for (int i = 0; i < points * 2; i++) {
      final double r = (i % 2 == 0) ? radius : innerRadius;
      final double angle = (i * math.pi / points) - (math.pi / 2);
      final double x = center.dx + r * math.cos(angle);
      final double y = center.dy + r * math.sin(angle);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();
    canvas.drawPath(path, fillPaint);
    canvas.drawPath(path, borderPaint);
  }

  static Future<BitmapDescriptor> createBaseMarker(ui.Image image, double targetSize) async {
    final ui.PictureRecorder recorder = ui.PictureRecorder();
    final Canvas canvas = Canvas(recorder);

    final Rect destRect = Rect.fromLTWH(0, 0, targetSize, targetSize);
    canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        destRect,
        Paint());

    final ui.Picture picture = recorder.endRecording();
    final ui.Image finalImage = await picture.toImage(targetSize.toInt(), targetSize.toInt());
    final ByteData? byteData = await finalImage.toByteData(format: ui.ImageByteFormat.png);
    final Uint8List uint8List = byteData!.buffer.asUint8List();

    return BitmapDescriptor.fromBytes(uint8List);
  }

  /// حقل مورد: أيقونة المورد فوق هالة نيونية شبه شفافة بلون خاص بذلك المورد
  /// (راجع docs/prompt_resources_final.md §7 — لون موحّد لكل مورد بكل الواجهة).
  /// يرجع بايتات PNG خام (لا BitmapDescriptor) لاستخدامها مباشرة مع
  /// GroundOverlay عبر BitmapDescriptor.bytes(..., bitmapScaling: none).
  /// [iconFraction] نسبة قطر أيقونة المورد من قطر الهالة. عند مضاعفة قطر
  /// الهالة الواقعي (_kResourceFieldFootprintMeters) تُنصَّف هذه النسبة كي
  /// تبقى الأيقونة بنفس حجمها الفعلي على الأرض ولا تتضخم معها.
  static Future<Uint8List> createResourceFieldOverlay({
    required ui.Image icon,
    required Color haloColor,
    double targetSize = 256,
    double iconFraction = 0.25,
  }) async {
    final ui.PictureRecorder recorder = ui.PictureRecorder();
    final Canvas canvas = Canvas(recorder);
    final Offset center = Offset(targetSize / 2, targetSize / 2);
    final double haloRadius = targetSize / 2;

    final Paint haloPaint = Paint()
      ..shader = ui.Gradient.radial(
        center,
        haloRadius,
        [
          haloColor.withValues(alpha: 0.55),
          haloColor.withValues(alpha: 0.18),
          haloColor.withValues(alpha: 0.0),
        ],
        [0.0, 0.65, 1.0],
      );
    canvas.drawCircle(center, haloRadius, haloPaint);

    final Paint ringPaint = Paint()
      ..color = haloColor.withValues(alpha: 0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(2.0, targetSize * 0.015);
    canvas.drawCircle(center, haloRadius * 0.62, ringPaint);

    final double iconSize = targetSize * iconFraction;
    final Rect destRect = Rect.fromLTWH(
      center.dx - iconSize / 2,
      center.dy - iconSize / 2,
      iconSize,
      iconSize,
    );
    canvas.drawImageRect(
      icon,
      Rect.fromLTWH(0, 0, icon.width.toDouble(), icon.height.toDouble()),
      destRect,
      Paint(),
    );

    final ui.Picture picture = recorder.endRecording();
    final ui.Image finalImage = await picture.toImage(targetSize.toInt(), targetSize.toInt());
    final ByteData? byteData = await finalImage.toByteData(format: ui.ImageByteFormat.png);
    return byteData!.buffer.asUint8List();
  }

  /// شارة عداد تنازلي صغيرة (نص "MM:SS" على خلفية داكنة نصف شفافة). تُولَّد
  /// من جديد كل ثانية أثناء رحلة عربة نشطة — حجمها الصغير يجعل ذلك رخيصاً
  /// حسابياً حتى مع عربتين متزامنتين (الحد الأقصى بالمواصفات).
  static Future<Uint8List> createCountdownLabel(
    String text, {
    double fontSize = 22,
    Color textColor = Colors.white,
    Color backgroundColor = const Color(0xEB1A4272),
  }) async {
    final textPainter = TextPainter(
      text: TextSpan(
        text: text,
        style: AppTheme.heading(fontSize: fontSize, color: textColor).copyWith(height: 1.15),
      ),
      // من اليمين لليسار حتى تظهر الكلمة العربية ("يجمع") قبل الوقت.
      textDirection: TextDirection.rtl,
    )..layout();

    const paddingH = 16.0, paddingV = 4.0, border = 2.5;
    final width = textPainter.width + paddingH * 2;
    final height = textPainter.height + paddingV * 2;

    final ui.PictureRecorder recorder = ui.PictureRecorder();
    final Canvas canvas = Canvas(recorder);
    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(border / 2, border / 2, width - border, height - border),
      Radius.circular(height / 2),
    );
    // لوح داكن بحد ذهبي، بنفس أسلوب شارات الواجهة.
    canvas.drawRRect(rrect, Paint()..color = backgroundColor);
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = border
        ..color = AppTheme.accent,
    );
    textPainter.paint(canvas, Offset(paddingH, paddingV));

    final ui.Picture picture = recorder.endRecording();
    final ui.Image image = await picture.toImage(width.ceil(), height.ceil());
    final ByteData? byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    return byteData!.buffer.asUint8List();
  }
}
