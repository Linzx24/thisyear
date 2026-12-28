import 'package:flutter/material.dart';

/// Claude 风格语义化设计 Token（支持浅色 / 深色双模式逐项映射）
@immutable
class AppThemeTokens extends ThemeExtension<AppThemeTokens> {
  final Color surface0; // 侧栏、根底
  final Color surface1; // 主内容画布
  final Color surface2; // 独立卡片
  final Color surface3; // 输入框、浮层
  final Color textPrimary;
  final Color textSecondary;
  final Color borderSubtle;
  final Color accentTerracotta; // 陶土强调色
  final Color accentOnDark; // 陶土底色上的高对比文字
  final Color userBubbleTint; // 用户消息弱底色

  // 经典间距序列
  static const double spaceXs = 4;
  static const double spaceSm = 8;
  static const double spaceMd = 12;
  static const double spaceLg = 16;
  static const double spaceXl = 24;
  static const double space2xl = 32;

  // 经典圆角
  static const double radiusSm = 8;
  static const double radiusMd = 12;
  static const double radiusLg = 16;
  static const double radiusBubble = 18;

  // 克制动效时长
  static const Duration durationFast = Duration(milliseconds: 120);
  static const Duration durationNormal = Duration(milliseconds: 200);
  static const Duration durationSlow = Duration(milliseconds: 300);

  const AppThemeTokens({
    required this.surface0,
    required this.surface1,
    required this.surface2,
    required this.surface3,
    required this.textPrimary,
    required this.textSecondary,
    required this.borderSubtle,
    required this.accentTerracotta,
    required this.accentOnDark,
    required this.userBubbleTint,
  });

  static const light = AppThemeTokens(
    surface0: Color(0xFFF5F5F3),
    surface1: Color(0xFFFCFCFB),
    surface2: Color(0xFFFFFFFF),
    surface3: Color(0xFFFFFFFF),
    textPrimary: Color(0xFF151515),
    textSecondary: Color(0xFF525252),
    borderSubtle: Color(0x14000000), // rgba(0,0,0,0.08)
    accentTerracotta: Color(0xFFD97757),
    accentOnDark: Color(0xFF151515),
    userBubbleTint: Color(0xFFF0F4F8),
  );

  static const dark = AppThemeTokens(
    surface0: Color(0xFF0B0B0A),
    surface1: Color(0xFF151515),
    surface2: Color(0xFF1A1A19),
    surface3: Color(0xFF20201E),
    textPrimary: Color(0xFFF5F5F5),
    textSecondary: Color(0xFFA3A3A3),
    borderSubtle: Color(0x17FFFFFF), // rgba(255,255,255,0.09)
    accentTerracotta: Color(0xFFD97757),
    accentOnDark: Color(0xFF151515),
    userBubbleTint: Color(0x0FFFFFFF), // rgba(255,255,255,0.06)
  );

  @override
  AppThemeTokens copyWith({
    Color? surface0,
    Color? surface1,
    Color? surface2,
    Color? surface3,
    Color? textPrimary,
    Color? textSecondary,
    Color? borderSubtle,
    Color? accentTerracotta,
    Color? accentOnDark,
    Color? userBubbleTint,
  }) {
    return AppThemeTokens(
      surface0: surface0 ?? this.surface0,
      surface1: surface1 ?? this.surface1,
      surface2: surface2 ?? this.surface2,
      surface3: surface3 ?? this.surface3,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      borderSubtle: borderSubtle ?? this.borderSubtle,
      accentTerracotta: accentTerracotta ?? this.accentTerracotta,
      accentOnDark: accentOnDark ?? this.accentOnDark,
      userBubbleTint: userBubbleTint ?? this.userBubbleTint,
    );
  }

  @override
  AppThemeTokens lerp(ThemeExtension<AppThemeTokens>? other, double t) {
    if (other is! AppThemeTokens) return this;
    return AppThemeTokens(
      surface0: Color.lerp(surface0, other.surface0, t)!,
      surface1: Color.lerp(surface1, other.surface1, t)!,
      surface2: Color.lerp(surface2, other.surface2, t)!,
      surface3: Color.lerp(surface3, other.surface3, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      borderSubtle: Color.lerp(borderSubtle, other.borderSubtle, t)!,
      accentTerracotta:
          Color.lerp(accentTerracotta, other.accentTerracotta, t)!,
      accentOnDark: Color.lerp(accentOnDark, other.accentOnDark, t)!,
      userBubbleTint: Color.lerp(userBubbleTint, other.userBubbleTint, t)!,
    );
  }
}

extension AppThemeTokensX on BuildContext {
  AppThemeTokens get tokens =>
      Theme.of(this).extension<AppThemeTokens>() ?? AppThemeTokens.light;
}
