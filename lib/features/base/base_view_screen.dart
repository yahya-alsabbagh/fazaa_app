import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/models/game_rules.dart';
import '../../core/models/resource_models.dart';
import '../../core/services/clan_service.dart';
import '../../core/services/player_base_service.dart';
import '../../core/services/resource_service.dart';
import '../../core/theme/app_theme.dart';
import 'base_ui.dart';
import 'my_base_sheet.dart';
import 'tower_sheet.dart';

/// يفتح شاشة القاعدة: أرض القاعدة، ومركز القيادة بالوسط، وكل مبنى بمكانه.
void openBaseView(BuildContext context) {
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BaseViewScreen()));
}

/// أرض القاعدة: جزيرة بسور وسط البحر. نسبة العرض للارتفاع ثابتة، والأماكن
/// تحت محسوبة كنسبة منها. حواف الصورة تذوب بلون البحر [_kSea].
const _kGroundAsset = 'assets/images/base/base_ground.jpg';
const double _kGroundAspect = 1536 / 1024;
const Color _kSea = Color(0xFF27474C);

/// الجزء الظاهر من عرض الرسمة على الهاتف الطولي: تُكبَّر الأرض حتى تظهر المباني
/// بحجم يسهل الضغط عليه، وتبقى كل أماكن المباني ولوحات أسمائها داخل الشاشة،
/// ويظهر طرفا السور بالسحب.
const double _kFieldWidthFraction = 0.7;

/// مركز القيادة بوسط الساحة.
const Offset _kHqCenter = Offset(0.5, 0.43);
const double _kHqSize = 0.15;

/// أماكن المباني الثمانية على الأرض (نسبة من العرض والارتفاع): ثلاثة صفوف على
/// جانبي مركز القيادة، وموقع فوقه وآخر تحته. المبنى ذو `baseSlot` يأخذ مكانه،
/// والباقي يأخذ الأماكن الفارغة حسب `order`. الأماكن مرتبطة بالرسمة نفسها،
/// فتتغير معها إذا تبدّلت الأرض.
const List<Offset> _kBuildingSlots = [
  Offset(0.29, 0.265),
  Offset(0.71, 0.265),
  Offset(0.255, 0.455),
  Offset(0.745, 0.455),
  Offset(0.29, 0.68),
  Offset(0.71, 0.68),
  Offset(0.5, 0.185),
  Offset(0.5, 0.68),
];

/// مواقع الأبراج الـ12 على سور الأرض (نسبة من العرض والارتفاع)، مرتبة حسب
/// ترتيب فتحها في مسبك الدفاعات: الموقع 0 يُفتح أولاً. مرتبطة برسمة الأرض.
const List<Offset> kTowerSlots = [
  Offset(0.498, 0.073), // منتصف الأعلى
  Offset(0.501, 0.840), // منتصف الأسفل
  Offset(0.339, 0.083), // الأعلى يساراً
  Offset(0.658, 0.083), // الأعلى يميناً
  Offset(0.339, 0.825), // الأسفل يساراً
  Offset(0.658, 0.825), // الأسفل يميناً
  // المواقع التالية قرب حافة الرسمة، وعلى الهاتف قد تحتاج تحريكاً حتى تظهر،
  // لذلك تُفتح بعد المواقع الظاهرة.
  Offset(0.182, 0.220), // الزاوية العليا اليسرى
  Offset(0.814, 0.220), // الزاوية العليا اليمنى
  Offset(0.173, 0.688), // الزاوية السفلى اليسرى
  Offset(0.827, 0.688), // الزاوية السفلى اليمنى
  Offset(0.091, 0.444), // منتصف اليسار
  Offset(0.908, 0.444), // منتصف اليمين
];
const double _kTowerMarkerSize = 0.05;

/// عرض منطقة المبنى ولوحة اسمه كنسبة من حجم المبنى، حتى لا يُقصّ الاسم.
const double _kTileWidthFactor = 2.2;
const double _kBuildingSize = 0.095;

class BaseViewScreen extends StatefulWidget {
  const BaseViewScreen({super.key});

  @override
  State<BaseViewScreen> createState() => _BaseViewScreenState();
}

class _BaseViewScreenState extends State<BaseViewScreen> {
  final _viewer = TransformationController();
  Timer? _ticker;
  Size? _centeredFor;

