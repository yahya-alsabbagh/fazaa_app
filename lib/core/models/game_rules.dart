import 'dart:math' as math;

/// نظير functions/game_rules.js بالعميل — للعرض فقط (الكلفة والوقت والسعة
/// والوحدات الجاهزة)؛ السيرفر يعيد الحساب ويرفض أي طلب غير صالح. أي تعديل
/// بالمعادلات هناك يُطبَّق هنا أيضاً. راجع docs/buildings_army.md.

typedef Cost = Map<String, int>;

Cost _scaleCost(Cost base, double growth, int steps) =>
    base.map((k, v) => MapEntry(k, (v * math.pow(growth, steps)).round()));

double _scaleMinutes(double base, double growth, int steps) => base * math.pow(growth, steps);

Cost _parseCost(Object? raw) {
  final map = (raw as Map?)?.cast<String, dynamic>() ?? const {};
  return map.map((k, v) => MapEntry(k, (v as num).toInt()));
}

/// كلفة ووقت خطوة بناء/ترقية واحدة.
class UpgradeSpec {
  final Cost cost;
  final double minutes;
  const UpgradeSpec(this.cost, this.minutes);

  Duration get duration => Duration(milliseconds: (minutes * 60000).round());
}

/// معادلة ترقية مركز القيادة (`hqUpgrade`) + أي قيمة صريحة لمستوى معيّن.
class HqUpgradeFormula {
  final Cost baseCost;
  final double baseTimeMinutes;
  final double costGrowth;
  final double timeGrowth;
  final int maxLevel;
  final Map<int, Cost> costOverrides;
  final Map<int, double> timeOverrides;

  const HqUpgradeFormula({
    required this.baseCost,
    required this.baseTimeMinutes,
    required this.costGrowth,
    required this.timeGrowth,
    required this.maxLevel,
    required this.costOverrides,
    required this.timeOverrides,
  });

  static HqUpgradeFormula? fromConfig(Map<String, dynamic> data) {
    final raw = (data['hqUpgrade'] as Map?)?.cast<String, dynamic>();
    if (raw == null) return null;
    int? levelOf(String key) => int.tryParse(key.replaceFirst('level', ''));
    final costOverrides = <int, Cost>{};
    ((data['hqUpgradeCost'] as Map?)?.cast<String, dynamic>() ?? {}).forEach((k, v) {
      final level = levelOf(k);
      if (level != null) costOverrides[level] = _parseCost(v);
    });
    final timeOverrides = <int, double>{};
    ((data['hqUpgradeTimeMinutes'] as Map?)?.cast<String, dynamic>() ?? {}).forEach((k, v) {
      final level = levelOf(k);
      if (level != null && v is num) timeOverrides[level] = v.toDouble();
    });
    return HqUpgradeFormula(
      baseCost: _parseCost(raw['baseCost']),
      baseTimeMinutes: (raw['baseTimeMinutes'] as num).toDouble(),
      costGrowth: (raw['costGrowth'] as num).toDouble(),
      timeGrowth: (raw['timeGrowth'] as num).toDouble(),
      maxLevel: (raw['maxLevel'] as num).toInt(),
      costOverrides: costOverrides,
      timeOverrides: timeOverrides,
    );
  }

  /// null = ما بعده مستوى.
  UpgradeSpec? specFor(int targetLevel) {
    if (targetLevel < 2 || targetLevel > maxLevel) return null;
    final steps = targetLevel - 2;
    return UpgradeSpec(
      costOverrides[targetLevel] ?? _scaleCost(baseCost, costGrowth, steps),
      timeOverrides[targetLevel] ?? _scaleMinutes(baseTimeMinutes, timeGrowth, steps),
    );
  }
}

/// إنتاج مبنى (`buildings.<id>.production`) — نفس productionSpec و
/// accruedProduction بـfunctions/game_rules.js.
class ProductionDef {
  final String output;
  final double baseRatePerHour;
  final double rateGrowth;
  final double capacityHours;

  /// كمية كل مورد مدخل لكل وحدة ناتجة.
  final Map<String, double> inputs;

  const ProductionDef({
    required this.output,
    required this.baseRatePerHour,
    required this.rateGrowth,
    required this.capacityHours,
    required this.inputs,
  });

