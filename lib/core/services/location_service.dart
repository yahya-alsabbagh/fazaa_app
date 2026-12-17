import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import '../constants/app_strings.dart';

// kIsWeb is already available from package:flutter/foundation.dart

// ── Custom Exceptions ─────────────────────────────────────────────────────────

class LocationPermissionDeniedException implements Exception {
  final String message;
  const LocationPermissionDeniedException(
      [this.message = AppStrings.locationPermissionDenied]);
  @override
  String toString() => message;
}

class LocationPermissionPermanentlyDeniedException implements Exception {
  final String message;
  const LocationPermissionPermanentlyDeniedException(
      [this.message = AppStrings.locationPermissionPermanentlyDenied]);
  @override
  String toString() => message;
}

class GpsDisabledException implements Exception {
  final String message;
  const GpsDisabledException([this.message = AppStrings.gpsDisabled]);
  @override
  String toString() => message;
}

// ── LocationService Singleton ─────────────────────────────────────────────────

/// Manages all GPS interactions for Fazaa.
///
/// Usage:
/// ```dart
/// final service = LocationService();
/// await service.requestPermission();
/// service.positionStream.listen((pos) { ... });
/// ```
class LocationService extends ChangeNotifier {
  // Singleton boilerplate
  static final LocationService _instance = LocationService._internal();
  factory LocationService() => _instance;
  LocationService._internal();

  // ── State ──────────────────────────────────────────────────
  Position? _lastPosition;
  bool _isTracking = false;
  StreamSubscription<Position>? _positionSubscription;

  Position? get lastPosition => _lastPosition;
  bool get isTracking => _isTracking;

  // ── Location settings ─────────────────────────────────────
  static const LocationSettings _locationSettings = LocationSettings(
    accuracy: LocationAccuracy.best,
    distanceFilter: 5, // meters — only emit when moved ≥ 5m
  );

  // ── Permission ────────────────────────────────────────────

  /// Checks and requests location permission.
  /// Throws [LocationPermissionDeniedException] or
  /// [LocationPermissionPermanentlyDeniedException] on failure.
  Future<void> requestPermission() async {
    // ── Mobile/Desktop/Web: full permission flow ─────────────────────
    // 1. Check if GPS service is enabled (Skip on Web as it may be unsupported)
    if (!kIsWeb) {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        throw const GpsDisabledException();
      }
    }

    // 2. Check current permission status
    LocationPermission permission = await Geolocator.checkPermission();

    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        throw const LocationPermissionDeniedException();
      }
    }

    if (permission == LocationPermission.deniedForever) {
      throw const LocationPermissionPermanentlyDeniedException();
    }

    // permission is whileInUse or always at this point — OK
  }

  // ── One-shot fetch ────────────────────────────────────────

  /// Returns the current [Position] with best accuracy.
  /// Always call [requestPermission] first.
  Future<Position> getCurrentPosition() async {
    final position = await Geolocator.getCurrentPosition(
      locationSettings: _locationSettings,
    );
    _remember(position);
    return position;
  }

  /// يحفظ آخر موقع وصل من أي طلب (لحظي أو تيار)، حتى تقرأه الخدمات الثانية
  /// (الدردشة وورقة حقل الموارد) بلا ما تفتح تيار موقع خاص بيها.
  void _remember(Position position) {
    _lastPosition = position;
    notifyListeners();
  }

  // ── Continuous Stream ─────────────────────────────────────

  /// Broadcast stream of real-time [Position] updates.
  Stream<Position> get positionStream =>
      Geolocator.getPositionStream(locationSettings: _locationSettings)
          .map((position) {
        _remember(position);
        return position;
      }).handleError((Object error) {
        debugPrint('[LocationService] Stream error: $error');
      });

  /// Starts internal tracking and caches [lastPosition].
  Future<void> startTracking() async {
    if (_isTracking) return;
    await requestPermission();

    _positionSubscription = positionStream.listen(
      (_) => _isTracking = true,
      onError: (Object error) {
        debugPrint('[LocationService] Tracking error: $error');
      },
    );
  }

  /// Stops internal tracking.
  void stopTracking() {
    _positionSubscription?.cancel();
    _positionSubscription = null;
    _isTracking = false;
    notifyListeners();
  }

  @override
  void dispose() {
    stopTracking();
    super.dispose();
  }
}
