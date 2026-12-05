import 'package:flutter/material.dart';

/// 逐项对应老工程 qml/KAL/Theme.qml。
///
/// 主色可在「个性化」页运行时切换：[setAccent] 会按 Theme.qml 的 mix 公式
/// 重算所有派生色（primaryDark / sidebar / card …）。固定色（surface / 文本 /
/// warning 等）保持 const，不随主题变化。
class AppColors {
  AppColors._();

  /// 默认主色（老版 #2A9D8F）。
  static const Color defaultAccent = Color(0xFF2A9D8F);

  /// 个性化页可选的预设主色板。
  static const List<Color> presets = <Color>[
    Color(0xFF2A9D8F), // 青绿（默认）
    Color(0xFF3B82F6), // 蓝
    Color(0xFF8B5CF6), // 紫
    Color(0xFFEC4899), // 粉
    Color(0xFFEF4444), // 红
    Color(0xFFF59E0B), // 橙
    Color(0xFF10B981), // 绿
    Color(0xFF64748B), // 灰蓝
  ];

  // ── 主色（可运行时切换） ──
  static Color primary = defaultAccent;
  static Color primaryDark = Color.lerp(defaultAccent, Colors.black, 0.22)!;
  static Color primaryLight = Color.lerp(defaultAccent, Colors.white, 0.20)!;
  static Color primaryText = defaultAccent;

  // ── 背景 / 侧边栏（派生自主色） ──
  static Color background = defaultAccent;
  static const Color surface = Color(0xFFFFFFFF);
  static Color sidebar = Color.lerp(defaultAccent, Colors.black, 0.28)!;
  static Color sidebarHover = Color.lerp(
      Color.lerp(defaultAccent, Colors.black, 0.28)!, Colors.white, 0.12)!;
  static const Color sidebarActive = Color(0xFFFFFFFF);

  // ── 文本 ──
  static const Color textPrimary = Color(0xFF1F3B38);
  static const Color textOnPrimary = Color(0xFFFFFFFF);
  static const Color textOnSidebar = Color(0xFFFFFFFF);
  static Color textMuted = Color.lerp(defaultAccent, Colors.white, 0.55)!;

  // ── 卡片 / 徽标 / 警示 ──
  static Color card = Color.lerp(defaultAccent, Colors.white, 0.92)!;
  static Color cardHover = Color.lerp(defaultAccent, Colors.white, 0.84)!;
  static Color badgeRelease = defaultAccent;
  static const Color badgeSnapshot = Color(0xFFE9A03B);
  static const Color badgeModLoader = Color(0xFF7C6BD9);
  static const Color warning = Color(0xFFE9A03B);

  // ── 全局提示（todoToast）──
  static Color toast =
      Color.lerp(defaultAccent, Colors.black, 0.5)!.withValues(alpha: 0.9);

  /// 切换主色并重算所有派生色（对齐 Theme.qml 的 mix 公式）。
  static void setAccent(Color accent) {
    primary = accent;
    primaryDark = Color.lerp(accent, Colors.black, 0.22)!;
    primaryLight = Color.lerp(accent, Colors.white, 0.20)!;
    primaryText = accent;
    background = accent;
    sidebar = Color.lerp(accent, Colors.black, 0.28)!;
    sidebarHover = Color.lerp(sidebar, Colors.white, 0.12)!;
    textMuted = Color.lerp(accent, Colors.white, 0.55)!;
    card = Color.lerp(accent, Colors.white, 0.92)!;
    cardHover = Color.lerp(accent, Colors.white, 0.84)!;
    badgeRelease = accent;
    toast = Color.lerp(accent, Colors.black, 0.5)!.withValues(alpha: 0.9);
  }
}

/// 字号 / 间距 / 圆角 / 尺寸 / 动画，全部取自 Theme.qml。
class AppTheme {
  AppTheme._();

  // ── 字体大小：运行时可缩放（定律：改字体不关窗口，通过 getter 即时生效）──
  static double _fontScale = 1.0;

  /// 设置全局字体缩放（0.8~1.4），随后触发 FontBus 重建即可生效。
  static void setFontScale(double scale) {
    _fontScale = scale.clamp(0.8, 1.4);
  }

  static double get fontScale => _fontScale;

  // 基准字号 × 缩放系数（原来是 const，改为 getter 后引用处不能再用 const）
  static double get fontXS => 11 * _fontScale;
  static double get fontSM => 13 * _fontScale;
  static double get fontMD => 15 * _fontScale;
  static double get fontLG => 18 * _fontScale;
  static double get fontXL => 24 * _fontScale;
  static double get fontXXL => 32 * _fontScale;

  static const double spacingXS = 4;
  static const double spacingSM = 8;
  static const double spacingMD = 16;
  static const double spacingLG = 24;
  static const double spacingXL = 32;

  static const double radiusSM = 6;
  static const double radiusMD = 10;
  static const double radiusLG = 16;

  static const double sidebarWidth = 240;

  static const Duration animFast = Duration(milliseconds: 120);
  static const Duration animNormal = Duration(milliseconds: 220);
  static const Duration animSlow = Duration(milliseconds: 260);
  static const Curve easingType = Curves.easeOutBack;

  static const String fontFamily = 'MiSans';

  static ThemeData light() {
    final ThemeData base = ThemeData(
      useMaterial3: false,
      fontFamily: fontFamily,
      fontFamilyFallback: const <String>[
        'Microsoft YaHei UI',
        'Microsoft YaHei'
      ],
      scaffoldBackgroundColor: AppColors.background,
      canvasColor: AppColors.surface,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      hoverColor: Colors.transparent,
    );

    return base.copyWith(
      textTheme: base.textTheme.apply(
        bodyColor: AppColors.textPrimary,
        displayColor: AppColors.textPrimary,
        fontFamily: fontFamily,
      ),
      dividerTheme: DividerThemeData(
        color: AppColors.cardHover,
        thickness: 1,
        space: 1,
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 450),
        textStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: AppTheme.fontXS,
          color: AppColors.textOnPrimary,
        ),
        decoration: BoxDecoration(
          color: AppColors.toast,
          borderRadius: BorderRadius.circular(AppTheme.radiusSM),
        ),
      ),
    );
  }
}