  static ProductionDef? fromConfig(Object? raw) {
    final m = (raw as Map?)?.cast<String, dynamic>();
    final output = m?['output'] as String?;
    final rate = m?['baseRatePerHour'] as num?;
    final growth = m?['rateGrowth'] as num?;
    final cap = m?['capacityHours'] as num?;
    if (m == null || output == null || rate == null || growth == null || cap == null) return null;
    final inputs = <String, double>{};
    ((m['inputs'] as Map?)?.cast<String, dynamic>() ?? {}).forEach((k, v) {
      if (v is num && v > 0) inputs[k] = v.toDouble();
    });
    return ProductionDef(
      output: output,
      baseRatePerHour: rate.toDouble(),
      rateGrowth: growth.toDouble(),
      capacityHours: cap.toDouble(),
      inputs: inputs,
    );
  }

  double ratePerHour(int level) => level < 1 ? 0 : baseRatePerHour * math.pow(rateGrowth, level - 1);

  /// أقصى ما يتجمّع بالمبنى بمستوى معيّن.
  int capacity(int level) => (ratePerHour(level) * capacityHours).floor();

  /// المتجمّع الآن من [since] (بعد قص السعة).
  int accrued(int level, DateTime? since, DateTime now) {
    if (since == null || level < 1 || !now.isAfter(since)) return 0;
    final cap = Duration(milliseconds: (capacityHours * 3600000).round());
    final from = now.difference(since) > cap ? now.subtract(cap) : since;
    return (now.difference(from).inMilliseconds / 3600000 * ratePerHour(level)).floor();
  }

  /// كم يتحول فعلاً حسب المدخلات الموجودة عند اللاعب.
  int collectable(int accrued, int Function(String resource) balance) {
    var amount = accrued;
    inputs.forEach((resource, perUnit) => amount = math.min(amount, (balance(resource) / perUnit).floor()));
    return amount;
  }
}

/// تعريف مبنى من `buildings.<id>` بالإعدادات.
class BuildingDef {
  final String id;
  final String displayName;
  final String description;
  final String icon;
  final int order;
  final int unlockHqLevel;
  final Cost baseCost;
  final double baseTimeMinutes;
  final double costGrowth;
  final double timeGrowth;
  final int maxLevel;

  /// زيادة سرعة التدريب لكل مستوى بعد الأول (0.05 = +5%)، للمباني اللي تدرّب.
  final double trainingSpeedBonusPerLevel;

  /// رقم مكان المبنى بشاشة القاعدة (`baseSlot`). بدونه يأخذ أول مكان فاضي حسب `order`.
  final int? baseSlot;

  /// دقائق كل مستوى من الجدول (`timeTableMinutes.level<n>` بالمبنى، وإلا
  /// بـ`buildingGrowth`). المستوى اللي ما بالجدول ياخذ المعادلة.
  final Map<int, double> timeTable;

  /// مضاعف كلفة كل مستوى نسبة للمستوى 1 (`costMultiplierTable.level<n>`).
  /// المستوى اللي ما بالجدول ياخذ معادلة `costGrowth`.
  final Map<int, double> costMultipliers;

  /// إنتاج المبنى لو هو مبنى إنتاج.
  final ProductionDef? production;

  /// سعة دفعة التدريب لكل مستوى (`trainingCapacityTable.level<n>`).
  final Map<int, int> trainingCapacity;

  /// لمسبك الدفاعات: عدد مواقع الأبراج المفتوحة بكل مستوى (`towerSlotsTable`).
  final Map<int, int> towerSlots;

  const BuildingDef({
    required this.id,
    required this.displayName,
    required this.description,
    required this.icon,
    required this.order,
    required this.unlockHqLevel,
    required this.baseCost,
    required this.baseTimeMinutes,
    required this.costGrowth,
    required this.timeGrowth,
    required this.maxLevel,
    required this.trainingSpeedBonusPerLevel,
    this.baseSlot,
    this.timeTable = const {},
    this.costMultipliers = const {},
    this.production,
    this.trainingCapacity = const {},
    this.towerSlots = const {},
  });

