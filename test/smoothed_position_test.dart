import 'package:fazaa_app/core/utils/smoothed_position.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:google_maps_flutter/google_maps_flutter.dart';

/// نقطة تبعد [meters] شمالاً عن بغداد تقريباً.
LatLng north(double meters) => LatLng(33.3 + meters / 111320.0, 44.4);

double dist(LatLng a, LatLng b) => geo.Geolocator.distanceBetween(a.latitude, a.longitude, b.latitude, b.longitude);

void main() {
  final t0 = DateTime(2026, 12, 10, 12);
  DateTime at(int ms) => t0.add(Duration(milliseconds: ms));

  test('أول قراءة تُعرض فوراً', () {
    final s = SmoothedPosition();
    expect(s.addFix(north(0), 5, t0), FixResult.snapped);
    expect(dist(s.positionAt(t0)!, north(0)), lessThan(0.01));
  });

  test('القيادة بسرعة 40 كم/س: حركة متصلة بلا قفز ولا توقف', () {
    final s = SmoothedPosition();
    // قراءة كل ثانية، وكل قراءة تبعد 11 متراً (40 كم/س).
    for (var i = 0; i <= 10; i++) {
      s.addFix(north(11.0 * i), 5, at(1000 * i));
    }
    // بعد القراءة الأخيرة، نراقب الموقع المعروض كل 66 ملي ثانية.
    LatLng? prev;
    double maxStep = 0;
    final steps = <double>[];
    for (var ms = 0; ms <= 1000; ms += 66) {
      final p = s.positionAt(at(10000 + ms))!;
      if (prev != null) {
        final d = dist(prev, p);
        steps.add(d);
        if (d > maxStep) maxStep = d;
      }
      prev = p;
    }
    // كل خطوة صغيرة (نحو 0.7 متر) بدل قفزة 11 متراً كل ثانية.
    expect(maxStep, lessThan(1.0));
    // والحركة مستمرة طوال الثانية، لا تتوقف في منتصفها.
    expect(steps.where((d) => d < 0.3).length, lessThanOrEqualTo(1));
    expect(dist(s.positionAt(at(11000))!, north(110)), lessThan(0.01));
  });

  test('الانزلاق يبدأ من الموقع المعروض لا من القراءة السابقة', () {
    final s = SmoothedPosition();
    s.addFix(north(0), 5, at(0));
    s.addFix(north(10), 5, at(1000));
    // قراءة مبكرة بعد نصف ثانية: الموقع المعروض عند 5 أمتار، فلا رجوع ولا قفز.
    final before = s.positionAt(at(1500))!;
    s.addFix(north(20), 5, at(1500));
    expect(dist(s.positionAt(at(1500))!, before), lessThan(0.01));
  });

  test('تذبذب الوقوف يُهمل', () {
    final s = SmoothedPosition();
    s.addFix(north(0), 5, at(0));
    expect(s.addFix(north(1.2), 5, at(1000)), FixResult.ignored);
    expect(dist(s.positionAt(at(2000))!, north(0)), lessThan(0.01));
  });

  test('قراءة ضعيفة الدقة تُهمل إذا كانت هناك قراءة جيدة حديثة', () {
    final s = SmoothedPosition();
    s.addFix(north(0), 5, at(0));
    expect(s.addFix(north(80), 120, at(1000)), FixResult.ignored);
    // بعد انقطاع طويل تُقبل حتى لا يعلق الموقع.
    expect(s.addFix(north(80), 120, at(15000)), FixResult.glide);
  });

  test('قفزة كبيرة تُعرض فوراً', () {
    final s = SmoothedPosition();
    s.addFix(north(0), 5, at(0));
    expect(s.addFix(north(900), 5, at(1000)), FixResult.snapped);
    expect(s.isSettledAt(at(1000)), isTrue);
  });
}
