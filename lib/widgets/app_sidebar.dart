import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'acl_icon.dart';

/// 语义导航项，对应 Main.qml 中 navTop / navBottom 的 ListModel。
class _NavItem {
  _NavItem({required this.icon, required this.label, required this.key});

  final String icon;
  final String label;
  final String key;
}

/// 逐行翻译 Main.qml 的左侧侧边栏（Rectangle id: sidebar）：
/// 固定 240 宽、Theme.sidebar 底色、46 高导航项、radius 10、
/// 选中为白色胶囊 + primaryText 文字、按下 scale 0.94 的 OutBack 回弹。
class AppSidebar extends StatefulWidget {
  const AppSidebar({
    super.key,
    required this.currentPage,
    required this.onSelect,
    required this.playerName,
    this.sidebarColor,
  });

  final String currentPage;
  final ValueChanged<String> onSelect;
  final String playerName;

  /// 自定义侧边栏底色（有背景图时传半透明色）；为空用默认。
  final Color? sidebarColor;

  @override
  State<AppSidebar> createState() => _AppSidebarState();
}

class _AppSidebarState extends State<AppSidebar> {
  static final List<_NavItem> _navTop = <_NavItem>[
    _NavItem(icon: 'home', label: '主页', key: 'home'),
    _NavItem(icon: 'box', label: '版本', key: 'versions'),
    _NavItem(icon: 'download', label: '下载中心', key: 'download'),
    _NavItem(icon: 'image', label: '皮肤', key: 'skin'),
    _NavItem(icon: 'clock', label: '存档管理', key: 'saves'),
    _NavItem(icon: 'settings', label: '设置', key: 'settings'),
  ];

  static final List<_NavItem> _navBottom = <_NavItem>[
    _NavItem(icon: 'palette', label: '个性化', key: 'personalize'),
    _NavItem(icon: '❔', label: '帮助与反馈', key: 'help'),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      width: AppTheme.sidebarWidth,
      color: widget.sidebarColor ?? AppColors.sidebar,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // 上半部：主导航（Main.qml Column id: navTop，margins 16、spacing 8）
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(AppTheme.spacingMD),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _buildLogo(),
                  for (final _NavItem item in _navTop) ...<Widget>[
                    _NavTile(
                      item: item,
                      selected: widget.currentPage == item.key,
                      onTap: () => widget.onSelect(item.key),
                    ),
                    const SizedBox(height: AppTheme.spacingSM),
                  ],
                ],
              ),
            ),
          ),
          // 下半部：个性化 / 帮助与反馈 + 当前账号（navBottom，margins 16）
          Padding(
            padding: const EdgeInsets.all(AppTheme.spacingMD),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (final _NavItem item in _navBottom) ...<Widget>[
                  _NavTile(
                    item: item,
                    selected: widget.currentPage == item.key,
                    onTap: () => widget.onSelect(item.key),
                  ),
                  const SizedBox(height: AppTheme.spacingSM),
                ],
                _buildAccountRow(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Logo 区：Row 40 高 logo + "ACL" 24 号粗体，整体高 56、底部留 16。
  Widget _buildLogo() {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppTheme.spacingMD),
      child: SizedBox(
        height: 56,
        child: Row(
          children: <Widget>[
            Image.asset(
              'assets/images/acl_logo.png',
              width: 40,
              height: 40,
              fit: BoxFit.contain,
              filterQuality: FilterQuality.high,
            ),
            const SizedBox(width: AppTheme.spacingSM),
            Text(
              'ACL',
              style: TextStyle(
                fontSize: AppTheme.fontXL,
                fontWeight: FontWeight.w700,
                color: AppColors.textOnPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 当前账号：Icon user 18 + 玩家名（Main.qml 底部 Row）。
  Widget _buildAccountRow() {
    return Row(
      children: <Widget>[
        AclIcon(name: 'user', size: 18, color: AppColors.textMuted),
        const SizedBox(width: AppTheme.spacingSM),
        Expanded(
          child: Text(
            widget.playerName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: AppTheme.fontSM,
              color: AppColors.textOnSidebar,
            ),
          ),
        ),
      ],
    );
  }
}

/// 单个导航项（Main.qml 中 Repeater 的 delegate Rectangle）。
class _NavTile extends StatefulWidget {
  const _NavTile({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final _NavItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_NavTile> createState() => _NavTileState();
}

class _NavTileState extends State<_NavTile> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final Color background = widget.selected
        ? AppColors.sidebarActive
        : (_hover ? AppColors.sidebarHover : Colors.transparent);
    final Color foreground =
        widget.selected ? AppColors.primaryText : AppColors.textOnSidebar;

    return Tooltip(
      message: '切换到${widget.item.label}页面',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapCancel: () => setState(() => _pressed = false),
          onTapUp: (_) => setState(() => _pressed = false),
          onTap: widget.onTap,
          child: AnimatedScale(
            duration: AppTheme.animNormal,
            curve: AppTheme.easingType,
            scale: _pressed ? 0.94 : 1.0,
            child: AnimatedContainer(
              duration: AppTheme.animFast,
              curve: Curves.easeInOut,
              height: 46,
              decoration: BoxDecoration(
                color: background,
                borderRadius: BorderRadius.circular(AppTheme.radiusMD),
              ),
              child: Row(
                children: <Widget>[
                  const SizedBox(width: AppTheme.spacingMD),
                  AclIcon(name: widget.item.icon, size: 20, color: foreground),
                  const SizedBox(width: AppTheme.spacingSM),
                  Expanded(
                    child: Text(
                      widget.item.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppTheme.fontMD,
                        fontWeight:
                            widget.selected ? FontWeight.w700 : FontWeight.w400,
                        color: foreground,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
