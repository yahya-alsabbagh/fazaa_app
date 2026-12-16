import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

/// إعدادات القتال (`battle` في game_core_config). المعارك تُحسم على السيرفر
/// وحده (functions/battle.js)، والعميل يحتاج هذه القيم للعرض والتنبيه فقط.
class BattleConfig {
  final int maxArmiesBase;
  final int maxArmiesPerLevels;
  final int maxArmiesCap;
  final double maxAttackDistanceKm;
  final int minTravelSeconds;
  final int newPlayerShieldDays;
  final int newPlayerShieldMaxHq;
  final double levelGapPenaltyPerLevel;
  final double levelGapPenaltyMax;
  final double defenderRecoveryPercent;
  final double defenderRecoveryHours;
  final double postAttackShieldHours;

  const BattleConfig({
    required this.maxArmiesBase,
    required this.maxArmiesPerLevels,
    required this.maxArmiesCap,
    required this.maxAttackDistanceKm,
    required this.minTravelSeconds,
    required this.newPlayerShieldDays,
    required this.newPlayerShieldMaxHq,
    required this.levelGapPenaltyPerLevel,
    required this.levelGapPenaltyMax,
    required this.defenderRecoveryPercent,
    required this.defenderRecoveryHours,
    required this.postAttackShieldHours,
  });

  static BattleConfig? fromConfig(Map<String, dynamic> data) {
    final b = (data['battle'] as Map?)?.cast<String, dynamic>();
    final armies = (b?['maxArmies'] as Map?)?.cast<String, dynamic>();
    if (b == null || armies == null) return null;
    double d(String k) => (b[k] as num?)?.toDouble() ?? 0;
    int i(String k) => (b[k] as num?)?.toInt() ?? 0;
    return BattleConfig(
      maxArmiesBase: (armies['base'] as num).toInt(),
      maxArmiesPerLevels: (armies['perLevels'] as num).toInt(),
      maxArmiesCap: (armies['cap'] as num).toInt(),
      maxAttackDistanceKm: d('maxAttackDistanceKm'),
      minTravelSeconds: i('minTravelSeconds'),
      newPlayerShieldDays: i('newPlayerShieldDays'),
      newPlayerShieldMaxHq: i('newPlayerShieldMaxHq'),
      levelGapPenaltyPerLevel: d('levelGapPenaltyPerLevel'),
      levelGapPenaltyMax: d('levelGapPenaltyMax'),
      defenderRecoveryPercent: d('defenderRecoveryPercent'),
      defenderRecoveryHours: d('defenderRecoveryHours'),
      postAttackShieldHours: d('postAttackShieldHours'),
    );
  }

  /// أقصى عدد جيوش خارجة في الوقت نفسه (المواصفات 8.4).
  int maxArmies(int hqLevel) => math.min(maxArmiesCap, maxArmiesBase + hqLevel ~/ maxArmiesPerLevels);

  /// نسبة تخفيض قوة المهاجم الأعلى مستوى (المواصفات 8.6).
  double levelGapPenalty(int attackerLevel, int defenderLevel) {
    final gap = attackerLevel - defenderLevel;
    if (gap <= 0) return 0;
    return math.min(levelGapPenaltyMax, levelGapPenaltyPerLevel * gap);
  }
}

/// حقول الدرع في وثيقة القاعدة، كما يكتبها السيرفر.
class ShieldFields {
  final int createdAtMs;
  final int shieldUntilMs;
  final String? shieldReason;
  final bool newbieShieldBroken;

  const ShieldFields({
    this.createdAtMs = 0,
    this.shieldUntilMs = 0,
    this.shieldReason,
    this.newbieShieldBroken = false,
  });

  static ShieldFields fromBaseDoc(Map<String, dynamic> data) {
    final created = data['createdAt'];
    return ShieldFields(
      createdAtMs: created is Timestamp ? created.millisecondsSinceEpoch : (created as num?)?.toInt() ?? 0,
      shieldUntilMs: (data['shieldUntil'] as num?)?.toInt() ?? 0,
      shieldReason: data['shieldReason'] as String?,
      newbieShieldBroken: data['newbieShieldBroken'] == true,
    );
  }

