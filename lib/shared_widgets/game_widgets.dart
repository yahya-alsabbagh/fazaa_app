import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';

/// قطع الواجهة بطابع ألعاب الحرب: ألواح بإطار معدني، وصور داخل إطارات،
/// وشارات مستوى، وأرقام قتال بأيقوناتها. كل الشاشات تبني منها.

/// لوح بإطار معدني: حد خارجي داكن، وخط رملي رفيع بالداخل، وتدرج من الأعلى.
class GamePanel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final double radius;

  /// لون الخط الداخلي (الافتراضي رملي خفيف). لوح الخطر أو النجاح يلوّنه.
  final Color? rim;
  final double opacity;

  const GamePanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(12),
    this.margin,
    this.radius = 14,
    this.rim,
    this.opacity = 1,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: margin,
      decoration: BoxDecoration(
        color: AppTheme.frameDark.withValues(alpha: opacity),
        borderRadius: BorderRadius.circular(radius),
        boxShadow: const [BoxShadow(color: AppTheme.shadow, blurRadius: 8, offset: Offset(0, 3))],
      ),
      padding: const EdgeInsets.all(1.5),
      child: Container(
        padding: padding,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius - 1.5),
          border: Border.all(color: (rim ?? AppTheme.accent).withValues(alpha: rim == null ? 0.28 : 0.7)),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              AppTheme.panelTop.withValues(alpha: opacity),
              AppTheme.panelBottom.withValues(alpha: opacity),
            ],
          ),
        ),
        child: child,
      ),
    );
  }
}

/// صورة داخل إطار مربع: خلفية متدرجة من الوسط، وحد داكن وخط رملي، وشارة
/// مستوى اختيارية بالزاوية. بلا صورة يُرسم [GameEmblem] بالأيقونة.
class GamePortrait extends StatelessWidget {
  final String? image;
  final IconData fallbackIcon;
  final double size;
  final int? level;
  final bool locked;

  /// لون الخلفية (الوحدات والأبراج والمباني تختلف قليلاً).
  final Color tint;

  const GamePortrait({
    super.key,
    required this.image,
    required this.fallbackIcon,
    this.size = 64,
    this.level,
    this.locked = false,
    this.tint = AppTheme.portraitGlow,
  });

  @override
  Widget build(BuildContext context) {
    Widget art = image != null
        ? Image.asset(image!, fit: BoxFit.contain, filterQuality: FilterQuality.medium)
        : GameEmblem(icon: fallbackIcon, size: size * 0.52);
    if (locked) {
      art = ColorFiltered(
        colorFilter: const ColorFilter.matrix([
          0.25, 0.5, 0.1, 0, 0, //
          0.25, 0.5, 0.1, 0, 0, //
          0.25, 0.5, 0.1, 0, 0, //
          0, 0, 0, 0.7, 0,
        ]),
        child: art,
      );
    }
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                color: AppTheme.frameDark,
                borderRadius: BorderRadius.circular(size * 0.18),
                boxShadow: const [BoxShadow(color: AppTheme.shadow, blurRadius: 6, offset: Offset(0, 2))],
              ),
              padding: const EdgeInsets.all(1.5),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(size * 0.18 - 1.5),
                  border: Border.all(color: AppTheme.accent.withValues(alpha: locked ? 0.15 : 0.45)),
                  gradient: RadialGradient(
                    center: const Alignment(0, -0.2),
                    radius: 0.9,
                    colors: [tint, AppTheme.portraitEdge],
                  ),
                ),
                padding: EdgeInsets.all(size * 0.08),
                child: Center(child: art),
              ),
            ),
          ),
          if (locked)
            const Positioned.fill(
              child: Center(child: Icon(Icons.lock, color: AppTheme.textPrimary, size: 22)),
            ),
          if (level != null && !locked)
            Positioned(
              bottom: -6,
              left: 0,
              right: 0,
              child: Center(child: LevelBadge(level!)),
            ),
        ],
      ),
    );
  }
}

/// أيقونة بلون معدني ذهبي وظل، بديل الرسمة إلى أن تتوفر.
class GameEmblem extends StatelessWidget {
  final IconData icon;
  final double size;
  const GameEmblem({super.key, required this.icon, this.size = 32});

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        Transform.translate(
          offset: Offset(0, size * 0.05),
          child: Icon(icon, size: size, color: Colors.black.withValues(alpha: 0.55)),
        ),
        ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (r) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [AppTheme.goldLight, AppTheme.gold, AppTheme.goldDeep],
          ).createShader(r),
          child: Icon(icon, size: size, color: Colors.white),
        ),
      ],
    );
  }
}

