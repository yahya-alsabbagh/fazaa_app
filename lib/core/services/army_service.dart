import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../models/game_rules.dart';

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
  Map<String, List<TrainingBatch>> _queues = const {};

  void _onUser(User? user) {
    _armySub?.cancel();
    _storedUnits = const {};
    _queues = const {};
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
    _queues = queues;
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

  /// يرجع null بالنجاح أو رسالة الخطأ بالعربي من السيرفر.
  Future<String?> train(String unitId, int count) async {
    try {
      await FirebaseFunctions.instance.httpsCallable('trainUnits').call({'unitId': unitId, 'count': count});
      return null;
    } on FirebaseFunctionsException catch (e) {
      return e.message ?? 'تعذّر بدء التدريب';
    }
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _armySub?.cancel();
    super.dispose();
  }
}