  /// الدرع الفعّال الآن، بنفس منطق `shieldState` في السيرفر (المواصفات 11.5، 11.6).
  ActiveShield? activeAt(BattleConfig config, int hqLevel, DateTime now) {
    final nowMs = now.millisecondsSinceEpoch;
    if (!newbieShieldBroken && createdAtMs > 0 && hqLevel < config.newPlayerShieldMaxHq) {
      final until = createdAtMs + config.newPlayerShieldDays * Duration.millisecondsPerDay;
      if (nowMs < until) return ActiveShield(DateTime.fromMillisecondsSinceEpoch(until), 'newPlayer');
    }
    if (shieldUntilMs > nowMs) {
      return ActiveShield(DateTime.fromMillisecondsSinceEpoch(shieldUntilMs), shieldReason ?? 'postAttack');
    }
    return null;
  }
}

class ActiveShield {
  final DateTime until;

  /// `newPlayer` أو `postAttack` أو `raidCap`.
  final String reason;
  const ActiveShield(this.until, this.reason);

  String get label => switch (reason) {
        'newPlayer' => 'درع اللاعب الجديد',
        'raidCap' => 'درع بعد غارتين',
        _ => 'درع بعد الهجوم',
      };
}

/// مسيرة هجوم (`marches/{id}`).
class March {
  final String id;
  final String ownerId;
  final String ownerName;
  final String targetUid;
  final String targetName;
  final LatLng from;
  final LatLng to;
  final Map<String, int> units;
  final DateTime departAt;
  final DateTime arriveAt;
  final DateTime? returnAt;

  /// `outbound` أو `returning` أو `done`.
  final String status;

  /// `victory` أو `defeat` أو `shielded` أو `noTarget` بعد الوصول.
  final String? outcome;
  final Map<String, int> survivors;
  final String? reportId;

  const March({
    required this.id,
    required this.ownerId,
    required this.ownerName,
    required this.targetUid,
    required this.targetName,
    required this.from,
    required this.to,
    required this.units,
    required this.departAt,
    required this.arriveAt,
    required this.returnAt,
    required this.status,
    required this.outcome,
    required this.survivors,
    required this.reportId,
  });

  static Map<String, int> _counts(Object? raw) {
    final out = <String, int>{};
    ((raw as Map?)?.cast<String, dynamic>() ?? const {}).forEach((k, v) {
      if (v is num && v > 0) out[k] = v.toInt();
    });
    return out;
  }

  static LatLng _point(Object? raw) {
    final m = (raw as Map?)?.cast<String, dynamic>() ?? const {};
    return LatLng((m['lat'] as num?)?.toDouble() ?? 0, (m['lng'] as num?)?.toDouble() ?? 0);
  }

  static March? fromDoc(String id, Map<String, dynamic> d) {
    final depart = (d['departAt'] as num?)?.toInt();
    final arrive = (d['arriveAt'] as num?)?.toInt();
    if (depart == null || arrive == null) return null;
    final ret = (d['returnAt'] as num?)?.toInt();
    return March(
      id: id,
      ownerId: d['ownerId'] as String? ?? '',
      ownerName: d['ownerName'] as String? ?? 'لاعب',
      targetUid: d['targetUid'] as String? ?? '',
      targetName: d['targetName'] as String? ?? 'لاعب',
      from: _point(d['from']),
      to: _point(d['to']),
      units: _counts(d['units']),
      departAt: DateTime.fromMillisecondsSinceEpoch(depart),
      arriveAt: DateTime.fromMillisecondsSinceEpoch(arrive),
      returnAt: ret == null ? null : DateTime.fromMillisecondsSinceEpoch(ret),
      status: d['status'] as String? ?? 'outbound',
      outcome: d['outcome'] as String?,
      survivors: _counts(d['survivors']),
      reportId: d['reportId'] as String?,
    );
  }

  Duration get travel => arriveAt.difference(departAt);
  bool get isOutbound => status == 'outbound';
  bool get isReturning => status == 'returning';

  /// الوقت الذي تنتهي فيه المرحلة الحالية (الوصول أو العودة).
  DateTime get dueAt => isReturning ? (returnAt ?? arriveAt) : arriveAt;

  /// الموضع على الخط المستقيم بين القاعدتين الآن.
  LatLng positionAt(DateTime now) {
    double t;
    if (isReturning && returnAt != null) {
      final start = returnAt!.subtract(travel);
      t = 1 - (now.difference(start).inMilliseconds / travel.inMilliseconds).clamp(0.0, 1.0);
    } else {
      t = (now.difference(departAt).inMilliseconds / travel.inMilliseconds).clamp(0.0, 1.0);
    }
    return LatLng(
      from.latitude + (to.latitude - from.latitude) * t,
      from.longitude + (to.longitude - from.longitude) * t,
    );
  }
}

