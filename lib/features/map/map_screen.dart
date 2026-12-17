import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show rootBundle;
import 'package:pointer_interceptor/pointer_interceptor.dart';
import '../inbox/inbox_screen.dart';
import '../../core/services/inbox_service.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:latlong2/latlong.dart' as latlong2;
import 'package:provider/provider.dart';

import '../../main.dart';
import '../../core/services/location_service.dart';
import '../../core/services/clan_service.dart';
import '../../core/models/combat.dart';
import '../../core/services/combat_service.dart';
import '../../core/services/player_base_service.dart';
import '../../core/services/resource_service.dart';
import '../../core/services/h3_service_interface.dart';
import '../../core/models/resource_models.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/map_style.dart';
import '../../core/utils/marker_generator.dart';
import '../../core/utils/resource_field_generator.dart';
import '../../core/utils/smoothed_position.dart';
import '../../core/utils/returning_player.dart';
import '../clan/clan_screen.dart';
import '../profile/profile_view.dart';
import '../../shared_widgets/guest_banner.dart';
import '../base/base_view_screen.dart';
import '../combat/attack_sheet.dart';
import '../combat/battle_reports.dart';


class MainMapScreen extends StatefulWidget {
  const MainMapScreen({super.key});

  @override
  State<MainMapScreen> createState() => _MainMapScreenState();
}

class _MainMapScreenState extends State<MainMapScreen> with RouteAware {
  bool _isOverlayOpen = false;

  /// لحظة إغلاق آخر لوحة: الضغطة التي تغلق اللوحة قد تصل للخريطة أيضاً، فتُهمل
  /// الضغطات على الحقول والعربات لحظة قصيرة بعد الإغلاق.
  DateTime _sheetClosedAt = DateTime.fromMillisecondsSinceEpoch(0);

  bool get _mapTapsBlocked =>
      _isOverlayOpen || DateTime.now().difference(_sheetClosedAt) < const Duration(milliseconds: 450);
  bool _isRoutePushed = false;
  // ── Map Controller ──────────────────────────────────────
  GoogleMapController? _googleMapController;

  // Default: Baghdad, Iraq
  static const LatLng _baghdad = LatLng(33.3152, 44.3661);

  // ── Location Stream ─────────────────────────────────────
  StreamSubscription<geo.Position>? _locationSub;
  StreamSubscription<ConvoyReward>? _rewardSub;



  geo.Position? _lastPosition;
  bool _isWarRoomMode = false;

  // ── تنعيم حركة اللاعب (SmoothedPosition) ─────────────────
  final SmoothedPosition _smoothed = SmoothedPosition();
  LatLng? _displayPos;
  Timer? _followTimer;
  int _followTick = 0;

  /// الكاميرا تتبع اللاعب: أيقونته ثابتة بوسط الشاشة والخريطة تنزلق تحتها.
  /// يتوقف التتبع إذا حرّك اللاعب الخريطة بنفسه، ويعود بزر "موقعي".
  bool _followMe = true;

  /// مهلة بعد تحريك الكاميرا برمجياً لا يُعدّ فيها ابتعاد الكاميرا تحريكاً
  /// من اللاعب (الانتقال إلى الموقع قد يمر بنقاط بعيدة).
  DateTime _followGraceUntil = DateTime.now();
  Uint8List? _playerDotBytes;
  BitmapDescriptor? _playerDotDescriptor;
  double _currentZoom = 17.0;

  CameraPosition? _initialCamera;

  // The one "fixed perspective" (منظور ثابت) used everywhere the camera
  // needs to land at a close, ground-level view: first launch, and the
  // "locate me" / "go to my base" buttons. Google Maps' flat (non-tilted)
  // web renderer has no real notion of camera altitude to compute this
  // from physically — zoom is the only lever that actually does anything
  // on Web (see _resolveInitialCamera) — so this is simply the single zoom
  // level all three of those places share, kept in one constant so "same
  // perspective as first login" is guaranteed by construction, not by
  // copy-pasting the same number three times.
  static const double _kGroundLevelZoom = 18.5;

  // ── Player Base Placement (Layer A — القاعدة الرئيسية) ──
  // Real-world footprint of a base icon, in meters. This is deliberately
  // well ABOVE the 10m min-distance rule (CLAUDE.md §8) per two rounds of
  // explicit user requests to double it (9m -> 18m -> 36m) — two bases
  // placed at the legal minimum 10m apart now overlap substantially. That
  // trade-off (realistic-looking icon size vs. overlap at the rare
  // minimum-spacing edge case) was an explicit, informed choice, not an
  // oversight.
  static const double _kBaseFootprintMeters = 36.0;

  Uint8List? _myBaseIconBytes;
  Uint8List? _enemyBaseIconBytes;
  // BitmapDescriptor مخبَّأة (لا تُبنى فقط من البايتات الخام) — راجع التعليق
  // فوق _resourceOverlayDescriptorByType لسبب أهمية هذا التخبئة تحديداً.
  // النوع BytesMapBitmap (لا BitmapDescriptor) عمداً: هو نفس نوع الإرجاع
  // الفعلي لـ BitmapDescriptor.bytes(...)، ويرث من MapBitmap ثم
  // BitmapDescriptor، فيصلح لسياقي GroundOverlay.image وMarker.icon معاً.
  BytesMapBitmap? _myBaseIconDescriptor;
  BytesMapBitmap? _enemyBaseIconDescriptor;
  BytesMapBitmap? _truckIconDescriptor;

  // علامتا الجيوش على الخريطة: جيشي، والجيش المعادي القادم نحوي.
  BytesMapBitmap? _myArmyIcon;
  BytesMapBitmap? _enemyArmyIcon;

  // تقارير المعارك المعروفة، حتى يظهر إشعار عند وصول تقرير جديد فقط.
  final Set<String> _knownReportIds = {};
  bool _reportsPrimed = false;
  CombatService? _combat;
  bool _hasShownBuildPrompt = false;
  bool _isPlacingBase = false;
  LatLng? _pendingBasePosition;
  double _placementZoom = _kGroundLevelZoom;
  String? _placementError;

  // ── Player Base Placement (Layer A) ──

  // ── Resource Fields (Layer B — المرحلة 1: عرض + عربة) ──
  // قطر هالة الحقل بالأمتار الواقعية. ضوعف (50م → 100م) بطلب صريح من
  // المستخدم لتوضيح "هالة الجمع" حول المورد. يبقى أصغر من تباعد الخلايا
  // (~300م) فلا تتداخل هالتان، وتبقى شبكة H3 نفسها مخفية تماماً عن اللاعب
  // (أداة فهرسة داخلية فقط، لا عنصر واجهة). أيقونة المورد داخلها لم يتغير
  // حجمها الفعلي — راجع iconFraction بـMarkerGenerator.
  static const double _kResourceFieldFootprintMeters = 100.0;

  // إزاحة تجميلية قصوى (شمال/شرق) عن مركز الخلية الهندسي — تكسر مظهر
  // "الشبكة السداسية الواضحة" الذي يظهر عند رسم كل حقل بدقة على مركز خليته
  // (خصوصاً بكثافة 100%). محدودة تحت ثلث تباعد الخلايا (~300م) لتفادي
  // اقتراب حقلين مجاورين لبعضهما أكثر من اللازم بصرياً.
  static const double _kResourceFieldJitterMeters = 90.0;

  // truck.png صورة جانبية ومقدمتها تتجه غرباً عند rotation=0 (وليس شمالاً).
  // تُستخدم لتصحيح Marker.rotation فتُدار العربة فعلياً نحو وجهتها الحقيقية.
  static const double _kTruckImageFacingBearing = 270.0;

  final H3ServiceBase _h3Service = H3ServiceBase();
  // ⚠️ BitmapDescriptor.bytes(...) لا يطبّق أي مساواة قيمية (لا `==` ولا
  // `hashCode` مُعرَّفان بـBytesMapBitmap إطلاقاً) — فكل استدعاء ينتج كائناً
  // "مختلفاً" حتى ببايتات مطابقة تماماً. وبما أن GroundOverlay.== يقارن
  // حقل `image` بهذا الشكل، فإعادة بناء BitmapDescriptor داخل build() يجعل
  // كل حقل مورد "يبدو متغيّراً" بكل مرة يعمل بها مؤقت حركة العربة (10
  // مرات/ثانية) — فيهدم الإضافة الأصلية ويعيد إنشاءها بالكامل على مستوى
  // الخريطة الأصلية بلا داعٍ، وهذا بالضبط سبب التقطّع المرئي. الحل: بناء
  // BitmapDescriptor **مرة واحدة فقط** لكل نوع مورد (4 أنواع فقط) وتخبئته،
  // لا بايتاته الخام فقط.
  final Map<String, BytesMapBitmap> _resourceOverlayDescriptorByType = {};
  final Map<String, LatLng> _fieldCenterCache = {};
  Uint8List? _truckIconBytes;
  final Map<String, Uint8List> _countdownLabelBytes = {};
  int? _hqLevelBadgeForLevel;
  Uint8List? _hqLevelBadgeBytes;
  bool _resourceIconsRequested = false;
  Timer? _convoyAnimationTimer;
  Timer? _convoyPositionTimer;

  /// الحقول الظاهرة حالياً — محسوبة محلياً وحتمياً من خلايا H3 المحيطة بمركز
  /// الكاميرا (بلا أي طلب شبكة أو مستند Firestore). تُعاد الحسبة عند كل
  /// توقّف عن تحريك الخريطة، فتظهر موارد جديدة أينما تحرّك اللاعب الخريطة.
  List<ResourceFieldModel> _visibleFields = [];

  /// آخر خلية مركز حُسبت لها الحقول — يمنع إعادة الحساب عند حركات مجهرية.
  String? _lastFieldsCenterCell;

  /// آخر وضع كاميرا معروف — `onCameraIdle` لا يمرّر الموضع، فنلتقطه من
  /// `onCameraMove` لنعرف أين توقّف اللاعب.
  CameraPosition? _lastCameraPosition;

  /// سقف نصف قطر البحث بالحلقات (k). عدد الخلايا ينمو تربيعياً
  /// (3k²+3k+1)، فـk=12 ≈ 469 خلية — أقصى حد مقبول أداءً عند التبعيد.
  static const int _kMaxFieldRingRadius = 12;

