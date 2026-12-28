import 'package:flutter/material.dart';

import 'app_theme_tokens.dart';

/// Claude 风格 Flutter 主题构建器（浅色 / 深色）
class ClaudeTheme {
  static const String _fontFamily = 'HarmonyOS Sans SC';

  static ThemeData light() => _build(AppThemeTokens.light, Brightness.light);

  static ThemeData dark() => _build(AppThemeTokens.dark, Brightness.dark);

  static ThemeData _build(AppThemeTokens t, Brightness brightness) {
    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: t.accentTerracotta,
      onPrimary: t.accentOnDark,
      secondary: t.accentTerracotta,
      onSecondary: t.accentOnDark,
      error: const Color(0xFFB91C1C),
      onError: Colors.white,
      surface: t.surface1,
      onSurface: t.textPrimary,
      outline: t.borderSubtle,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: _fontFamily,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: t.surface1,
      extensions: [t],
      textTheme: TextTheme(
        headlineSmall: TextStyle(
          fontFamily: _fontFamily,
          fontSize: 22,
          height: 1.35,
          fontWeight: FontWeight.w600,
          color: t.textPrimary,
        ),
        titleMedium: TextStyle(
          fontFamily: _fontFamily,
          fontSize: 16,
          height: 1.4,
          fontWeight: FontWeight.w600,
          color: t.textPrimary,
        ),
        bodyLarge: TextStyle(
          fontFamily: _fontFamily,
          fontSize: 15,
          height: 1.55,
          color: t.textPrimary,
        ),
        bodyMedium: TextStyle(
          fontFamily: _fontFamily,
          fontSize: 14,
          height: 1.5,
          color: t.textSecondary,
        ),
        bodySmall: TextStyle(
          fontFamily: _fontFamily,
          fontSize: 12.5,
          height: 1.45,
          color: t.textSecondary,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: t.surface2,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppThemeTokens.radiusMd),
          side: BorderSide(color: t.borderSubtle, width: 1),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: t.borderSubtle,
        thickness: 1,
        space: 1,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: t.accentTerracotta,
          foregroundColor: t.accentOnDark,
          elevation: 0,
          minimumSize: const Size(0, 36),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppThemeTokens.radiusSm),
          ),
          textStyle: const TextStyle(
            fontFamily: _fontFamily,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: t.textPrimary,
          side: BorderSide(color: t.borderSubtle),
          minimumSize: const Size(0, 36),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppThemeTokens.radiusSm),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: t.surface3,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppThemeTokens.radiusSm),
          borderSide: BorderSide(color: t.borderSubtle),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppThemeTokens.radiusSm),
          borderSide: BorderSide(color: t.borderSubtle),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppThemeTokens.radiusSm),
          borderSide: BorderSide(color: t.accentTerracotta, width: 1.5),
        ),
      ),
    );
  }
}
