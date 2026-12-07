import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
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

/// ترقية جارية لمركز القيادة — تقييم كسول (الجاهزية تُحسب من [completeAt]،
/// بلا أي حالة "منتهية" مخزَّنة، مطابقاً لآلية convoys/returnAt).
class HqUpgradeState {
  final int targetLevel;
  final DateTime startedAt;
  final DateTime completeAt;

  const HqUpgradeState({required this.targetLevel, required this.startedAt, required this.completeAt});

  bool get isReady => DateTime.now().isAfter(completeAt);
}

/// بناء/ترقية جارية لمبنى عام (`buildingUpgrades.<id>`). تقييم كسول مثل
/// [HqUpgradeState]: بعد [completeAt] يُعتبر المبنى بمستواه الجديد فوراً،
/// والسيرفر يثبّته عند أول عملية بناء لاحقة (functions/game_rules.js).
class BuildingUpgradeState {
  final int targetLevel;
  final DateTime startedAt;
  final DateTime completeAt;

  const BuildingUpgradeState({
    required this.targetLevel,
    required this.startedAt,
    required this.completeAt,
  });

  bool get isReady => !DateTime.now().isBefore(completeAt);

  static BuildingUpgradeState? fromMap(Object? raw) {
    final m = (raw as Map?)?.cast<String, dynamic>();
    final target = (m?['targetLevel'] as num?)?.toInt();
    final started = (m?['startedAt'] as num?)?.toInt();
    final complete = (m?['completeAt'] as num?)?.toInt();
    if (target == null || started == null || complete == null) return null;
    return BuildingUpgradeState(
      targetLevel: target,
      startedAt: DateTime.fromMillisecondsSinceEpoch(started),
      completeAt: DateTime.fromMillisecondsSinceEpoch(complete),
    );
  }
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
  int _hqLevel = 1;
  HqUpgradeState? _hqUpgrade;
  Map<String, int> _storedBuildingLevels = const {};
  Map<String, BuildingUpgradeState> _buildingUpgrades = const {};
  final Map<String, OtherPlayerBase> _otherBases = {};

  String? _currentUid;
  StreamSubscription<QuerySnapshot>? _basesSub;
  Timer? _hqUpgradeCompletionTimer;
  bool _completeHqUpgradeInFlight = false;

  bool get isLoaded => _isLoaded;
  bool get hasBase => _hasBase;
  LatLng? get myBase => _myBase;
  int get hqLevel => _hqLevel;
  HqUpgradeState? get hqUpgrade => _hqUpgrade;
  List<OtherPlayerBase> get otherBases => _otherBases.values.toList(growable: false);

  /// مستوى المبنى الفعلي الآن (0 = غير مبني)، شاملاً أي ترقية انتهى وقتها.
  int buildingLevel(String id) {
    final upgrade = _buildingUpgrades[id];
    if (upgrade != null && upgrade.isReady) return upgrade.targetLevel;
    return _storedBuildingLevels[id] ?? 0;
  }

  /// الترقية الجارية للمبنى، أو null لو ماكو (أو انتهى وقتها).
  BuildingUpgradeState? buildingUpgrade(String id) {
    final upgrade = _buildingUpgrades[id];
    return upgrade == null || upgrade.isReady ? null : upgrade;
  }

  /// عدد عمليات البناء الجارية الآن (مركز القيادة + المباني) — تقارَن بـbuildQueueSlots.
  int get activeConstructions =>
      _buildingUpgrades.values.where((u) => !u.isReady).length +
      (_hqUpgrade != null && !_hqUpgrade!.isReady ? 1 : 0);

