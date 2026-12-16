import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../models/combat.dart';
import '../utils/geohash.dart';
import 'cloud_functions.dart';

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
  final int hqLevel;
  final ShieldFields shield;

  const OtherPlayerBase({
    required this.ownerId,
    required this.position,
    required this.playerName,
    this.hqLevel = 1,
    this.shield = const ShieldFields(),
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

/// برج على السور (`towers.<slot>`): قيد البناء حتى [completeAt].
class TowerState {
  final String type;
  final DateTime startedAt;
  final DateTime completeAt;

  const TowerState({required this.type, required this.startedAt, required this.completeAt});

  bool get isBuilt => !DateTime.now().isBefore(completeAt);

  static TowerState? fromMap(Object? raw) {
    final m = (raw as Map?)?.cast<String, dynamic>();
    final type = m?['type'] as String?;
    final complete = (m?['completeAt'] as num?)?.toInt();
    if (type == null || complete == null) return null;
    final started = (m?['startedAt'] as num?)?.toInt() ?? complete;
    return TowerState(
      type: type,
      startedAt: DateTime.fromMillisecondsSinceEpoch(started),
      completeAt: DateTime.fromMillisecondsSinceEpoch(complete),
    );
  }
}

/// تطوير تقنية نوع برج جارٍ (`towerTechUpgrade`).
class TowerTechUpgrade {
  final String towerId;
  final int targetLevel;
  final DateTime startedAt;
  final DateTime completeAt;

  const TowerTechUpgrade({
    required this.towerId,
    required this.targetLevel,
    required this.startedAt,
    required this.completeAt,
  });

  bool get isReady => !DateTime.now().isBefore(completeAt);

  static TowerTechUpgrade? fromMap(Object? raw) {
    final m = (raw as Map?)?.cast<String, dynamic>();
    final id = m?['towerId'] as String?;
    final target = (m?['targetLevel'] as num?)?.toInt();
    final started = (m?['startedAt'] as num?)?.toInt();
    final complete = (m?['completeAt'] as num?)?.toInt();
    if (id == null || target == null || started == null || complete == null) return null;
    return TowerTechUpgrade(
      towerId: id,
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

  // عرض فوري: أول ما يضغط اللاعب "ابنِ/طوّر" تبين الترقية بوقتها المتوقع،
  // بدون انتظار السيرفر. تنشال لما توصل الترقية الحقيقية من قاعدة البيانات،
  // أو لما يرفض السيرفر الطلب (فترجع الواجهة لحالتها).
  HqUpgradeState? _pendingHq;
  final Map<String, BuildingUpgradeState> _pendingBuildings = {};

  // آخر وقت تجمّع بيه إنتاج كل مبنى (`productionAt.<id>`، ملي ثانية).
  Map<String, int> _productionAt = const {};

  // الأبراج وتقنيتها، والعرض الفوري لبناء برج أو تطوير تقنية قبل رد السيرفر.
  Map<String, TowerState> _towers = const {};
  Map<String, int> _towerTech = const {};
  TowerTechUpgrade? _towerTechUpgrade;
  final Map<String, TowerState> _pendingTowers = {};
  TowerTechUpgrade? _pendingTech;

  String? _currentUid;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _myBaseSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _nearbySub;
  List<String> _nearbyCells = const [];
  Timer? _hqUpgradeCompletionTimer;
  bool _completeHqUpgradeInFlight = false;

  bool get isLoaded => _isLoaded;
  bool get hasBase => _hasBase;
  LatLng? get myBase => _myBase;
  int get hqLevel => _hqLevel;
  HqUpgradeState? get hqUpgrade => _hqUpgrade ?? _pendingHq;
  List<OtherPlayerBase> get otherBases => _otherBases.values.toList(growable: false);
  OtherPlayerBase? otherBase(String uid) => _otherBases[uid];

  /// حقول درع قاعدتي (المواصفات 11.5).
  ShieldFields get myShield => _myShield;
  ShieldFields _myShield = const ShieldFields();

  /// البرج في الموقع [slot] (قيد البناء أو مبني)، أو null إن كان فارغاً.
  TowerState? towerAt(int slot) => _towers['$slot'] ?? _pendingTowers['$slot'];

  /// مستوى تقنية نوع البرج الآن، شاملاً أي تطوير انتهى وقته.
  int towerTechLevel(String towerId) {
    final up = towerTechUpgrade(includeReady: true);
    if (up != null && up.towerId == towerId && up.isReady) return up.targetLevel;
    return _towerTech[towerId] ?? 1;
  }

  /// تطوير التقنية الجاري، أو null إن لم يوجد (أو انتهى وقته).
  TowerTechUpgrade? towerTechUpgrade({bool includeReady = false}) {
    final up = _towerTechUpgrade ?? _pendingTech;
    if (up == null) return null;
    return includeReady || !up.isReady ? up : null;
  }

  /// آخر وقت تجمّع بيه إنتاج المبنى (null = ما بدى ينتج بعد).
  DateTime? productionSince(String id) {
    final ms = _productionAt[id];
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  /// مستوى المبنى الفعلي الآن (0 = غير مبني)، شاملاً أي ترقية انتهى وقتها.
  int buildingLevel(String id) {
    final upgrade = _buildingUpgrades[id] ?? _pendingBuildings[id];
    if (upgrade != null && upgrade.isReady) return upgrade.targetLevel;
    return _storedBuildingLevels[id] ?? 0;
  }

  /// الترقية الجارية للمبنى، أو null لو ماكو (أو انتهى وقتها).
  BuildingUpgradeState? buildingUpgrade(String id) {
    final upgrade = _buildingUpgrades[id] ?? _pendingBuildings[id];
    return upgrade == null || upgrade.isReady ? null : upgrade;
  }

  /// عدد عمليات البناء الجارية الآن (مركز القيادة + المباني) — تقارَن بـbuildQueueSlots.
  int get activeConstructions {
    final ids = {..._buildingUpgrades.keys, ..._pendingBuildings.keys};
    final buildings = ids.where((id) => buildingUpgrade(id) != null).length;
    final hq = hqUpgrade;
    final towers = {..._towers.keys, ..._pendingTowers.keys}.where((k) {
      final t = _towers[k] ?? _pendingTowers[k];
      return t != null && !t.isBuilt;
    }).length;
    return buildings + towers + (hq != null && !hq.isReady ? 1 : 0);
  }

  void init() {
    FirebaseAuth.instance.authStateChanges().listen((User? user) {
      _myBaseSub?.cancel();
      _nearbySub?.cancel();
      _nearbySub = null;
      _nearbyCells = const [];
      _productionAt = const {};
      _towers = const {};
      _towerTech = const {};
      _towerTechUpgrade = null;
      _pendingTowers.clear();
      _pendingTech = null;
      _hqUpgradeCompletionTimer?.cancel();
      _hqUpgradeCompletionTimer = null;
      _otherBases.clear();
      _hasBase = false;
      _myBase = null;
      _hqLevel = 1;
      _hqUpgrade = null;
      _storedBuildingLevels = const {};
      _buildingUpgrades = const {};
      _pendingHq = null;
      _pendingBuildings.clear();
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

  /// قاعدتي: وثيقة وحدة تنقرا لوحدها، فتحديثات اللاعبين الثانيين ما توصلني.
  void _listenToBases() {
    _myBaseSub = FirebaseFirestore.instance
        .collection('playerBases')
        .doc(_currentUid)
        .snapshots()
        .listen(_onMyBase, onError: (e) {
      debugPrint('[PlayerBaseService] Error listening to my base: $e');
      _isLoaded = true;
      notifyListeners();
    });
  }

  /// الخريطة تبلّغ وين الكاميرا، وتنقرا القواعد بمربع الكاميرا و8 مربعات حوله
  /// بس (`gh5`، حوالي 15 × 15 كم). ما يتجدد الاستماع إلا لما تطلع الكاميرا
  /// لمربع ثاني.
  void setViewCenter(LatLng center) {
    if (_currentUid == null) return;
    final cells = geohashNeighborhood(center.latitude, center.longitude);
    if (listEquals(cells, _nearbyCells)) return;
    _nearbyCells = cells;
    _nearbySub?.cancel();
    _nearbySub = FirebaseFirestore.instance
        .collection('playerBases')
        .where('gh5', whereIn: cells)
        .snapshots()
        .listen(_onNearbyBases, onError: (e) => debugPrint('[PlayerBaseService] nearby bases error: $e'));
  }

  void _onNearbyBases(QuerySnapshot<Map<String, dynamic>> snapshot) {
    _otherBases.clear();
    for (final doc in snapshot.docs) {
      if (doc.id == _currentUid) continue;
      final data = doc.data();
      final lat = (data['lat'] as num?)?.toDouble();
      final lng = (data['lng'] as num?)?.toDouble();
      if (lat == null || lng == null) continue;
      _otherBases[doc.id] = OtherPlayerBase(
        ownerId: doc.id,
        position: LatLng(lat, lng),
        playerName: (data['playerName'] as String?) ?? 'لاعب',
        hqLevel: (data['hqLevel'] as num?)?.toInt() ?? 1,
        shield: ShieldFields.fromBaseDoc(data),
      );
    }
    notifyListeners();
  }

  void _onMyBase(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data();
    final lat = (data?['lat'] as num?)?.toDouble();
    final lng = (data?['lng'] as num?)?.toDouble();
    if (data == null || lat == null || lng == null) {
      _hasBase = false;
      _myBase = null;
      _isLoaded = true;
      notifyListeners();
      return;
    }
    final hqLevel = (data['hqLevel'] as num?)?.toInt() ?? 1;
    HqUpgradeState? hqUpgrade;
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
    final buildingLevels = <String, int>{};
    ((data['buildings'] as Map?)?.cast<String, dynamic>() ?? {}).forEach((id, value) {
      final level = ((value as Map?)?['level'] as num?)?.toInt();
      if (level != null) buildingLevels[id] = level;
    });
    final buildingUpgrades = <String, BuildingUpgradeState>{};
    ((data['buildingUpgrades'] as Map?)?.cast<String, dynamic>() ?? {}).forEach((id, value) {
      final upgrade = BuildingUpgradeState.fromMap(value);
      if (upgrade != null) buildingUpgrades[id] = upgrade;
    });
    final production = <String, int>{};
    ((data['productionAt'] as Map?)?.cast<String, dynamic>() ?? {}).forEach((id, value) {
      if (value is num) production[id] = value.toInt();
    });

    final towers = <String, TowerState>{};
    ((data['towers'] as Map?)?.cast<String, dynamic>() ?? {}).forEach((slot, value) {
      final t = TowerState.fromMap(value);
      if (t != null) towers[slot] = t;
    });
    final towerTech = <String, int>{};
    ((data['towerTech'] as Map?)?.cast<String, dynamic>() ?? {}).forEach((id, value) {
      if (value is num) towerTech[id] = value.toInt();
    });
    _towers = towers;
    _towerTech = towerTech;
    _towerTechUpgrade = TowerTechUpgrade.fromMap(data['towerTechUpgrade']);
    _pendingTowers.removeWhere((slot, _) => towers.containsKey(slot));
    final pendingTech = _pendingTech;
    if (pendingTech != null &&
        (_towerTechUpgrade != null || (towerTech[pendingTech.towerId] ?? 1) >= pendingTech.targetLevel)) {
      _pendingTech = null;
    }

    _hasBase = true;
    _myShield = ShieldFields.fromBaseDoc(data);
    _myBase = LatLng(lat, lng);
    _hqLevel = hqLevel;
    _hqUpgrade = hqUpgrade;
    _storedBuildingLevels = buildingLevels;
    _buildingUpgrades = buildingUpgrades;
    _productionAt = production;
    // الترقية الحقيقية وصلت (أو المستوى صار فوك الهدف): العرض الفوري خلص دوره.
    final pendingHq = _pendingHq;
    if (pendingHq != null && (hqUpgrade != null || hqLevel >= pendingHq.targetLevel)) _pendingHq = null;
    _pendingBuildings.removeWhere((id, p) =>
        buildingUpgrades.containsKey(id) || (buildingLevels[id] ?? 0) >= p.targetLevel);
    _manageHqUpgradeCompletionTimer();
    _isLoaded = true;
    notifyListeners();
  }

  /// يبدأ ترقية مركز القيادة للمستوى التالي. يرجع null بالنجاح، أو رسالة
  /// خطأ بالعربي (رصيد غير كافٍ، ترقية جارية بالفعل، أقصى مستوى...).
  /// [expected] = المدة المحسوبة بالعميل، للعرض الفوري لحد ما يرد السيرفر.
  Future<String?> startHqUpgrade({Duration? expected}) async {
    HqUpgradeState? pending;
    if (expected != null) {
      final now = DateTime.now();
      pending = _pendingHq = HqUpgradeState(targetLevel: _hqLevel + 1, startedAt: now, completeAt: now.add(expected));
      notifyListeners();
    }
    final error = await _call('startHqUpgrade', null, 'تعذّر بدء الترقية');
    _settlePending(error, () {
      if (identical(_pendingHq, pending)) _pendingHq = null;
    });
    return error;
  }

  /// يبني المبنى أو يرقّيه للمستوى التالي. يرجع null بالنجاح أو رسالة الخطأ.
  /// [expected] = المدة المحسوبة بالعميل، للعرض الفوري لحد ما يرد السيرفر.
  Future<String?> startBuildingUpgrade(String buildingId, {Duration? expected}) async {
    BuildingUpgradeState? pending;
    if (expected != null) {
      final now = DateTime.now();
      pending = _pendingBuildings[buildingId] = BuildingUpgradeState(
        targetLevel: buildingLevel(buildingId) + 1,
        startedAt: now,
        completeAt: now.add(expected),
      );
      notifyListeners();
    }
    final error = await _call('startBuildingUpgrade', {'buildingId': buildingId}, 'تعذّر بدء البناء');
    _settlePending(error, () {
      if (identical(_pendingBuildings[buildingId], pending)) _pendingBuildings.remove(buildingId);
    });
    return error;
  }

  Future<String?> _call(String name, Object? data, String fallback) async {
    try {
      await gameFunctions.httpsCallable(name).call(data);
      return null;
    } on FirebaseFunctionsException catch (e) {
      return e.message ?? fallback;
    } catch (_) {
      return 'تعذّر الاتصال بالسيرفر';
    }
  }

  /// بعد رد السيرفر: لو رفض، العرض الفوري ينشال هسه وترجع الواجهة لحالتها.
  /// لو قبل، يبقى لحد ما توصل الترقية الحقيقية من قاعدة البيانات (عادة خلال
  /// لحظات)، وكاحتياط ينشال بعد 10 ثواني.
  void _settlePending(String? error, void Function() drop) {
    void apply() {
      drop();
      notifyListeners();
    }

    if (error != null) {
      apply();
    } else {
      Future<void>.delayed(const Duration(seconds: 10), apply);
    }
  }

  /// يبني برجاً من نوع [towerId] في الموقع [slot]. يرجع null بالنجاح أو رسالة الخطأ.
  Future<String?> buildTower(int slot, String towerId, {Duration? expected}) async {
    TowerState? pending;
    if (expected != null) {
      final now = DateTime.now();
      pending = _pendingTowers['$slot'] = TowerState(type: towerId, startedAt: now, completeAt: now.add(expected));
      notifyListeners();
    }
    final error = await _call('buildTower', {'slot': slot, 'towerId': towerId}, 'تعذّر بناء البرج');
    _settlePending(error, () {
      if (identical(_pendingTowers['$slot'], pending)) _pendingTowers.remove('$slot');
    });
    return error;
  }

  /// يطوّر مستوى تقنية نوع برج في مسبك الدفاعات.
  Future<String?> startTowerTech(String towerId, {Duration? expected}) async {
    TowerTechUpgrade? pending;
    if (expected != null) {
      final now = DateTime.now();
      pending = _pendingTech = TowerTechUpgrade(
        towerId: towerId,
        targetLevel: towerTechLevel(towerId) + 1,
        startedAt: now,
        completeAt: now.add(expected),
      );
      notifyListeners();
    }
    final error = await _call('startTowerTech', {'towerId': towerId}, 'تعذّر بدء التطوير');
    _settlePending(error, () {
      if (identical(_pendingTech, pending)) _pendingTech = null;
    });
    return error;
  }

  /// يجمع إنتاج مبنى (محطة الطاقة، المصهر...). يرجع null بالنجاح أو رسالة
  /// الخطأ. العرض فوري: المتجمّع يصفر هسه، ويرجع لو السيرفر رفض.
  /// [partial] = اللي راح يتحول أقل من المتجمّع (المدخلات ما تكفي)، فما نصفّر.
  Future<String?> collectProduction(String buildingId, {bool partial = false}) async {
    final before = _productionAt;
    if (!partial) {
      _productionAt = {...before, buildingId: DateTime.now().millisecondsSinceEpoch};
      notifyListeners();
    }
    final error = await _call('collectProduction', {'buildingId': buildingId}, 'تعذّر الجمع');
    // رفض: السيرفر ما كتب شي، فنرجّع الوقت القديم.
    if (error != null && !partial) {
      final restored = Map<String, int>.from(_productionAt)..remove(buildingId);
      final old = before[buildingId];
      if (old != null) restored[buildingId] = old;
      _productionAt = restored;
      notifyListeners();
    }
    return error;
  }

  /// يستأجر العامل الثاني بالجواهر (المواصفات 17.1).
  Future<String?> rentSecondBuilder() async {
    try {
      await gameFunctions.httpsCallable('rentSecondBuilder').call();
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
      await gameFunctions.httpsCallable('completeHqUpgrade').call();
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

  /// يثبّت قاعدة اللاعب الوحيدة عن طريق السيرفر (`placeBase` بـfunctions/base.js)،
  /// اللي يفحص الحد الأدنى بين القواعد ويحسب `gh5`.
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

    final error = await _call(
      'placeBase',
      {'lat': position.latitude, 'lng': position.longitude, 'playerName': playerName},
      'فشل حفظ القاعدة، حاول مرة أخرى.',
    );
    if (error == null) setViewCenter(position);
    return error;
  }

  @override
  void dispose() {
    _myBaseSub?.cancel();
    _nearbySub?.cancel();
    _hqUpgradeCompletionTimer?.cancel();
    super.dispose();
  }
}
