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

  // ── الثيم ────────────────────────────────────────────────
  static ThemeData get darkTheme {
    final textTheme = _buildTextTheme();
    final buttonShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(10));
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
          elevation: 2,
          shadowColor: shadow,
          textStyle: GoogleFonts.cairo(fontWeight: FontWeight.w700),
          shape: buttonShape,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: accent,
          side: const BorderSide(color: accent, width: 1.5),
          textStyle: GoogleFonts.cairo(fontWeight: FontWeight.w700),
          shape: buttonShape,
        ),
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
      cardTheme: const CardThemeData(color: surfaceDark),
      iconTheme: const IconThemeData(color: accent),
      dividerColor: border,
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: accent),
    );
  }
}