/// نتيجة نوع وحدة في المعركة.
class UnitOutcome {
  final int sent;
  final int lost;
  final int survived;
  const UnitOutcome(this.sent, this.lost, this.survived);
}

class TowerOutcome {
  final String type;
  final int tech;
  final bool fell;
  const TowerOutcome(this.type, this.tech, this.fell);
}

/// تقرير معركة (`users/{uid}/battleReports/{id}`).
class BattleReport {
  final String id;

  /// `attacker` أو `defender`: طرف صاحب التقرير.
  final String side;

  /// `battle` أو `shielded` أو `noTarget`.
  final String outcome;

  /// `attacker` أو `defender`، في المعارك فقط.
  final String? winner;
  final DateTime at;
  final bool seen;
  final int rounds;
  final double penalty;
  final String attackerName;
  final int attackerLevel;
  final String defenderName;
  final int? defenderLevel;
  final Map<String, UnitOutcome> attackerUnits;
  final Map<String, UnitOutcome> defenderUnits;
  final Map<String, int> wounded;
  final DateTime? woundedAt;
  final List<TowerOutcome> towers;
  final DateTime? shieldUntil;

  const BattleReport({
    required this.id,
    required this.side,
    required this.outcome,
    required this.winner,
    required this.at,
    required this.seen,
    required this.rounds,
    required this.penalty,
    required this.attackerName,
    required this.attackerLevel,
    required this.defenderName,
    required this.defenderLevel,
    required this.attackerUnits,
    required this.defenderUnits,
    required this.wounded,
    required this.woundedAt,
    required this.towers,
    required this.shieldUntil,
  });

  static Map<String, UnitOutcome> _outcomes(Object? raw) {
    final out = <String, UnitOutcome>{};
    ((raw as Map?)?.cast<String, dynamic>() ?? const {}).forEach((id, v) {
      final m = (v as Map?)?.cast<String, dynamic>() ?? const {};
      int n(String k) => (m[k] as num?)?.toInt() ?? 0;
      out[id] = UnitOutcome(n('sent'), n('lost'), n('survived'));
    });
    return out;
  }

  static BattleReport fromDoc(String id, Map<String, dynamic> d) {
    final att = (d['attacker'] as Map?)?.cast<String, dynamic>() ?? const {};
    final def = (d['defender'] as Map?)?.cast<String, dynamic>() ?? const {};
    DateTime? ms(Object? v) => v is num && v > 0 ? DateTime.fromMillisecondsSinceEpoch(v.toInt()) : null;
    final wounded = <String, int>{};
    ((def['wounded'] as Map?)?.cast<String, dynamic>() ?? const {}).forEach((k, v) {
      if (v is num && v > 0) wounded[k] = v.toInt();
    });
    return BattleReport(
      id: id,
      side: d['side'] as String? ?? 'attacker',
      outcome: d['outcome'] as String? ?? 'battle',
      winner: d['winner'] as String?,
      at: ms(d['at']) ?? DateTime.now(),
      seen: d['seen'] == true,
      rounds: (d['rounds'] as num?)?.toInt() ?? 0,
      penalty: (d['penalty'] as num?)?.toDouble() ?? 0,
      attackerName: att['name'] as String? ?? 'لاعب',
      attackerLevel: (att['level'] as num?)?.toInt() ?? 1,
      defenderName: def['name'] as String? ?? 'لاعب',
      defenderLevel: (def['level'] as num?)?.toInt(),
      attackerUnits: _outcomes(att['units']),
      defenderUnits: _outcomes(def['units']),
      wounded: wounded,
      woundedAt: ms(def['woundedAt']),
      towers: ((def['towers'] as List?) ?? const [])
          .whereType<Map>()
          .map((t) => TowerOutcome(t['type'] as String? ?? '', (t['tech'] as num?)?.toInt() ?? 1, t['fell'] == true))
          .toList(growable: false),
      shieldUntil: ms(d['shieldUntil']),
    );
  }

  bool get isBattle => outcome == 'battle';

  /// هل فاز صاحب التقرير؟ (الارتداد عن درع ليس فوزاً ولا خسارة.)
  bool get won => isBattle && winner == side;

  String get title {
    if (outcome == 'shielded') return 'رجع جيشك: $defenderName تحت الدرع';
    if (outcome == 'noTarget') return 'رجع جيشك: القاعدة ما موجودة';
    if (side == 'attacker') return won ? 'انتصرت على $defenderName' : 'انكسر هجومك على $defenderName';
    return won ? 'صدّيت هجوم $attackerName' : '$attackerName اقتحم قاعدتك';
  }
}
