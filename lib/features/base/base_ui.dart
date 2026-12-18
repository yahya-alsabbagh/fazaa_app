import 'package:flutter/material.dart';

import '../../core/models/game_rules.dart';
import '../../core/models/resource_models.dart';
import '../../core/services/clan_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/game_art.dart';
import '../../shared_widgets/game_widgets.dart';

export '../../core/theme/game_art.dart';
export '../../shared_widgets/game_widgets.dart';

/// قطع واجهة مشتركة بين شاشة "قاعدتي" وشاشة الثكنة.

/// رصيد اللاعب من مورد معيّن (الذهب حقل مستقل، والباقي تحت resources).
int balanceOf(ClanService clan, String resource) =>
    resource == 'gold' ? clan.userGold : (clan.resources[resource] ?? 0);

bool canAfford(ClanService clan, Cost cost) => cost.entries.every((e) => balanceOf(clan, e.key) >= e.value);

/// "21ي 2س" / "1س 05د" / "4د 30ث" / "25ث".
String formatDuration(Duration d) {
  if (d.isNegative) d = Duration.zero;
  final days = d.inDays;
  // يُحذف الجزء الثاني إذا كان صفراً: "10د" بدل "10د 00ث".
  String two(String big, int small, String unit) =>
      small == 0 ? big : '$big ${small.toString().padLeft(2, '0')}$unit';
  if (days > 0) return two('$daysي', d.inHours % 24, 'س');
  final h = d.inHours;
  final m = d.inMinutes % 60;
  final s = d.inSeconds % 60;
  if (h > 0) return two('$hس', m, 'د');
  if (m > 0) return two('$mد', s, 'ث');
  return '$sث';
}

/// أيقونة مؤقتة لكل مبنى حسب حقل `icon` بالإعدادات (الرسومات النهائية لاحقاً).
IconData buildingIcon(String key) => switch (key) {
      'hq' => Icons.location_city,
      'barracks' => Icons.groups_2,
      'powerPlant' => Icons.bolt,
      'smelter' => Icons.local_fire_department,
      'defenseFoundry' => Icons.shield,
      'ironMine' => Icons.hardware,
      'oilWell' => Icons.oil_barrel,
      'scrapYard' => Icons.recycling,
      'taxOffice' => Icons.account_balance,
      _ => Icons.domain,
    };

/// أيقونة مؤقتة لكل نوع برج (الرسومات النهائية لاحقاً).
IconData towerIcon(String key) => switch (key) {
      'gatling' => Icons.track_changes,
      'inferno' => Icons.whatshot,
      'missile' => Icons.rocket,
      'prism' => Icons.flare,
      'emp' => Icons.wifi_tethering,
      _ => Icons.cell_tower,
    };

/// العمّال المتاحون الآن: الدائمون والعامل الثاني إن كان فعّالاً.
int buildersNow(GameConfigModel config, ClanService clan) =>
    config.buildQueueSlots + (clan.builders.secondActiveAt(DateTime.now()) ? 1 : 0);

/// هل البناء القادم سيفعّل التجربة المجانية للعامل الثاني؟ (نفس شرط reserveBuilder بالسيرفر)
bool trialWouldStart(int activeConstructions, GameConfigModel config, ClanService clan) =>
    config.secondBuilder != null &&
    !clan.builders.secondActiveAt(DateTime.now()) &&
    !clan.builders.trialUsed &&
    activeConstructions == config.buildQueueSlots;

const Map<String, (IconData, Color)> _resourceGlyphs = {
  'energy': (Icons.bolt, Color(0xFFFFD54F)),
  'steel': (Icons.view_in_ar, Color(0xFF90A4AE)),
  'microchips': (Icons.memory, Color(0xFF8FB3A8)),
};

/// الموارد اللي تبين بشريط القاعدة، بالترتيب.
const List<String> kBarResources = ['iron', 'oil', 'electronicScrap', 'gold', 'energy', 'steel'];

/// صورة المورد من مجلد الرسومات ([GameArt.resource])، وإلا أيقونة ولون.
class ResourceIcon extends StatelessWidget {
  final String resource;
  final double size;
  const ResourceIcon(this.resource, {super.key, this.size = 16});

  @override
  Widget build(BuildContext context) {
    final image = GameArt.resource(resource);
    if (image != null) {
      return Image.asset(image, width: size, height: size, filterQuality: FilterQuality.medium);
    }
    final (icon, color) = _resourceGlyphs[resource] ?? (Icons.inventory_2, AppTheme.textMuted);
    return Icon(icon, size: size, color: color);
  }
}