  @override
  void initState() {
    super.initState();
    // يحدّث العدادات كل ثانية ويُظهر اكتمال البناء الكسول فوراً.
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _viewer.dispose();
    super.dispose();
  }

  /// يوزّع المباني على الأماكن: `baseSlot` أولاً، والباقي بالترتيب.
  Map<int, BuildingDef> _assignSlots(List<BuildingDef> defs) {
    final bySlot = <int, BuildingDef>{};
    final rest = <BuildingDef>[];
    for (final d in defs) {
      final slot = d.baseSlot;
      if (slot != null && slot >= 0 && slot < _kBuildingSlots.length && !bySlot.containsKey(slot)) {
        bySlot[slot] = d;
      } else {
        rest.add(d);
      }
    }
    var next = 0;
    for (final d in rest) {
      while (next < _kBuildingSlots.length && bySlot.containsKey(next)) {
        next++;
      }
      if (next >= _kBuildingSlots.length) break;
      bySlot[next] = d;
    }
    return bySlot;
  }

  @override
  Widget build(BuildContext context) {
    final base = context.watch<PlayerBaseService>();
    final config = context.watch<ResourceService>().config;
    final clan = context.watch<ClanService>();

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: _kSea,
        body: Stack(
          children: [
            Positioned.fill(
              child: LayoutBuilder(builder: (context, box) => _ground(box.biggest, base, config)),
            ),
            // ظلال الأطراف: البحر يغمق نحو الحواف فتبرز الجزيرة.
            const Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      radius: 0.95,
                      colors: [Color(0x00000000), Color(0x00000000), Color(0x8C000000)],
                      stops: [0, 0.55, 1],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(top: 0, left: 0, right: 0, child: _hud(context, base, config, clan)),
            Positioned(bottom: 0, left: 0, right: 0, child: _bottomBar(context)),
          ],
        ),
      ),
    );
  }

  /// الأرض تغطي الشاشة. بالموبايل الطولي (الأساس) الساحة الخضراء تملي العرض،
  /// والسور على الجانبين ينشاف بالسحب، وفوك وجوه بحر. تنسحب وتتكبّر، وأول
  /// مرة تتوسّط على مركز القيادة.
  Widget _ground(Size view, PlayerBaseService base, GameConfigModel? config) {
    final width =
        math.min(math.max(view.width, view.height * _kGroundAspect), view.width / _kFieldWidthFraction);
    final height = width / _kGroundAspect;
    final canvas = Size(math.max(width, view.width), math.max(height, view.height));
    final ox = (canvas.width - width) / 2;
    // لوحات الأسماء تصغر شوية بالموبايل حتى ما تتداخل، وتبقى مقروءة.
    final tagScale = (width / 600).clamp(0.9, 1.0);
    final oy = (canvas.height - height) / 2;
    if (_centeredFor != view) {
      _centeredFor = view;
      _viewer.value = Matrix4.translationValues(
        -(canvas.width - view.width) / 2,
        -(oy + height * _kHqCenter.dy - view.height / 2).clamp(0.0, canvas.height - view.height),
        0,
      );
    }

    final children = <Widget>[
      Positioned(
        left: ox,
        top: oy,
        width: width,
        height: height,
        child: Image.asset(_kGroundAsset, fit: BoxFit.fill, filterQuality: FilterQuality.medium),
      ),
    ];

    if (config != null) {
      final slots = _assignSlots(config.buildings);
      final now = DateTime.now();
      slots.forEach((slot, def) {
        final size = width * _kBuildingSize;
        final center = _kBuildingSlots[slot];
        final level = base.buildingLevel(def.id);
        final production = def.production;
        final ready = production == null ? 0 : production.accrued(level, base.productionSince(def.id), now);
        children.add(Positioned(
          left: ox + center.dx * width - size * _kTileWidthFactor / 2,
          top: oy + center.dy * height - size / 2,
          width: size * _kTileWidthFactor,
          child: _BuildingTile(
            def: def,
            size: size,
            level: level,
            ready: ready,
            full: production != null && level > 0 && ready >= production.capacity(level),
            onCollect: () => _collect(def, ready),
            upgrade: base.buildingUpgrade(def.id),
            locked: base.hqLevel < def.unlockHqLevel,
            tagScale: tagScale,
            onTap: () => showMyBaseSheet(context, focus: def.id),
          ),
        ));
      });
    }

    if (config != null && config.towerTech != null) {
      final unlocked = unlockedTowerSlots(config, base);
      final markerSize = width * _kTowerMarkerSize;
      for (var i = 0; i < kTowerSlots.length; i++) {
        final tower = base.towerAt(i);
        final def = tower == null ? null : config.towers.where((t) => t.id == tower.type).firstOrNull;
        final art = tower != null && tower.isBuilt ? GameArt.tower(tower.type) : null;
        // البرج المبني برسمته يغطي برج السور تحته، فيكبر عن العلامة. يُرسم تحت
        // المباني حتى لا يغطي لوحات أسمائها.
        final size = art != null ? markerSize * 1.75 : markerSize;
        children.insert(1, Positioned(
          left: ox + kTowerSlots[i].dx * width - size,
          top: oy + kTowerSlots[i].dy * height - size * (art != null ? 0.62 : 0.5),
          width: size * 2,
          child: _TowerMarker(
            size: size,
            locked: tower == null && i >= unlocked,
            tower: tower,
            art: art,
            icon: def == null ? null : towerIcon(def.icon),
            techLevel: def == null ? null : base.towerTechLevel(def.id),
            onTap: () => showTowerSheet(context, i),
          ),
        ));
      }
    }

    final hqSize = width * _kHqSize;
    final hqUpgrade = base.hqUpgrade;
    children.add(Positioned(
      left: ox + _kHqCenter.dx * width - hqSize * 0.75,
      top: oy + _kHqCenter.dy * height - hqSize / 2,
      width: hqSize * 1.5,
      child: GestureDetector(
        onTap: () => showMyBaseSheet(context, focus: 'hq'),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: hqSize,
              height: hqSize,
              child: Image.asset('assets/images/base/base_256.png', fit: BoxFit.contain),
            ),
            _tagUnder(hqSize, tagScale, _NameTag(
              name: 'مركز القيادة',
              level: base.hqLevel,
              progress: hqUpgrade == null ? null : _progress(hqUpgrade.startedAt, hqUpgrade.completeAt),
              remaining: hqUpgrade?.completeAt.difference(DateTime.now()),
            )),
          ],
        ),
      ),
    ));

    return InteractiveViewer(
      transformationController: _viewer,
      constrained: false,
      minScale: math.min(view.width / canvas.width, view.height / canvas.height),
      maxScale: 2.5,
      child: SizedBox.fromSize(size: canvas, child: Stack(clipBehavior: Clip.none, children: children)),
    );
  }

  /// ضغطة على فقاعة الإنتاج فوك المبنى: تجمع بدون ما تفتح ورقته.
  Future<void> _collect(BuildingDef def, int ready) async {
    final p = def.production;
    if (p == null) return;
    final clan = context.read<ClanService>();
    final config = context.read<ResourceService>().config;
    final collectable = p.collectable(ready, (r) => balanceOf(clan, r));
    final messenger = ScaffoldMessenger.of(context);
    void show(String text, bool error) => messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(text, textAlign: TextAlign.center),
        backgroundColor: error ? AppTheme.danger : AppTheme.successFill,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ));
    if (collectable < 1) {
      final missing = p.inputs.keys.where((r) => balanceOf(clan, r) < p.inputs[r]!).map((r) => config?.resourceName(r) ?? r);
      show('ينقصك ${missing.join(' و')} حتى تجمع إنتاج ${def.displayName}', true);
      return;
    }
    show('+$collectable ${config?.resourceName(p.output) ?? p.output}', false);
    final error = await context.read<PlayerBaseService>().collectProduction(def.id, partial: collectable < ready);
    if (error != null && mounted) show(error, true);
  }

  Widget _hud(BuildContext context, PlayerBaseService base, GameConfigModel? config, ClanService clan) {
    final slots = config == null
        ? 0
        : config.buildQueueSlots + (clan.builders.secondActiveAt(DateTime.now()) ? 1 : 0);
    final busy = base.activeConstructions;
    Widget chip(Widget icon, String text) => Container(
          padding: const EdgeInsets.fromLTRB(8, 2, 5, 2),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppTheme.accent.withValues(alpha: 0.18)),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            icon,
            const SizedBox(width: 4),
            Text(text, style: AppTheme.heading(fontSize: 13, fontWeight: FontWeight.w600, color: AppTheme.textPrimary)),
          ]),
        );
    return SafeArea(
      bottom: false,
      child: GamePanel(
        margin: const EdgeInsets.all(10),
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
        opacity: 0.94,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                buildingPortrait('hq', level: base.hqLevel, size: 38),
                const SizedBox(width: 10),
                Expanded(
                  child: Text('قاعدتي',
                      style: AppTheme.heading(fontSize: 19, color: AppTheme.goldLight).copyWith(
                        shadows: const [Shadow(color: Colors.black, blurRadius: 4, offset: Offset(0, 2))],
                      )),
                ),
                chip(const GemIcon(size: 18), '${clan.gems}'),
                const SizedBox(width: 6),
                chip(Icon(Icons.engineering, size: 18, color: busy >= slots ? AppTheme.warning : AppTheme.accent),
                    '$busy/$slots'),
              ],
            ),
            const SizedBox(height: 8),
            ResourceBar(clan: clan),
          ],
        ),
      ),
    );
  }

  /// أزرار تحت الشاشة، بمتناول الإبهام بالموبايل.
  Widget _bottomBar(BuildContext context) {
    Widget button(IconData icon, String label, VoidCallback onTap) => Expanded(
          child: SizedBox(
            height: 52,
            child: OutlinedButton.icon(
              onPressed: onTap,
              icon: Icon(icon, size: 22),
              label: Text(label, style: AppTheme.heading(fontSize: 16)),
            ),
          ),
        );
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: Row(
          children: [
            button(Icons.map, 'الخريطة', () => Navigator.of(context).pop()),
            const SizedBox(width: 10),
            button(Icons.apartment, 'المباني', () => showMyBaseSheet(context)),
          ],
        ),
      ),
    );
  }
}

