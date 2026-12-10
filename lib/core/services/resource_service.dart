import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/resource_models.dart';
import 'location_service.dart';
import 'cloud_functions.dart';

/// Layer B — نظام الموارد العادية، المرحلة 1: عرض الحقول بالخريطة + الجمع
/// عبر عربة فقط (بلا حصاد بالحضور بعد، راجع docs/resources_system.md).
///
/// ⚠️ حقول الموارد نفسها **ليست** هنا: تُولَّد حتمياً محلياً من فهرس خلية
/// H3 (راجع `core/utils/resource_field_generator.dart`) بلا أي مستند
/// Firestore ولا طلب شبكة. هذه الخدمة مسؤولة فقط عن الإعدادات والعربات.
class ResourceService extends ChangeNotifier {
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _convoysSub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _configSub;
  Timer? _autoCollectTimer;

  List<ConvoyModel> _myConvoys = [];
  GameConfigModel? _config;

  // عربات تبين فوراً لحظة الإرسال (بنفس معادلة السيرفر للوقت)، لحد ما توصل
  // العربة الحقيقية من قاعدة البيانات أو يرفض السيرفر الطلب.
  final List<ConvoyModel> _pendingConvoys = [];

  List<ConvoyModel> get myConvoys =>
      _pendingConvoys.isEmpty ? _myConvoys : [..._myConvoys, ..._pendingConvoys];
  GameConfigModel? get config => _config;

  void init() {
    FirebaseAuth.instance.authStateChanges().listen((User? user) {
      _convoysSub?.cancel();
      _myConvoys = [];
      _pendingConvoys.clear();

      if (user == null) {
        notifyListeners();
        return;
      }

      _listenToMyConvoys(user.uid);
    });

    _listenToConfig();

    // نصف ثانية (لا ثانيتان) — تقليل الفجوة الظاهرة بين لحظة وصول العدّاد
    // التنازلي للصفر وبين تنفيذ الاستلام الفعلي، فلا تبدو العربة "متجمدة" عند
    // القاعدة. تكرار الفحص لا يزيد عدد نداءات collectConvoy الفعلية (نداء
    // واحد فقط لكل عربة بفضل _collectInFlight)، فقط يكتشف جاهزيتها أسرع.
    _autoCollectTimer = Timer.periodic(const Duration(milliseconds: 500), (_) => _autoCollectReadyConvoys());
  }

  void _listenToConfig() {
    _configSub = FirebaseFirestore.instance
        .collection('config')
        .doc('game_core_config')
        .snapshots()
        .listen((snap) {
      if (snap.exists) {
        _config = GameConfigModel.fromMap(snap.data()!);
        notifyListeners();
      }
    }, onError: (e) => debugPrint('[ResourceService] config listen error: $e'));
  }

  void _listenToMyConvoys(String uid) {
    _convoysSub = FirebaseFirestore.instance
        .collection('convoys')
        .where('ownerId', isEqualTo: uid)
        .snapshots()
        .listen((snap) {
      _myConvoys = snap.docs.map(ConvoyModel.fromDoc).toList();
      _pendingConvoys.removeWhere((p) => _myConvoys.any((c) => c.isEnRoute && c.fieldId == p.fieldId));
      notifyListeners();
    }, onError: (e) => debugPrint('[ResourceService] convoys listen error: $e'));
  }

  /// عربات نشطة حالياً (لعرض "X/2 بالطريق" بالواجهة والتحقق المحلي السريع
  /// قبل محاولة الإرسال — السيرفر هو المرجع النهائي دائماً).
  int get activeConvoyCount => myConvoys.where((c) => c.isEnRoute).length;

  /// يرسل عربة جمع لحقل مورد. يرجع null عند النجاح، أو رسالة خطأ بالعربي.
  /// [straightKm] = المسافة المستقيمة من القاعدة للحقل: لو انطت، العربة تبين
  /// على الخريطة فوراً بوقتها المتوقع بدون انتظار السيرفر.
  /// [option] = رقم خيار مدة الجمع من `convoyGatherOptions`.
  Future<String?> sendConvoy(String fieldId, {int option = 0, String? resourceType, double? straightKm}) async {
    ConvoyModel? pending;
    final speed = _config?.convoySpeedKmh;
    final circuity = _config?.convoyCircuityFactor;
    if (straightKm != null && speed != null && speed > 0 && circuity != null) {
      final distanceKm = straightKm * circuity;
      final oneWay = Duration(milliseconds: (distanceKm / speed * 3600000).round());
      final now = DateTime.now();
      final options = _config?.convoyGatherOptions ?? const [];
      final gather = option < options.length ? options[option].duration : Duration.zero;
      pending = ConvoyModel(
        id: 'pending_$fieldId',
        fieldId: fieldId,
        resourceType: resourceType ?? 'iron',
        distanceKm: distanceKm,
        departAt: now,
        arriveAtFieldAt: now.add(oneWay),
        gatherEndsAt: now.add(oneWay + gather),
        returnAt: now.add(oneWay * 2 + gather),
        status: 'enRoute',
      );
      _pendingConvoys.add(pending);
      notifyListeners();
    }
    String? error;
    try {
      await gameFunctions.httpsCallable('sendConvoy').call({'fieldId': fieldId, 'option': option});
    } on FirebaseFunctionsException catch (e) {
      error = _arabicMessageFor(e);
    } catch (_) {
      error = 'تعذّر الاتصال بالسيرفر';
    }
    if (pending != null) {
      final p = pending;
      void drop() {
        if (_pendingConvoys.remove(p)) notifyListeners();
      }

      // رفض: تختفي هسه. قبول: تنتظر العربة الحقيقية، وكاحتياط تنشال بعد 10 ثواني.
      error != null ? drop() : Future<void>.delayed(const Duration(seconds: 10), drop);
    }
    return error;
  }

