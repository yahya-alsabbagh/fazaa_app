import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// الهوية البصرية لفزعة: الطابع العسكري الدافئ (المواصفات 0.2).
/// ألواح زيتونية داكنة، ولمسات رملية وذهبية، وأزرار ممتلئة بلا توهج.
/// كل لون في الواجهة يُؤخذ من هنا باسمه الوظيفي.
class AppTheme {
  AppTheme._(); // prevent instantiation

  // ── الأرضيات ─────────────────────────────────────────────
  static const Color scaffoldBg = Color(0xFF24231E);
  static const Color surfaceDark = Color(0xFF34322A); // اللوحات والبطاقات
  static const Color surfaceRaised = Color(0xFF3F3C30); // عنصر مرفوع داخل لوحة
  static const Color border = Color(0xFF5C5539);

  // ── النص ─────────────────────────────────────────────────
  static const Color textPrimary = Color(0xFFEDE3CC);
  static const Color textMuted = Color(0xFFB5A989);

  // ── الألوان الوظيفية ─────────────────────────────────────
  /// الرملي الذهبي: العناوين والأيقونات والتحديد والزر الأساسي.
  static const Color accent = Color(0xFFD9B36C);

  /// الذهب والعروض المميزة.
  static const Color gold = Color(0xFFE0B04A);

  /// نص الخطر وأيقوناته، و[dangerFill] لخلفية أزرار الخطر.
  static const Color danger = Color(0xFFE4806A);
  static const Color dangerFill = Color(0xFFA8432F);

  /// النجاح والتأكيد، و[successFill] لخلفية أزرار التأكيد.
  static const Color success = Color(0xFF9DBF63);
  static const Color successFill = Color(0xFF5E7D3A);
  static const Color successFillDark = Color(0xFF3E5626);

  /// التنبيه والانشغال.
  static const Color warning = Color(0xFFE8A04E);

  /// الجواهر.
  static const Color gem = Color(0xFFB48CE0);

  /// ظل اللوحات والعلامات بدل التوهج.
  static const Color shadow = Color(0x59000000);

  // ── الإطارات المعدنية والأزرار البارزة ─────────────────────
  /// الحد الخارجي الداكن لكل لوح وزر وإطار صورة.
  static const Color frameDark = Color(0xFF15130E);

  /// تدرج اللوح من الأعلى للأسفل.
  static const Color panelTop = Color(0xFF45412F);
  static const Color panelBottom = Color(0xFF2B2920);

  /// الذهبي المعدني: فاتح للعناوين واللمعة، وغامق لأسفل التدرج.
  static const Color goldLight = Color(0xFFF3D98F);
  static const Color goldDeep = Color(0xFFA87A2E);

  /// الزر الثانوي (فولاذي).
  static const Color steel = Color(0xFF4D4A3D);

  /// خلفية إطار الصورة: وسط فاتح وأطراف داكنة.
  static const Color portraitGlow = Color(0xFF6B6146);
  static const Color portraitEdge = Color(0xFF221F17);

  /// أرقام القتال.
  static const Color statAttack = Color(0xFFE4806A);
  static const Color statDefense = Color(0xFF8FB3D9);
  static const Color statHealth = Color(0xFF9DBF63);

  /// ألوان رايات العشائر: ألوان قماش وطلاء عسكري هادئة، بلا نيون. القائد
  /// يختار منها، واللون يُحفظ بوثيقة العشيرة.
  static const List<Color> clanColors = [
    Color(0xFFB5473A), // طابوقي
    Color(0xFF7E8C4A), // زيتوني
    Color(0xFFC9A25A), // رملي
    Color(0xFF5F7F95), // فولاذي
    Color(0xFFB8743A), // نحاسي
    Color(0xFF7D5A7A), // خمري
    Color(0xFF4E7A6A), // صنوبري
    Color(0xFF8A8576), // رصاصي
  ];

  // ── الخطوط ───────────────────────────────────────────────
  /// العناوين بخط Changa (يدعم العربية بطابع عسكري)، والنص بخط Cairo.
  static TextStyle heading({double? fontSize, FontWeight fontWeight = FontWeight.w700, Color? color}) =>
      GoogleFonts.changa(fontSize: fontSize, fontWeight: fontWeight, color: color);

  static TextTheme _buildTextTheme() {
    return TextTheme(
      displayLarge: heading(fontSize: 32, color: accent),
      displayMedium: heading(fontSize: 24, color: accent),
      displaySmall: heading(fontSize: 20, fontWeight: FontWeight.w600, color: accent),
      headlineLarge: heading(fontSize: 18, fontWeight: FontWeight.w600, color: textPrimary),
      headlineMedium: heading(fontSize: 16, fontWeight: FontWeight.w500, color: textPrimary),
      headlineSmall: heading(fontSize: 14, fontWeight: FontWeight.w500, color: textPrimary),
      titleLarge: heading(fontSize: 20, color: textPrimary),
      titleMedium: GoogleFonts.cairo(fontSize: 16, fontWeight: FontWeight.w700, color: textPrimary),
      titleSmall: GoogleFonts.cairo(fontSize: 14, fontWeight: FontWeight.w700, color: textPrimary),
      bodyLarge: GoogleFonts.cairo(fontSize: 16, fontWeight: FontWeight.w400, color: textPrimary),
      bodyMedium: GoogleFonts.cairo(fontSize: 14, fontWeight: FontWeight.w400, color: textPrimary),
      bodySmall: GoogleFonts.cairo(fontSize: 12, fontWeight: FontWeight.w400, color: textMuted),
      labelLarge: GoogleFonts.cairo(fontSize: 14, fontWeight: FontWeight.w700, color: accent),
      labelMedium: GoogleFonts.cairo(fontSize: 12, fontWeight: FontWeight.w400, color: textMuted),
      labelSmall: GoogleFonts.cairo(fontSize: 10, fontWeight: FontWeight.w400, color: textMuted),
    );
  }