/// صورة الجوهرة.
class GemIcon extends StatelessWidget {
  final double size;
  const GemIcon({super.key, this.size = 16});

  @override
  Widget build(BuildContext context) =>
      Image.asset(GameArt.gem, width: size, height: size, filterQuality: FilterQuality.medium);
}

/// 950 / 12.4K / 3.1M — أرقام قصيرة لشريط الموارد.
String compactNumber(int n) {
  if (n < 10000) return '$n';
  if (n < 1000000) return '${(n / 1000).toStringAsFixed(n < 100000 ? 1 : 0)}K';
  return '${(n / 1000000).toStringAsFixed(1)}M';
}

/// شريط الموارد: كل مورد بصورته ورصيده المختصر داخل خانة كحلية.
class ResourceBar extends StatelessWidget {
  final ClanService clan;
  final List<String> resources;
  const ResourceBar({super.key, required this.clan, this.resources = kBarResources});

  @override
  Widget build(BuildContext context) {
    // سطر واحد يصغر قليلاً إن ضاق العرض، بدل أن ينكسر لسطرين.
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < resources.length; i++) ...[
            if (i > 0) const SizedBox(width: 4),
            ResourceAmount(resource: resources[i], amount: balanceOf(clan, resources[i])),
          ],
        ],
      ),
    );
  }
}

/// خانة مورد واحد: الصورة بارزة على الحافة والرقم الأبيض بجانبها، على خانة
/// كحلية تُقرأ فوق الخريطة وفوق الألواح الفاتحة وشريط العنوان.
class ResourceAmount extends StatelessWidget {
  final String resource;
  final int amount;
  final double iconSize;
  const ResourceAmount({super.key, required this.resource, required this.amount, this.iconSize = 20});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 2, 3, 2),
      decoration: BoxDecoration(
        color: AppTheme.headerBottom.withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ResourceIcon(resource, size: iconSize),
          const SizedBox(width: 3),
          Text(
            compactNumber(amount),
            style: AppTheme.heading(fontSize: 13, fontWeight: FontWeight.w600, color: AppTheme.onHeader)
                .copyWith(height: 1.2),
          ),
        ],
      ),
    );
  }
}

IconData unitIcon(String unitId) => switch (unitId) {
      'rifleman' => Icons.person,
      'rpg' => Icons.rocket_launch,
      'sniper' => Icons.gps_fixed,
      _ => Icons.person_outline,
    };

/// صورة الوحدة بإطارها.
Widget unitPortrait(String unitId, {double size = 64, bool locked = false, int? level}) => GamePortrait(
      image: GameArt.unit(unitId),
      fallbackIcon: unitIcon(unitId),
      size: size,
      locked: locked,
      level: level,
      tint: const Color(0xFFE3F0E2),
    );

/// صورة المبنى بإطارها ومستواه.
Widget buildingPortrait(String icon, {int level = 0, double size = 64, bool locked = false}) => GamePortrait(
      image: GameArt.building(icon, level: level < 1 ? 1 : level),
      fallbackIcon: buildingIcon(icon),
      size: size,
      locked: locked,
      level: level > 0 ? level : null,
    );

/// صورة البرج بإطارها.
Widget towerPortrait(String towerId, {double size = 64, int? level, bool locked = false}) => GamePortrait(
      image: GameArt.tower(towerId),
      fallbackIcon: towerIcon(towerId),
      size: size,
      level: level,
      locked: locked,
      tint: const Color(0xFFE6ECF4),
    );

/// شرائح الكلفة: صورة كل مورد والكمية، والناقص منها بالأحمر مع رصيدك.
class CostChips extends StatelessWidget {
  final Cost cost;
  final GameConfigModel config;
  final ClanService clan;
  final Duration? duration;

  const CostChips({
    super.key,
    required this.cost,
    required this.config,
    required this.clan,
    this.duration,
  });

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final e in cost.entries)
          Tooltip(
            message: config.resourceName(e.key),
            child: _CostChip(
              icon: ResourceIcon(e.key, size: 22),
              text: compactNumber(e.value),
              have: balanceOf(clan, e.key),
              need: e.value,
            ),
          ),
        if (duration != null)
          _CostChip(
            icon: const Icon(Icons.schedule, size: 17, color: AppTheme.accent),
            text: formatDuration(duration!),
          ),
      ],
    );
  }
}