/// لوحة الاسم تطلع لاصقة بأسفل الرسمة (الرسمة بيها فراغ تحت المنصة).
Widget _tagUnder(double artSize, double scale, Widget tag) => Transform.translate(
      offset: Offset(0, -artSize * 0.12),
      child: scale == 1 ? tag : Transform.scale(scale: scale, alignment: Alignment.topCenter, child: tag),
    );

double _progress(DateTime startedAt, DateTime completeAt) {
  final total = completeAt.difference(startedAt).inMilliseconds;
  if (total <= 0) return 1;
  return (DateTime.now().difference(startedAt).inMilliseconds / total).clamp(0.0, 1.0);
}

/// مبنى واحد على الأرض: رسمته (أو شكل مرسوم بالكود)، واسمه ومستواه، وشريط
/// البناء لو قيد البناء.
class _BuildingTile extends StatelessWidget {
  final BuildingDef def;
  final double size;
  final int level;

  /// إنتاج متجمّع جاهز للجمع (0 = ماكو فقاعة)، و[full] = المخزن مليان.
  final int ready;
  final bool full;
  final VoidCallback onCollect;
  final BuildingUpgradeState? upgrade;
  final bool locked;
  final double tagScale;
  final VoidCallback onTap;

  const _BuildingTile({
    required this.def,
    required this.size,
    required this.level,
    required this.ready,
    required this.full,
    required this.onCollect,
    required this.upgrade,
    required this.locked,
    required this.tagScale,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final building = upgrade != null;
    final output = def.production?.output;
    final art = level > 0 ? GameArt.building(def.icon, level: level) : null;
    final state = locked
        ? _PlotState.locked
        : building
            ? _PlotState.constructing
            : level == 0
                ? _PlotState.empty
                : _PlotState.built;

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.translucent,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: size,
            height: size,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: art != null && !building
                      ? Image.asset(art, fit: BoxFit.contain)
                      : _PlotGraphic(state: state, icon: buildingIcon(def.icon), size: size),
                ),
                if (output != null && ready > 0)
                  Positioned(
                    // فوق أعلى المبنى نفسه لا فوقه، حتى لا تغطي لوحة اسم المبنى الذي فوقه.
                    top: size * 0.1,
                    left: -size * 0.5,
                    right: -size * 0.5,
                    child: Center(child: _ProductionBubble(resource: output, amount: ready, full: full, onTap: onCollect)),
                  ),
              ],
            ),
          ),
          _tagUnder(size, tagScale, _NameTag(
            name: def.displayName,
            level: level,
            dimmed: locked,
            note: locked ? 'يفتح بالمركز ${def.unlockHqLevel}' : (state == _PlotState.empty ? 'ابنِ' : null),
            progress: building ? _progress(upgrade!.startedAt, upgrade!.completeAt) : null,
            remaining: upgrade?.completeAt.difference(DateTime.now()),
          )),
        ],
      ),
    );
  }
}