  // ── حقول الإدخال ─────────────────────────────────────────
  static InputDecorationTheme _buildInputDecoration() {
    OutlineInputBorder outline(Color color, double width) => OutlineInputBorder(
          borderRadius: const BorderRadius.all(Radius.circular(10)),
          borderSide: BorderSide(color: color, width: width),
        );
    return InputDecorationTheme(
      filled: true,
      fillColor: surfaceRaised,
      enabledBorder: outline(border, 1.5),
      focusedBorder: outline(accent, 2),
      errorBorder: outline(danger, 1.5),
      focusedErrorBorder: outline(danger, 2),
      labelStyle: GoogleFonts.cairo(color: textMuted),
      hintStyle: GoogleFonts.cairo(color: textMuted),
    );
  }

  /// بروز الزر فوق لون خلفيته: لمعة بالنصف الأعلى وظل بالأسفل، وينعكس عند الضغط.
  static Widget _bevel(BuildContext context, Set<WidgetState> states, Widget? child) {
    final pressed = states.contains(WidgetState.pressed);
    final disabled = states.contains(WidgetState.disabled);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: const BorderRadius.all(Radius.circular(9)),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0, 0.48, 0.52, 1],
          colors: pressed
              ? const [Color(0x33000000), Color(0x0F000000), Color(0x00000000), Color(0x14FFFFFF)]
              : [
                  Colors.white.withValues(alpha: disabled ? 0.08 : 0.30),
                  Colors.white.withValues(alpha: disabled ? 0.02 : 0.08),
                  const Color(0x00000000),
                  Colors.black.withValues(alpha: 0.22),
                ],
        ),
      ),
      child: child,
    );
  }

  // ── الثيم ────────────────────────────────────────────────
  static ThemeData get darkTheme {
    final textTheme = _buildTextTheme();
    // الأزرار بارزة: حد داكن، ولمعة بالأعلى وظل بالأسفل فوق أي لون خلفية.
    const buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(10)),
      side: BorderSide(color: frameDark, width: 1.5),
    );
    final buttonText = heading(fontSize: 15, fontWeight: FontWeight.w700);
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: scaffoldBg,
      colorScheme: const ColorScheme.dark(
        primary: accent,
        secondary: successFill,
        error: danger,
        surface: surfaceDark,
        onPrimary: scaffoldBg,
        onSecondary: Colors.white,
        onSurface: textPrimary,
      ),
      textTheme: textTheme,
      inputDecorationTheme: _buildInputDecoration(),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: scaffoldBg,
          disabledBackgroundColor: steel,
          disabledForegroundColor: textMuted,
          elevation: 3,
          shadowColor: Colors.black,
          textStyle: buttonText,
          shape: buttonShape,
          minimumSize: const Size(64, 42),
        ).copyWith(backgroundBuilder: _bevel),
      ),
      // الزر الثانوي فولاذي ممتلئ بنص رملي.
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          backgroundColor: steel,
          foregroundColor: accent,
          disabledForegroundColor: textMuted,
          side: const BorderSide(color: frameDark, width: 1.5),
          textStyle: buttonText,
          shape: buttonShape,
          minimumSize: const Size(64, 42),
        ).copyWith(backgroundBuilder: _bevel),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: accent, textStyle: GoogleFonts.cairo(fontWeight: FontWeight.w700)),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: surfaceRaised,
        contentTextStyle: GoogleFonts.cairo(color: textPrimary),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surfaceDark,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: border, width: 1.5),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(backgroundColor: surfaceDark),
      // شريط العنوان: لوح داكن بخط سفلي رملي، والعنوان بخط Changa ذهبي.
      appBarTheme: AppBarTheme(
        backgroundColor: panelBottom,
        foregroundColor: accent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        titleTextStyle: heading(fontSize: 21, color: goldLight),
        shape: Border(bottom: BorderSide(color: accent.withValues(alpha: 0.35))),
      ),
      tabBarTheme: TabBarThemeData(
        indicatorColor: accent,
        indicatorSize: TabBarIndicatorSize.tab,
        labelColor: goldLight,
        unselectedLabelColor: textMuted,
        labelStyle: heading(fontSize: 14.5),
        unselectedLabelStyle: heading(fontSize: 14.5, fontWeight: FontWeight.w500),
        dividerColor: Colors.transparent,
      ),
      cardTheme: const CardThemeData(color: surfaceDark),
      iconTheme: const IconThemeData(color: accent),
      dividerColor: border,
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: accent),
    );
  }
}