  /// مضاعف سرعة التدريب بمستوى معيّن — نفس حساب functions/army.js.
  double trainingSpeedAt(int level) => 1 + trainingSpeedBonusPerLevel * math.max(0, level - 1);

  /// سعة الدفعة الواحدة بمستوى معيّن (`trainingCapacityTable`)، 0 لو ما يدرّب.
  int trainingCapacityAt(int level) => trainingCapacity[level] ?? 0;

  /// ثواني تدريب الوحدة بعد سرعة المبنى، مقرّبة لعُشر ثانية مثل السيرفر.
  double trainSecondsAt(double baseSeconds, int level) => (baseSeconds / trainingSpeedAt(level) * 10).round() / 10;

  /// المستوى 1 = البناء نفسه بالكلفة الأساسية.
  UpgradeSpec specFor(int targetLevel) => UpgradeSpec(
        costMultipliers.containsKey(targetLevel)
            ? _scaleCost(baseCost, costMultipliers[targetLevel]!, 1)
            : _scaleCost(baseCost, costGrowth, targetLevel - 1),
        timeTable[targetLevel] ?? _scaleMinutes(baseTimeMinutes, timeGrowth, targetLevel - 1),
      );

  /// يقرأ كل المباني المفعّلة مرتبة حسب `order`. مبنى ناقص الحقول يُتجاهل
  /// (السيرفر يرفضه أيضاً).
  static List<BuildingDef> listFromConfig(Map<String, dynamic> data) {
    final growth = (data['buildingGrowth'] as Map?)?.cast<String, dynamic>();
    final raw = (data['buildings'] as Map?)?.cast<String, dynamic>();
    if (growth == null || raw == null) return const [];
    final globalMax = (growth['maxLevel'] as num).toInt();
    final globalTable = _parseTimeTable(growth['timeTableMinutes']);
    final globalCost = _parseTimeTable(growth['costMultiplierTable']);
    final defs = <BuildingDef>[];
    raw.forEach((id, value) {
      final d = (value as Map?)?.cast<String, dynamic>();
      if (d == null || d['enabled'] == false) return;
      final unlock = d['unlockHqLevel'] as num?;
      final baseTime = d['baseTimeMinutes'] as num?;
      if (unlock == null || baseTime == null || d['baseCost'] == null) return;
      defs.add(BuildingDef(
        id: id,
        displayName: d['displayName'] as String? ?? id,
        description: d['description'] as String? ?? '',
        icon: d['icon'] as String? ?? id,
        order: (d['order'] as num?)?.toInt() ?? 999,
        unlockHqLevel: unlock.toInt(),
        baseCost: _parseCost(d['baseCost']),
        baseTimeMinutes: baseTime.toDouble(),
        costGrowth: ((d['costGrowth'] ?? growth['costGrowth']) as num).toDouble(),
        timeGrowth: ((d['timeGrowth'] ?? growth['timeGrowth']) as num).toDouble(),
        maxLevel: math.min(((d['maxLevel'] ?? globalMax) as num).toInt(), globalMax),
        trainingSpeedBonusPerLevel: (d['trainingSpeedBonusPerLevel'] as num?)?.toDouble() ?? 0,
        baseSlot: (d['baseSlot'] as num?)?.toInt(),
        timeTable: {...globalTable, ..._parseTimeTable(d['timeTableMinutes'])},
        costMultipliers: {...globalCost, ..._parseTimeTable(d['costMultiplierTable'])},
        production: ProductionDef.fromConfig(d['production']),
        trainingCapacity: _parseTimeTable(d['trainingCapacityTable']).map((k, v) => MapEntry(k, v.round())),
        towerSlots: _parseTimeTable(d['towerSlotsTable']).map((k, v) => MapEntry(k, v.round())),
      ));
    });
    defs.sort((a, b) => a.order.compareTo(b.order));
    return defs;
  }
}

/// `{level<n>: رقم}` → `{n: رقم}`، نفس مفاتيح السيرفر (جداول الوقت والكلفة).
Map<int, double> _parseTimeTable(Object? raw) {
  final table = <int, double>{};
  ((raw as Map?)?.cast<String, dynamic>() ?? {}).forEach((k, v) {
    final level = int.tryParse(k.replaceFirst('level', ''));
    if (level != null && v is num) table[level] = v.toDouble();
  });
  return table;
}