/// علامة موقع برج على السور: قفل، أو "+" للبناء، أو برج قيد البناء، أو برج
/// مبني بأيقونة نوعه ومستوى تقنيته. الرسمة نفسها فيها البرج، والعلامة فوقه.
class _TowerMarker extends StatelessWidget {
  final double size;
  final bool locked;
  final TowerState? tower;
  final IconData? icon;
  final String? art;
  final int? techLevel;
  final VoidCallback onTap;

  const _TowerMarker({
    required this.size,
    required this.locked,
    required this.tower,
    required this.art,
    required this.icon,
    required this.techLevel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final t = tower;
    final building = t != null && !t.isBuilt;
    final (IconData glyph, Color color) = locked
        ? (Icons.lock, Colors.white54)
        : t == null
            ? (Icons.add, AppTheme.accent)
            : building
                ? (Icons.construction, AppTheme.warning)
                : (icon ?? Icons.cell_tower, AppTheme.accent);
    if (art != null) {
      return GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(width: size, height: size, child: Image.asset(art!, fit: BoxFit.contain)),
            if (techLevel != null) Transform.translate(offset: Offset(0, -size * 0.16), child: LevelBadge(techLevel!, fontSize: 10)),
          ],
        ),
      );
    }
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.black.withValues(alpha: locked ? 0.45 : 0.7),
              border: Border.all(color: color, width: 1.5),
              boxShadow: locked ? null : [BoxShadow(color: AppTheme.shadow, blurRadius: 6)],
            ),
            child: Icon(glyph, color: color, size: size * 0.6),
          ),
          if (building)
            Text(formatDuration(t.completeAt.difference(DateTime.now())),
                style: const TextStyle(color: AppTheme.warning, fontSize: 9.5, fontWeight: FontWeight.bold))
          else if (t != null && techLevel != null)
            Container(
              margin: const EdgeInsets.only(top: 1),
              padding: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.7), borderRadius: BorderRadius.circular(6)),
              child: Text('$techLevel',
                  style: const TextStyle(color: AppTheme.accent, fontSize: 9.5, fontWeight: FontWeight.bold)),
            ),
        ],
      ),
    );
  }
}