/// شارة المستوى: رقم ذهبي على لوح داكن بحد رملي.
class LevelBadge extends StatelessWidget {
  final int level;
  final double fontSize;
  const LevelBadge(this.level, {super.key, this.fontSize = 11});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: fontSize * 0.6, vertical: 0),
      decoration: BoxDecoration(
        color: AppTheme.frameDark,
        borderRadius: BorderRadius.circular(fontSize),
        border: Border.all(color: AppTheme.accent, width: 1.2),
      ),
      child: Text(
        '$level',
        style: AppTheme.heading(fontSize: fontSize, color: AppTheme.goldLight).copyWith(height: 1.35),
      ),
    );
  }
}

/// رقم قتالي بأيقونته ولونه، ومعه قيمة المستوى التالي إن تغيّرت.
enum GameStat { attack, defense, health, dps, range, speed, capacity }

class StatPill extends StatelessWidget {
  final GameStat stat;
  final String value;
  final String? next;
  final String? label;

  const StatPill(this.stat, this.value, {super.key, this.next, this.label});

  static (IconData, Color, String) _look(GameStat s) => switch (s) {
        GameStat.attack => (Icons.local_fire_department, AppTheme.statAttack, 'هجوم'),
        GameStat.defense => (Icons.shield, AppTheme.statDefense, 'دفاع'),
        GameStat.health => (Icons.favorite, AppTheme.statHealth, 'صحة'),
        GameStat.dps => (Icons.flash_on, AppTheme.warning, 'الضرر/ث'),
        GameStat.range => (Icons.straighten, AppTheme.textMuted, 'المدى'),
        GameStat.speed => (Icons.speed, AppTheme.textMuted, 'السرعة'),
        GameStat.capacity => (Icons.inventory_2, AppTheme.accent, 'الحمولة'),
      };

  @override
  Widget build(BuildContext context) {
    final (icon, color, defaultLabel) = _look(stat);
    return Tooltip(
      message: label ?? defaultLabel,
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 2, 6, 2),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.28),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 4),
            Text(value,
                style: const TextStyle(color: AppTheme.textPrimary, fontSize: 12.5, fontWeight: FontWeight.w700)),
            if (next != null && next != value) ...[
              const Icon(Icons.arrow_left, size: 16, color: AppTheme.success),
              Text(next!,
                  style: const TextStyle(color: AppTheme.success, fontSize: 12.5, fontWeight: FontWeight.w700)),
            ],
          ],
        ),
      ),
    );
  }
}

/// عنوان الورقة: صورة بإطار، والعنوان بخط Changa، وسطر وصف، وعنصر جانبي.
class SheetTitle extends StatelessWidget {
  final Widget? leading;
  final String title;
  final String? subtitle;
  final Widget? trailing;

  const SheetTitle({super.key, this.leading, required this.title, this.subtitle, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (leading != null) ...[leading!, const SizedBox(width: 12)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: AppTheme.heading(fontSize: 21, color: AppTheme.goldLight).copyWith(
                      height: 1.25,
                      shadows: const [Shadow(color: Colors.black, blurRadius: 4, offset: Offset(0, 2))],
                    ),
                  ),
                  if (subtitle != null)
                    Text(subtitle!, style: const TextStyle(color: AppTheme.textMuted, fontSize: 12.5)),
                ],
              ),
            ),
            if (trailing != null) trailing!,
          ],
        ),
        const SizedBox(height: 10),
        const GoldDivider(),
      ],
    );
  }
}

/// خط فاصل رملي يذوب عند الطرفين.
class GoldDivider extends StatelessWidget {
  const GoldDivider({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 1.5,
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [
          AppTheme.accent.withValues(alpha: 0),
          AppTheme.accent.withValues(alpha: 0.7),
          AppTheme.accent.withValues(alpha: 0),
        ]),
      ),
    );
  }
}

/// عنوان قسم داخل الورقة: نص صغير بخطين جانبيين.
class SectionLabel extends StatelessWidget {
  final String text;
  const SectionLabel(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 8),
      child: Row(
        children: [
          Text(text, style: AppTheme.heading(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.accent)),
          const SizedBox(width: 8),
          Expanded(
            child: Container(
              height: 1,
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: [
                  AppTheme.accent.withValues(alpha: 0.5),
                  AppTheme.accent.withValues(alpha: 0),
                ]),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