/// تعريف وحدة من `units.<id>` بالإعدادات (المواصفات 6.1).
class UnitDef {
  final String id;
  final String displayName;
  final String role;
  final String trainedIn;
  final int requiresBuildingLevel;

  /// كلفة الوحدة الواحدة، وقد تكون كسرية (على غرار Whiteout Survival).
  final Map<String, double> cost;
  final double trainSeconds;
  final int storage;
  final int attack;
  final int defense;
  final int health;

  /// سرعة المسير (المواصفات 10.3). الجيش يمشي بسرعة أبطأ وحدة فيه.
  final double speedKmh;
  final int order;
  final bool enabled;
  final String? lockedReason;

  const UnitDef({
    required this.id,
    required this.displayName,
    required this.role,
    required this.trainedIn,
    required this.requiresBuildingLevel,
    required this.cost,
    required this.trainSeconds,
    required this.storage,
    required this.attack,
    required this.defense,
    required this.health,
    this.speedKmh = 0,
    required this.order,
    required this.enabled,
    required this.lockedReason,
  });

  /// كلفة دفعة من [count] وحدة: كلفة الوحدة × العدد مقرّبةً للأعلى، مثل السيرفر.
  Cost costFor(int count) {
    final total = <String, int>{};
    cost.forEach((resource, perUnit) {
      final amount = (perUnit * count - 1e-9).ceil();
      if (amount > 0) total[resource] = amount;
    });
    return total;
  }

  /// أكبر عدد تكفيه الموارد الحالية.
  int affordable(int Function(String resource) balance) {
    var n = 1 << 30;
    cost.forEach((resource, perUnit) {
      if (perUnit > 0) n = math.min(n, (balance(resource) / perUnit + 1e-9).floor());
    });
    return n;
  }

  static Map<String, UnitDef> mapFromConfig(Map<String, dynamic> data) {
    final raw = (data['units'] as Map?)?.cast<String, dynamic>() ?? const {};
    final units = <String, UnitDef>{};
    raw.forEach((id, value) {
      final d = (value as Map?)?.cast<String, dynamic>();
      if (d == null || d['trainedIn'] == null || d['storage'] == null || d['trainSeconds'] == null) {
        return;
      }
      int n(String key) => (d[key] as num?)?.toInt() ?? 0;
      units[id] = UnitDef(
        id: id,
        displayName: d['displayName'] as String? ?? id,
        role: d['role'] as String? ?? '',
        trainedIn: d['trainedIn'] as String,
        requiresBuildingLevel: (d['requiresBuildingLevel'] as num?)?.toInt() ?? 1,
        cost: ((d['cost'] as Map?)?.cast<String, dynamic>() ?? const {})
            .map((k, v) => MapEntry(k, (v as num).toDouble())),
        trainSeconds: (d['trainSeconds'] as num).toDouble(),
        storage: n('storage'),
        attack: n('attack'),
        defense: n('defense'),
        health: n('health'),
        speedKmh: (d['speedKmh'] as num?)?.toDouble() ?? 0,
        order: (d['order'] as num?)?.toInt() ?? 999,
        enabled: d['enabled'] != false,
        lockedReason: d['lockedReason'] as String?,
      );
    });
    return units;
  }
}

/// سعة الجيش (المواصفات 8.3): base + perLevelSquared × المستوى².
class ArmyCapacityFormula {
  final int base;
  final int perLevelSquared;
  const ArmyCapacityFormula(this.base, this.perLevelSquared);

  static ArmyCapacityFormula? fromConfig(Map<String, dynamic> data) {
    final raw = (data['armyCapacity'] as Map?)?.cast<String, dynamic>();
    if (raw == null) return null;
    return ArmyCapacityFormula((raw['base'] as num).toInt(), (raw['perLevelSquared'] as num).toInt());
  }

  int capacityAt(int hqLevel) => base + perLevelSquared * hqLevel * hqLevel;
}

/// دفعة تدريب: وحدة تطلع كل [secondsPerUnit] ابتداءً من [startAt].
class TrainingBatch {
  final String unitId;
  final int count;
  final DateTime startAt;
  final double secondsPerUnit;