/// فقاعة فوك مبنى الإنتاج: المورد والكمية المتجمّعة، وضغطة وحدة تجمعها.
class _ProductionBubble extends StatelessWidget {
  final String resource;
  final int amount;
  final bool full;
  final VoidCallback onTap;

  const _ProductionBubble({required this.resource, required this.amount, required this.full, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final color = full ? AppTheme.warning : AppTheme.success;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(9, 2, 4, 2),
        decoration: BoxDecoration(
          color: AppTheme.frameDark.withValues(alpha: 0.88),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: color, width: 2),
          boxShadow: const [BoxShadow(color: AppTheme.shadow, blurRadius: 8, offset: Offset(0, 3))],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ResourceIcon(resource, size: 24),
            const SizedBox(width: 4),
            Text(compactNumber(amount), style: AppTheme.heading(fontSize: 14, color: color)),
          ],
        ),
      ),
    );
  }
}

enum _PlotState { locked, empty, constructing, built }

/// الشكل المؤقت للمبنى لحد ما تجهز رسوماته: منصة سداسية بنفس روح أرض القاعدة.
class _PlotGraphic extends StatelessWidget {
  final _PlotState state;
  final IconData icon;
  final double size;

  const _PlotGraphic({required this.state, required this.icon, required this.size});

  @override
  Widget build(BuildContext context) {
    final (IconData glyph, Color color) = switch (state) {
      _PlotState.locked => (Icons.lock, Colors.white54),
      _PlotState.empty => (Icons.add, AppTheme.accent),
      _PlotState.constructing => (Icons.construction, AppTheme.warning),
      _PlotState.built => (icon, AppTheme.accent),
    };
    return CustomPaint(
      painter: _HexPlatePainter(state: state, accent: color),
      child: Center(
        child: Transform.translate(
          offset: Offset(0, -size * 0.05),
          child: state == _PlotState.built
              ? GameEmblem(icon: glyph, size: size * 0.42)
              : Icon(glyph, color: color, size: size * 0.38),
        ),
      ),
    );
  }
}