  void init() {
    FirebaseAuth.instance.authStateChanges().listen((User? user) {
      _basesSub?.cancel();
      _hqUpgradeCompletionTimer?.cancel();
      _hqUpgradeCompletionTimer = null;
      _otherBases.clear();
      _hasBase = false;
      _myBase = null;
      _hqLevel = 1;
      _hqUpgrade = null;
      _storedBuildingLevels = const {};
      _buildingUpgrades = const {};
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
      var hqLevel = 1;
      HqUpgradeState? hqUpgrade;
      final buildingLevels = <String, int>{};
      final buildingUpgrades = <String, BuildingUpgradeState>{};

      for (final doc in snapshot.docs) {
        final data = doc.data();
        final lat = (data['lat'] as num?)?.toDouble();
        final lng = (data['lng'] as num?)?.toDouble();
        if (lat == null || lng == null) continue;

        if (doc.id == _currentUid) {
          foundMine = true;
          mine = LatLng(lat, lng);
          hqLevel = (data['hqLevel'] as num?)?.toInt() ?? 1;
          final upgradeRaw = (data['hqUpgrade'] as Map?)?.cast<String, dynamic>();
          if (upgradeRaw != null) {
            final completeAtMs = (upgradeRaw['completeAt'] as num?)?.toInt();
            final startedAtMs = (upgradeRaw['startedAt'] as num?)?.toInt();
            final targetLevel = (upgradeRaw['targetLevel'] as num?)?.toInt();
            if (completeAtMs != null && targetLevel != null) {
              hqUpgrade = HqUpgradeState(
                targetLevel: targetLevel,
                startedAt: DateTime.fromMillisecondsSinceEpoch(startedAtMs ?? completeAtMs),
                completeAt: DateTime.fromMillisecondsSinceEpoch(completeAtMs),
              );
            }
          }
          final buildingsRaw = (data['buildings'] as Map?)?.cast<String, dynamic>() ?? {};
          buildingsRaw.forEach((id, value) {
            final level = ((value as Map?)?['level'] as num?)?.toInt();
            if (level != null) buildingLevels[id] = level;
          });
          final upgradesRaw = (data['buildingUpgrades'] as Map?)?.cast<String, dynamic>() ?? {};
          upgradesRaw.forEach((id, value) {
            final upgrade = BuildingUpgradeState.fromMap(value);
            if (upgrade != null) buildingUpgrades[id] = upgrade;
          });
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
      _hqLevel = hqLevel;
      _hqUpgrade = hqUpgrade;
      _storedBuildingLevels = buildingLevels;
      _buildingUpgrades = buildingUpgrades;
      _manageHqUpgradeCompletionTimer();
      _isLoaded = true;
      notifyListeners();
    }, onError: (e) {
      debugPrint('[PlayerBaseService] Error listening to playerBases: $e');
      _isLoaded = true;
      notifyListeners();
    });
  }

  /// يبدأ ترقية مركز القيادة للمستوى التالي. يرجع null بالنجاح، أو رسالة
  /// خطأ بالعربي (رصيد غير كافٍ، ترقية جارية بالفعل، أقصى مستوى...).
  Future<String?> startHqUpgrade() async {
    try {
      await FirebaseFunctions.instance.httpsCallable('startHqUpgrade').call();
      return null;
    } on FirebaseFunctionsException catch (e) {
      return e.message ?? 'تعذّر بدء الترقية';
    }
  }

  /// يبني المبنى أو يرقّيه للمستوى التالي. يرجع null بالنجاح أو رسالة الخطأ.
  Future<String?> startBuildingUpgrade(String buildingId) async {
    try {
      await FirebaseFunctions.instance
          .httpsCallable('startBuildingUpgrade')
          .call({'buildingId': buildingId});
      return null;
    } on FirebaseFunctionsException catch (e) {
      return e.message ?? 'تعذّر بدء البناء';
    }
  }

  /// يستأجر العامل الثاني بالجواهر (المواصفات 17.1).
  Future<String?> rentSecondBuilder() async {
    try {
      await FirebaseFunctions.instance.httpsCallable('rentSecondBuilder').call();
      return null;
    } on FirebaseFunctionsException catch (e) {
      return e.message ?? 'تعذّر الإيجار';
    }
  }

  /// يفحص كل نصف ثانية إن اكتملت مدة الترقية الجارية، وينادي completeHqUpgrade
  /// تلقائياً — نفس فكرة الاستلام التلقائي للعربات بـResourceService.
  void _manageHqUpgradeCompletionTimer() {
    final shouldBeActive = _hqUpgrade != null;
    if (shouldBeActive && _hqUpgradeCompletionTimer == null) {
      _hqUpgradeCompletionTimer =
          Timer.periodic(const Duration(milliseconds: 500), (_) => _autoCompleteHqUpgrade());
    } else if (!shouldBeActive && _hqUpgradeCompletionTimer != null) {
      _hqUpgradeCompletionTimer!.cancel();
      _hqUpgradeCompletionTimer = null;
    }
  }

  Future<void> _autoCompleteHqUpgrade() async {
    final upgrade = _hqUpgrade;
    if (upgrade == null || !upgrade.isReady || _completeHqUpgradeInFlight) return;
    _completeHqUpgradeInFlight = true;
    try {
      await FirebaseFunctions.instance.httpsCallable('completeHqUpgrade').call();
    } catch (e) {
      debugPrint('[PlayerBaseService] completeHqUpgrade error: $e');
    } finally {
      _completeHqUpgradeInFlight = false;
    }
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
    _hqUpgradeCompletionTimer?.cancel();
    super.dispose();
  }
}