  const TrainingBatch({
    required this.unitId,
    required this.count,
    required this.startAt,
    required this.secondsPerUnit,
  });

  Duration get _unit => Duration(milliseconds: (secondsPerUnit * 1000).round());
  DateTime get endAt => startAt.add(_unit * count);

  int doneAt(DateTime now) {
    if (!now.isAfter(startAt)) return 0;
    return math.min(count, now.difference(startAt).inMilliseconds ~/ _unit.inMilliseconds);
  }

  static TrainingBatch? fromMap(Object? raw) {
    final m = (raw as Map?)?.cast<String, dynamic>();
    if (m == null) return null;
    final startAt = m['startAt'] as num?;
    final count = m['count'] as num?;
    final sec = m['secondsPerUnit'] as num?;
    final unitId = m['unitId'] as String?;
    if (startAt == null || count == null || sec == null || unitId == null) return null;
    return TrainingBatch(
      unitId: unitId,
      count: count.toInt(),
      startAt: DateTime.fromMillisecondsSinceEpoch(startAt.toInt()),
      secondsPerUnit: sec.toDouble(),
    );
  }
}

/// إعدادات العامل الثاني (`secondBuilder`، المواصفات 17.1).
class SecondBuilderConfig {
  final double trialHours;
  final double rentHours;
  final int rentGemPrice;
  const SecondBuilderConfig(this.trialHours, this.rentHours, this.rentGemPrice);

  static SecondBuilderConfig? fromConfig(Map<String, dynamic> data) {
    final raw = (data['secondBuilder'] as Map?)?.cast<String, dynamic>();
    if (raw == null) return null;
    return SecondBuilderConfig(
      (raw['trialHours'] as num).toDouble(),
      (raw['rentHours'] as num).toDouble(),
      (raw['rentGemPrice'] as num).toInt(),
    );
  }
}

/// حالة عمّال اللاعب من `users/{uid}.builders`.
class BuildersState {
  final DateTime? secondTrialStartedAt;
  final DateTime? secondUntil;
  final bool secondPermanent;
  const BuildersState({this.secondTrialStartedAt, this.secondUntil, this.secondPermanent = false});

  static const empty = BuildersState();

  static BuildersState fromMap(Object? raw) {
    final m = (raw as Map?)?.cast<String, dynamic>();
    if (m == null) return empty;
    DateTime? at(String key) {
      final v = m[key];
      return v is num ? DateTime.fromMillisecondsSinceEpoch(v.toInt()) : null;
    }

    return BuildersState(
      secondTrialStartedAt: at('secondTrialStartedAt'),
      secondUntil: at('secondUntil'),
      secondPermanent: m['secondPermanent'] == true,
    );
  }

  bool get trialUsed => secondTrialStartedAt != null;
  bool secondActiveAt(DateTime now) => secondPermanent || (secondUntil?.isAfter(now) ?? false);
}

/// نوع برج من `towers.<id>` بالإعدادات (المواصفات 5.1).
class TowerDef {
  final String id;
  final String displayName;
  final String damageType;
  final String role;
  final String icon;
  final int order;
  final bool enabled;
  final String? lockedReason;
  final Cost buildCost;
  final double buildMinutes;

  /// الأرقام الأساسية بمستوى التقنية 1: الضرر بالثانية، الدفاع، الصحة، المدى (هكس).
  final double dps;
  final double defense;
  final double health;
  final int range;

  /// كلفة إضافية لمستويات تقنية معيّنة (مثل البيانات المشفرة لمدفع النبض 6-10).
  final Map<int, Cost> techExtraCost;

  const TowerDef({
    required this.id,
    required this.displayName,
    required this.damageType,
    required this.role,
    required this.icon,
    required this.order,
    required this.enabled,
    required this.lockedReason,
    required this.buildCost,
    required this.buildMinutes,
    required this.dps,
    required this.defense,
    required this.health,
    required this.range,
    required this.techExtraCost,
  });

  Duration get buildDuration => Duration(milliseconds: (buildMinutes * 60000).round());

