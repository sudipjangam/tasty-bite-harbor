import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class AppColors {
  // Light Mode (Mirrors src/index.css :root)
  static const bgLight = Color(0xFFF7FAFC);
  static const cardLight = Color(0xFFFFFFFF);
  static const surfaceMutedLight = Color(0xFFF1F5F9);
  static const textLight = Color(0xFF1A202C);
  static const textMutedLight = Color(0xFF718096);
  static const borderLight = Color(0xFFE2E8F0);

  // Dark Mode (Mirrors src/index.css .dark)
  static const bgDark = Color(0xFF0F172A);
  static const cardDark = Color(0xFF1E293B);
  static const surfaceMutedDark = Color(0xFF162032);
  static const textDark = Color(0xFFF8FAFC);
  static const textMutedDark = Color(0xFF94A3B8);
  static const borderDark = Color(0xFF334155);

  // Primary Brand Colors
  static const primary = Color(0xFF4F46E5); // Indigo
  static const primaryHover = Color(0xFF4338CA);
  static const secondary = Color(0xFF64748B);

  // Status Colors (Matching Badges)
  static const available = Color(0xFF10B981); // Emerald
  static const occupied = Color(0xFFF59E0B); // Amber
  static const billed = Color(0xFF3B82F6); // Blue
  static const reserved = Color(0xFF8B5CF6); // Purple
  static const destructive = Color(0xFFEF4444); // Red

  // Semantic & Food-Type Aliases
  static const success = available;
  static const warning = occupied;
  static const info = billed;
  static const accent = reserved;
  static const vegGreen = Color(0xFF16A34A);
  static const nonVegRed = Color(0xFFDC2626);
}

class AppGradients {
  static const dashboard = LinearGradient(colors: [Color(0xFF8B5CF6), Color(0xFF9333EA)]);
  static const qsrPos = LinearGradient(colors: [Color(0xFFF59E0B), Color(0xFFEA580C)]);
  static const quickServe = LinearGradient(colors: [Color(0xFFF97316), Color(0xFFEC4899)]);
  static const orders = LinearGradient(colors: [Color(0xFF3B82F6), Color(0xFF4F46E5)]);
  static const kitchen = LinearGradient(colors: [Color(0xFF10B981), Color(0xFF059669)]);
  static const emeraldTeal = LinearGradient(colors: [Color(0xFF10B981), Color(0xFF0D9488)]);
  static const webHeader = LinearGradient(
    colors: [Color(0xFF6366F1), Color(0xFFA855F7), Color(0xFFEC4899)],
  );
}

extension BuildContextThemeX on BuildContext {
  bool get isDark => Theme.of(this).brightness == Brightness.dark;
  Color get bgColor => isDark ? AppColors.bgDark : AppColors.bgLight;
  Color get cardColor => isDark ? AppColors.cardDark : AppColors.cardLight;
  Color get surfaceMutedColor =>
      isDark ? AppColors.surfaceMutedDark : AppColors.surfaceMutedLight;
  Color get textColor => isDark ? AppColors.textDark : AppColors.textLight;
  Color get mutedTextColor =>
      isDark ? AppColors.textMutedDark : AppColors.textMutedLight;
  Color get borderColor => isDark ? AppColors.borderDark : AppColors.borderLight;
}

class AppTheme {
  static final ThemeData lightTheme = _buildLightTheme();
  static final ThemeData darkTheme = _buildDarkTheme();

  static ThemeData _buildLightTheme() {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: AppColors.bgLight,
      colorScheme: const ColorScheme.light(
        primary: AppColors.primary,
        secondary: AppColors.secondary,
        surface: AppColors.cardLight,
        onSurface: AppColors.textLight,
        outline: AppColors.borderLight,
        error: AppColors.destructive,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.cardLight,
        foregroundColor: AppColors.textLight,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: GoogleFonts.poppins(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: AppColors.textLight,
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: AppColors.borderLight,
        thickness: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surfaceMutedLight,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.borderLight),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.borderLight),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AppColors.cardLight,
        surfaceTintColor: Colors.transparent,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AppColors.cardLight,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      textTheme: GoogleFonts.poppinsTextTheme().copyWith(
        bodyLarge: GoogleFonts.inter(fontSize: 16, color: AppColors.textLight),
        bodyMedium: GoogleFonts.inter(fontSize: 14, color: AppColors.textLight),
        bodySmall: GoogleFonts.inter(fontSize: 12, color: AppColors.textMutedLight),
      ),
      cardTheme: CardThemeData(
        color: AppColors.cardLight,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          side: const BorderSide(color: AppColors.borderLight, width: 1),
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );
  }

  static ThemeData _buildDarkTheme() {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: AppColors.bgDark,
      colorScheme: const ColorScheme.dark(
        primary: AppColors.primary,
        secondary: AppColors.secondary,
        surface: AppColors.cardDark,
        onSurface: AppColors.textDark,
        outline: AppColors.borderDark,
        error: AppColors.destructive,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.cardDark,
        foregroundColor: AppColors.textDark,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: GoogleFonts.poppins(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: AppColors.textDark,
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: AppColors.borderDark,
        thickness: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surfaceMutedDark,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.borderDark),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.borderDark),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AppColors.cardDark,
        surfaceTintColor: Colors.transparent,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AppColors.cardDark,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      textTheme: GoogleFonts.poppinsTextTheme(ThemeData.dark().textTheme).copyWith(
        bodyLarge: GoogleFonts.inter(fontSize: 16, color: AppColors.textDark),
        bodyMedium: GoogleFonts.inter(fontSize: 14, color: AppColors.textDark),
        bodySmall: GoogleFonts.inter(fontSize: 12, color: AppColors.textMutedDark),
      ),
      cardTheme: CardThemeData(
        color: AppColors.cardDark,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          side: const BorderSide(color: AppColors.borderDark, width: 1),
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );
  }
}
