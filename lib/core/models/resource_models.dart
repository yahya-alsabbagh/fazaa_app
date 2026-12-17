import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:latlong2/latlong.dart';

import 'chat_models.dart';
import 'combat.dart';
import 'game_rules.dart';

/// حقل مورد واحد (Layer B — حقول الموارد اليومية). معرّف المستند = فهرس H3
/// (سداسي عشري)، مطابق تماماً لما يبذره `ensureResourceFieldsNearby`.
class ResourceFieldModel {
  final String id; // h3Index (hex string), نفس معرّف المستند
  final String resourceType;
  final bool active;

  const ResourceFieldModel({
    required this.id,
    required this.resourceType,
    required this.active,
  });

  factory ResourceFieldModel.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? {};
    return ResourceFieldModel(
      id: doc.id,
      resourceType: data['resourceType'] as String? ?? 'iron',
      active: data['active'] as bool? ?? true,
    );
  }
}

/// عربة جمع موارد واحدة (تخص اللاعب الحالي فقط — راجع firestore.rules).
class ConvoyModel {
  final String id;
  final String fieldId;
  final String resourceType;
  final double distanceKm;
  final DateTime departAt;
  final DateTime arriveAtFieldAt;

  /// نهاية الجمع عند الحقل؛ بعدها تبدأ العودة (يساوي [arriveAtFieldAt] في
  /// العربات القديمة التي لم يكن فيها جمع).
  final DateTime gatherEndsAt;
  final DateTime returnAt;
  final String status; // "enRoute" | "collected"
  final int? quantity;
  final int? critTier;

  /// معامل الحمولة (قيمة حصادة بالحضور × المعامل). بعد الاسترجاع يصبح ما جُمع فعلاً.
  final double loadMultiplier;

  /// إذا استُرجعت في طريق الذهاب: نسبة ما قطعته من الطريق قبل أن تعود.
  final double? turnFraction;

  /// استُرجعت قبل انتهاء وقتها.
  final bool recalled;

  const ConvoyModel({
    required this.id,
    required this.fieldId,
    required this.resourceType,
    required this.distanceKm,
    required this.departAt,
    required this.arriveAtFieldAt,
    DateTime? gatherEndsAt,
    required this.returnAt,
    required this.status,
    this.quantity,
    this.critTier,
    this.loadMultiplier = 0,
    this.turnFraction,
    this.recalled = false,
  }) : gatherEndsAt = gatherEndsAt ?? arriveAtFieldAt;

  bool get isEnRoute => status == 'enRoute';
  bool get hasReturned => DateTime.now().isAfter(returnAt);

  factory ConvoyModel.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? {};
    DateTime tsOrNow(String key) {
      final ts = data[key];
      return ts is Timestamp ? ts.toDate() : DateTime.now();
    }

