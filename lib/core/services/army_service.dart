import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../models/game_rules.dart';
import 'cloud_functions.dart';

/// جيش اللاعب وطوابير التدريب (`armies/{uid}`، يقرأها صاحبها فقط).
///
/// التدريب كسول: الوثيقة تحفظ الدفعات بوقت بدايتها، والوحدات الجاهزة تُحسب
/// من الوقت الحالي ([unitsAt]) بلا أي استدعاء سيرفر عند اكتمالها. السيرفر
/// يثبّتها عند أول عملية تدريب لاحقة (functions/army.js).
class ArmyService extends ChangeNotifier {
  ArmyService() {
    _authSub = FirebaseAuth.instance.authStateChanges().listen(_onUser);
  }

  StreamSubscription<User?>? _authSub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _armySub;

  Map<String, int> _storedUnits = const {};
  Map<String, List<TrainingBatch>> _serverQueues = const {};

  // دفعات تبين فوراً لحظة الضغط على "درّب"، لحد ما توصل من قاعدة البيانات
  // أو يرفضها السيرفر. [_queues] = طوابير السيرفر + هذي الدفعات.
  final Map<String, List<TrainingBatch>> _pending = {};
  Map<String, List<TrainingBatch>> _queues = const {};

  void _rebuildQueues() {
    if (_pending.isEmpty) {
      _queues = _serverQueues;
      return;
    }
    final merged = <String, List<TrainingBatch>>{
      for (final e in _serverQueues.entries) e.key: [...e.value],
    };
    _pending.forEach((buildingId, batches) => (merged[buildingId] ??= []).addAll(batches));
    _queues = merged;
  }

  /// نفس الدفعة اللي حسبها السيرفر: نفس الوحدة والعدد، وبداية قريبة.
  static bool _sameBatch(TrainingBatch a, TrainingBatch b) =>
      a.unitId == b.unitId && a.count == b.count && a.startAt.difference(b.startAt).inSeconds.abs() < 15;

  void _onUser(User? user) {
    _armySub?.cancel();
    _storedUnits = const {};
    _serverQueues = const {};
    _pending.clear();
    _rebuildQueues();
    notifyListeners();
    if (user == null) return;
    _armySub = FirebaseFirestore.instance
        .collection('armies')
        .doc(user.uid)
        .snapshots()
        .listen(_onArmy, onError: (e) => debugPrint('[ArmyService] listen error: $e'));
  }

  void _onArmy(DocumentSnapshot<Map<String, dynamic>> snap) {
    final data = snap.data() ?? const {};
    final units = <String, int>{};
    ((data['units'] as Map?)?.cast<String, dynamic>() ?? {}).forEach((id, v) {
      if (v is num) units[id] = v.toInt();
    });
    final queues = <String, List<TrainingBatch>>{};
    ((data['queues'] as Map?)?.cast<String, dynamic>() ?? {}).forEach((buildingId, list) {
      final batches = (list as List? ?? const []).map(TrainingBatch.fromMap).whereType<TrainingBatch>().toList();
      if (batches.isNotEmpty) queues[buildingId] = batches;
    });
    _storedUnits = units;
    _serverQueues = queues;
    _pending.forEach((buildingId, batches) =>
        batches.removeWhere((p) => (queues[buildingId] ?? const []).any((b) => _sameBatch(b, p))));
    _pending.removeWhere((_, batches) => batches.isEmpty);
    _rebuildQueues();
    notifyListeners();
  }

  /// الوحدات الجاهزة عند [now] (المخزّنة + المكتملة من الطوابير).
  Map<String, int> unitsAt(DateTime now) {
    final units = Map<String, int>.from(_storedUnits);
    for (final queue in _queues.values) {
      for (final batch in queue) {
        final done = batch.doneAt(now);
        if (done > 0) units[batch.unitId] = (units[batch.unitId] ?? 0) + done;
      }
    }
    return units;
  }

  /// الدفعات اللي ما خلصت بعد بطابور مبنى معيّن، بعددها المتبقي.
  List<({TrainingBatch batch, int remaining})> pendingIn(String buildingId, DateTime now) {
    return [
      for (final batch in _queues[buildingId] ?? const <TrainingBatch>[])
        if (batch.doneAt(now) < batch.count) (batch: batch, remaining: batch.count - batch.doneAt(now)),
    ];
  }

  /// مساحة التخزين المحجوزة الآن (الجاهز + كل ما بالطوابير) — نفس حساب السيرفر.
  int usedStorage(Map<String, UnitDef> defs) {
    var used = 0;
    _storedUnits.forEach((id, n) => used += n * (defs[id]?.storage ?? 0));
    for (final queue in _queues.values) {
      for (final batch in queue) {
        used += batch.count * (defs[batch.unitId]?.storage ?? 0);
      }
    }
    return used;
  }

  bool get hasActiveTraining {
    final now = DateTime.now();
    return _queues.values.any((q) => q.any((b) => b.doneAt(now) < b.count));
  }

  /// يرجع null بالنجاح أو رسالة الخطأ بالعربي من السيرفر. لو انطت
  /// [buildingId] و[secondsPerUnit]، الدفعة تبين بالطابور فوراً.
  Future<String?> train(String unitId, int count, {String? buildingId, double? secondsPerUnit}) async {
    TrainingBatch? pending;
    if (buildingId != null && secondsPerUnit != null && secondsPerUnit > 0) {
      final now = DateTime.now();
      var startAt = now;
      for (final b in _queues[buildingId] ?? const <TrainingBatch>[]) {
        if (b.endAt.isAfter(startAt)) startAt = b.endAt;
      }
      pending = TrainingBatch(unitId: unitId, count: count, startAt: startAt, secondsPerUnit: secondsPerUnit);
      (_pending[buildingId] ??= []).add(pending);
      _rebuildQueues();
      notifyListeners();
    }
    String? error;
    try {
      await gameFunctions.httpsCallable('trainUnits').call({'unitId': unitId, 'count': count});
    } on FirebaseFunctionsException catch (e) {
      error = e.message ?? 'تعذّر بدء التدريب';
    } catch (_) {
      error = 'تعذّر الاتصال بالسيرفر';
    }
    if (pending != null) {
      final p = pending;
      void drop() {
        final list = _pending[buildingId];
        if (list == null || !list.remove(p)) return;
        if (list.isEmpty) _pending.remove(buildingId);
        _rebuildQueues();
        notifyListeners();
      }

      // رفض: تختفي هسه. قبول: تنتظر الدفعة الحقيقية، وكاحتياط تنشال بعد 10 ثواني.
      error != null ? drop() : Future<void>.delayed(const Duration(seconds: 10), drop);
    }
    return error;
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _armySub?.cancel();
    super.dispose();
  }
}
