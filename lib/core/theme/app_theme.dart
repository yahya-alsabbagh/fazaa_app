import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// الهوية البصرية لفزعة: الطابع الثلجي المشرق (المواصفات د26).
/// ألواح فاتحة بيضاء مزرقة بنص كحلي، وأشرطة عناوين كحلية بنص أبيض، وأزرار
/// بارزة ملونة: أزرق للأساسي، وأخضر للتأكيد، وأحمر للخطر، وبرتقالي ذهبي للمميز.
/// كل لون في الواجهة يُؤخذ من هنا باسمه الوظيفي.
class AppTheme {
  AppTheme._(); // prevent instantiation

  // ── الأرضيات ─────────────────────────────────────────────
  /// خلفية الشاشات: سماوي جليدي فاتح.
  static const Color scaffoldBg = Color(0xFFD3E4F1);

  /// اللوحات والبطاقات والأوراق.
  static const Color surface = Color(0xFFEEF5FB);

  /// عنصر مرفوع داخل لوحة (حقول الإدخال والخانات).
  static const Color surfaceRaised = Color(0xFFFFFFFF);

  /// حدود الحقول والفواصل.
  static const Color border = Color(0xFFA9C4DA);

  // ── النص ─────────────────────────────────────────────────
  static const Color textPrimary = Color(0xFF1B2F45);
  static const Color textMuted = Color(0xFF5B718A);

  /// العناوين فوق الألواح الفاتحة.
  static const Color titleInk = Color(0xFF15375E);

  // ── أشرطة العناوين ───────────────────────────────────────
  /// شريط العنوان والأشرطة الكحلية (تدرج من الأعلى للأسفل).
  static const Color headerTop = Color(0xFF2C6299);
  static const Color headerBottom = Color(0xFF1A4272);

  /// النص فوق الأشرطة الكحلية.
  static const Color onHeader = Color(0xFFFFFFFF);
  static const Color onHeaderMuted = Color(0xFFB7D2EA);

  // ── الألوان الوظيفية ─────────────────────────────────────
  /// الأزرق المشرق: الأيقونات والتحديد والزر الأساسي وعناوين الأقسام.
  static const Color accent = Color(0xFF2A84D8);

  /// الذهب والعروض المميزة (برتقالي ذهبي).
  static const Color gold = Color(0xFFF2A223);

  /// نص الخطر وأيقوناته، و[dangerFill] لخلفية أزرار الخطر.
  static const Color danger = Color(0xFFD63F2E);
  static const Color dangerFill = Color(0xFFE5513D);

  /// النجاح والتأكيد، و[successFill] لخلفية أزرار التأكيد.
  static const Color success = Color(0xFF2E963A);
  static const Color successFill = Color(0xFF4CAF47);
  static const Color successFillDark = Color(0xFF2F7F33);

  /// التنبيه والانشغال.
  static const Color warning = Color(0xFFE07B0E);

  /// الجواهر.
  static const Color gem = Color(0xFF8A52D8);

  /// ظل اللوحات والعلامات (كحلي شفاف بدل الأسود).
  static const Color shadow = Color(0x3A1E4A78);

  // ── الإطارات والأزرار البارزة ─────────────────────────────
  /// الحد الخارجي الكحلي للأزرار والشارات وإطارات الصور.
  static const Color frameDark = Color(0xFF1C3A5C);

  /// الحد الخارجي للألواح: أزرق رمادي أخف من [frameDark].
  static const Color panelEdge = Color(0xFF7FA4C6);

  /// تدرج اللوح من الأعلى للأسفل: أبيض يميل للأزرق.
  static const Color panelTop = Color(0xFFFBFDFF);
  static const Color panelBottom = Color(0xFFE2EEF8);

  /// الذهبي المعدني: فاتح للمعة، وغامق لأسفل التدرج (الشعارات والمميز).
  static const Color goldLight = Color(0xFFFFDB73);
  static const Color goldDeep = Color(0xFFC8741A);

  /// الزر الثانوي: أبيض جليدي بنص كحلي.
  static const Color secondaryFill = Color(0xFFF2F8FD);

  /// خلفية إطار الصورة: وسط فاتح وأطراف زرقاء.
  static const Color portraitGlow = Color(0xFFEAF5FE);
  static const Color portraitEdge = Color(0xFF8DB4D8);

  /// أرقام القتال.
  static const Color statAttack = Color(0xFFE0503B);
  static const Color statDefense = Color(0xFF2F7ED0);
  static const Color statHealth = Color(0xFF3A9A3E);