    return ConvoyModel(
      id: doc.id,
      fieldId: data['fieldId'] as String? ?? '',
      resourceType: data['resourceType'] as String? ?? 'iron',
      distanceKm: (data['distanceKm'] as num?)?.toDouble() ?? 0,
      departAt: tsOrNow('departAt'),
      arriveAtFieldAt: tsOrNow('arriveAtFieldAt'),
      gatherEndsAt: data['gatherEndsAt'] is Timestamp ? (data['gatherEndsAt'] as Timestamp).toDate() : null,
      returnAt: tsOrNow('returnAt'),
      status: data['status'] as String? ?? 'enRoute',
      quantity: (data['quantity'] as num?)?.toInt(),
      critTier: (data['critTier'] as num?)?.toInt(),
      loadMultiplier: (data['loadMultiplier'] as num?)?.toDouble() ?? 0,
      turnFraction: (data['turnFraction'] as num?)?.toDouble(),
      recalled: data['recalledAt'] != null,
    );
  }

  /// يمكن استرجاعها: ما زالت في طريق الذهاب أو تجمع عند الحقل.
  bool get canRecall => isEnRoute && DateTime.now().isBefore(gatherEndsAt);

  /// نسبة ما جمعته حتى الآن من حمولتها الكاملة (0 في طريق الذهاب).
  double get gatheredFraction {
    final now = DateTime.now();
    if (now.isBefore(arriveAtFieldAt)) return 0;
    final total = gatherEndsAt.difference(arriveAtFieldAt).inMilliseconds;
    if (total <= 0 || !now.isBefore(gatherEndsAt)) return 1;
    return now.difference(arriveAtFieldAt).inMilliseconds / total;
  }

  /// مرحلة الرحلة: 0..0.5 ذهاب، 0.5 ثابتة أثناء الجمع عند الحقل، 0.5..1 عودة.
  /// تُستخدم لاستيفاء موقع أيقونة العربة على الخريطة بين القاعدة والحقل.
  double progressFraction() {
    final now = DateTime.now();
    double leg(DateTime from, DateTime to) {
      final total = to.difference(from).inMilliseconds;
      if (total <= 0) return 1.0;
      return (now.difference(from).inMilliseconds / total).clamp(0.0, 1.0);
    }

    if (now.isBefore(arriveAtFieldAt)) return 0.5 * leg(departAt, arriveAtFieldAt);
    if (now.isBefore(gatherEndsAt)) return 0.5;
    final turn = turnFraction;
    if (turn != null) {
      // استُرجعت قبل الوصول: تعود من موضعها (نسبة [turn] من الطريق) إلى القاعدة.
      return 0.5 + (1 - turn * (1 - leg(gatherEndsAt, returnAt))) / 2;
    }
    return 0.5 + 0.5 * leg(gatherEndsAt, returnAt);
  }

  /// العربة واقفة عند الحقل تجمع الآن.
  bool get isGathering {
    final now = DateTime.now();
    return !now.isBefore(arriveAtFieldAt) && now.isBefore(gatherEndsAt);
  }

  /// الموعد الذي يعدّ إليه العدّاد: الوصول، ثم نهاية الجمع، ثم العودة.
  DateTime get nextMilestone {
    final now = DateTime.now();
    if (now.isBefore(arriveAtFieldAt)) return arriveAtFieldAt;
    if (now.isBefore(gatherEndsAt)) return gatherEndsAt;
    return returnAt;
  }
}

/// مكافأة عربة عادت واستُلمت — تُبثّ من `ResourceService.rewards` لتعرضها
/// الواجهة. الاستلام تلقائي بالخلفية، فبلا هذا لن يعرف اللاعب أنه ربح شيئاً.
class ConvoyReward {
  final String resourceType;
  final int quantity;
  final int critTier; // 1 = عادي، 2 = ×2، 3 = ×3

  /// true = عربة عادت، false = حصاد بالحضور.
  final bool fromConvoy;

  const ConvoyReward({
    required this.resourceType,
    required this.quantity,
    required this.critTier,
    this.fromConvoy = true,
  });
}

/// إعدادات اللعبة المركزية (`config/game_core_config`) — القيم الوحيدة التي
/// يحتاجها العميل مباشرة (عرض بصري وحدود واجهة)؛ كل الحسابات الفعلية تتم
/// سيرفرياً حصراً (راجع resources.js).
class GameConfigModel {
  final Map<String, String> resourceIconPath;
  final Map<String, int> resourceHaloColor; // ARGB int
  final int dailyCapConvoyPerResource;
  final int convoyConcurrentLimit;

  /// أقصى عدد من العربات الإضافية التي يفتحها العرض الخاص فوق المجانية (د25).
  final int convoyExtraSlotsMax;

  /// حد العربات المتزامنة للاعب يملك [extraSlots] عربة إضافية.
  int convoySlotsFor(int extraSlots) => convoyConcurrentLimit + extraSlots.clamp(0, convoyExtraSlotsMax);

  /// احتمال وجود حقل مورد بكل خلية H3 (0-100). عند دقة 9 تتباعد مراكز
  /// الخلايا ~300م، فقيمة 100 = حقل بكل خلية = أكثف توزيع ممكن.
  /// يجب أن يطابق ما يقرأه السيرفر بـfunctions/resources.js تماماً.
  final double resourceDensityPercent;

