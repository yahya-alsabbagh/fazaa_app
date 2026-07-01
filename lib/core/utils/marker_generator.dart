import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:flutter/services.dart';

class MarkerGenerator {
  static Future<BitmapDescriptor> createBlueDotMarker() async {
    final int size = 60;
    final ui.PictureRecorder pictureRecorder = ui.PictureRecorder();
    final Canvas canvas = Canvas(pictureRecorder);

    final Paint shadowPaint = Paint()
      ..color = Colors.blue.withValues(alpha: 0.3)
      ..style = PaintingStyle.fill;
    
    final Paint borderPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;
      
    final Paint dotPaint = Paint()
      ..color = Colors.blue
      ..style = PaintingStyle.fill;

    // Draw shadow/glow (outermost)
    canvas.drawCircle(Offset(size / 2, size / 2), size / 2, shadowPaint);
    
    // Draw white border
    canvas.drawCircle(Offset(size / 2, size / 2), size / 2 - 8, borderPaint);
    
    // Draw blue center dot
    canvas.drawCircle(Offset(size / 2, size / 2), size / 2 - 12, dotPaint);

    final ui.Image image = await pictureRecorder.endRecording().toImage(size, size);
    final ByteData? byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    final Uint8List uint8List = byteData!.buffer.asUint8List();

    return BitmapDescriptor.fromBytes(uint8List);
  }
}
