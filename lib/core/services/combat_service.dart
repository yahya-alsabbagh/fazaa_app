import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../models/combat.dart';
import 'cloud_functions.dart';

/// نتيجة طلب الهجوم.
class AttackResult {
  final String? error;

  /// الهجوم يلغي درع المهاجم: الواجهة تسأله ثم تعيد الطلب بـbreakShield.
  final bool needsShieldBreak;
  final DateTime? arriveAt;
  const AttackResult({this.error, this.needsShieldBreak = false, this.arriveAt});
}

/// الهجوم والمعارك (functions/marches.js): مسيراتي، والهجمات القادمة على
/// قاعدتي، وتقارير المعارك.
///
/// المعركة تُحسم على السيرفر بمهمة مجدولة عند الوصول بالضبط. إن تأخرت
/// المهمة، يطلب العميل الحسم بنفسه بعد انتهاء العدّاد بثوانٍ ([advanceMarch]).
class CombatService extends ChangeNotifier {
  /// [autoStart] = false لا يتصل بـFirebase (للمعاينة في الاختبارات).
  CombatService({bool autoStart = true}) {
    if (autoStart) _authSub = FirebaseAuth.instance.authStateChanges().listen(_onUser);
  }

  static const _advanceGrace = Duration(seconds: 4);

  StreamSubscription<User?>? _authSub;
  final List<StreamSubscription> _subs = [];
  final Map<String, Timer> _dueTimers = {};
  final Set<String> _advanceRequested = {};

  List<March> _myMarches = const [];
  List<March> _incoming = const [];
  List<BattleReport> _reports = const [];

  List<March> get myMarches => _myMarches;
  List<March> get incoming => _incoming;
  List<BattleReport> get reports => _reports;
  int get unseenReports => _reports.where((r) => !r.seen).length;

  /// وصلت أول قائمة تقارير من قاعدة البيانات (لتمييز التقرير الجديد عن القديم).
  bool get reportsLoaded => _reportsLoaded;
  bool _reportsLoaded = false;

  String? _uid;

  void _onUser(User? user) {
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    for (final t in _dueTimers.values) {
      t.cancel();
    }
    _dueTimers.clear();
    _advanceRequested.clear();
    _myMarches = const [];
    _incoming = const [];
    _reports = const [];
    _reportsLoaded = false;
    _uid = user?.uid;
    notifyListeners();
    if (user == null) return;

    final db = FirebaseFirestore.instance;
    void onError(Object e) => debugPrint('[CombatService] listen error: $e');
    _subs.add(db
        .collection('marches')
        .where('ownerId', isEqualTo: user.uid)
        .where('status', whereIn: const ['outbound', 'returning'])
        .snapshots()
        .listen((snap) {
      _myMarches = _parse(snap);
      _armTimers();
      notifyListeners();
    }, onError: onError));
    _subs.add(db
        .collection('marches')
        .where('targetUid', isEqualTo: user.uid)
        .where('status', isEqualTo: 'outbound')
        .snapshots()
        .listen((snap) {
      _incoming = _parse(snap);
      _armTimers();
      notifyListeners();
    }, onError: onError));
    _subs.add(db
        .collection('users')
        .doc(user.uid)
        .collection('battleReports')
        .orderBy('at', descending: true)
        .limit(30)
        .snapshots()
        .listen((snap) {
      _reports = [for (final d in snap.docs) BattleReport.fromDoc(d.id, d.data())];
      _reportsLoaded = true;
      notifyListeners();
    }, onError: onError));
  }

  List<March> _parse(QuerySnapshot<Map<String, dynamic>> snap) {
    final list = [
      for (final d in snap.docs)
        if (March.fromDoc(d.id, d.data()) case final m?) m,
    ]..sort((a, b) => a.dueAt.compareTo(b.dueAt));
    return list;
  }

  /// مؤقت لكل مسيرة عند انتهاء مرحلتها: إن لم يحسمها السيرفر خلال ثوانٍ،
  /// يطلب العميل الحسم.
  void _armTimers() {
    final live = <String>{};
    for (final m in [..._myMarches, ..._incoming]) {
      final key = '${m.id}:${m.status}';
      live.add(key);
      if (_dueTimers.containsKey(key)) continue;
      final wait = m.dueAt.add(_advanceGrace).difference(DateTime.now());
      _dueTimers[key] = Timer(wait.isNegative ? Duration.zero : wait, () => _advance(m.id, key));
    }
    _dueTimers.removeWhere((key, t) {
      if (live.contains(key)) return false;
      t.cancel();
      return true;
    });
  }

  Future<void> _advance(String marchId, String key) async {
    if (!_advanceRequested.add(key)) return;
    try {
      await gameFunctions.httpsCallable('advanceMarch').call({'marchId': marchId});
    } catch (e) {
      debugPrint('[CombatService] advanceMarch $marchId: $e');
      _advanceRequested.remove(key);
    }
  }

  /// يرسل جيشاً لمهاجمة قاعدة [targetUid].
  Future<AttackResult> sendAttack(String targetUid, Map<String, int> units, {bool breakShield = false}) async {
    try {
      final res = await gameFunctions.httpsCallable('sendAttack').call({
        'targetUid': targetUid,
        'units': units,
        if (breakShield) 'breakShield': true,
      });
      final data = (res.data as Map?)?.cast<String, dynamic>() ?? const {};
      final arrive = (data['arriveAt'] as num?)?.toInt();
      return AttackResult(arriveAt: arrive == null ? null : DateTime.fromMillisecondsSinceEpoch(arrive));
    } on FirebaseFunctionsException catch (e) {
      final details = (e.details as Map?)?.cast<String, dynamic>();
      if (details?['code'] == 'breaksShield') return const AttackResult(needsShieldBreak: true);
      return AttackResult(error: e.message ?? 'تعذّر إرسال الهجوم');
    } catch (_) {
      return const AttackResult(error: 'تعذّر الاتصال بالسيرفر');
    }
  }

  /// يعلّم التقرير مقروءاً.
  Future<void> markSeen(String reportId) async {
    final uid = _uid;
    if (uid == null) return;
    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('battleReports')
          .doc(reportId)
          .update({'seen': true});
    } catch (e) {
      debugPrint('[CombatService] markSeen: $e');
    }
  }

  @override
  void dispose() {
    _authSub?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    for (final t in _dueTimers.values) {
      t.cancel();
    }
    super.dispose();
  }
}