  /// أوزان اختيار نوع المورد — يستخدمها المولّد الحتمي على الطرفين.
  final Map<String, double> resourceSpawnRatio;

  /// مدة الضغط المستمر لإتمام الحصاد بالحضور الفعلي (ثوانٍ).
  final int harvestChannelDurationSeconds;

  /// معادلة ترقية مركز القيادة (null لو ناقصة بالإعدادات).
  final HqUpgradeFormula? hqUpgrade;

  /// المباني المفعّلة مرتبة للعرض (`buildings`).
  final List<BuildingDef> buildings;

  /// الوحدات القابلة للتدريب (`units`).
  final Map<String, UnitDef> units;

  final ArmyCapacityFormula? armyCapacity;

  /// العمّال الدائمين للكل (مركز القيادة والمباني يشتغلون عليهم سوية).
  final int buildQueueSlots;

  /// العامل الثاني: التجربة والإيجار بالجواهر (المواصفات 17.1).
  final SecondBuilderConfig? secondBuilder;

  /// الأسماء المعروضة للموارد (المواصفات 0.2).
  final Map<String, String> resourceDisplayName;

  /// سرعة العربة ومعامل التعرّج: نفس معادلة السيرفر لوقت الرحلة، يستخدمها
  /// العميل حتى تبين العربة فوراً لحظة الإرسال (null = تنتظر رد السيرفر).
  final double? convoySpeedKmh;
  final double? convoyCircuityFactor;

  /// خيارات مدة الجمع للعربة (`convoyGatherOptions`): كل خيار مدة بالساعات
  /// ومعامل حمولة يُضرب بقيمة الحصاد بالحضور.
  final List<ConvoyGatherOption> convoyGatherOptions;

  /// قيمة الحصاد الأساسية لكل مورد ونموها مع مستوى مركز القيادة، لعرض
  /// الحمولة المتوقعة قبل الإرسال (السيرفر هو المرجع).
  final Map<String, double> resourceBaseQuantity;
  final double harvestLevelGrowth;

  /// قيمة حصاد واحد بالحضور (بلا الحصاد الحرج وبونص الموطن).
  double harvestValue(String resource, int hqLevel) =>
      (resourceBaseQuantity[resource] ?? 0) * math.pow(harvestLevelGrowth, math.max(0, hqLevel - 1));

  /// أقصى عدد دفعات في طابور مبنى التدريب الواحد (`trainingQueueMaxBatches`).
  final int trainingQueueMaxBatches;

  /// أنواع الأبراج وتقنيتها (المواصفات 5، 6.2).
  final List<TowerDef> towers;
  final TowerTechConfig? towerTech;

  /// إعدادات القتال (null لو ناقصة بالإعدادات).
  final BattleConfig? battle;

  /// إعدادات الدردشة (null لو ناقصة بالإعدادات).
  final ChatConfig? chat;

  String resourceName(String resource) => resourceDisplayName[resource] ?? resource;

  const GameConfigModel({
    required this.resourceIconPath,
    required this.resourceHaloColor,
    required this.dailyCapConvoyPerResource,
    required this.convoyConcurrentLimit,
    required this.convoyExtraSlotsMax,
    required this.resourceDensityPercent,
    required this.resourceSpawnRatio,
    required this.harvestChannelDurationSeconds,
    required this.hqUpgrade,
    required this.buildings,
    required this.units,
    required this.armyCapacity,
    required this.buildQueueSlots,
    required this.secondBuilder,
    required this.resourceDisplayName,
    this.convoySpeedKmh,
    this.convoyCircuityFactor,
    this.convoyGatherOptions = const [],
    this.resourceBaseQuantity = const {},
    this.harvestLevelGrowth = 1,
    this.trainingQueueMaxBatches = 1,
    this.towers = const [],
    this.towerTech,
    this.battle,
    this.chat,
  });