  static List<TowerDef> listFromConfig(Map<String, dynamic> data) {
    final raw = (data['towers'] as Map?)?.cast<String, dynamic>() ?? const {};
    final list = <TowerDef>[];
    raw.forEach((id, value) {
      final d = (value as Map?)?.cast<String, dynamic>();
      if (d == null || d['buildCost'] == null || d['buildMinutes'] == null) return;
      final stats = (d['stats'] as Map?)?.cast<String, dynamic>() ?? const {};
      double stat(String k) => (stats[k] as num?)?.toDouble() ?? 0;
      final extra = <int, Cost>{};
      ((d['techExtraCost'] as Map?)?.cast<String, dynamic>() ?? {}).forEach((k, v) {
        final level = int.tryParse(k.replaceFirst('level', ''));
        if (level != null) extra[level] = _parseCost(v);
      });
      list.add(TowerDef(
        id: id,
        displayName: d['displayName'] as String? ?? id,
        damageType: d['damageType'] as String? ?? '',
        role: d['role'] as String? ?? '',
        icon: d['icon'] as String? ?? id,
        order: (d['order'] as num?)?.toInt() ?? 999,
        enabled: d['enabled'] != false,
        lockedReason: d['lockedReason'] as String?,
        buildCost: _parseCost(d['buildCost']),
        buildMinutes: (d['buildMinutes'] as num).toDouble(),
        dps: stat('dps'),
        defense: stat('defense'),
        health: stat('health'),
        range: stat('range').round(),
        techExtraCost: extra,
      ));
    });
    list.sort((a, b) => a.order.compareTo(b.order));
    return list;
  }
}

/// تقنية الأبراج (`towerTech`، المواصفات 6.2): نمو الأرقام لكل مستوى، وكلفة
/// كل مستوى كمضاعف لكلفة بناء البرج، ووقته، ومستوى المسبك المطلوب.
class TowerTechConfig {
  final int maxLevel;
  final double attackGrowth;
  final double healthGrowth;
  final double defenseGrowth;
  final Map<int, double> costMultipliers;
  final Map<int, double> timeMinutes;
  final Map<int, double> requiresFoundryLevel;

  const TowerTechConfig({
    required this.maxLevel,
    required this.attackGrowth,
    required this.healthGrowth,
    required this.defenseGrowth,
    required this.costMultipliers,
    required this.timeMinutes,
    required this.requiresFoundryLevel,
  });

  static TowerTechConfig? fromConfig(Map<String, dynamic> data) {
    final raw = (data['towerTech'] as Map?)?.cast<String, dynamic>();
    if (raw == null || raw['maxLevel'] == null) return null;
    final growth = (raw['growth'] as Map?)?.cast<String, dynamic>() ?? const {};
    double g(String k) => (growth[k] as num?)?.toDouble() ?? 1;
    return TowerTechConfig(
      maxLevel: (raw['maxLevel'] as num).toInt(),
      attackGrowth: g('attack'),
      healthGrowth: g('health'),
      defenseGrowth: g('defense'),
      costMultipliers: _parseTimeTable(raw['costMultiplierTable']),
      timeMinutes: _parseTimeTable(raw['timeTableMinutes']),
      requiresFoundryLevel: _parseTimeTable(raw['requiresFoundryLevel']),
    );
  }

  double dpsAt(TowerDef t, int level) => t.dps * math.pow(attackGrowth, level - 1);
  double healthAt(TowerDef t, int level) => t.health * math.pow(healthGrowth, level - 1);
  double defenseAt(TowerDef t, int level) => t.defense * math.pow(defenseGrowth, level - 1);

  int foundryLevelFor(int level) => requiresFoundryLevel[level]?.round() ?? 1;

  /// كلفة ووقت الوصول لمستوى التقنية [level] — مثل startTowerTech بالسيرفر.
  UpgradeSpec? specFor(TowerDef t, int level) {
    final m = costMultipliers[level];
    final minutes = timeMinutes[level];
    if (level > maxLevel || m == null || minutes == null) return null;
    final cost = t.buildCost.map((k, v) => MapEntry(k, (v * m).round()));
    (t.techExtraCost[level] ?? const {}).forEach((k, v) => cost[k] = (cost[k] ?? 0) + v);
    return UpgradeSpec(cost, minutes);
  }
}
