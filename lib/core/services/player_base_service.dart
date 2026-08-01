import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:google_maps_flutter/google_maps_flutter.dart';

/// Minimum distance (meters) required between any two player bases.
/// See CLAUDE.md section 8 and fazaa_spec_v2_final_1.md section 9.2.
const double kMinDistanceBetweenBasesMeters = 15.0;

/// Maximum distance (meters) a player may drag their proposed base away
/// from their real GPS position during the initial placement screen.
const double kMaxBasePlacementDragMeters = 300.0;

class OtherPlayerBase {
  final String ownerId;
  final LatLng position;
  final String playerName;

  const OtherPlayerBase({
    required this.ownerId,
    required this.position,
    required this.playerName,
  });
}

/// Manages the player's single main base (Layer A — القاعدة الرئيسية).
///
/// One base per player, registered once as a free `{lat, lng}` coordinate
/// (never a hex-cell ownership). Stored in the top-level `playerBases`
/// collection, doc id == uid.
class PlayerBaseService extends ChangeNotifier {
  bool _isLoaded = false;
  bool _hasBase = false;
  LatLng? _myBase;
  final Map<String, OtherPlayerBase> _otherBases = {};

  String? _currentUid;
  StreamSubscription<QuerySnapshot>? _basesSub;

  bool get isLoaded => _isLoaded;
  bool get hasBase => _hasBase;
  LatLng? get myBase => _myBase;
  List<OtherPlayerBase> get otherBases => _otherBases.values.toList(growable: false);

  void init() {
    FirebaseAuth.instance.authStateChanges().listen((User? user) {
      _basesSub?.cancel();
      _otherBases.clear();
      _hasBase = false;
      _myBase = null;
      _isLoaded = false;

      if (user == null) {
        _currentUid = null;
        notifyListeners();
        return;
      }

      _currentUid = user.uid;
      _listenToBases();
    });
  }

  void _listenToBases() {
    _basesSub = FirebaseFirestore.instance
        .collection('playerBases')
        .snapshots()
        .listen((snapshot) {
      _otherBases.clear();
      bool foundMine = false;
      LatLng? mine;

      for (final doc in snapshot.docs) {
        final data = doc.data();
        final lat = (data['lat'] as num?)?.toDouble();
        final lng = (data['lng'] as num?)?.toDouble();
        if (lat == null || lng == null) continue;

        if (doc.id == _currentUid) {
          foundMine = true;
          mine = LatLng(lat, lng);
        } else {
          _otherBases[doc.id] = OtherPlayerBase(
            ownerId: doc.id,
            position: LatLng(lat, lng),
            playerName: (data['playerName'] as String?) ?? 'لاعب',
          );
        }
      }

      _hasBase = foundMine;
      _myBase = mine;
      _isLoaded = true;
      notifyListeners();
    }, onError: (e) {
      debugPrint('[PlayerBaseService] Error listening to playerBases: $e');
      _isLoaded = true;
      notifyListeners();
    });
  }

  /// Validates a candidate base position against both placement rules.
  /// Returns null if valid, or an Arabic error message if not.
  String? validatePlacement({
    required LatLng candidate,
    required LatLng currentGpsPosition,
  }) {
    final distFromMe = geo.Geolocator.distanceBetween(
      currentGpsPosition.latitude,
      currentGpsPosition.longitude,
      candidate.latitude,
      candidate.longitude,
    );
    if (distFromMe > kMaxBasePlacementDragMeters) {
      return 'بعيد جداً عن موقعك الحالي (${distFromMe.toStringAsFixed(0)}م). الحد الأقصى ${kMaxBasePlacementDragMeters.toStringAsFixed(0)}م.';
    }

    for (final other in _otherBases.values) {
      final distFromOther = geo.Geolocator.distanceBetween(
        other.position.latitude,
        other.position.longitude,
        candidate.latitude,
        candidate.longitude,
      );
      if (distFromOther < kMinDistanceBetweenBasesMeters) {
        return 'قريب جداً من قاعدة لاعب آخر (${distFromOther.toStringAsFixed(0)}م). الحد الأدنى ${kMinDistanceBetweenBasesMeters.toStringAsFixed(0)}م.';
      }
    }

    return null;
  }

  /// Places (registers) the player's one-and-only base. Server-side rules
  /// enforce this can only ever be a `create` (one base per uid, immutable
  /// afterward) — see firestore.rules.
  Future<String?> placeBase({
    required LatLng position,
    required LatLng currentGpsPosition,
    required String playerName,
  }) async {
    if (_currentUid == null) return 'لم يتم تسجيل الدخول.';
    if (_hasBase) return 'لديك قاعدة بالفعل.';

    final validationError = validatePlacement(
      candidate: position,
      currentGpsPosition: currentGpsPosition,
    );
    if (validationError != null) return validationError;

    try {
      await FirebaseFirestore.instance
          .collection('playerBases')
          .doc(_currentUid)
          .set({
        'ownerId': _currentUid,
        'lat': position.latitude,
        'lng': position.longitude,
        'playerName': playerName,
        'createdAt': FieldValue.serverTimestamp(),
      });
      return null; // success
    } catch (e) {
      debugPrint('[PlayerBaseService] placeBase error: $e');
      return 'فشل حفظ القاعدة، حاول مرة أخرى.';
    }
  }

  @override
  void dispose() {
    _basesSub?.cancel();
    super.dispose();
  }
}
