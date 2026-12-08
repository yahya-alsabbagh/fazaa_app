import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/models/game_rules.dart';
import '../../core/models/resource_models.dart';
import '../../core/services/clan_service.dart';
import '../../core/services/player_base_service.dart';
import '../../core/services/resource_service.dart';
import '../../core/theme/app_theme.dart';
import 'base_ui.dart';
import 'my_base_sheet.dart';

/// يفتح شاشة القاعدة: أرض القاعدة، ومركز القيادة بالوسط، وكل مبنى بمكانه.
void openBaseView(BuildContext context) {
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BaseViewScreen()));
}

/// أرض القاعدة. نسبة العرض للارتفاع ثابتة، والأماكن تحت محسوبة كنسبة منها.
const _kGroundAsset = 'assets/images/base/base_ground.jpg';
const double _kGroundAspect = 1536 / 1024;

/// مركز القيادة: المضلع بوسط الأرض.
const Offset _kHqCenter = Offset(0.5, 0.485);
const double _kHqSize = 0.16;

/// أماكن المباني على الأرض (نسبة من العرض والارتفاع). ترتيبها ثابت: مبنى
/// بـ`baseSlot` ياخذ مكانه، والباقي ياخذون الأماكن الفاضية حسب `order`.
/// الأماكن مرتبطة بالرسمة نفسها، فتتغير وياها لما تتبدل الأرض.
const List<Offset> _kBuildingSlots = [
  Offset(0.32, 0.28),
  Offset(0.68, 0.28),
  Offset(0.25, 0.485),
  Offset(0.75, 0.485),
  Offset(0.32, 0.69),
  Offset(0.68, 0.69),
  Offset(0.5, 0.20),
  Offset(0.5, 0.77),
];
const double _kBuildingSize = 0.105;

/// رسومات المباني الاختيارية: `assets/images/buildings/<icon>.png` للمبنى، و
/// `<icon>_l<n>.png` لشكل يبدي من المستوى n. أي مبنى بلا رسمة يُرسم بالكود.
class _BuildingArt {
  static Set<String>? _assets;

  static Future<void> load() async {
    if (_assets != null) return;
    try {
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      _assets = manifest.listAssets().where((a) => a.startsWith('assets/images/buildings/')).toSet();
    } catch (_) {
      _assets = {};
    }
  }

