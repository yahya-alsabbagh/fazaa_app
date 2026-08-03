import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/resource_models.dart';
import 'location_service.dart';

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

  List<ConvoyModel> get myConvoys => _myConvoys;
  GameConfigModel? get config => _config;

  void init() {
    FirebaseAuth.instance.authStateChanges().listen((User? user) {
      _convoysSub?.cancel();
      _myConvoys = [];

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
      notifyListeners();
    }, onError: (e) => debugPrint('[ResourceService] convoys listen error: $e'));
  }

  /// عربات نشطة حالياً (لعرض "X/2 بالطريق" بالواجهة والتحقق المحلي السريع
  /// قبل محاولة الإرسال — السيرفر هو المرجع النهائي دائماً).
  int get activeConvoyCount => _myConvoys.where((c) => c.isEnRoute).length;

  /// يرسل عربة جمع لحقل مورد. يرجع null عند النجاح، أو رسالة خطأ بالعربي.
  Future<String?> sendConvoy(String fieldId) async {
    try {
      await FirebaseFunctions.instance.httpsCallable('sendConvoy').call({'fieldId': fieldId});
      return null;
    } on FirebaseFunctionsException catch (e) {
      return _arabicMessageFor(e);
    }
  }

  /// حصاد بالحضور الفعلي — يرسل موقع اللاعب الحالي مع الطلب، والسيرفر وحده
  /// يقرر صحته (تطابق خلية H3، السقف اليومي، واقعية سرعة التنقل).
  Future<String?> harvestResource(String fieldId) async {
    final position = LocationService().lastPosition;
    if (position == null) {
      return 'تعذّر تحديد موقعك الحالي';
    }
    try {
      final result = await FirebaseFunctions.instance.httpsCallable('harvestResource').call({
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
        ));
      }
      return null;
    } on FirebaseFunctionsException catch (e) {
      return _arabicMessageFor(e);
    }
  }

  Future<String?> collectConvoy(String convoyId) async {
    try {
      final result = await FirebaseFunctions.instance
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
