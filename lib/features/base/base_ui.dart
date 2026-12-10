import 'package:flutter/material.dart';

import '../../core/models/game_rules.dart';
import '../../core/models/resource_models.dart';
import '../../core/services/clan_service.dart';
import '../../core/theme/app_theme.dart';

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

/// صورة المورد لو عنده رسمة (الموارد الخام)، وإلا أيقونة ولون.
const Map<String, String> _resourceImages = {
  'iron': 'assets/images/rss/iron.png',
  'oil': 'assets/images/rss/oil.png',
  'electronicScrap': 'assets/images/rss/scrap.png',
  'gold': 'assets/images/rss/gold.png',
};

const Map<String, (IconData, Color)> _resourceGlyphs = {
  'energy': (Icons.bolt, Color(0xFFFFD54F)),
  'steel': (Icons.view_in_ar, Color(0xFF90A4AE)),
  'microchips': (Icons.memory, Color(0xFF4DD0E1)),
};

/// الموارد اللي تبين بشريط القاعدة، بالترتيب.
const List<String> kBarResources = ['iron', 'oil', 'electronicScrap', 'gold', 'energy', 'steel'];

class ResourceIcon extends StatelessWidget {
  final String resource;
  final double size;
  const ResourceIcon(this.resource, {super.key, this.size = 16});

  @override
  Widget build(BuildContext context) {
    final image = _resourceImages[resource];
    if (image != null) return Image.asset(image, width: size, height: size, filterQuality: FilterQuality.medium);
    final (icon, color) = _resourceGlyphs[resource] ?? (Icons.inventory_2, Colors.white70);
    return Icon(icon, size: size, color: color);
  }
}

/// 950 / 12.4K / 3.1M — أرقام قصيرة لشريط الموارد.
String compactNumber(int n) {
  if (n < 10000) return '$n';
  if (n < 1000000) return '${(n / 1000).toStringAsFixed(n < 100000 ? 1 : 0)}K';
  return '${(n / 1000000).toStringAsFixed(1)}M';
}

/// شريط الموارد: كل مورد بأيقونته ورصيده المختصر.
class ResourceBar extends StatelessWidget {
  final ClanService clan;
  final List<String> resources;
  const ResourceBar({super.key, required this.clan, this.resources = kBarResources});

  @override
  Widget build(BuildContext context) {
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 4,
      runSpacing: 4,
      children: [
        for (final r in resources)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ResourceIcon(r, size: 15),
                const SizedBox(width: 3),
                Text(compactNumber(balanceOf(clan, r)),
                    style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
              ],
            ),
          ),
      ],
    );
  }
}

IconData unitIcon(String unitId) => switch (unitId) {
      'rifleman' => Icons.person,
      'rpg' => Icons.rocket_launch,
      'sniper' => Icons.gps_fixed,
      _ => Icons.person_outline,
    };

/// شرائح الكلفة: الناقص منها بالأحمر.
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
      children: [
        for (final e in cost.entries)
          _chip(
            '${e.value} ${config.resourceName(e.key)}',
            balanceOf(clan, e.key) >= e.value ? Colors.white : AppTheme.cyberRed,
          ),
        if (duration != null) _chip('⏱ ${formatDuration(duration!)}', AppTheme.textMuted),
      ],
    );
  }

  Widget _chip(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Text(text, style: TextStyle(color: color, fontSize: 12)),
      );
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
            Expanded(child: Text(label, style: const TextStyle(color: Colors.white, fontSize: 12.5))),
            Text(
              'باقي ${formatDuration(completeAt.difference(now))}',
              style: const TextStyle(color: AppTheme.neonCyan, fontSize: 12.5, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: fraction,
            minHeight: 6,
            backgroundColor: Colors.white.withValues(alpha: 0.08),
            valueColor: const AlwaysStoppedAnimation(AppTheme.neonCyan),
          ),
        ),
      ],
    );
  }
}

/// إطار الورقة السفلية بنفس أسلوب باقي أوراق الخريطة.
class GameSheetFrame extends StatelessWidget {
  final Widget child;
  const GameSheetFrame({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85),
        decoration: BoxDecoration(
          color: AppTheme.scaffoldBg.withValues(alpha: 0.97),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border.all(color: AppTheme.neonCyan, width: 1.5),
        ),
        child: SafeArea(top: false, child: child),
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
    final color = isError ? AppTheme.cyberRed : Colors.greenAccent;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Text(text, style: TextStyle(color: color, fontSize: 13)),
    );
  }
}

/// بطاقة مبنى/عنصر داخل الأوراق.
class GameCard extends StatelessWidget {
  final Widget child;
  final bool dimmed;
  const GameCard({super.key, required this.child, this.dimmed = false});

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: dimmed ? 0.55 : 1,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppTheme.surfaceDark,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppTheme.neonCyan.withValues(alpha: dimmed ? 0.1 : 0.3)),
        ),
        child: child,
      ),
    );
  }
}