  static String? pathFor(String icon, int level) {
    final assets = _assets;
    if (assets == null || assets.isEmpty) return null;
    String? best;
    var bestLevel = -1;
    for (final a in assets) {
      final name = a.substring('assets/images/buildings/'.length);
      if (name == '$icon.png' && bestLevel < 0) {
        best = a;
        bestLevel = 0;
      }
      final match = RegExp('^${RegExp.escape(icon)}_l(\\d+)\\.png\$').firstMatch(name);
      if (match != null) {
        final from = int.parse(match.group(1)!);
        if (from <= level && from > bestLevel) {
          best = a;
          bestLevel = from;
        }
      }
    }
    return best;
  }
}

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
    _BuildingArt.load().then((_) {
      if (mounted) setState(() {});
    });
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
        backgroundColor: const Color(0xFF0B1E3D),
        body: Stack(
          children: [
            Positioned.fill(
              child: LayoutBuilder(builder: (context, box) => _ground(box.biggest, base, config)),
            ),
            Positioned(top: 0, left: 0, right: 0, child: _hud(context, base, config, clan)),
          ],
        ),
      ),
    );
  }

  /// الأرض تغطي الشاشة بالعرض، وبالشاشات الطولية تصغر لحد ما الساحة كلها
  /// (حوالي 72% من عرض الرسمة) تقريباً تملي العرض، والباقي بلون البحر. تنسحب وتتكبّر،
  /// وأول مرة تتوسّط على مركز القيادة.
  Widget _ground(Size view, PlayerBaseService base, GameConfigModel? config) {
    final width = math.min(math.max(view.width, view.height * _kGroundAspect), view.width / 0.62);
    final height = width / _kGroundAspect;
    final canvas = Size(math.max(width, view.width), math.max(height, view.height));
    final ox = (canvas.width - width) / 2;
    // لوحات الأسماء تصغر ويه الأرض بالشاشات الصغيرة حتى ما تتداخل.
    final tagScale = (width / 1280).clamp(0.75, 1.0);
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
      slots.forEach((slot, def) {
        final size = width * _kBuildingSize;
        final center = _kBuildingSlots[slot];
        children.add(Positioned(
          left: ox + center.dx * width - size / 2,
          top: oy + center.dy * height - size / 2,
          width: size,
          child: _BuildingTile(
            def: def,
            size: size,
            level: base.buildingLevel(def.id),
            upgrade: base.buildingUpgrade(def.id),
            locked: base.hqLevel < def.unlockHqLevel,
            tagScale: tagScale,
            onTap: () => showMyBaseSheet(context, focus: def.id),
          ),
        ));
      });
    }

    final hqSize = width * _kHqSize;
    final hqUpgrade = base.hqUpgrade;
    children.add(Positioned(
      left: ox + _kHqCenter.dx * width - hqSize / 2,
      top: oy + _kHqCenter.dy * height - hqSize / 2,
      width: hqSize,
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
            _scaledTag(tagScale, _NameTag(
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

  Widget _hud(BuildContext context, PlayerBaseService base, GameConfigModel? config, ClanService clan) {
    final slots = config == null
        ? 0
        : config.buildQueueSlots + (clan.builders.secondActiveAt(DateTime.now()) ? 1 : 0);
    final busy = base.activeConstructions;
    return SafeArea(
      bottom: false,
      child: Container(
        margin: const EdgeInsets.all(10),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        decoration: BoxDecoration(
          color: AppTheme.scaffoldBg.withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppTheme.neonCyan.withValues(alpha: 0.6)),
        ),
        child: Row(
          children: [
            IconButton(
              tooltip: 'رجوع للخريطة',
              icon: const Icon(Icons.arrow_forward, color: AppTheme.neonCyan),
              onPressed: () => Navigator.of(context).pop(),
            ),
            const Expanded(
              child: Text('قاعدتي',
                  style: TextStyle(color: AppTheme.neonCyan, fontWeight: FontWeight.bold, fontSize: 18)),
            ),
            const Icon(Icons.diamond, size: 16, color: Color(0xFFB47CFF)),
            const SizedBox(width: 3),
            Text('${clan.gems}', style: const TextStyle(color: Colors.white, fontSize: 13)),
            const SizedBox(width: 12),
            Icon(Icons.engineering, size: 18, color: busy >= slots ? Colors.orangeAccent : AppTheme.textMuted),
            const SizedBox(width: 4),
            Text('$busy/$slots', style: const TextStyle(color: Colors.white, fontSize: 13)),
            IconButton(
              tooltip: 'كل المباني',
              icon: const Icon(Icons.list_alt, color: AppTheme.neonCyan),
              onPressed: () => showMyBaseSheet(context),
            ),
          ],
        ),
      ),
    );
  }
}

Widget _scaledTag(double scale, Widget tag) =>
    scale == 1 ? tag : Transform.scale(scale: scale, alignment: Alignment.topCenter, child: tag);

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
  final BuildingUpgradeState? upgrade;
  final bool locked;
  final double tagScale;
  final VoidCallback onTap;

  const _BuildingTile({
    required this.def,
    required this.size,
    required this.level,
    required this.upgrade,
    required this.locked,
    required this.tagScale,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final building = upgrade != null;
    final art = level > 0 ? _BuildingArt.pathFor(def.icon, level) : null;
    final state = locked
        ? _PlotState.locked
        : building
            ? _PlotState.constructing
            : level == 0
                ? _PlotState.empty
                : _PlotState.built;

    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: size,
            height: size,
            child: art != null && !building
                ? Image.asset(art, fit: BoxFit.contain)
                : _PlotGraphic(state: state, icon: buildingIcon(def.icon), size: size),
          ),
          _scaledTag(tagScale, _NameTag(
            name: def.displayName,
            level: level,
            dimmed: locked,
            note: locked ? 'يفتح بمستوى ${def.unlockHqLevel} للمركز' : (state == _PlotState.empty ? 'ابنِ' : null),
            progress: building ? _progress(upgrade!.startedAt, upgrade!.completeAt) : null,
            remaining: upgrade?.completeAt.difference(DateTime.now()),
          )),
        ],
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
      _PlotState.empty => (Icons.add, AppTheme.neonCyan),
      _PlotState.constructing => (Icons.construction, Colors.orangeAccent),
      _PlotState.built => (icon, AppTheme.neonCyan),
    };
    return CustomPaint(
      painter: _HexPlatePainter(state: state, accent: color),
      child: Center(child: Icon(glyph, color: color, size: size * 0.38)),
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

    canvas.drawPath(_hex(edge), Paint()..color = const Color(0xFF1C2630));
    canvas.drawPath(
      _hex(plate),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF5B6B78), Color(0xFF2E3A45)],
        ).createShader(plate),
    );
    canvas.drawPath(
      _hex(plate),
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.5, size.width * 0.025),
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
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: (dimmed ? Colors.white24 : AppTheme.neonCyan).withValues(alpha: 0.6)),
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
                    style: TextStyle(
                        color: dimmed ? Colors.white60 : Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
              ),
              if (level > 0) ...[
                const SizedBox(width: 4),
                Text('$level',
                    style: const TextStyle(color: AppTheme.neonCyan, fontSize: 11, fontWeight: FontWeight.bold)),
              ],
            ],
          ),
          if (note != null)
            Text(note!, style: TextStyle(color: dimmed ? Colors.white54 : AppTheme.neonCyan, fontSize: 9.5)),
          if (progress != null) ...[
            const SizedBox(height: 3),
            SizedBox(
              width: 70,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 4,
                  backgroundColor: Colors.white12,
                  valueColor: const AlwaysStoppedAnimation(Colors.orangeAccent),
                ),
              ),
            ),
            if (remaining != null)
              Text(formatDuration(remaining!), style: const TextStyle(color: Colors.orangeAccent, fontSize: 9.5)),
          ],
        ],
      ),
    );
  }
}
