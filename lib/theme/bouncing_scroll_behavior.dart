import 'package:flutter/material.dart';

/// 全局 iOS 风格回弹滚动：划到边缘继续拖动会有橡皮筋回弹效果。
///
/// 桌面端默认用 `ClampingScrollPhysics`（到边界硬停），这里在 MaterialApp
/// 统一替换为 `BouncingScrollPhysics`，让所有 ListView / GridView /
/// SingleChildScrollView 都获得一致的顺滑回弹体验，无需逐个设置 physics。
class BouncingScrollBehavior extends MaterialScrollBehavior {
  const BouncingScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics();
}