  factory GameConfigModel.fromMap(Map<String, dynamic> data) {
    final iconPathRaw = (data['resourceIconPath'] as Map?)?.cast<String, dynamic>() ?? {};
    final haloColorRaw = (data['resourceHaloColor'] as Map?)?.cast<String, dynamic>() ?? {};
    final spawnRatioRaw = (data['resourceSpawnRatio'] as Map?)?.cast<String, dynamic>() ?? {};
    return GameConfigModel(
      resourceIconPath: iconPathRaw.map((k, v) => MapEntry(k, v as String)),
      resourceHaloColor: haloColorRaw.map((k, v) => MapEntry(k, (v as num).toInt())),
      dailyCapConvoyPerResource: (data['dailyCapConvoyPerResource'] as num?)?.toInt() ?? 8,
      convoyConcurrentLimit: (data['convoyConcurrentLimit'] as num?)?.toInt() ?? 2,
      convoyExtraSlotsMax: (data['convoyExtraSlotsMax'] as num?)?.toInt() ?? 0,
      resourceDensityPercent:
          ((data['resourceDensityPercent'] as num?)?.toDouble() ?? 100).clamp(0.0, 100.0),
      resourceSpawnRatio: spawnRatioRaw.map((k, v) => MapEntry(k, (v as num).toDouble())),
      harvestChannelDurationSeconds:
          (data['harvestChannelDurationSeconds'] as num?)?.toInt() ?? 7,
      hqUpgrade: HqUpgradeFormula.fromConfig(data),
      buildings: BuildingDef.listFromConfig(data),
      units: UnitDef.mapFromConfig(data),
      armyCapacity: ArmyCapacityFormula.fromConfig(data),
      buildQueueSlots: (data['buildQueueSlots'] as num?)?.toInt() ?? 1,
      secondBuilder: SecondBuilderConfig.fromConfig(data),
      resourceDisplayName: ((data['resourceDisplayName'] as Map?)?.cast<String, dynamic>() ?? {})
          .map((k, v) => MapEntry(k, v as String)),
      convoySpeedKmh: (data['convoySpeedKmh'] as num?)?.toDouble(),
      convoyCircuityFactor: (data['convoyCircuityFactor'] as num?)?.toDouble(),
      convoyGatherOptions: ((data['convoyGatherOptions'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => ConvoyGatherOption(
                hours: (m['hours'] as num?)?.toDouble() ?? 0,
                multiplier: (m['multiplier'] as num?)?.toDouble() ?? 0,
              ))
          .where((o) => o.hours > 0 && o.multiplier > 0)
          .toList(growable: false),
      resourceBaseQuantity: ((data['resourceBaseQuantity'] as Map?)?.cast<String, dynamic>() ?? {})
          .map((k, v) => MapEntry(k, (v as num).toDouble())),
      harvestLevelGrowth: (data['harvestLevelGrowth'] as num?)?.toDouble() ?? 1,
      trainingQueueMaxBatches: (data['trainingQueueMaxBatches'] as num?)?.toInt() ?? 1,
      towers: TowerDef.listFromConfig(data),
      towerTech: TowerTechConfig.fromConfig(data),
      battle: BattleConfig.fromConfig(data),
      chat: ChatConfig.fromConfig(data),
    );
  }
}

/// خيار مدة جمع العربة.
class ConvoyGatherOption {
  final double hours;
  final double multiplier;
  const ConvoyGatherOption({required this.hours, required this.multiplier});

  Duration get duration => Duration(minutes: (hours * 60).round());
}

/// مركز خلية H3 (تقريب بسيط: متوسط رؤوس المضلع — كافٍ لسداسي شبه منتظم).
LatLng centroidOf(List<LatLng> boundary) {
  if (boundary.isEmpty) return const LatLng(0, 0);
  var lat = 0.0, lng = 0.0;
  for (final p in boundary) {
    lat += p.latitude;
    lng += p.longitude;
  }
  return LatLng(lat / boundary.length, lng / boundary.length);
}
