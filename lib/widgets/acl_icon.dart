import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../theme/app_theme.dart';

/// 逐项对应 qml/KAL/Icon.qml：
/// 把语义名映射到 assets/icons/<name>.svg，并用 srcIn 上色，
/// 等价于 QML 里的 MultiEffect colorization。
class AclIcon extends StatelessWidget {
  const AclIcon({
    super.key,
    required this.name,
    this.size = 20,
    this.color = AppColors.textPrimary,
  });

  final String name;
  final double size;
  final Color color;

  static const Set<String> _available = <String>{
    'back',
    'box',
    'clock',
    'close',
    'download',
    'folder',
    'gamepad',
    'home',
    'image',
    'java',
    'log',
    'memory',
    'palette',
    'pickaxe',
    'play',
    'plus',
    'puzzle',
    'refresh',
    'search',
    'settings',
    'star',
    'sun',
    'trash',
    'user',
    'warning',
    'wrench',
  };

  static const Map<String, String> _emojiMap = <String, String>{
    '🏠': 'home',
    '📦': 'box',
    '⚙️': 'settings',
    '⚙': 'settings',
    '💾': 'memory',
    '☕': 'java',
    '📁': 'folder',
    '⬇️': 'download',
    '⬇': 'download',
    '▶️': 'play',
    '▶': 'play',
    '🔄': 'refresh',
    '⚠️': 'warning',
    '⏳': 'clock',
    '🎮': 'gamepad',
    '⛏️': 'pickaxe',
    '⛏': 'pickaxe',
    '👤': 'user',
    '🧩': 'puzzle',
    '🗑️': 'trash',
    '⭐': 'star',
    '🎨': 'palette',
    '🖼️': 'image',
    '☀️': 'sun',
    '❌': 'close',
    '🔍': 'search',
    '←': 'back',
    '📄': 'log',
    '➕': 'plus',
    '🔧': 'wrench',
  };

  @override
  Widget build(BuildContext context) {
    final String key = _emojiMap[name] ?? name;
    if (!_available.contains(key)) {
      // 对应 Icon.qml 的兜底分支：未匹配 SVG 时按 Emoji 文本渲染。
      return SizedBox(
        width: size,
        height: size,
        child: FittedBox(
          fit: BoxFit.contain,
          child: Text(name, style: TextStyle(fontSize: size, height: 1.0)),
        ),
      );
    }
    return SvgPicture.asset(
      'assets/icons/$key.svg',
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
    );
  }
}