  /// حصاد بالحضور الفعلي — يرسل موقع اللاعب الحالي مع الطلب، والسيرفر وحده
  /// يقرر صحته (تطابق خلية H3، السقف اليومي، واقعية سرعة التنقل).
  Future<String?> harvestResource(String fieldId) async {
    final position = LocationService().lastPosition;
    if (position == null) {
      return 'تعذّر تحديد موقعك الحالي';
    }
    try {
      final result = await gameFunctions.httpsCallable('harvestResource').call({
        'fieldId': fieldId,
        'lat': position.latitude,
        'lng': position.longitude,
      });
      final data = (result.data as Map?)?.cast<String, dynamic>();
      if (data != null) {
        _rewards.add(ConvoyReward(
          resourceType: data['resourceType'] as String? ?? 'iron',
          quantity: (data['quantity'] as num?)?.toInt() ?? 0,
          critTier: (data['critTier'] as num?)?.toInt() ?? 1,
          fromConvoy: false,
        ));
      }
      return null;
    } on FirebaseFunctionsException catch (e) {
      return _arabicMessageFor(e);
    }
  }

  /// يسترجع عربة قبل انتهاء وقتها: تعود بما جمعته حتى الآن. يرجع null بالنجاح
  /// أو رسالة خطأ. العربة تتحدث تلقائياً من مستندها.
  Future<String?> recallConvoy(String convoyId) async {
    try {
      await gameFunctions.httpsCallable('recallConvoy').call({'convoyId': convoyId});
      return null;
    } on FirebaseFunctionsException catch (e) {
      return _arabicMessageFor(e);
    } catch (_) {
      return 'تعذّر الاتصال بالسيرفر';
    }
  }

  Future<String?> collectConvoy(String convoyId) async {
    try {
      final result = await gameFunctions
          .httpsCallable('collectConvoy')
          .call({'convoyId': convoyId});
      final data = (result.data as Map?)?.cast<String, dynamic>();
      if (data != null) {
        _rewards.add(ConvoyReward(
          resourceType: data['resourceType'] as String? ?? 'iron',
          quantity: (data['quantity'] as num?)?.toInt() ?? 0,
          critTier: (data['critTier'] as num?)?.toInt() ?? 1,
        ));
      }
      return null;
    } on FirebaseFunctionsException catch (e) {
      return _arabicMessageFor(e);
    }
  }

  /// الاستلام يتم تلقائياً بالخلفية، فبلا هذا البثّ لن يعرف اللاعب أبداً أنه
  /// حصل على شيء. الواجهة تشترك به لتعرض إشعار المكافأة.
  final StreamController<ConvoyReward> _rewards = StreamController<ConvoyReward>.broadcast();
  Stream<ConvoyReward> get rewards => _rewards.stream;

  /// يمنع إطلاق استلام ثانٍ لنفس العربة أثناء انتظار رد الأول (المؤقت يدور
  /// كل 30 ثانية، والنداء قد يستغرق أطول ⇒ إشعار مكرر ومكافأة مضاعفة ظاهرياً).
  final Set<String> _collectInFlight = {};

  void _autoCollectReadyConvoys() {
    for (final convoy in _myConvoys) {
      if (convoy.isEnRoute && convoy.hasReturned && _collectInFlight.add(convoy.id)) {
        collectConvoy(convoy.id).whenComplete(() => _collectInFlight.remove(convoy.id));
      }
    }
  }

  String _arabicMessageFor(FirebaseFunctionsException e) {
    switch (e.code) {
      case 'resource-exhausted':
        return e.message ?? 'بلغت الحد المسموح لهذا اليوم';
      case 'failed-precondition':
        return e.message ?? 'لا يمكن تنفيذ هذا الإجراء الآن';
      case 'not-found':
        return e.message ?? 'العنصر المطلوب غير موجود';
      case 'unauthenticated':
        return 'يجب تسجيل الدخول';
      default:
        return e.message ?? 'حدث خطأ غير متوقع';
    }
  }

  @override
  void dispose() {
    _convoysSub?.cancel();
    _configSub?.cancel();
    _autoCollectTimer?.cancel();
    _rewards.close();
    super.dispose();
  }
}
