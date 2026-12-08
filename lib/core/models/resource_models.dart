import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:latlong2/latlong.dart';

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
  final DateTime returnAt;
  final String status; // "enRoute" | "collected"
  final int? quantity;
  final int? critTier;

  const ConvoyModel({
    required this.id,
    required this.fieldId,
    required this.resourceType,
    required this.distanceKm,
    required this.departAt,
    required this.arriveAtFieldAt,
    required this.returnAt,
    required this.status,
    this.quantity,
    this.critTier,
  });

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
      returnAt: tsOrNow('returnAt'),
      status: data['status'] as String? ?? 'enRoute',
      quantity: (data['quantity'] as num?)?.toInt(),
      critTier: (data['critTier'] as num?)?.toInt(),
    );
  }

  /// نسبة إتمام الرحلة (0.0 عند الإرسال، 1.0 عند العودة) — لاستيفاء موقع
  /// أيقونة العربة المتحركة على الخريطة خطياً بين القاعدة والحقل ورجوعاً.
  double progressFraction() {
    final total = returnAt.difference(departAt).inMilliseconds;
    if (total <= 0) return 1.0;
    final elapsed = DateTime.now().difference(departAt).inMilliseconds;
    return (elapsed / total).clamp(0.0, 1.0);
  }
}

/// مكافأة عربة عادت واستُلمت — تُبثّ من `ResourceService.rewards` لتعرضها
/// الواجهة. الاستلام تلقائي بالخلفية، فبلا هذا لن يعرف اللاعب أنه ربح شيئاً.
class ConvoyReward {
  final String resourceType;
  final int quantity;
  final int critTier; // 1 = عادي، 2 = ×2، 3 = ×3

  const ConvoyReward({
    required this.resourceType,
    required this.quantity,
    required this.critTier,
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

  String resourceName(String resource) => resourceDisplayName[resource] ?? resource;

  const GameConfigModel({
    required this.resourceIconPath,
    required this.resourceHaloColor,
    required this.dailyCapConvoyPerResource,
    required this.convoyConcurrentLimit,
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
    );
  }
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
