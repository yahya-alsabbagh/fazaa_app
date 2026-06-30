import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Fazaa Cyberpunk Visual Identity
class AppTheme {
  AppTheme._(); // prevent instantiation

  // ── Palette ──────────────────────────────────────────────
  static const Color scaffoldBg = Color(0xFF0A0A0A);
  static const Color neonCyan = Color(0xFF00FFFF);   // Primary
  static const Color cyberRed = Color(0xFFFF003C);   // Secondary
  static const Color surfaceDark = Color(0xFF1A1A1A);
  static const Color textMuted = Color(0xFF8A8A8A);

  // ── Typography ────────────────────────────────────────────
  static TextTheme _buildTextTheme() {
    return TextTheme(
      // Headlines → Orbitron (Cyberpunk feel)
      displayLarge: GoogleFonts.orbitron(
          fontSize: 32, fontWeight: FontWeight.w700, color: neonCyan),
      displayMedium: GoogleFonts.orbitron(
          fontSize: 24, fontWeight: FontWeight.w700, color: neonCyan),
      displaySmall: GoogleFonts.orbitron(
          fontSize: 20, fontWeight: FontWeight.w600, color: neonCyan),
      headlineLarge: GoogleFonts.orbitron(
          fontSize: 18, fontWeight: FontWeight.w600, color: Colors.white),
      headlineMedium: GoogleFonts.orbitron(
          fontSize: 16, fontWeight: FontWeight.w500, color: Colors.white),
      headlineSmall: GoogleFonts.orbitron(
          fontSize: 14, fontWeight: FontWeight.w500, color: Colors.white),

      // Body → Cairo (Arabic-optimized)
      bodyLarge: GoogleFonts.cairo(
          fontSize: 16, fontWeight: FontWeight.w400, color: Colors.white),
      bodyMedium: GoogleFonts.cairo(
          fontSize: 14, fontWeight: FontWeight.w400, color: Colors.white70),
      bodySmall: GoogleFonts.cairo(
          fontSize: 12, fontWeight: FontWeight.w300, color: textMuted),

      // Labels
      labelLarge: GoogleFonts.orbitron(
          fontSize: 14, fontWeight: FontWeight.w500, color: neonCyan),
      labelMedium: GoogleFonts.cairo(
          fontSize: 12, fontWeight: FontWeight.w400, color: textMuted),
      labelSmall: GoogleFonts.cairo(
          fontSize: 10, fontWeight: FontWeight.w300, color: textMuted),
    );
  }

  // ── Input Decoration ──────────────────────────────────────
  static InputDecorationTheme _buildInputDecoration() {
    const border = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(8)),
      borderSide: BorderSide(color: neonCyan, width: 1.5),
    );
    return InputDecorationTheme(
      filled: true,
      fillColor: surfaceDark,
      enabledBorder: border,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(8)),
        borderSide: BorderSide(color: neonCyan, width: 2.0),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(8)),
        borderSide: BorderSide(color: cyberRed, width: 1.5),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(8)),
        borderSide: BorderSide(color: cyberRed, width: 2.0),
      ),
      labelStyle: GoogleFonts.cairo(color: textMuted),
      hintStyle: GoogleFonts.cairo(color: textMuted),
    );
  }

  // ── Main Theme ────────────────────────────────────────────
  static ThemeData get darkTheme {
    final textTheme = _buildTextTheme();
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: scaffoldBg,
      colorScheme: const ColorScheme.dark(
        primary: neonCyan,
        secondary: cyberRed,
        surface: surfaceDark,
        onPrimary: Colors.black,
        onSecondary: Colors.white,
        onSurface: Colors.white,
      ),
      textTheme: textTheme,
      inputDecorationTheme: _buildInputDecoration(),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: neonCyan,
          foregroundColor: Colors.black,
          textStyle: GoogleFonts.orbitron(fontWeight: FontWeight.w700),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
        ),
      ),
      iconTheme: const IconThemeData(color: neonCyan),
      dividerColor: surfaceDark,
    );
  }
}