  /// ألوان رايات العشائر: ألوان مشرقة واضحة. القائد يختار منها، واللون يُحفظ
  /// بوثيقة العشيرة.
  static const List<Color> clanColors = [
    Color(0xFFD9473A), // أحمر
    Color(0xFF4DAA4A), // أخضر
    Color(0xFFF0AE2E), // ذهبي
    Color(0xFF2F86DA), // أزرق
    Color(0xFFF07A2C), // برتقالي
    Color(0xFF8B57D4), // بنفسجي
    Color(0xFF22A397), // فيروزي
    Color(0xFF6F8296), // رصاصي
  ];

  // ── الخطوط ───────────────────────────────────────────────
  /// العناوين بخط Changa (يدعم العربية بطابع عسكري)، والنص بخط Cairo.
  static TextStyle heading({double? fontSize, FontWeight fontWeight = FontWeight.w700, Color? color}) =>
      GoogleFonts.changa(fontSize: fontSize, fontWeight: fontWeight, color: color);

  static TextTheme _buildTextTheme() {
    return TextTheme(
      displayLarge: heading(fontSize: 32, color: titleInk),
      displayMedium: heading(fontSize: 24, color: titleInk),
      displaySmall: heading(fontSize: 20, fontWeight: FontWeight.w600, color: titleInk),
      headlineLarge: heading(fontSize: 18, fontWeight: FontWeight.w600, color: titleInk),
      headlineMedium: heading(fontSize: 16, fontWeight: FontWeight.w500, color: textPrimary),
      headlineSmall: heading(fontSize: 14, fontWeight: FontWeight.w500, color: textPrimary),
      titleLarge: heading(fontSize: 20, color: titleInk),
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
  static ThemeData get gameTheme {
    final textTheme = _buildTextTheme();
    // الأزرار بارزة: حد كحلي، ولمعة بالأعلى وظل بالأسفل فوق أي لون خلفية.
    const buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(10)),
      side: BorderSide(color: frameDark, width: 1.5),
    );
    final buttonText = heading(fontSize: 15, fontWeight: FontWeight.w700);
    const disabledFill = Color(0xFFBCCCDA);
    const disabledText = Color(0xFF7488A0);
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: scaffoldBg,
      colorScheme: const ColorScheme.light(
        primary: accent,
        secondary: successFill,
        error: danger,
        surface: surface,
        onPrimary: Colors.white,
        onSecondary: Colors.white,
        onSurface: textPrimary,
      ),
      textTheme: textTheme,
      inputDecorationTheme: _buildInputDecoration(),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: Colors.white,
          disabledBackgroundColor: disabledFill,
          disabledForegroundColor: disabledText,
          elevation: 3,
          shadowColor: shadow,
          textStyle: buttonText,
          shape: buttonShape,
          minimumSize: const Size(64, 42),
        ).copyWith(backgroundBuilder: _bevel),
      ),
      // الزر الثانوي أبيض جليدي بنص كحلي.
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          backgroundColor: secondaryFill,
          foregroundColor: titleInk,
          disabledForegroundColor: disabledText,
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
        backgroundColor: headerBottom,
        contentTextStyle: GoogleFonts.cairo(color: onHeader),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: panelEdge, width: 1.5),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(backgroundColor: surface),
      // شريط العنوان: كحلي بنص أبيض بخط Changa.
      appBarTheme: AppBarTheme(
        backgroundColor: headerBottom,
        foregroundColor: onHeader,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        titleTextStyle: heading(fontSize: 21, color: onHeader),
        iconTheme: const IconThemeData(color: onHeader),
        actionsIconTheme: const IconThemeData(color: onHeader),
        shape: const Border(bottom: BorderSide(color: frameDark, width: 1.5)),
      ),
      // التبويبات تحت شريط العنوان الكحلي.
      tabBarTheme: TabBarThemeData(
        indicatorColor: gold,
        indicatorSize: TabBarIndicatorSize.tab,
        labelColor: onHeader,
        unselectedLabelColor: onHeaderMuted,
        labelStyle: heading(fontSize: 14.5),
        unselectedLabelStyle: heading(fontSize: 14.5, fontWeight: FontWeight.w500),
        dividerColor: Colors.transparent,
      ),
      cardTheme: const CardThemeData(color: surface),
      iconTheme: const IconThemeData(color: accent),
      dividerColor: border,
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: accent),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : textMuted),
        trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? success : border),
      ),
    );
  }
}
