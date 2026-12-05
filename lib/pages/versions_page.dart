import 'package:flutter/material.dart';

import '../core/minecraft/mod_manager.dart';
import '../core/minecraft/version_manager.dart';
import '../theme/app_theme.dart';
import '../widgets/acl_icon.dart';

/// 版本管理页：只展示**已安装**的版本（下载/安装统一收口到「下载」页）。
/// 点击卡片进入版本详情，在里面管理 Mod、修改设置、打开目录等。
class VersionsPage extends StatefulWidget {
  const VersionsPage({
    super.key,
    required this.manager,
    required this.onToast,
    required this.onManageVersion,
    required this.onGoDownload,
    required this.onLaunch,
  });

  final VersionManager manager;
  final ValueChanged<String> onToast;
  final ValueChanged<String> onManageVersion;
  final ValueChanged<String> onLaunch;
  final VoidCallback onGoDownload;

  @override
  State<VersionsPage> createState() => _VersionsPageState();
}

class _VersionsPageState extends State<VersionsPage> {
  String _pendingDelete = '';

  /// mod 数量缓存：key = 版本 id，value = (已启用, 总数)。
  final Map<String, ({int enabled, int total})> _modCounts =
      <String, ({int enabled, int total})>{};
  String _lastSig = '';

  @override
  void initState() {
    super.initState();
    // 进来就重扫一次已安装版本（对齐老版 Component.onCompleted）
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.manager.refreshInstalled();
    });
  }

  ({int enabled, int total}) _countMods(String id) {
    final String sig = widget.manager.installedVersions.join(',');
    if (sig != _lastSig) {
      _lastSig = sig;
      _modCounts.clear();
    }
    return _modCounts.putIfAbsent(id, () {
      // 注意：这里 _mods 的 mcDir 未初始化，必须用 manager 的真实目录重算
      final ModManager real = ModManager(widget.manager.gameDir);
      final List<ModItem> list = real.listMods(id);
      final int enabled = list.where((ModItem m) => m.enabled).length;
      return (enabled: enabled, total: list.length);
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.manager,
      builder: (BuildContext context, Widget? _) {
        final VersionManager manager = widget.manager;
        final List<InstalledVersion> installed = manager.installedInfo;
        return Stack(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.all(AppTheme.spacingLG),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _buildHeader(manager, installed.length),
                  const SizedBox(height: AppTheme.spacingMD),
                  if (installed.isEmpty)
                    Expanded(child: _buildEmpty())
                  else
                    Expanded(child: _buildGrid(manager, installed)),
                ],
              ),
            ),
            if (_pendingDelete.isNotEmpty) _buildDeleteDialog(),
          ],
        );
      },
    );
  }

  Widget _buildHeader(VersionManager manager, int count) {
    return Row(
      children: <Widget>[
        AclIcon(
          name: 'box',
          size: 28,
          color: AppColors.primary,
        ),
        const SizedBox(width: AppTheme.spacingSM),
        Text(
          '版本管理',
          style: TextStyle(
            fontSize: AppTheme.fontXL,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(width: AppTheme.spacingSM),
        Text(
          '已安装 $count 个版本 · 点击进入管理',
          style: TextStyle(
            fontSize: AppTheme.fontXS,
            color: AppColors.textMuted,
          ),
        ),
        const Spacer(),
        _RefreshButton(
          onTap: () {
            manager.refreshInstalled();
            widget.onToast('已刷新版本列表');
          },
        ),
      ],
    );
  }

  Widget _buildEmpty() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          AclIcon(
            name: 'box',
            size: 56,
            color: AppColors.textMuted,
          ),
          const SizedBox(height: AppTheme.spacingMD),
          Text(
            '还没有安装任何版本',
            style: TextStyle(
              fontSize: AppTheme.fontMD,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: AppTheme.spacingXS),
          Text(
            '到「下载」页选一个版本，配置加载器后一键安装',
            style: TextStyle(
              fontSize: AppTheme.fontXS,
              color: AppColors.textMuted,
            ),
          ),
          const SizedBox(height: AppTheme.spacingLG),
          _PillButton(
            label: '去下载',
            icon: 'download',
            onTap: widget.onGoDownload,
          ),
        ],
      ),
    );
  }

  Widget _buildGrid(VersionManager manager, List<InstalledVersion> installed) {
    return GridView.builder(
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 340,
        mainAxisExtent: 150,
        crossAxisSpacing: AppTheme.spacingMD,
        mainAxisSpacing: AppTheme.spacingMD,
      ),
      itemCount: installed.length,
      itemBuilder: (BuildContext context, int index) {
        final InstalledVersion info = installed[index];
        return _InstalledCard(
          key: ValueKey<String>(info.id),
          info: info,
          baseVersion: manager.baseGameVersion(info.id),
          modCount: _countMods(info.id),
          manager: manager,
          onManage: () => widget.onManageVersion(info.id),
          onLaunch: () => widget.onLaunch(info.id),
          onDelete: () => setState(() => _pendingDelete = info.id),
        );
      },
    );
  }

  Widget _buildDeleteDialog() {
    return Positioned.fill(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {},
        child: Container(
          color: const Color(0x80000000),
          alignment: Alignment.center,
          child: Container(
            width: 420,
            padding: const EdgeInsets.all(AppTheme.spacingXL),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AppTheme.radiusLG),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const Center(
                  child: AclIcon(
                    name: 'trash',
                    size: 36,
                    color: AppColors.warning,
                  ),
                ),
                const SizedBox(height: AppTheme.spacingMD),
                Text(
                  '确定删除版本 $_pendingDelete ？',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: AppTheme.fontMD,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: AppTheme.spacingMD),
                Text(
                  '将删除 versions 下该版本文件夹（含版本设置与隔离 mods），'
                  '共享库与资源保留，可重新安装。',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: AppTheme.fontXS,
                    color: AppColors.textMuted,
                  ),
                ),
                const SizedBox(height: AppTheme.spacingMD),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    _DialogButton(
                      label: '取消',
                      onTap: () => setState(() => _pendingDelete = ''),
                    ),
                    const SizedBox(width: AppTheme.spacingMD),
                    _DialogButton(
                      label: '删除',
                      danger: true,
                      onTap: () {
                        final String id = _pendingDelete;
                        setState(() => _pendingDelete = '');
                        widget.manager.deleteVersion(id);
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── 已安装版本卡片 ──────────────────────────
class _InstalledCard extends StatefulWidget {
  const _InstalledCard({
    super.key,
    required this.info,
    required this.baseVersion,
    required this.modCount,
    required this.manager,
    required this.onManage,
    required this.onLaunch,
    required this.onDelete,
  });

  final InstalledVersion info;
  final String baseVersion;
  final ({int enabled, int total}) modCount;
  final VersionManager manager;
  final VoidCallback onManage;
  final VoidCallback onLaunch;
  final VoidCallback onDelete;

  @override
  State<_InstalledCard> createState() => _InstalledCardState();
}

class _InstalledCardState extends State<_InstalledCard> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final InstalledVersion info = widget.info;
    final bool isolated =
        widget.manager.versionConfig(info.id)['isolated'] == true;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onManage,
        child: AnimatedScale(
          duration: AppTheme.animNormal,
          curve: AppTheme.easingType,
          scale: _pressed ? 0.97 : (_hover ? 1.02 : 1.0),
          child: AnimatedContainer(
            duration: AppTheme.animFast,
            padding: const EdgeInsets.all(AppTheme.spacingMD),
            decoration: BoxDecoration(
              color: _hover ? AppColors.cardHover : AppColors.card,
              borderRadius: BorderRadius.circular(AppTheme.radiusMD),
              border: Border.all(color: AppColors.cardHover),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        width: 46,
                        height: 46,
                        color: AppColors.surface,
                        alignment: Alignment.center,
                        child: AclIcon(
                          name: info.icon.isNotEmpty ? info.icon : 'gamepad',
                          size: 26,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppTheme.spacingSM),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            info.name.isNotEmpty ? info.name : info.id,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: AppTheme.fontMD,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: <Widget>[
                              _Badge(label: info.category),
                              const SizedBox(width: 6),
                              Text(
                                widget.baseVersion,
                                style: TextStyle(
                                  fontSize: AppTheme.fontXS,
                                  color: AppColors.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    _IconAction(
                      icon: 'star',
                      color: info.favorite
                          ? AppColors.warning
                          : AppColors.cardHover,
                      hoverColor: AppColors.warning,
                      onTap: () => widget.manager.toggleFavorite(info.id),
                    ),
                  ],
                ),
                const Spacer(),
                Row(
                  children: <Widget>[
                    AclIcon(
                      name: 'puzzle',
                      size: 14,
                      color: AppColors.textMuted,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'Mod ${widget.modCount.enabled}/${widget.modCount.total}',
                      style: TextStyle(
                        fontSize: AppTheme.fontXS,
                        color: AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(width: AppTheme.spacingMD),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: isolated
                            ? AppColors.primary.withValues(alpha: 0.1)
                            : AppColors.cardHover,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        isolated ? '隔离' : '共享',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: isolated
                              ? AppColors.primary
                              : AppColors.textMuted,
                        ),
                      ),
                    ),
                    const Spacer(),
                    _IconAction(
                      icon: 'trash',
                      color: AppColors.textMuted,
                      hoverColor: AppColors.warning,
                      onTap: widget.onDelete,
                    ),
                    const SizedBox(width: 4),
                    _LaunchButton(onTap: widget.onLaunch),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final bool isLoader = label != '原版' && label != '整合包' && label.isNotEmpty;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: isLoader ? AppColors.badgeModLoader : AppColors.badgeSnapshot,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
    );
  }
}

class _IconAction extends StatefulWidget {
  const _IconAction({
    required this.icon,
    required this.color,
    required this.hoverColor,
    required this.onTap,
  });

  final String icon;
  final Color color;
  final Color hoverColor;
  final VoidCallback onTap;

  @override
  State<_IconAction> createState() => _IconActionState();
}

class _IconActionState extends State<_IconAction> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: AclIcon(
            name: widget.icon,
            size: 18,
            color: _hover ? widget.hoverColor : widget.color,
          ),
        ),
      ),
    );
  }
}

class _LaunchButton extends StatefulWidget {
  const _LaunchButton({required this.onTap});

  final VoidCallback onTap;

  @override
  State<_LaunchButton> createState() => _LaunchButtonState();
}

class _LaunchButtonState extends State<_LaunchButton> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final Color color = _pressed
        ? AppColors.primaryDark
        : (_hover ? AppColors.primaryLight : AppColors.primary);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          duration: AppTheme.animNormal,
          curve: AppTheme.easingType,
          scale: _pressed ? 0.92 : 1.0,
          child: AnimatedContainer(
            duration: AppTheme.animFast,
            height: 30,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(AppTheme.radiusSM),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const AclIcon(
                  name: 'play',
                  size: 13,
                  color: AppColors.textOnPrimary,
                ),
                const SizedBox(width: 4),
                Text(
                  '启动',
                  style: TextStyle(
                    fontSize: AppTheme.fontXS,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textOnPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RefreshButton extends StatefulWidget {
  const _RefreshButton({required this.onTap});

  final VoidCallback onTap;

  @override
  State<_RefreshButton> createState() => _RefreshButtonState();
}

class _RefreshButtonState extends State<_RefreshButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  bool _hover = false;
  bool _pressed = false;

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Color color = _pressed
        ? AppColors.primaryDark
        : (_hover ? AppColors.primaryLight : AppColors.primary);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTapDown: (_) {
          setState(() => _pressed = true);
          _spin.forward(from: 0);
        },
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          duration: AppTheme.animNormal,
          curve: AppTheme.easingType,
          scale: _pressed ? 0.92 : 1.0,
          child: AnimatedContainer(
            duration: AppTheme.animFast,
            height: 40,
            padding: const EdgeInsets.symmetric(
              horizontal: AppTheme.spacingLG / 2,
            ),
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(AppTheme.radiusMD),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                RotationTransition(
                  turns: _spin,
                  child: const AclIcon(
                    name: 'refresh',
                    size: 18,
                    color: AppColors.textOnPrimary,
                  ),
                ),
                const SizedBox(width: AppTheme.spacingXS),
                Text(
                  '刷新',
                  style: TextStyle(
                    fontSize: AppTheme.fontSM,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textOnPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PillButton extends StatefulWidget {
  const _PillButton({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final String icon;
  final VoidCallback onTap;

  @override
  State<_PillButton> createState() => _PillButtonState();
}

class _PillButtonState extends State<_PillButton> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final Color color = _pressed
        ? AppColors.primaryDark
        : (_hover ? AppColors.primaryLight : AppColors.primary);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          duration: AppTheme.animNormal,
          curve: AppTheme.easingType,
          scale: _pressed ? 0.94 : 1.0,
          child: AnimatedContainer(
            duration: AppTheme.animFast,
            height: 42,
            padding: const EdgeInsets.symmetric(horizontal: 18),
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(AppTheme.radiusMD),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                AclIcon(
                  name: widget.icon,
                  size: 16,
                  color: AppColors.textOnPrimary,
                ),
                const SizedBox(width: 6),
                Text(
                  widget.label,
                  style: TextStyle(
                    fontSize: AppTheme.fontSM,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textOnPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DialogButton extends StatefulWidget {
  const _DialogButton({
    required this.label,
    required this.onTap,
    this.danger = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool danger;

  @override
  State<_DialogButton> createState() => _DialogButtonState();
}

class _DialogButtonState extends State<_DialogButton> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final Color bg = widget.danger
        ? (_pressed
            ? const Color(0xFFB84343)
            : (_hover ? const Color(0xFFE47575) : const Color(0xFFD95C5C)))
        : (_hover ? AppColors.cardHover : AppColors.surface);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          duration: AppTheme.animNormal,
          curve: AppTheme.easingType,
          scale: _pressed ? 0.92 : 1.0,
          child: Container(
            width: 110,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(AppTheme.radiusMD),
              border:
                  widget.danger ? null : Border.all(color: AppColors.textMuted),
            ),
            child: Text(
              widget.label,
              style: TextStyle(
                fontSize: AppTheme.fontMD,
                fontWeight: widget.danger ? FontWeight.w700 : FontWeight.w400,
                color: widget.danger ? Colors.white : AppColors.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
