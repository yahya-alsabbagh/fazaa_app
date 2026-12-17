import 'package:latlong2/latlong.dart';

// ── Conditional Import ────────────────────────────────────────────────────────
// The compiler picks ONLY the correct file per target platform.
// Mobile/Desktop → h3_service_native.dart (dart:ffi via h3_flutter)
// Web            → h3_service_web.dart    (JS Interop via h3-js)
// Unknown        → h3_service_stub.dart   (UnsupportedError — CI/CD safety)
import 'h3_service_stub.dart'
    if (dart.library.io) 'h3_service_native.dart'
    if (dart.library.js_interop) 'h3_service_web.dart' as platform;

/// Platform-agnostic H3 hexagonal grid contract.
///
/// Usage:
/// ```dart
/// final h3 = H3ServiceBase();
/// final index = h3.getH3Index(LatLng(33.3152, 44.3661));
/// ```
abstract class H3ServiceBase {
  /// Shared H3 resolution for all platforms.
  /// Resolution 9 ≈ 174m edge length — matches CLAUDE.md's confirmed choice
  /// for Layer B (daily resource fields, §9.3): realistic 2-5 min walking
  /// distance between fields, without requiring a car.
  static const int resolution = 9;

  /// Factory constructor — dispatches to the correct platform implementation.
  factory H3ServiceBase() => platform.createH3Service();

  /// Converts GPS coordinates to an H3 cell index, at [resolution] when
  /// given (default [H3ServiceBase.resolution]).
  BigInt getH3Index(LatLng location, {int? resolution});

  /// Returns the polygon boundary (vertices) for a given H3 cell.
  List<LatLng> getHexagonBoundary(BigInt h3Index);

  /// Returns all H3 cell indices within [k] rings of [centerIndex].
  List<BigInt> getHexagonsInRadius(BigInt centerIndex, int k);
}