class _CostChip extends StatelessWidget {
  final Widget icon;
  final String text;
  final int? have;
  final int? need;
  const _CostChip({required this.icon, required this.text, this.have, this.need});

  @override
  Widget build(BuildContext context) {
    final short = have != null && need != null && have! < need!;
    return Container(
      padding: const EdgeInsets.fromLTRB(9, 2, 4, 2),
      decoration: BoxDecoration(
        color: short ? AppTheme.dangerFill.withValues(alpha: 0.14) : AppTheme.surfaceRaised,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: short ? AppTheme.danger.withValues(alpha: 0.8) : AppTheme.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          icon,
          const SizedBox(width: 4),
          Text(
            text,
            style: AppTheme.heading(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: short ? AppTheme.danger : AppTheme.textPrimary,
            ).copyWith(height: 1.25),
          ),
          if (short)
            Text(
              ' / ${compactNumber(have!)}',
              style: const TextStyle(color: AppTheme.textMuted, fontSize: 11),
            ),
        ],
      ),
    );
  }
}

/// شريط تقدّم بعملية جارية مع الوقت المتبقي.
class TimedProgress extends StatelessWidget {
  final String label;
  final DateTime startedAt;
  final DateTime completeAt;

  const TimedProgress({
    super.key,
    required this.label,
    required this.startedAt,
    required this.completeAt,
  });

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final total = completeAt.difference(startedAt).inMilliseconds;
    final fraction = total <= 0 ? 1.0 : (now.difference(startedAt).inMilliseconds / total).clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text(label, style: const TextStyle(color: AppTheme.textPrimary, fontSize: 12.5))),
            Text(
              'باقي ${formatDuration(completeAt.difference(now))}',
              style: const TextStyle(color: AppTheme.accent, fontSize: 12.5, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        const SizedBox(height: 6),
        GameProgressBar(value: fraction),
      ],
    );
  }
}

/// إطار الورقة السفلية: لوح ثلجي بحافة زرقاء بالأعلى ومقبض سحب.
class GameSheetFrame extends StatelessWidget {
  final Widget child;
  const GameSheetFrame({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    const radius = BorderRadius.vertical(top: Radius.circular(22));
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85),
        decoration: const BoxDecoration(
          borderRadius: radius,
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [AppTheme.headerTop, AppTheme.headerBottom],
          ),
          boxShadow: [BoxShadow(color: AppTheme.shadow, blurRadius: 16, offset: Offset(0, -4))],
        ),
        padding: const EdgeInsets.only(top: 3.5),
        child: Container(
          decoration: const BoxDecoration(
            borderRadius: radius,
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [AppTheme.panelTop, AppTheme.surface],
              stops: [0, 0.3],
            ),
          ),
          child: SafeArea(
            top: false,
            child: Stack(
              children: [
                child,
                // مقبض السحب
                Positioned(
                  top: 6,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: Container(
                      width: 44,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppTheme.accent.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// شريط تقدّم ملوّن بإطار كحلي.
class GameProgressBar extends StatelessWidget {
  final double value;
  final double height;
  final Color color;
  const GameProgressBar({super.key, required this.value, this.height = 9, this.color = AppTheme.accent});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: const Color(0xFFC6D7E6),
        borderRadius: BorderRadius.circular(height),
        border: Border.all(color: AppTheme.frameDark, width: 1),
      ),
      child: LayoutBuilder(
        builder: (context, c) => Align(
          alignment: AlignmentDirectional.centerStart,
          child: Container(
            width: c.maxWidth * value.clamp(0.0, 1.0),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(height),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color.lerp(color, Colors.white, 0.45)!, color, Color.lerp(color, Colors.black, 0.35)!],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// رسالة داخل الورقة (الـSnackBar يطلع تحت الورقة فما ينشاف).
class SheetMessage extends StatelessWidget {
  final String text;
  final bool isError;
  const SheetMessage({super.key, required this.text, required this.isError});

  @override
  Widget build(BuildContext context) {
    final color = isError ? AppTheme.danger : AppTheme.success;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Text(text, style: TextStyle(color: color, fontSize: 13)),
    );
  }
}

/// بطاقة مبنى/عنصر داخل الأوراق: لوح بإطار معدني.
class GameCard extends StatelessWidget {
  final Widget child;
  final bool dimmed;
  const GameCard({super.key, required this.child, this.dimmed = false});

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: dimmed ? 0.6 : 1,
      child: GamePanel(margin: const EdgeInsets.only(bottom: 12), child: child),
    );
  }
}