  @override
  void initState() {
    super.initState();

    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null) ReturningPlayer.remember(uid);

    _resolveInitialCamera();
    _loadBaseIcons();
    _loadTruckIcon();
    _loadPlayerDot();
    _loadArmyIcons();
    _combat = context.read<CombatService>()..addListener(_onCombatChanged);

    // الاستلام يحدث تلقائياً بالخلفية عند عودة العربة، فبلا هذا الإشعار لن
    // يلاحظ اللاعب أنه حصل على موارد إطلاقاً.
    _rewardSub = context.read<ResourceService>().rewards.listen((reward) {
      if (!mounted) return;
      final name = _resourceArabicNames[reward.resourceType] ?? reward.resourceType;
      final crit = reward.critTier > 1 ? ' (حصاد حرج ×${reward.critTier}!)' : '';
      if (!reward.fromConvoy) {
        _showSnack('تم الحصاد: ${reward.quantity} $name$crit');
      } else if (reward.quantity == 0) {
        _showSnack('عادت العربة فارغة، فقد استُرجعت قبل أن تبدأ الجمع');
      } else {
        _showSnack('عادت العربة ومعها ${reward.quantity} $name$crit');
      }
    });
  }

  Future<void> _loadArmyIcons() async {
    final mine = await MarkerGenerator.createArmyMarker(AppTheme.successFill);
    final enemy = await MarkerGenerator.createArmyMarker(AppTheme.dangerFill);
    if (!mounted) return;
    setState(() {
      _myArmyIcon = BitmapDescriptor.bytes(mine, width: 30, height: 30);
      _enemyArmyIcon = BitmapDescriptor.bytes(enemy, width: 30, height: 30);
    });
  }

  /// إشعار عند وصول تقرير معركة جديد (حُسمت معركة لي أو عليّ).
  void _onCombatChanged() {
    final combat = _combat;
    if (combat == null || !mounted || !combat.reportsLoaded) return;
    final fresh = combat.reports.where((r) => !_knownReportIds.contains(r.id)).toList();
    _knownReportIds.addAll(fresh.map((r) => r.id));
    if (!_reportsPrimed) {
      _reportsPrimed = true;
      return;
    }
    for (final r in fresh.where((r) => !r.seen).take(1)) {
      final color = !r.isBattle ? AppTheme.surfaceRaised : (r.won ? AppTheme.successFill : AppTheme.dangerFill);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(r.title, textAlign: TextAlign.center),
        backgroundColor: color,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 6),
        action: SnackBarAction(
          label: 'التقرير',
          textColor: AppTheme.textPrimary,
          onPressed: () => openBattleReport(context, r),
        ),
      ));
    }
  }

  /// Resolves the very first camera position from a real GPS fix before the
  /// map ever renders, so first launch opens on the player's real location
  /// instead of flashing Baghdad and animating away a moment later.
  Future<void> _resolveInitialCamera() async {
    final locationService = context.read<LocationService>();
    geo.Position? pos = locationService.lastPosition;

    if (pos == null) {
      try {
        await locationService.requestPermission();
        pos = await locationService
            .getCurrentPosition()
            .timeout(const Duration(seconds: 8));
      } catch (e) {
        debugPrint('[MainMapScreen] Initial GPS fix failed, falling back to Baghdad: $e');
      }
    }

    if (!mounted) return;
    setState(() {
      _initialCamera = CameraPosition(
        target: pos != null ? LatLng(pos.latitude, pos.longitude) : _baghdad,
        zoom: _kGroundLevelZoom,
      );
      _currentZoom = _kGroundLevelZoom;
    });

    _startLocationTracking(pos);
  }

  Future<void> _loadBaseIcons() async {
    try {
      final myData = await rootBundle.load('assets/images/base/base_256.png');
      final enemyData = await rootBundle.load('assets/images/base/enemy_base_256.png');
      if (!mounted) return;
      setState(() {
        _myBaseIconBytes = myData.buffer.asUint8List();
        _enemyBaseIconBytes = enemyData.buffer.asUint8List();
        _myBaseIconDescriptor =
            BitmapDescriptor.bytes(_myBaseIconBytes!, bitmapScaling: MapBitmapScaling.none);
        _enemyBaseIconDescriptor =
            BitmapDescriptor.bytes(_enemyBaseIconBytes!, bitmapScaling: MapBitmapScaling.none);
      });
    } catch (e) {
      debugPrint('[MainMapScreen] Failed to load base icons: $e');
    }
  }

  Future<void> _loadTruckIcon() async {
    try {
      final data = await rootBundle.load('assets/images/types/truck.png');
      if (!mounted) return;
      setState(() {
        _truckIconBytes = data.buffer.asUint8List();
        _truckIconDescriptor = BitmapDescriptor.bytes(_truckIconBytes!, width: 40, height: 40);
      });
    } catch (e) {
      debugPrint('[MainMapScreen] Failed to load truck icon: $e');
    }
  }

  /// يُستدعى من build() (مرة واحدة فقط، بمجرد توفر الإعدادات من Firestore)
  /// لتوليد أيقونة+هالة كل نوع مورد مرة واحدة (وليس لكل حقل على حدة).
  Future<void> _maybeLoadResourceIcons(GameConfigModel? config) async {
    if (_resourceIconsRequested || config == null) return;
    _resourceIconsRequested = true;

    for (final entry in config.resourceIconPath.entries) {
      final resourceType = entry.key;
      final iconImage = await MarkerGenerator.loadUiImage(entry.value);
      if (iconImage == null) continue;
      final haloColorValue = config.resourceHaloColor[resourceType] ?? 0xFFFFFFFF;
      final overlayBytes = await MarkerGenerator.createResourceFieldOverlay(
        icon: iconImage,
        haloColor: Color(haloColorValue),
      );
      _resourceOverlayDescriptorByType[resourceType] =
          BitmapDescriptor.bytes(overlayBytes, bitmapScaling: MapBitmapScaling.none);
    }
    if (mounted) setState(() {});
  }

  /// شارة رقم مستوى مركز القيادة فوق أيقونة القاعدة — تُبنى مرة واحدة فقط
  /// عند تغيّر الرقم فعلياً (لا كل إطار)، بنفس مبدأ تخبئة BitmapDescriptor
  /// أعلاه: `createCountdownLabel` نص عام أصلاً (لا خاص بالعدّاد التنازلي).
  Future<void> _maybeUpdateHqLevelBadge(int level) async {
    if (_hqLevelBadgeForLevel == level) return;
    _hqLevelBadgeForLevel = level;
    final bytes = await MarkerGenerator.createCountdownLabel('Lv.$level');
    if (!mounted) return;
    setState(() => _hqLevelBadgeBytes = bytes);
  }

  /// مركز حقل مورد — مشتق من مركز خلية H3 الهندسي + إزاحة تجميلية حتمية
  /// (راجع `jitterOffsetMeters`) تكسر النمط الشبكي الواضح. لا حقل موقع
  /// مخزَّن إطلاقاً بأي مكان. يُخزَّن مؤقتاً محلياً لتفادي إعادة الحساب بكل
  /// استدعاء build().
  LatLng _fieldCenter(String h3IndexHex) {
    return _fieldCenterCache.putIfAbsent(h3IndexHex, () {
      final boundary = _h3Service.getHexagonBoundary(BigInt.parse(h3IndexHex, radix: 16));
      final centroid = centroidOf(boundary); // latlong2.LatLng (H3Service's type)
      final jitter = jitterOffsetMeters(h3IndexHex, _kResourceFieldJitterMeters);
      return _offsetLatLng(
        LatLng(centroid.latitude, centroid.longitude),
        jitter.northMeters,
        jitter.eastMeters,
      );
    });
  }

  LatLng _offsetLatLng(LatLng center, double northMeters, double eastMeters) {
    const metersPerDegreeLat = 111320.0;
    final metersPerDegreeLng = metersPerDegreeLat * math.cos(center.latitude * math.pi / 180);
    return LatLng(
      center.latitude + northMeters / metersPerDegreeLat,
      center.longitude + eastMeters / metersPerDegreeLng,
    );
  }

  /// يعيد حساب حقول الموارد الظاهرة حول [center] بشكل حتمي بالكامل محلياً.
  ///
  /// لا شبكة، لا Firestore، لا انتظار — الحقول تظهر فوراً. ولأن التوليد
  /// حتمي من فهرس الخلية وحده، يرى كل اللاعبين نفس الحقول تماماً بلا أي
  /// مزامنة، والسيرفر يعيد حساب نفس الدالة عند إرسال عربة (راجع
  /// resource_field_generator.dart ونظيره بـfunctions/resources.js).
  void _recomputeVisibleFields(LatLng center, double zoom) {
    context.read<PlayerBaseService>().setViewCenter(center);
    final config = context.read<ResourceService>().config;
    if (config == null) return; // الإعدادات لم تصل بعد — ستُعاد المحاولة

    final centerCell = _h3Service.getH3Index(
      latlong2.LatLng(center.latitude, center.longitude),
    );
    final centerCellHex = centerCell.toRadixString(16);

    // نصف قطر الحلقات مشتق من مستوى التقريب: كلما بعُدنا اتسعت الرقعة
    // الظاهرة فنحتاج خلايا أكثر. خلية دقة 9 ≈ 300م، وعرض الشاشة يتضاعف
    // مع كل درجة تبعيد، فـk يتضاعف كذلك.
    final int ringRadius = zoom >= 18
        ? 2
        : zoom >= 16.5
            ? 4
            : zoom >= 15
                ? 7
                : _kMaxFieldRingRadius;

    // تخطٍّ سريع: نفس الخلية المركزية ونفس النطاق ⇒ لا شيء تغيّر فعلياً.
    final cacheKey = '$centerCellHex@$ringRadius';
    if (_lastFieldsCenterCell == cacheKey) return;
    _lastFieldsCenterCell = cacheKey;

    final densityPercent = config.resourceDensityPercent;
    final spawnRatio = config.resourceSpawnRatio;

    final cells = _h3Service.getHexagonsInRadius(centerCell, ringRadius);
    final fields = <ResourceFieldModel>[];
    for (final cell in cells) {
      final hex = cell.toRadixString(16);
      if (!hasResourceField(hex, densityPercent)) continue;
      fields.add(ResourceFieldModel(
        id: hex,
        resourceType: resourceTypeFor(hex, spawnRatio),
        active: true,
      ));
    }

    if (!mounted) return;
    setState(() => _visibleFields = fields);
  }

  /// Real-world meters-per-screen-pixel at [zoom]/[latitude] (standard Web
  /// Mercator approximation), used to size both the ground overlays and the
  /// placement-preview icon so they always look like real building
  /// footprints — big up close, shrinking to a dot zoomed far out.
  double _metersPerPixel(double zoom, double latitude) {
    return 156543.03392 * math.cos(latitude * math.pi / 180) / math.pow(2, zoom);
  }

  double _screenSizeForFootprint(double zoom, double latitude) {
    final size = _kBaseFootprintMeters / _metersPerPixel(zoom, latitude);
    return size.clamp(14.0, 220.0).toDouble();
  }

  LatLngBounds _boundsAroundMeters(LatLng center, double meters) {
    const metersPerDegreeLat = 111320.0;
    final metersPerDegreeLng = metersPerDegreeLat * math.cos(center.latitude * math.pi / 180);
    final dLat = (meters / 2) / metersPerDegreeLat;
    final dLng = (meters / 2) / metersPerDegreeLng;
    return LatLngBounds(
      southwest: LatLng(center.latitude - dLat, center.longitude - dLng),
      northeast: LatLng(center.latitude + dLat, center.longitude + dLng),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    routeObserver.subscribe(this, ModalRoute.of(context)!);
  }

  Future<void> _startLocationTracking([geo.Position? initialPosition]) async {
    final locationService = context.read<LocationService>();
    try {
      await locationService.requestPermission();

      // إعادة استخدام الموقع الذي جلبه _resolveInitialCamera بدل طلب GPS
      // ثانٍ من الصفر — طلب ثانٍ متتالٍ بلا مهلة زمنية على الويب قد يعلَّق
      // للأبد بلا أي خطأ ظاهر، ما يمنع _onPositionUpdate (وبالتالي بذر
      // حقول الموارد) من العمل إطلاقاً رغم أن الخريطة تظهر بشكل طبيعي.
      final pos = initialPosition ??
          await locationService.getCurrentPosition().timeout(const Duration(seconds: 8));
      _onPositionUpdate(pos);

      _locationSub = locationService.positionStream.listen(_onPositionUpdate);
    } catch (e) {
      debugPrint('[MainMapScreen] Location error: $e');
    }
  }

  /// تحديث الكاميرا أثناء الانزلاق: 15 مرة بالثانية تكفي لحركة ناعمة.
  static const Duration _kFollowTickInterval = Duration(milliseconds: 66);

  void _onPositionUpdate(geo.Position position) {
    final now = DateTime.now();
    final target = LatLng(position.latitude, position.longitude);
    final result = _smoothed.addFix(target, position.accuracy, now);
    if (result == FixResult.ignored) return;
    if (result == FixResult.snapped) {
      _followGraceUntil = now.add(const Duration(milliseconds: 1500));
    }

    // تحديث واحد للشاشة لكل قراءة (لا لكل خطوة انزلاق).
    setState(() {
      _lastPosition = position;
      if (_isPlacingBase && _pendingBasePosition != null) {
        _placementError = _computePlacementError(_pendingBasePosition!);
      }
    });

    if (_followMe && !_isWarRoomMode && !_isPlacingBase) {
      _recomputeVisibleFields(target, _currentZoom);
    }
    _startFollowTimer();
  }

  void _startFollowTimer() {
    _stepDisplayPosition();
    if (_followTimer != null) return;
    _followTimer = Timer.periodic(_kFollowTickInterval, (_) => _stepDisplayPosition());
  }

  /// يحرّك الموقع المعروض خطوة على المقطع الحالي. أثناء التتبع تتحرك الكاميرا
  /// وحدها (بلا إعادة بناء الشاشة)، وبدونه تتحرك علامة اللاعب خمس مرات بالثانية.
  void _stepDisplayPosition() {
    if (!mounted) return;
    final now = DateTime.now();
    final pos = _smoothed.positionAt(now);
    if (pos == null) return;
    _displayPos = pos;
    final settled = _smoothed.isSettledAt(now);

    final following = _followMe && !_isWarRoomMode && !_isPlacingBase;
    if (following) {
      _googleMapController?.moveCamera(CameraUpdate.newLatLng(pos));
    } else if (settled || _followTick++ % 3 == 0) {
      setState(() {});
    }

    if (settled) {
      _followTimer?.cancel();
      _followTimer = null;
    }
  }

  /// يشغّل التتبع أو يوقفه. عند التشغيل تنتقل الكاميرا إلى اللاعب.
  void _setFollow(bool follow) {
    if (_followMe == follow) return;
    setState(() => _followMe = follow);
    if (follow) _followGraceUntil = DateTime.now().add(const Duration(milliseconds: 1500));
  }

  /// يوقف التتبع إذا ابتعد مركز الكاميرا عن اللاعب أكثر مما تبرره حركة
  /// الانزلاق نفسها، أي أن اللاعب سحب الخريطة بإصبعه.
  void _detectManualPan(CameraPosition position) {
    final me = _displayPos;
    if (!_followMe || me == null || _isWarRoomMode || _isPlacingBase) return;
    if (DateTime.now().isBefore(_followGraceUntil)) return;
    final offMeters = geo.Geolocator.distanceBetween(
        me.latitude, me.longitude, position.target.latitude, position.target.longitude);
    if (offMeters > _metersPerPixel(position.zoom, me.latitude) * 60) {
      _setFollow(false);
    }
  }

  Future<void> _loadPlayerDot() async {
    final bytes = await MarkerGenerator.createPlayerDot();
    if (!mounted) return;
    setState(() {
      _playerDotBytes = bytes;
      _playerDotDescriptor = BitmapDescriptor.bytes(bytes, imagePixelRatio: 2);
    });
  }

  // ── Player Base Placement ──────────────────────────────

  void _maybeShowBuildBasePrompt(PlayerBaseService baseService) {
    if (_hasShownBuildPrompt || _isPlacingBase) return;
    if (!baseService.isLoaded || baseService.hasBase) return;

    _hasShownBuildPrompt = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _showBuildBasePrompt();
    });
  }

  void _showBuildBasePrompt() {
    if (!mounted) return;
    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) => _BuildBaseDialog(
        onConfirm: () {
          Navigator.pop(dialogContext);
          _startBasePlacement();
        },
        onDismiss: () => Navigator.pop(dialogContext),
      ),
    );
  }

  void _startBasePlacement() {
    final pos = _lastPosition ?? context.read<LocationService>().lastPosition;
    if (pos == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'تعذر تحديد موقعك الحالي، تأكد من تفعيل GPS وحاول مرة أخرى',
            textAlign: TextAlign.center,
          ),
          backgroundColor: AppTheme.danger,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final initialPosition = LatLng(pos.latitude, pos.longitude);
    setState(() {
      _isPlacingBase = true;
      _pendingBasePosition = initialPosition;
      _placementZoom = _currentZoom;
      _placementError = _computePlacementError(initialPosition);
    });

    // Center the fixed pin exactly on the player's real position; from here
    // the player pans the MAP underneath the screen-fixed base icon.
    _googleMapController?.animateCamera(CameraUpdate.newLatLng(initialPosition));
  }

  /// Validates [candidate] against the live GPS position (falls back to the
  /// candidate itself if no GPS fix is available yet).
  String? _computePlacementError(LatLng candidate) {
    final gps = _lastPosition;
    return context.read<PlayerBaseService>().validatePlacement(
      candidate: candidate,
      currentGpsPosition: gps != null ? LatLng(gps.latitude, gps.longitude) : candidate,
    );
  }

  /// Called continuously while the map camera moves during placement mode —
  /// the base icon stays pinned at screen-center, so the map's current
  /// center *is* the candidate coordinate.
  void _onPlacementCameraMove(CameraPosition position) {
    setState(() {
      _pendingBasePosition = position.target;
      _placementZoom = position.zoom;
      _placementError = _computePlacementError(position.target);
    });
  }

  /// يرجع الكاميرا إلى اللاعب إذا كان التتبع فعّالاً، لأن أيقونته أثناء
  /// التتبع مرسومة بوسط الشاشة.
  void _recenterIfFollowing() {
    final me = _displayPos;
    if (!_followMe || me == null) return;
    _followGraceUntil = DateTime.now().add(const Duration(milliseconds: 1500));
    _googleMapController?.moveCamera(CameraUpdate.newLatLng(me));
  }

  void _cancelBasePlacement() {
    _recenterIfFollowing();
    setState(() {
      _isPlacingBase = false;
      _pendingBasePosition = null;
      _placementError = null;
    });
  }

  Future<void> _confirmBasePlacement() async {
    final position = _pendingBasePosition;
    final currentPos = _lastPosition;
    if (position == null || currentPos == null || _placementError != null) return;

    final playerName = context.read<ClanService>().playerName;
    final error = await context.read<PlayerBaseService>().placeBase(
      position: position,
      currentGpsPosition: LatLng(currentPos.latitude, currentPos.longitude),
      playerName: playerName,
    );

    if (!mounted) return;

    if (error == null) {
      _recenterIfFollowing();
      setState(() {
        _isPlacingBase = false;
        _pendingBasePosition = null;
        _placementError = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تم تثبيت قاعدتك بنجاح!', textAlign: TextAlign.center),
          backgroundColor: AppTheme.successFill,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } else {
      setState(() => _placementError = error);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error, textAlign: TextAlign.center),
          backgroundColor: AppTheme.danger,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  void dispose() {
    routeObserver.unsubscribe(this);
    _locationSub?.cancel();
    _rewardSub?.cancel();
    _combat?.removeListener(_onCombatChanged);
    _convoyAnimationTimer?.cancel();
    _convoyPositionTimer?.cancel();
    _followTimer?.cancel();
    _googleMapController?.dispose();
    super.dispose();
  }

  @override
  void didPushNext() {
    setState(() => _isRoutePushed = true);
  }

  @override
  void didPopNext() {
    setState(() => _isRoutePushed = false);
  }

  // ── Callbacks ───────────────────────────────────────────

  Future<void> _toggleWarRoomMode() async {
    setState(() {
      _isWarRoomMode = !_isWarRoomMode;
    });

    final position = context.read<LocationService>().lastPosition;

    if (_isWarRoomMode) {
      _googleMapController?.animateCamera(
        CameraUpdate.zoomTo(9.5),
      );
    } else {
      final target = _displayPos ?? (position != null ? LatLng(position.latitude, position.longitude) : null);
      if (target != null) {
        // العودة من غرفة العمليات ترجع التتبع.
        setState(() => _followMe = true);
        _followGraceUntil = DateTime.now().add(const Duration(milliseconds: 1500));
        _googleMapController?.moveCamera(
          CameraUpdate.newCameraPosition(CameraPosition(target: target, zoom: 16.0)),
        );
      }
    }
  }

  Future<void> _locateMe() async {
    if (_isWarRoomMode) {
      setState(() {
        _isWarRoomMode = false;
      });
    }

    LatLng? targetLatLng;

    // Try GPS location
    final locationService = context.read<LocationService>();
    geo.Position? position = locationService.lastPosition ?? _lastPosition;
    if (position != null) {
      targetLatLng = LatLng(position.latitude, position.longitude);
    } else {
      try {
        position = await locationService.getCurrentPosition();
        targetLatLng = LatLng(position.latitude, position.longitude);
      } catch (e) {
        debugPrint('[MainMapScreen] _locateMe error: $e');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'تعذر تحديد الموقع، تفقد خدمة الـ GPS وصلاحيات الموقع',
                style: TextStyle(fontWeight: FontWeight.bold),
                textAlign: TextAlign.center,
              ),
              backgroundColor: AppTheme.danger,
              duration: Duration(seconds: 3),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        return;
      }
    }

    if (targetLatLng != null) { // ignore: unnecessary_null_comparison
      // زر "موقعي" يرجع التتبع، والكاميرا تنتقل إلى الموقع المعروض نفسه.
      _setFollow(true);
      _followGraceUntil = DateTime.now().add(const Duration(milliseconds: 1500));
      _googleMapController?.moveCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: _displayPos ?? targetLatLng,
            zoom: _kGroundLevelZoom,
          ),
        ),
      );
    }
  }

  /// Jumps the camera straight to the player's placed base, at the same
  /// fixed ground-level perspective used everywhere else.
  void _goToMyBase() {
    final basePosition = context.read<PlayerBaseService>().myBase;
    if (basePosition == null) return;

    if (_isWarRoomMode) {
      setState(() => _isWarRoomMode = false);
    }
    // القاعدة قد تكون بعيدة عن اللاعب، فالتتبع يتوقف حتى يضغط "موقعي".
    _setFollow(false);

    _googleMapController?.moveCamera(
      CameraUpdate.newCameraPosition(
        CameraPosition(target: basePosition, zoom: _kGroundLevelZoom),
      ),
    );
  }

  /// استيفاء خطي لموقع العربة: نصف الرحلة الأول قاعدة←حقل، والثاني حقل←قاعدة.
  LatLng _interpolateConvoyPosition(LatLng base, LatLng field, double progress) {
    if (progress <= 0.5) {
      final t = progress / 0.5;
      return LatLng(
        base.latitude + (field.latitude - base.latitude) * t,
        base.longitude + (field.longitude - base.longitude) * t,
      );
    }
    final t = (progress - 0.5) / 0.5;
    return LatLng(
      field.latitude + (base.latitude - field.latitude) * t,
      field.longitude + (base.longitude - field.longitude) * t,
    );
  }

  /// اتجاه البوصلة (درجات، 0=شمال، بعقارب الساعة) من [from] إلى [to] —
  /// يُستخدم كـ`Marker.rotation` لتدوير صورة العربة (ثنائية الأبعاد) نحو
  /// وجهتها الفعلية بدل ثباتها على اتجاه واحد بغض النظر عن حركتها.
  double _bearingDegrees(LatLng from, LatLng to) {
    final lat1 = from.latitude * math.pi / 180;
    final lat2 = to.latitude * math.pi / 180;
    final dLon = (to.longitude - from.longitude) * math.pi / 180;
    final y = math.sin(dLon) * math.cos(lat2);
    final x = math.cos(lat1) * math.sin(lat2) - math.sin(lat1) * math.cos(lat2) * math.cos(dLon);
    final brng = math.atan2(y, x) * 180 / math.pi;
    return (brng + 360) % 360;
  }

  String _formatCountdown(Duration remaining) {
    final total = remaining.isNegative ? 0 : remaining.inSeconds;
    final hours = total ~/ 3600;
    final minutes = (total % 3600) ~/ 60;
    final seconds = total % 60;
    final mmss = '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
    return hours > 0 ? '$hours:$mmss' : mmss;
  }

  /// يعيد توليد شارات العدّاد التنازلي لكل عربة نشطة — مرة كل ثانية فقط
  /// (كافٍ لدقة عرض "MM:SS"، ومنفصل عمداً عن مؤقت تحريك الموقع الأسرع
  /// أدناه، فلا داعي لرسم Canvas وتحويله PNG أسرع من ثانية واحدة).
  Future<void> _tickCountdownLabels() async {
    if (!mounted) return;
    final convoys = context.read<ResourceService>().myConvoys.where((c) => c.isEnRoute);
    for (final convoy in convoys) {
      final countdown = _formatCountdown(convoy.nextMilestone.difference(DateTime.now()));
      final bytes = await MarkerGenerator.createCountdownLabel(
        convoy.isGathering ? 'يجمع $countdown' : countdown,
      );
      if (!mounted) return;
      _countdownLabelBytes[convoy.id] = bytes;
    }
    final combat = context.read<CombatService>();
    for (final march in [...combat.myMarches, ...combat.incoming]) {
      final left = march.dueAt.difference(DateTime.now());
      final bytes = await MarkerGenerator.createCountdownLabel(
        left.isNegative ? 'معركة!' : _formatCountdown(left),
        backgroundColor: combat.incoming.contains(march) ? const Color(0xE6A8432F) : const Color(0xE634322A),
      );
      if (!mounted) return;
      _countdownLabelBytes['march_${march.id}'] = bytes;
    }
    if (mounted) setState(() {});
  }

  void _manageConvoyAnimationTimer(bool shouldBeActive) {
    if (shouldBeActive && _convoyAnimationTimer == null) {
      // مؤقتان منفصلان عمداً:
      // 1) موقع العربة (كل 100ms — 10 تحديثات/ثانية): موقعها يُحسب من
      //    الوقت الفعلي المنقضي (convoy.progressFraction) لا بخطوات مسبقة،
      //    فتحديثه بتردد كافٍ يجعله يبدو سيراً متصلاً حقيقياً بدل قفزات
      //    منفصلة كل ثانية (وهذا بالضبط ما كان يبدو "متقطعاً" سابقاً).
      // 2) شارة العدّاد النصية (كل ثانية): تغيير نص "MM:SS" لا يحتاج أسرع
      //    من ثانية، وإعادة رسمه على Canvas أثقل قليلاً من مجرد setState.
      _convoyPositionTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
        if (mounted) setState(() {});
      });
      _convoyAnimationTimer = Timer.periodic(const Duration(seconds: 1), (_) => _tickCountdownLabels());
    } else if (!shouldBeActive && _convoyAnimationTimer != null) {
      _convoyPositionTimer?.cancel();
      _convoyPositionTimer = null;
      _convoyAnimationTimer?.cancel();
      _convoyAnimationTimer = null;
      _countdownLabelBytes.clear();
    }
  }

  static const Map<String, String> _resourceArabicNames = {
    'iron': 'حديد',
    'oil': 'نفط',
    'electronicScrap': 'خردة تقنية',
    'gold': 'ذهب',
  };

  /// يفتح لوحة سفلية فوق الخريطة: تتوقف حركة الخريطة طوال فتحها، ولا تصل
  /// الضغطات التي على اللوحة إلى الخريطة تحتها (PointerInterceptor على الويب).
  Future<void> _showMapSheet(WidgetBuilder builder) async {
    if (_mapTapsBlocked) return;
    setState(() => _isOverlayOpen = true);
    try {
      await showModalBottomSheet(
        context: context,
        backgroundColor: Colors.transparent,
        isScrollControlled: true,
        builder: (sheetContext) => PointerInterceptor(child: builder(sheetContext)),
      );
    } finally {
      _sheetClosedAt = DateTime.now();
      if (mounted) setState(() => _isOverlayOpen = false);
    }
  }

  void _showResourceFieldSheet(ResourceFieldModel field) {
    final iconAssetPath = context.read<ResourceService>().config?.resourceIconPath[field.resourceType];
    _showMapSheet(
      (sheetContext) => _ResourceFieldSheet(
        resourceArabicName: _resourceArabicNames[field.resourceType] ?? field.resourceType,
        iconAssetPath: iconAssetPath,
        field: field,
        onSendConvoy: (option) async {
          final resourceService = context.read<ResourceService>();
          final config = resourceService.config;
          final extra = context.read<ClanService>().extraConvoySlots;
          final slots = config?.convoySlotsFor(extra);
          if (config != null && slots != null && resourceService.activeConvoyCount >= slots) {
            Navigator.pop(sheetContext);
            final locked = config.convoyExtraSlotsMax - extra;
            _showSnack(
                locked > 0
                    ? 'كل عرباتك بالطريق ($slots). يمكنك فتح عربات إضافية من العرض الخاص'
                    : 'كل عرباتك بالطريق ($slots). انتظر عودة إحداها',
                isError: true);
            return;
          }
          Navigator.pop(sheetContext);
          // المسافة للعرض الفوري: العربة تبين وتمشي هسه، والسيرفر يأكد.
          final base = context.read<PlayerBaseService>().myBase;
          final fieldPos = _fieldCenter(field.id);
          final straightKm = base == null
              ? null
              : geo.Geolocator.distanceBetween(
                      base.latitude, base.longitude, fieldPos.latitude, fieldPos.longitude) /
                  1000;
          final error =
              await resourceService.sendConvoy(field.id,
                  option: option, resourceType: field.resourceType, straightKm: straightKm);
          if (!mounted) return;
          if (error == null) {
            _showSnack('انطلقت العربة! ستصلك المكافأة تلقائياً عند عودتها');
          } else {
            _showSnack(error, isError: true);
          }
        },
        onHarvest: () async {
          Navigator.pop(sheetContext);
          final error = await context.read<ResourceService>().harvestResource(field.id);
          if (!mounted) return;
          // النجاح يُعرض من إشعار المكافأة بالكمية الفعلية.
          if (error != null) _showSnack(error, isError: true);
        },
      ),
    );
  }

  /// لوحة العربة: حالتها والوقت المتبقي وما جمعته، وزر الاسترجاع.
  void _showConvoySheet(String convoyId) {
    _showMapSheet(
      (sheetContext) => _ConvoySheet(
        convoyId: convoyId,
        resourceNames: _resourceArabicNames,
        onRecall: (estimate) async {
          Navigator.pop(sheetContext);
          final error = await context.read<ResourceService>().recallConvoy(convoyId);
          if (!mounted) return;
          if (error != null) {
            _showSnack(error, isError: true);
          } else {
            _showSnack(estimate > 0 ? 'استُرجعت العربة، وستعود ومعها نحو $estimate' : 'استُرجعت العربة، وستعود فارغة');
          }
        },
      ),
    );
  }

  /// قاعدة لاعب آخر: معلوماته ودرعه، ومنها يُرسل الهجوم.
  void _showEnemyBaseSheet(OtherPlayerBase target) {
    _showMapSheet(
      (sheetContext) => EnemyBaseSheet(
        target: target,
        onSent: (arriveAt) {
          if (!mounted) return;
          _showSnack('انطلق جيشك! يوصل خلال ${_formatCountdown(arriveAt.difference(DateTime.now()))}');
        },
      ),
    );
  }

  void _showMarchSheet(String marchId) {
    _showMapSheet((sheetContext) => MarchSheet(marchId: marchId));
  }

  void _showSnack(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, textAlign: TextAlign.center),
        backgroundColor: isError ? AppTheme.danger : AppTheme.successFill,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _onMapCreated(GoogleMapController controller) {
    _googleMapController = controller;
  }

  // ── Build ───────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    if (_initialCamera == null) {
      return Scaffold(
        backgroundColor: AppTheme.scaffoldBg,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(color: AppTheme.accent),
              const SizedBox(height: 16),
              Text(
                'جاري تحديد موقعك الحالي...',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
          ),
        ),
      );
    }

    final baseService = context.watch<PlayerBaseService>();
    _maybeShowBuildBasePrompt(baseService);

    // Placed bases are GroundOverlays (real-world meters, not screen
    // pixels) so they scale with zoom exactly like any building on the
    // map. The base being placed right now is NOT one of these — it's a
    // screen-fixed widget rendered separately below, over the map.
    final Set<GroundOverlay> allGroundOverlays = {};

    final Set<Marker> baseLevelBadgeMarkers = {};
    if (!_isPlacingBase && baseService.hasBase && baseService.myBase != null && _myBaseIconDescriptor != null) {
      allGroundOverlays.add(GroundOverlay.fromBounds(
        groundOverlayId: const GroundOverlayId('my_base'),
        image: _myBaseIconDescriptor!,
        bounds: _boundsAroundMeters(baseService.myBase!, _kBaseFootprintMeters),
        zIndex: 150,
      ));

      // شارة رقم مستوى مركز القيادة فوق أيقونة القاعدة (نفس حيلة موضع شارة
      // عدّاد العربة: Marker بنفس الإحداثية، انزياح رأسي عبر anchor فقط).
      _maybeUpdateHqLevelBadge(baseService.hqLevel);
      final levelBadgeBytes = _hqLevelBadgeBytes;
      if (levelBadgeBytes != null) {
        baseLevelBadgeMarkers.add(Marker(
          markerId: const MarkerId('my_base_hq_level'),
          position: baseService.myBase!,
          icon: BitmapDescriptor.bytes(levelBadgeBytes),
          anchor: const Offset(0.5, 2.2),
          zIndexInt: 155,
        ));
      }
    }

    if (_enemyBaseIconDescriptor != null) {
      for (final other in baseService.otherBases) {
        allGroundOverlays.add(GroundOverlay.fromBounds(
          groundOverlayId: GroundOverlayId('base_${other.ownerId}'),
          image: _enemyBaseIconDescriptor!,
          bounds: _boundsAroundMeters(other.position, _kBaseFootprintMeters),
          zIndex: 140,
        ));
      }
    }

    // ── Layer B — حقول الموارد (المرحلة 1: عرض ثابت + عربة) ──
    final resourceService = context.watch<ResourceService>();
    _maybeLoadResourceIcons(resourceService.config);

    // الإعدادات تصل من Firestore بعد استقرار الكاميرا غالباً، وعندها يكون
    // _recomputeVisibleFields قد عاد مبكراً بلا حساب (ولا onCameraIdle آخر
    // يأتي لأن اللاعب لم يحرّك شيئاً). هذه أول حسبة بمجرد توفرها.
    if (resourceService.config != null && _lastFieldsCenterCell == null) {
      final cam = _lastCameraPosition ?? _initialCamera;
      if (cam != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _recomputeVisibleFields(cam.target, cam.zoom);
        });
      }
    }

    final Map<String, LatLng> fieldPositionById = {};
    // ⚠️ GroundOverlay.onTap لا يعمل إطلاقاً بأي منصة (ويب/أندرويد/آيفون):
    // حزمة google_maps_flutter (لا الويب فقط) لا تشترك بحدث GroundOverlayTap
    // إطلاقاً بملف controller.dart رغم أن الويب يبثّه فعلياً — onTap المكتوب
    // على GroundOverlay كود ميت لا يُستدعى أبداً بأي منصة، بخلاف Circle
    // وMarker المشترَك بهما فعلياً بكل المنصات. لذا الكشف عن الضغط يتم عبر
    // Circle شفاف تماماً فوق كل حقل، بنفس موضعه ونصف قطره بالضبط.
    final Set<Circle> resourceFieldTapZones = {};
    for (final field in _visibleFields) {
      final overlayDescriptor = _resourceOverlayDescriptorByType[field.resourceType];
      if (overlayDescriptor == null) continue;
      final center = _fieldCenter(field.id);
      fieldPositionById[field.id] = center;
      allGroundOverlays.add(GroundOverlay.fromBounds(
        groundOverlayId: GroundOverlayId('field_${field.id}'),
        image: overlayDescriptor,
        bounds: _boundsAroundMeters(center, _kResourceFieldFootprintMeters),
        zIndex: 130,
      ));
      resourceFieldTapZones.add(Circle(
        circleId: CircleId('field_tap_${field.id}'),
        center: center,
        radius: _kResourceFieldFootprintMeters / 2,
        fillColor: Colors.transparent,
        strokeWidth: 0,
        consumeTapEvents: true,
        onTap: () => _showResourceFieldSheet(field),
      ));
    }

    // قواعد اللاعبين الآخرين: ضغطة تفتح ورقة الهجوم، والقاعدة المحمية
    // بدرع تحيطها دائرة ذهبية شفافة.
    final battleConfig = resourceService.config?.battle;
    final now = DateTime.now();
    for (final other in baseService.otherBases) {
      final shielded = battleConfig != null && other.shield.activeAt(battleConfig, other.hqLevel, now) != null;
      resourceFieldTapZones.add(Circle(
        circleId: CircleId('base_tap_${other.ownerId}'),
        center: other.position,
        radius: _kBaseFootprintMeters * (shielded ? 0.75 : 0.5),
        fillColor: shielded ? AppTheme.accent.withValues(alpha: 0.18) : Colors.transparent,
        strokeColor: shielded ? AppTheme.accent : Colors.transparent,
        strokeWidth: shielded ? 2 : 0,
        consumeTapEvents: true,
        zIndex: 2,
        onTap: () {
          if (!_mapTapsBlocked && !_isPlacingBase) _showEnemyBaseSheet(other);
        },
      ));
    }
    final myShield = battleConfig == null || !baseService.hasBase
        ? null
        : baseService.myShield.activeAt(battleConfig, baseService.hqLevel, now);
    if (myShield != null && baseService.myBase != null && !_isPlacingBase) {
      resourceFieldTapZones.add(Circle(
        circleId: const CircleId('my_base_shield'),
        center: baseService.myBase!,
        radius: _kBaseFootprintMeters * 0.75,
        fillColor: AppTheme.accent.withValues(alpha: 0.18),
        strokeColor: AppTheme.accent,
        strokeWidth: 2,
        zIndex: 1,
      ));
    }

    if (!_isPlacingBase && baseService.hasBase && baseService.myBase != null) {
      resourceFieldTapZones.add(Circle(
        circleId: const CircleId('my_base_tap'),
        center: baseService.myBase!,
        radius: _kBaseFootprintMeters / 2,
        fillColor: Colors.transparent,
        strokeWidth: 0,
        consumeTapEvents: true,
        onTap: () {
          if (!_mapTapsBlocked) openBaseView(context);
        },
      ));
    }

    // عربات الجمع النشطة: علامة شاحنة متحركة فعلياً (استيفاء خطي: قاعدة →
    // حقل → قاعدة)، وليست GroundOverlay لأنها عنصر متحرك لا "جزء ثابت من
    // الخريطة". يشغّل مؤقت تحديث دوري كل ثانية طالما توجد عربة نشطة واحدة
    // فأكثر — يحرّك الشاحنة ويحدّث عدّاد الوقت المتبقي معاً.
    final Set<Marker> convoyMarkers = {};
    final Set<Polyline> convoyRoutes = {};
    if (_truckIconDescriptor != null && baseService.myBase != null) {
      for (final convoy in resourceService.myConvoys) {
        if (!convoy.isEnRoute) continue;
        final base = baseService.myBase!;
        final fieldPos = fieldPositionById[convoy.fieldId] ?? _fieldCenter(convoy.fieldId);
        final position = _interpolateConvoyPosition(base, fieldPos, convoy.progressFraction());

        // خط رفيع أخضر خفيف من القاعدة للمورد — العربة تسير فوقه بالضبط
        // (نفس الخط المستقيم المستخدم بالاستيفاء أعلاه). خط فقط — بلا سهم
        // بطلب صريح من المستخدم (كان هناك سهم بمنتصف الخط، أُزيل).
        convoyRoutes.add(Polyline(
          polylineId: PolylineId('convoy_route_${convoy.id}'),
          points: [base, fieldPos],
          color: const Color(0xCC4E6B2A),
          width: 2,
          zIndex: 120,
        ));

        // صورة العربة ثنائية الأبعاد (لا تدور تلقائياً بحكم اتجاه الحركة)،
        // فتُدار يدوياً نحو وجهتها الحالية: المورد بالذهاب، القاعدة بالعودة.
        // truck.png صورة جانبية ومقدمة العربة فيها تتجه غرباً (يساراً) عند
        // rotation=0 — وليس شمالاً كما تفترضه صيغة "الدوران = الاتجاه"
        // القياسية. لذا نطرح اتجاه مواجهة الصورة الفعلي (غرب=270°) من
        // البوصلة المطلوبة قبل تمريره لـMarker.rotation، وإلا كانت العربة
        // تظهر منحرفة عن اتجاه سيرها الحقيقي (وهذا بالضبط ما كان يبدو
        // "بالعكس" بالرحلة الراجعة والاتجاه لليمين).
        final targetBearing = convoy.progressFraction() <= 0.5
            ? _bearingDegrees(base, fieldPos)
            : _bearingDegrees(fieldPos, base);
        final heading = (targetBearing - _kTruckImageFacingBearing + 360) % 360;
        convoyMarkers.add(Marker(
          markerId: MarkerId('convoy_${convoy.id}'),
          position: position,
          icon: _truckIconDescriptor!,
          anchor: const Offset(0.5, 0.5),
          rotation: heading,
          flat: true,
          zIndexInt: 160,
          onTap: () => _showConvoySheet(convoy.id),
        ));

        // عدّاد تنازلي فوق الشاحنة بالوقت المتبقي حتى محطتها التالية
        // (الوصول للمورد بالذهاب، أو العودة للقاعدة بالرجوع).
        final countdownBytes = _countdownLabelBytes[convoy.id];
        if (countdownBytes != null) {
          convoyMarkers.add(Marker(
            markerId: MarkerId('convoy_countdown_${convoy.id}'),
            position: position,
            icon: BitmapDescriptor.bytes(countdownBytes),
            anchor: const Offset(0.5, 2.2),
            zIndexInt: 170,
            onTap: () => _showConvoySheet(convoy.id),
          ));
        }
      }
    }
    // الجيوش: جيشي (زيتوني) في طريقه أو راجع، والجيوش المعادية القادمة
    // نحوي (أحمر). خط مستقيم بين القاعدتين، والعلامة تمشي عليه بالوقت.
    final combat = context.watch<CombatService>();
    final Set<Marker> marchMarkers = {};
    for (final march in [...combat.myMarches, ...combat.incoming]) {
      final enemy = combat.incoming.contains(march);
      final icon = enemy ? _enemyArmyIcon : _myArmyIcon;
      if (icon == null) continue;
      final pos = march.positionAt(now);
      convoyRoutes.add(Polyline(
        polylineId: PolylineId('march_route_${march.id}'),
        points: [march.from, march.to],
        color: enemy ? AppTheme.dangerFill.withValues(alpha: 0.8) : AppTheme.successFill.withValues(alpha: 0.8),
        width: 3,
        zIndex: 121,
      ));
      marchMarkers.add(Marker(
        markerId: MarkerId('march_${march.id}'),
        position: pos,
        icon: icon,
        anchor: const Offset(0.5, 0.5),
        rotation: march.isReturning ? _bearingDegrees(march.to, march.from) : _bearingDegrees(march.from, march.to),
        flat: true,
        zIndexInt: 165,
        onTap: () => _showMarchSheet(march.id),
      ));
      final label = _countdownLabelBytes['march_${march.id}'];
      if (label != null) {
        marchMarkers.add(Marker(
          markerId: MarkerId('march_countdown_${march.id}'),
          position: pos,
          icon: BitmapDescriptor.bytes(label),
          anchor: const Offset(0.5, 2.0),
          zIndexInt: 171,
          onTap: () => _showMarchSheet(march.id),
        ));
      }
    }
    _manageConvoyAnimationTimer(convoyMarkers.isNotEmpty || marchMarkers.isNotEmpty);

    // أثناء التتبع تُرسم أيقونة اللاعب ثابتة بوسط الشاشة (أدناه)، وبدونه
    // علامة على الخريطة بموقعه المعروض.
    final followingNow = _followMe && !_isWarRoomMode && !_isPlacingBase;
    final Set<Marker> myLocationMarkers = {};
    if (!followingNow && _displayPos != null && _playerDotDescriptor != null) {
      myLocationMarkers.add(Marker(
        markerId: const MarkerId('my_location'),
        position: _displayPos!,
        icon: _playerDotDescriptor!,
        anchor: const Offset(0.5, 0.5),
        zIndexInt: 100,
      ));
    }

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg,
      body: Stack(
        children: [
          // ── Full-Screen Google Map ─────────
          if (_initialCamera != null)
            GoogleMap(
              key: const ValueKey('googleMapWidget'),
              // على المتصفح تطلب الخريطة افتراضياً إصبعين للتحريك حتى لا تمنع تمرير
              // الصفحة. اللعبة بملء الشاشة ولا تمرير فيها، فالتحريك بإصبع واحد.
              // هذا الإعداد يتقدّم على إيقاف الإيماءات أدناه في نسخة الويب، لذلك
              // يُضبط على none صراحةً عندما تكون لوحة أو شاشة فوق الخريطة.
              webGestureHandling: (_isOverlayOpen || _isRoutePushed) ? WebGestureHandling.none : WebGestureHandling.greedy,
              style: warmMapStyle,
              onMapCreated: _onMapCreated,
              onCameraMove: (position) {
                _lastCameraPosition = position;
                if ((position.zoom - _currentZoom).abs() >= 1.0) {
                  _currentZoom = position.zoom;
                }
                _detectManualPan(position);
                if (_isPlacingBase) {
                  _onPlacementCameraMove(position);
                }
              },
              // بمجرد توقّف اللاعب عن تحريك الخريطة، تُحسب حقول المنطقة
              // الجديدة محلياً وتظهر فوراً — فالموارد منتشرة بكل مكان
              // يذهب إليه، لا حول موقعه الأول فقط.
              onCameraIdle: () {
                final cam = _lastCameraPosition;
                if (cam != null) _recomputeVisibleFields(cam.target, cam.zoom);
              },
              initialCameraPosition: _initialCamera!,
              markers: {...myLocationMarkers, ...convoyMarkers, ...marchMarkers, ...baseLevelBadgeMarkers},
              groundOverlays: allGroundOverlays,
              circles: resourceFieldTapZones,
              polylines: convoyRoutes,
              // علامة اللاعب مرسومة بالكود (انظر _displayPos)، فلا نقطة أصلية فوقها.
              myLocationEnabled: false,
              myLocationButtonEnabled: false,
              compassEnabled: false,
              mapToolbarEnabled: false,
              zoomControlsEnabled: false,
              scrollGesturesEnabled: !(_isOverlayOpen || _isRoutePushed),
              zoomGesturesEnabled: !(_isOverlayOpen || _isRoutePushed),
              rotateGesturesEnabled: !kIsWeb && !(_isOverlayOpen || _isRoutePushed),
              tiltGesturesEnabled: !kIsWeb && !(_isOverlayOpen || _isRoutePushed),
            ),

          // ── أيقونة اللاعب أثناء التتبع: ثابتة بالوسط والخريطة تنزلق تحتها ──
          if (followingNow && _displayPos != null && _playerDotBytes != null)
            IgnorePointer(
              child: Center(
                child: Image.memory(_playerDotBytes!, width: 26, height: 26, gaplessPlayback: true),
              ),
            ),

          // ── Screen-fixed base pin while placing ───────────
          // The base stays glued to the center of the screen; the map pans
          // underneath it. Sized live from the current zoom so it previews
          // exactly what the GroundOverlay will look like once placed.
          if (_isPlacingBase && _myBaseIconBytes != null)
            IgnorePointer(
              child: Center(
                child: Image.memory(
                  _myBaseIconBytes!,
                  width: _screenSizeForFootprint(
                    _placementZoom,
                    _pendingBasePosition?.latitude ?? _initialCamera!.target.latitude,
                  ),
                  height: _screenSizeForFootprint(
                    _placementZoom,
                    _pendingBasePosition?.latitude ?? _initialCamera!.target.latitude,
                  ),
                  fit: BoxFit.contain,
                ),
              ),
            ),

          Positioned.fill(
            child: Listener(
              behavior: HitTestBehavior.deferToChild,
              child: Stack(
                children: [
                  // ── Status Card Overlay (top) ─────────────────
                  SafeArea(
                    child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: PointerInterceptor(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    StatusCard(
                      playerName: context.watch<ClanService>().playerName,
                      powerLevel: context.watch<ClanService>().energy,
                    ),
                    const SizedBox(height: 8),
                    const GuestBanner(),
                    if (combat.incoming.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      _IncomingAttackBanner(
                        march: combat.incoming.first,
                        more: combat.incoming.length - 1,
                        onTap: () => _showMarchSheet(combat.incoming.first.id),
                      ),
                    ],
                    if (myShield != null) ...[
                      const SizedBox(height: 8),
                      _ShieldChip(shield: myShield),
                    ],
                  ],
                ),
              ),
            ),
          ),

          // ── Action Buttons ────────────────────
          Positioned(
            bottom: 75, // Positioned nicely above the thinner bottom nav bar
            right: 16,
            child: PointerInterceptor(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {},
                child: Column(
                  mainAxisSize: MainAxisSize.min,
              children: [
                FloatingActionButton(
                  heroTag: 'warRoomBtn',
                  onPressed: _toggleWarRoomMode,
                  backgroundColor: AppTheme.surfaceDark,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side:
                        const BorderSide(color: AppTheme.accent, width: 1.5),
                  ),
                  child: Icon(
                    _isWarRoomMode ? Icons.person_pin_circle : Icons.public,
                    color: AppTheme.accent,
                  ),
                ),
                if (baseService.hasBase && baseService.myBase != null) ...[
                  const SizedBox(height: 16),
                  FloatingActionButton(
                    heroTag: 'goToBaseBtn',
                    onPressed: _goToMyBase,
                    backgroundColor: AppTheme.surfaceDark,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: const BorderSide(color: AppTheme.accent, width: 1.5),
                    ),
                    child: const Icon(
                      Icons.cottage,
                      color: AppTheme.accent,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                FloatingActionButton(
                  heroTag: 'locateMeBtn',
                  onPressed: _locateMe,
                  backgroundColor: AppTheme.surfaceDark,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side:
                        const BorderSide(color: AppTheme.accent, width: 1.5),
                  ),
                  child: const Icon(
                    Icons.my_location,
                    color: AppTheme.accent,
                  ),
                ),
                if (!baseService.hasBase && !_isPlacingBase) ...[
                  const SizedBox(height: 16),
                  FloatingActionButton(
                    heroTag: 'buildBaseBtn',
                    onPressed: _showBuildBasePrompt,
                    backgroundColor: AppTheme.danger,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: const BorderSide(color: Colors.white, width: 1.5),
                    ),
                    child: const Icon(
                      Icons.home_work,
                      color: Colors.white,
                    ),
                  ),
                ],
              ],
            ),
            ),
            ),
          ),

          // ── Bottom Navigation Bar ─────────────────────
          Positioned(
            left: 16,
            right: 16,
            bottom: 6, // Almost touching the bottom edge of the screen!
            child: PointerInterceptor(
              child: Container(
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
              decoration: BoxDecoration(
                color: AppTheme.surfaceDark.withValues(alpha: 0.90),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppTheme.accent, width: 1.5),
                boxShadow: [
                  BoxShadow(
                    color: AppTheme.shadow,
                    blurRadius: 20,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _NavButton(
                    icon: Icons.backpack,
                    label: 'الحقيبة',
                    onTap: () {},
                  ),
                  _NavButton(
                    icon: Icons.storefront,
                    label: 'المتجر',
                    onTap: () {},
                  ),
                  _NavButton(
                    icon: Icons.shield,
                    label: 'العشيرة',
                    onTap: () {
                      Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => const ClanScreen()));
                    },
                  ),
                  Consumer2<InboxService, CombatService>(
                    builder: (context, inboxService, combatService, child) {
                      final hasUnread = inboxService.unreadCount > 0 || combatService.unseenReports > 0;
                      return _NavButton(
                        icon: Icons.mail_outline,
                        label: 'الرسائل',
                        showBadge: hasUnread,
                        onTap: () {
                          _isRoutePushed = true;
                          Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => const InboxScreen()),
                          ).then((_) {
                            if (mounted) setState(() => _isRoutePushed = false);
                          });
                        },
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
          ),

          // ── Base Placement Panel ──────────────────────
          if (_isPlacingBase)
            Positioned(
              left: 16,
              right: 16,
              bottom: 82,
              child: PointerInterceptor(
                child: _BasePlacementPanel(
                  errorMessage: _placementError,
                  onConfirm: _placementError == null ? _confirmBasePlacement : null,
                  onCancel: _cancelBasePlacement,
                ),
              ),
            ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Build Base Prompt Dialog ──────────────────────────────
class _BuildBaseDialog extends StatelessWidget {
  final VoidCallback onConfirm;
  final VoidCallback onDismiss;

  const _BuildBaseDialog({required this.onConfirm, required this.onDismiss});

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(24),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 380),
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: AppTheme.scaffoldBg.withValues(alpha: 0.95),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppTheme.accent, width: 2),
            boxShadow: [
              BoxShadow(
                color: AppTheme.shadow,
                blurRadius: 24,
                spreadRadius: 2,
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Image.asset(
                'assets/images/base/base_256.png',
                width: 120,
                height: 120,
              ),
              const SizedBox(height: 16),
              Text(
                'ابنِ قاعدتك الأساسية!',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      color: AppTheme.accent,
                      fontWeight: FontWeight.bold,
                    ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              Text(
                'كل لاعب له الحق ببناء قاعدة أساسية واحدة فقط. اضغط "موافق" ثم حرّك الخريطة تحت القاعدة الثابتة بمنتصف الشاشة لضبط موقعها بدقة (ضمن 300 متر من موقعك الحالي)، بشرط ألا تقترب أكثر من 15 متراً من قاعدة أي لاعب آخر.',
                style: Theme.of(context).textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: onDismiss,
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: AppTheme.textMuted),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      child: const Text('لاحقاً', style: TextStyle(color: AppTheme.textMuted)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: onConfirm,
                      child: const Text('موافق، لنبدأ'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Base Placement Confirm/Cancel Panel ───────────────────
class _BasePlacementPanel extends StatelessWidget {
  final String? errorMessage;
  final VoidCallback? onConfirm;
  final VoidCallback onCancel;

  const _BasePlacementPanel({
    required this.errorMessage,
    required this.onConfirm,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final bool isValid = errorMessage == null;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppTheme.surfaceDark.withValues(alpha: 0.95),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isValid ? AppTheme.success : AppTheme.danger,
            width: 1.5,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(
                  isValid ? Icons.check_circle : Icons.error_outline,
                  color: isValid ? AppTheme.success : AppTheme.danger,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isValid ? 'الموقع صالح — حرّك الخريطة لضبط الموقع ثم ثبّت' : errorMessage!,
                    style: TextStyle(
                      color: isValid ? AppTheme.success : AppTheme.danger,
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: onCancel,
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: AppTheme.textMuted),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                    child: const Text('إلغاء', style: TextStyle(color: AppTheme.textMuted)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: onConfirm,
                    child: const Text('تثبيت القاعدة هنا'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// خانات العربات: المشغولة، والمتاحة، والمقفلة التي يفتحها العرض الخاص (د25).
class _ConvoySlotsIndicator extends StatelessWidget {
  const _ConvoySlotsIndicator();

  @override
  Widget build(BuildContext context) {
    final resources = context.watch<ResourceService>();
    final config = resources.config!;
    final slots = config.convoySlotsFor(context.watch<ClanService>().extraConvoySlots);
    final total = config.convoyConcurrentLimit + config.convoyExtraSlotsMax;
    final active = resources.activeConvoyCount;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('$active/$slots', style: const TextStyle(color: AppTheme.textMuted, fontSize: 12.5)),
        const SizedBox(width: 4),
        for (var i = 0; i < total; i++)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 1.5),
            child: Icon(
              i < active
                  ? Icons.local_shipping
                  : i < slots
                      ? Icons.local_shipping_outlined
                      : Icons.lock_outline,
              size: 16,
              color: i < active
                  ? AppTheme.accent
                  : i < slots
                      ? Colors.white60
                      : AppTheme.gold,
            ),
          ),
      ],
    );
  }
}

// ── Resource Field Bottom Sheet (send-convoy only, phase 1) ───
class _ResourceFieldSheet extends StatelessWidget {
  final String resourceArabicName;
  final String? iconAssetPath;
  final ResourceFieldModel field;
  final ValueChanged<int> onSendConvoy;
  final VoidCallback onHarvest;

  const _ResourceFieldSheet({
    required this.resourceArabicName,
    required this.iconAssetPath,
    required this.field,
    required this.onSendConvoy,
    required this.onHarvest,
  });

  @override
  Widget build(BuildContext context) {
    final position = context.watch<LocationService>().lastPosition;
    final durationSeconds =
        context.read<ResourceService>().config?.harvestChannelDurationSeconds ?? 7;
    final config = context.read<ResourceService>().config;
    final options = config?.convoyGatherOptions ?? const <ConvoyGatherOption>[];
    final hqLevel = context.read<PlayerBaseService>().hqLevel;
    final perHarvest = config?.harvestValue(field.resourceType, hqLevel) ?? 0;
    final extraSlots = context.watch<ClanService>().extraConvoySlots;
    final lockedSlots = config == null ? 0 : config.convoyExtraSlotsMax - extraSlots.clamp(0, config.convoyExtraSlotsMax);
    var isInsideField = false;
    if (position != null) {
      final playerCell = H3ServiceBase().getH3Index(
        latlong2.LatLng(position.latitude, position.longitude),
      );
      isInsideField = playerCell.toRadixString(16) == field.id;
    }

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        decoration: BoxDecoration(
          color: AppTheme.scaffoldBg.withValues(alpha: 0.97),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border.all(color: AppTheme.accent, width: 1.5),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (iconAssetPath != null)
              Image.asset(iconAssetPath!, width: 72, height: 72)
            else
              const Icon(Icons.diamond, color: AppTheme.accent, size: 56),
            const SizedBox(height: 12),
            Text(
              'حقل $resourceArabicName',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    color: AppTheme.accent,
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 8),
            Text(
              isInsideField
                  ? 'اضغط مطوّلاً $durationSeconds ثوانٍ لحصاد القيمة الكاملة'
                  : 'قف داخل حدود الحقل لتفعيل الحصاد بالحضور الفعلي (قيمة كاملة)',
              style: Theme.of(context).textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            _HoldToHarvestButton(
              enabled: isInsideField,
              durationSeconds: durationSeconds,
              onComplete: onHarvest,
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                const Icon(Icons.local_shipping, color: AppTheme.accent, size: 20),
                const SizedBox(width: 6),
                Text('أرسل عربة تجمع لك', style: Theme.of(context).textTheme.titleSmall),
                const Spacer(),
                if (config != null) const _ConvoySlotsIndicator(),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                for (var i = 0; i < options.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: _ConvoyOptionButton(
                      option: options[i],
                      amount: (perHarvest * options[i].multiplier).round(),
                      resourceName: resourceArabicName,
                      onTap: () => onSendConvoy(i),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'المدة هي وقت الجمع عند الحقل، ويُضاف إليها وقت الطريق ذهاباً وإياباً',
              style: Theme.of(context).textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
            if (config != null && lockedSlots > 0) ...[
              const SizedBox(height: 6),
              Text(
                '${lockedSlots == 1 ? 'عربة إضافية دائمة' : lockedSlots == 2 ? 'عربتان إضافيتان دائمتان' : '$lockedSlots عربات إضافية دائمة'} في العرض الخاص — قريباً',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppTheme.gold),
                textAlign: TextAlign.center,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// لوحة عربة على الطريق: الحالة والعدّاد وما جمعته، وزر الاسترجاع (على غرار
/// استدعاء المسيرة في Whiteout Survival). تتحدث كل ثانية من مستند العربة.
class _ConvoySheet extends StatefulWidget {
  final String convoyId;
  final Map<String, String> resourceNames;
  final ValueChanged<int> onRecall;

  const _ConvoySheet({required this.convoyId, required this.resourceNames, required this.onRecall});

  @override
  State<_ConvoySheet> createState() => _ConvoySheetState();
}

class _ConvoySheetState extends State<_ConvoySheet> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  static String _clock(Duration d) {
    final total = d.isNegative ? 0 : d.inSeconds;
    final h = total ~/ 3600, m = (total % 3600) ~/ 60, s = total % 60;
    String two(int v) => v.toString().padLeft(2, '0');
    return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
  }

  @override
  Widget build(BuildContext context) {
    final resources = context.watch<ResourceService>();
    final convoy = resources.myConvoys.where((c) => c.id == widget.convoyId && c.isEnRoute).firstOrNull;
    final config = resources.config;
    final hqLevel = context.read<PlayerBaseService>().hqLevel;
    final now = DateTime.now();

    Widget body;
    if (convoy == null) {
      body = const Text('عادت العربة', textAlign: TextAlign.center);
    } else {
      final name = widget.resourceNames[convoy.resourceType] ?? convoy.resourceType;
      final perHarvest = config?.harvestValue(convoy.resourceType, hqLevel) ?? 0;
      final full = (perHarvest * convoy.loadMultiplier).round();
      final gathering = convoy.isGathering;
      final outbound = now.isBefore(convoy.arriveAtFieldAt);
      final gathered = (perHarvest * convoy.loadMultiplier * convoy.gatheredFraction).round();
      final (String phase, String carry) = outbound
          ? ('في طريق الذهاب إلى الحقل', 'الحمولة الكاملة عند انتهاء الجمع: نحو $full $name')
          : gathering
              ? ('تجمع عند الحقل', 'جمعت حتى الآن نحو $gathered من $full $name')
              : ('في طريق العودة', full > 0 ? 'تحمل نحو $full $name' : 'تعود فارغة');
      final recallable = convoy.canRecall && !convoy.id.startsWith('pending_');
      final recallEstimate = outbound ? 0 : gathered;
      body = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(phase, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Text(_clock(convoy.nextMilestone.difference(now)),
              style: const TextStyle(color: AppTheme.accent, fontSize: 28, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Text(carry, style: const TextStyle(color: Colors.white70, fontSize: 13.5), textAlign: TextAlign.center),
          if (gathering) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: convoy.gatheredFraction,
                minHeight: 8,
                backgroundColor: Colors.white12,
                valueColor: const AlwaysStoppedAnimation(AppTheme.accent),
              ),
            ),
          ],
          if (recallable) ...[
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () => widget.onRecall(recallEstimate),
                icon: const Icon(Icons.undo),
                label: const Text('استرجاع العربة'),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              outbound
                  ? 'تعود فارغة من مكانها الحالي، بالمدة التي قطعتها'
                  : 'تعود الآن بما جمعته حتى هذه اللحظة',
              style: Theme.of(context).textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
          ],
        ],
      );
    }

    final name = convoy == null ? '' : (widget.resourceNames[convoy.resourceType] ?? convoy.resourceType);
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        decoration: BoxDecoration(
          color: AppTheme.scaffoldBg.withValues(alpha: 0.97),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border.all(color: AppTheme.accent, width: 1.5),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.local_shipping, color: AppTheme.accent),
                const SizedBox(width: 8),
                Text(convoy == null ? 'العربة' : 'عربة $name',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          color: AppTheme.accent,
                          fontWeight: FontWeight.bold,
                        )),
              ],
            ),
            const SizedBox(height: 14),
            body,
          ],
        ),
      ),
    );
  }
}

/// زر خيار مدة العربة: المدة والحمولة المتوقعة.
class _ConvoyOptionButton extends StatelessWidget {
  final ConvoyGatherOption option;
  final int amount;
  final String resourceName;
  final VoidCallback onTap;

  const _ConvoyOptionButton({
    required this.option,
    required this.amount,
    required this.resourceName,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final h = option.hours;
    final label = h == 1
        ? 'ساعة'
        : h == 2
            ? 'ساعتان'
            : h < 1
                ? '${option.duration.inMinutes} دقيقة'
                : '${h % 1 == 0 ? h.toInt() : h} ساعات';
    return Material(
      color: AppTheme.accent.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppTheme.accent.withValues(alpha: 0.6)),
          ),
          child: Column(
            children: [
              Text(label,
                  style: const TextStyle(color: AppTheme.accent, fontWeight: FontWeight.bold, fontSize: 15)),
              const SizedBox(height: 4),
              Text('≈ $amount',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
              Text(resourceName, style: const TextStyle(color: Colors.white70, fontSize: 11.5)),
            ],
          ),
        ),
      ),
    );
  }
}

/// زر الضغط المستمر لحصاد المورد بالحضور الفعلي (أول نمط "ضغط مطوّل بمؤقت"
/// بهذا المشروع). يُلغى فوراً بلا استئناف جزئي عند رفع الإصبع، أو عند تحوّل
/// [enabled] إلى false أثناء الضغط (خروج اللاعب من حدود الحقل حياً).
class _HoldToHarvestButton extends StatefulWidget {
  final bool enabled;
  final int durationSeconds;
  final VoidCallback onComplete;

  const _HoldToHarvestButton({
    required this.enabled,
    required this.durationSeconds,
    required this.onComplete,
  });

  @override
  State<_HoldToHarvestButton> createState() => _HoldToHarvestButtonState();
}

class _HoldToHarvestButtonState extends State<_HoldToHarvestButton>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: Duration(seconds: widget.durationSeconds),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          widget.onComplete();
        }
      });
  }

  @override
  void didUpdateWidget(covariant _HoldToHarvestButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled) {
      _controller.stop();
      _controller.value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _start() {
    if (!widget.enabled) return;
    _controller.forward(from: 0);
  }

  void _cancel() {
    if (_controller.status != AnimationStatus.completed) {
      _controller.stop();
      _controller.value = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.enabled ? AppTheme.accent : Colors.grey;
    return GestureDetector(
      onLongPressDown: (_) => _start(),
      onLongPressUp: _cancel,
      onLongPressCancel: _cancel,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          return Container(
            height: 52,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: color, width: 1.5),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned.fill(
                  child: FractionallySizedBox(
                    alignment: AlignmentDirectional.centerStart,
                    widthFactor: _controller.value,
                    child: Container(color: color.withValues(alpha: 0.35)),
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.front_hand, color: color),
                    const SizedBox(width: 8),
                    Text(
                      'اضغط مطوّلاً للحصاد',
                      style: TextStyle(color: color, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool showBadge;

  const _NavButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.showBadge = false,
  });

  @override
  Widget build(BuildContext context) {
    const goldColor = AppTheme.gold; // Matching Profile Gold
    return InkWell(
      onTap: onTap,
      splashColor: goldColor.withValues(alpha: 0.2),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(
                  icon,
                  color: goldColor,
                  size: 22,
                ),
                if (showBadge)
                  Positioned(
                    right: -2,
                    top: -2,
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: AppTheme.dangerFill,
                        shape: BoxShape.circle,
                        border: Border.all(color: AppTheme.surfaceDark, width: 1.0),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: goldColor,
                    fontWeight: FontWeight.bold,
                    fontSize: 11,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

/// شريط تحذير أعلى الخريطة: جيش معادٍ في طريقه لقاعدتي (المواصفات 11.4).
class _IncomingAttackBanner extends StatefulWidget {
  final March march;
  final int more;
  final VoidCallback onTap;
  const _IncomingAttackBanner({required this.march, required this.more, required this.onTap});

  @override
  State<_IncomingAttackBanner> createState() => _IncomingAttackBannerState();
}

class _IncomingAttackBannerState extends State<_IncomingAttackBanner> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = widget.march.arriveAt.difference(DateTime.now());
    final secs = left.isNegative ? 0 : left.inSeconds;
    final clock = '${(secs ~/ 60).toString().padLeft(2, '0')}:${(secs % 60).toString().padLeft(2, '0')}';
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Material(
        color: AppTheme.dangerFill,
        borderRadius: BorderRadius.circular(12),
        elevation: 3,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: widget.onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Row(
              children: [
                const Icon(Icons.warning_amber, color: AppTheme.textPrimary, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'هجوم قادم من ${widget.march.ownerName}${widget.more > 0 ? ' و${widget.more} غيره' : ''}',
                    style: const TextStyle(color: AppTheme.textPrimary, fontWeight: FontWeight.bold, fontSize: 13),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text(left.isNegative ? 'الآن' : clock,
                    style: const TextStyle(color: AppTheme.textPrimary, fontWeight: FontWeight.bold, fontSize: 15)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// شارة درع قاعدتي والوقت المتبقي منه.
class _ShieldChip extends StatelessWidget {
  final ActiveShield shield;
  const _ShieldChip({required this.shield});

  @override
  Widget build(BuildContext context) {
    final left = shield.until.difference(DateTime.now());
    final h = left.inHours;
    final text = h >= 24 ? '${left.inDays} يوم' : (h > 0 ? '$h ساعة' : '${left.inMinutes.clamp(1, 59)} دقيقة');
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: AppTheme.surfaceDark.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppTheme.accent),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.shield, color: AppTheme.accent, size: 16),
              const SizedBox(width: 6),
              Text('${shield.label}: $text',
                  style: const TextStyle(color: AppTheme.textPrimary, fontSize: 12, fontWeight: FontWeight.bold)),
            ],
          ),
        ),
      ),
    );
  }
}
