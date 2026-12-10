import 'package:geolocator/geolocator.dart' as geo;
import 'package:google_maps_flutter/google_maps_flutter.dart';

/// تنعيم موقع اللاعب بين قراءات GPS.
///
/// القراءات تصل تقريباً كل ثانية، وفي السيارة تبعد كل قراءة عن السابقة نحو
/// 10 أمتار. بدل القفز إليها، ينزلق الموقع المعروض من موقعه الحالي إلى
/// القراءة الجديدة خلال المدة بين آخر قراءتين، فيصل إليها تقريباً مع وصول
/// التي بعدها، بلا توقف ولا قفز.
class SmoothedPosition {
  /// قراءة ضعيفة الدقة (تحت جسر أو بين بنايات) تُهمل إذا كانت عندنا قراءة
  /// جيدة حديثة، حتى لا يقفز الموقع ثم يرجع.
  static const double maxAcceptedAccuracyMeters = 50;
  static const Duration goodFixFreshness = Duration(seconds: 10);

  /// حركة أصغر من هذا تذبذب في الـGPS مع الوقوف، لا حركة حقيقية.
  static const double jitterMeters = 2;

  /// قفزة أكبر من هذا (أول قراءة بعد انقطاع مثلاً) تُعرض فوراً بلا انزلاق.
  static const double snapMeters = 300;

  static const int minGlideMs = 300;
  static const int maxGlideMs = 2000;

  LatLng? _from;
  LatLng? _to;
  DateTime _start = DateTime.fromMillisecondsSinceEpoch(0);
  int _durationMs = 0;
  LatLng? _lastFix;
  DateTime? _lastFixAt;

  bool get hasPosition => _to != null;

  /// يضيف قراءة جديدة. يرجع ما حدث لها حتى يعرف المستدعي هل يحدّث شيئاً.
  FixResult addFix(LatLng fix, double accuracyMeters, DateTime now) {
    final last = _lastFix;
    if (last != null) {
      final recentGoodFix = _lastFixAt != null && now.difference(_lastFixAt!) < goodFixFreshness;
      if (accuracyMeters > maxAcceptedAccuracyMeters && recentGoodFix) return FixResult.ignored;
      if (_distance(last, fix) < jitterMeters) return FixResult.ignored;
    }

    final current = positionAt(now);
    final interval = _lastFixAt == null ? 0 : now.difference(_lastFixAt!).inMilliseconds;
    _lastFix = fix;
    _lastFixAt = now;
    _to = fix;
    _start = now;

    if (current == null || _distance(current, fix) > snapMeters) {
      _from = fix;
      _durationMs = 0;
      return FixResult.snapped;
    }
    _from = current;
    _durationMs = interval.clamp(minGlideMs, maxGlideMs);
    return FixResult.glide;
  }

  /// الموقع المعروض في اللحظة [now].
  LatLng? positionAt(DateTime now) {
    final from = _from, to = _to;
    if (from == null || to == null) return null;
    final t = progressAt(now);
    return LatLng(
      from.latitude + (to.latitude - from.latitude) * t,
      from.longitude + (to.longitude - from.longitude) * t,
    );
  }

  /// تقدّم الانزلاق الحالي من 0 إلى 1.
  double progressAt(DateTime now) {
    if (_durationMs == 0) return 1;
    return (now.difference(_start).inMilliseconds / _durationMs).clamp(0.0, 1.0);
  }

  bool isSettledAt(DateTime now) => progressAt(now) >= 1;

  static double _distance(LatLng a, LatLng b) =>
      geo.Geolocator.distanceBetween(a.latitude, a.longitude, b.latitude, b.longitude);
}

enum FixResult {
  /// تذبذب أو قراءة ضعيفة، لا شيء تغيّر.
  ignored,

  /// انزلاق من الموقع المعروض إلى القراءة.
  glide,

  /// قفز مباشر إلى القراءة (أول قراءة أو قفزة كبيرة).
  snapped,
}