class _HexPlatePainter extends CustomPainter {
  final _PlotState state;
  final Color accent;

  _HexPlatePainter({required this.state, required this.accent});

  Path _hex(Rect r) {
    final c = r.center;
    final rx = r.width / 2;
    final ry = r.height / 2;
    final path = Path();
    for (var i = 0; i < 6; i++) {
      final a = math.pi / 3 * i;
      final p = Offset(c.dx + rx * math.cos(a), c.dy + ry * math.sin(a));
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    return path..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    // منظور مائل: المنصة أعرض من ارتفاعها، وتحتها حافة تعطيها سُمك.
    final plate = Rect.fromCenter(
      center: Offset(size.width / 2, size.height * 0.5),
      width: size.width * 0.92,
      height: size.height * 0.62,
    );
    final edge = plate.shift(Offset(0, size.height * 0.07));

    if (state == _PlotState.empty || state == _PlotState.locked) {
      canvas.drawPath(_hex(plate), Paint()..color = Colors.black.withValues(alpha: state == _PlotState.locked ? 0.45 : 0.3));
      final dash = Paint()
        ..color = accent.withValues(alpha: 0.8)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.5, size.width * 0.02);
      for (final metric in _hex(plate).computeMetrics()) {
        final step = size.width * 0.07;
        for (var d = 0.0; d < metric.length; d += step * 2) {
          canvas.drawPath(metric.extractPath(d, d + step), dash);
        }
      }
      return;
    }

    // منصة خرسانية مثل منصة رسمة مركز القيادة: حافة رمادية داكنة وسطح فاتح.
    canvas.drawPath(_hex(edge.shift(Offset(0, size.height * 0.03))), Paint()..color = Colors.black.withValues(alpha: 0.35));
    canvas.drawPath(_hex(edge), Paint()..color = const Color(0xFF6E6F6C));
    canvas.drawPath(
      _hex(plate),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFD5D4CC), Color(0xFF9C9B94)],
        ).createShader(plate),
    );
    final inner = Rect.fromCenter(center: plate.center, width: plate.width * 0.78, height: plate.height * 0.74);
    canvas.drawPath(
      _hex(inner),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF4A4636), Color(0xFF2A281F)],
        ).createShader(inner),
    );
    canvas.drawPath(
      _hex(inner),
      Paint()
        ..color = accent.withValues(alpha: 0.7)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.2, size.width * 0.018),
    );
  }

  @override
  bool shouldRepaint(_HexPlatePainter old) => old.state != state || old.accent != accent;
}

/// لوحة الاسم تحت المبنى: الاسم والمستوى، وشريط ووقت متبقي لو قيد البناء.
class _NameTag extends StatelessWidget {
  final String name;
  final int level;
  final bool dimmed;
  final String? note;
  final double? progress;
  final Duration? remaining;

  const _NameTag({
    required this.name,
    required this.level,
    this.dimmed = false,
    this.note,
    this.progress,
    this.remaining,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppTheme.panelTop.withValues(alpha: 0.95), AppTheme.frameDark.withValues(alpha: 0.95)],
        ),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: (dimmed ? Colors.white24 : AppTheme.accent).withValues(alpha: 0.7)),
        boxShadow: const [BoxShadow(color: AppTheme.shadow, blurRadius: 4, offset: Offset(0, 2))],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(name,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.heading(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: dimmed ? Colors.white60 : AppTheme.textPrimary)
                        .copyWith(height: 1.3)),
              ),
              if (level > 0) ...[
                const SizedBox(width: 5),
                LevelBadge(level, fontSize: 10),
              ],
            ],
          ),
          if (note != null)
            Text(note!, style: TextStyle(color: dimmed ? Colors.white54 : AppTheme.accent, fontSize: 9.5)),
          if (progress != null) ...[
            const SizedBox(height: 3),
            SizedBox(width: 70, child: GameProgressBar(value: progress!, height: 6, color: AppTheme.warning)),
            if (remaining != null)
              Text(formatDuration(remaining!), style: const TextStyle(color: AppTheme.warning, fontSize: 9.5)),
          ],
        ],
      ),
    );
  }
}
