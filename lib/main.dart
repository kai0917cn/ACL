import 'package:flutter/material.dart';

import 'app/app_shell.dart';
import 'core/storage/app_config.dart';
import 'theme/app_theme.dart';
import 'theme/bouncing_scroll_behavior.dart';

void main() {
  runApp(const AclApp());
}

class AclApp extends StatefulWidget {
  const AclApp({super.key});

  @override
  State<AclApp> createState() => _AclAppState();
}

class _AclAppState extends State<AclApp> {
  @override
  void initState() {
    super.initState();
    // 字体变更（粗细走主题、大小走 AppTheme getter）→ 普通 setState，
    // 不换 key、不动 MediaQuery、不销毁任何树（定律：不关窗口不闪退）
    FontBus.add(_onFontChanged);
  }

  @override
  void dispose() {
    FontBus.remove(_onFontChanged);
    super.dispose();
  }

  void _onFontChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final AppConfig cfg = AppConfig.instance;
    // 字体缩放：AppTheme 的字号 getter 按 _fontScale 输出（启动与变更共用）
    AppTheme.setFontScale(cfg.fontScale);
    // 字体粗细走主题 textTheme（Material 的 DefaultTextStyle 会覆盖
    // DefaultTextStyle.merge，所以必须在主题里改才全局生效）
    final FontWeight fw = AppConfig.fontWeights[cfg.fontWeightLevel];
    final TextTheme base = AppTheme.light().textTheme;
    final TextTheme themed = base.copyWith(
      displayLarge: base.displayLarge?.copyWith(fontWeight: fw),
      displayMedium: base.displayMedium?.copyWith(fontWeight: fw),
      displaySmall: base.displaySmall?.copyWith(fontWeight: fw),
      headlineLarge: base.headlineLarge?.copyWith(fontWeight: fw),
      headlineMedium: base.headlineMedium?.copyWith(fontWeight: fw),
      headlineSmall: base.headlineSmall?.copyWith(fontWeight: fw),
      titleLarge: base.titleLarge?.copyWith(fontWeight: fw),
      titleMedium: base.titleMedium?.copyWith(fontWeight: fw),
      titleSmall: base.titleSmall?.copyWith(fontWeight: fw),
      bodyLarge: base.bodyLarge?.copyWith(fontWeight: fw),
      bodyMedium: base.bodyMedium?.copyWith(fontWeight: fw),
      bodySmall: base.bodySmall?.copyWith(fontWeight: fw),
      labelLarge: base.labelLarge?.copyWith(fontWeight: fw),
      labelMedium: base.labelMedium?.copyWith(fontWeight: fw),
      labelSmall: base.labelSmall?.copyWith(fontWeight: fw),
    );
    return MaterialApp(
      // 对应 Main.qml 的 ApplicationWindow.title
      title: 'Aurora Craft Launcher',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light().copyWith(textTheme: themed),
      // 全局 iOS 风格回弹滚动：所有可滚动区域边缘拖动都有橡皮筋回弹
      scrollBehavior: const BouncingScrollBehavior(),
      // 仅提供 Material 祖先（DropdownButton 等需要），不用 Scaffold/AppBar
      home: Material(
        color: AppColors.background,
        child: const AppShell(),
      ),
    );
  }
}
