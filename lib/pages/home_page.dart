import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/auth/account_manager.dart';
import '../core/minecraft/version_manager.dart';
import '../core/platform/platform_shell.dart';
import '../theme/app_theme.dart';
import '../widgets/acl_icon.dart';

/// 主页，逐行翻译 qml/pages/HomePage.qml。
///
/// M3：版本下拉接 versionManager.installedInfo，快捷目录接真实路径；
/// 游戏启动 / 版本专属设置 / Mod 管理仍待后续阶段。
class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.onToast,
    required this.accountManager,
    required this.versionManager,
    required this.onLaunch,
    required this.onOpenVersionDetail,
    required this.onOpenVersions,
    required this.onOptimize,
  });

  final ValueChanged<String> onToast;
  final ValueChanged<String> onLaunch;
  final AccountManager accountManager;
  final VersionManager versionManager;

  /// 打开版本详情页并跳到指定标签（overview / mods / settings）。
  final void Function(String id, String tab) onOpenVersionDetail;

  /// 跳到版本管理页（选版本）。
  final VoidCallback onOpenVersions;

  /// 一键极速优化当前选中版本。
  final VoidCallback onOptimize;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  /// 打开游戏相关目录（对应 gameLauncher 的 openXxxFolder，跨平台）。
  Future<void> _openFolder(Directory dir) async {
    try {
      if (!dir.existsSync()) dir.createSync(recursive: true);
      await PlatformShell.openFolder(dir.path);
    } catch (error) {
      widget.onToast('打开目录失败：$error');
    }
  }

  /// 账号小窗口：居中毛玻璃弹窗（点击头像卡片打开）。
  Future<void> _openAccountMenu() async {
    final bool? openLogin = await showGeneralDialog<bool>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '账号管理',
      barrierColor: Colors.black54,
      transitionDuration: AppTheme.animNormal,
      pageBuilder: (
        BuildContext context,
        Animation<double> animation,
        Animation<double> secondary,
      ) {
        final Animation<double> fade = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOut,
        );
        final Animation<double> scale = Tween<double>(
          begin: 0.92,
          end: 1.0,
        ).animate(
          CurvedAnimation(parent: animation, curve: AppTheme.easingType),
        );
        return Center(
          child: FadeTransition(
            opacity: fade,
            child: ScaleTransition(
              scale: scale,
              // 毛玻璃：BackdropFilter 模糊背景 + 半透明表面色
              child: Material(
                type: MaterialType.transparency,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(AppTheme.radiusLG),
                  child: BackdropFilter(
                    filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                    child: Container(
                      decoration: BoxDecoration(
                        color: AppColors.surface.withOpacity(0.88),
                        borderRadius:
                            BorderRadius.circular(AppTheme.radiusLG),
                        border: Border.all(
                          color: AppColors.primary.withOpacity(0.45),
                        ),
                        boxShadow: const <BoxShadow>[
                          BoxShadow(
                            color: Colors.black26,
                            blurRadius: 24,
                            offset: Offset(0, 8),
                          ),
                        ],
                      ),
                      child:
                          _AccountMenu(
                            accountManager: widget.accountManager,
                            onToast: widget.onToast,
                          ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (
        BuildContext context,
        Animation<double> animation,
        Animation<double> secondary,
        Widget child,
      ) =>
          child,
    );

    if (openLogin == true && mounted) {
      await _openMsLoginDialog();
    }
  }

  /// 微软登录对话框（420 宽、居中、radius 16）。
  Future<void> _openMsLoginDialog() async {
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierLabel: '微软正版登录',
      barrierColor: Colors.transparent,
      transitionDuration: Duration.zero,
      pageBuilder: (
        BuildContext context,
        Animation<double> animation,
        Animation<double> secondary,
      ) {
        return Center(
          child: Material(
            type: MaterialType.transparency,
            child: _MsLoginDialog(accountManager: widget.accountManager),
          ),
        );
      },
      transitionBuilder: (
        BuildContext context,
        Animation<double> animation,
        Animation<double> secondary,
        Widget child,
      ) =>
          child,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.versionManager,
      builder: (BuildContext context, Widget? _) {
        final List<InstalledVersion> info = widget.versionManager.installedInfo;
        final bool hasVersions = info.isNotEmpty;
        InstalledVersion? current;
        for (final InstalledVersion version in info) {
          if (version.id == widget.versionManager.selectedVersionId) {
            current = version;
            break;
          }
        }

        return Stack(
          children: <Widget>[
            // ── 顶部栏：头像 + 版本下拉 + 齿轮 + 快捷文件夹（margins 24）──
            Positioned(
              top: AppTheme.spacingLG,
              left: AppTheme.spacingLG,
              right: AppTheme.spacingLG,
              child: _buildTopBar(info, current),
            ),
            // ── 中央：Logo + 标题 + 账号行 + 大启动按钮（垂直上移 20）──
            Positioned.fill(
              child: Center(
                child: Transform.translate(
                  offset: const Offset(0, -20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Image.asset(
                            'assets/images/acl_logo.png',
                            width: 96,
                            height: 96,
                            fit: BoxFit.contain,
                            filterQuality: FilterQuality.high,
                          ),
                          const SizedBox(height: AppTheme.spacingSM),
                          Text(
                            'Aurora Craft Launcher',
                            style: TextStyle(
                              fontSize: AppTheme.fontXXL,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: AppTheme.spacingSM),
                          Text(
                            '${widget.accountManager.playerName} · '
                            '${widget.accountManager.accountType == 'ms'
                                ? '微软正版'
                                : widget.accountManager.accountType ==
                                        'yggdrasil'
                                    ? '第三方皮肤站'
                                    : '离线模式'}',
                            style: TextStyle(
                              fontSize: AppTheme.fontSM,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppTheme.spacingLG),
                      // 开始游戏：版本号显示在按钮框内（淡色小字）
                      _LaunchButton(
                        hasVersions: hasVersions,
                        running: false,
                        versionLabel: current == null
                            ? '未选择版本'
                            : '目前版本：${current.name}',
                        onTap: () {
                          final String? id =
                              widget.versionManager.selectedVersionId;
                          if (id == null || id.isEmpty) {
                            widget.onToast('请先选择一个版本');
                          } else {
                            widget.onLaunch(id);
                          }
                        },
                      ),
                      // 版本管理 / 一键极速优化：与开始游戏同款主色按钮，纵向一列
                      const SizedBox(height: AppTheme.spacingSM),
                      SizedBox(
                        width: 320,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            _PrimaryMiniButton(
                              icon: 'box',
                              label: '版本管理',
                              tooltip: '打开版本管理页，选择或安装版本',
                              onTap: widget.onOpenVersions,
                            ),
                            const SizedBox(height: AppTheme.spacingXS),
                            _PrimaryMiniButton(
                              icon: 'wrench',
                              label: '一键极速优化',
                              tooltip:
                                  '自动下载性能优化 Mod 到当前版本（Fabric: Sodium/Lithium/Iris，Forge: Embeddium/FerriteCore/Oculus）',
                              onTap: widget.onOptimize,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildTopBar(
    List<InstalledVersion> info,
    InstalledVersion? current,
  ) {
    final String? currentId = widget.versionManager.selectedVersionId;
    final String accountLabel = widget.accountManager.accountType == 'ms'
        ? '微软正版'
        : widget.accountManager.accountType == 'yggdrasil'
            ? '第三方皮肤站'
            : '离线模式';
    return Row(
      children: <Widget>[
        // 账号卡片：64 头像 + 名字/类型（点击弹出账号管理小窗口）
        _AccountCard(
          avatarBytes: widget.accountManager.avatarBytes,
          playerName: widget.accountManager.playerName,
          accountLabel: accountLabel,
          onTap: _openAccountMenu,
        ),
        const SizedBox(width: AppTheme.spacingMD),
        // 版本选择区：下拉 + 齿轮整合进同一张卡片
        if (info.isNotEmpty && currentId != null)
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(AppTheme.radiusLG),
              border: Border.all(color: AppColors.cardHover),
              boxShadow: const <BoxShadow>[
                BoxShadow(
                  color: Colors.black12,
                  blurRadius: 10,
                  offset: Offset(0, 3),
                ),
              ],
            ),
            child: Row(
              children: <Widget>[
                _VersionComboBox(
                  versions: info,
                  selectedId: currentId,
                  onChanged: widget.versionManager.selectVersion,
                ),
                const SizedBox(width: 6),
                // 齿轮：当前版本专属设置
                _SquareButton(
                  size: 44,
                  radius: AppTheme.radiusMD,
                  icon: 'settings',
                  iconSize: 22,
                  iconColor: AppColors.primary,
                  pressedScale: 0.9,
                  tooltip: '进入当前版本的专属设置',
                  onTap: () =>
                      widget.onOpenVersionDetail(currentId, 'settings'),
                ),
              ],
            ),
          )
        else
          Text(
            '还没有安装任何版本',
            style: TextStyle(
              fontSize: AppTheme.fontMD,
              color: AppColors.textMuted,
            ),
          ),
        // 弹簧
        const Expanded(child: SizedBox()),
        // 快捷文件夹（40×40、radius 6）
        _QuickFolder(
          icon: 'folder',
          tooltip: '打开 .minecraft 目录',
          onTap: () => _openFolder(widget.versionManager.gameDir),
        ),
        _QuickFolder(
          icon: 'box',
          tooltip: '打开当前版本目录',
          onTap: () {
            final String? id = widget.versionManager.selectedVersionId;
            if (id == null || id.isEmpty) return;
            _openFolder(
              Directory(
                '${widget.versionManager.gameDir.path}/versions/$id',
              ),
            );
          },
        ),
        _QuickFolder(
          icon: 'log',
          tooltip: '打开日志目录',
          onTap: () => _openFolder(
            Directory('${widget.versionManager.gameDir.path}/logs'),
          ),
        ),
        _QuickFolder(
          icon: 'puzzle',
          tooltip: '管理当前版本的 Mod',
          onTap: () {
            final String? id = widget.versionManager.selectedVersionId;
            if (id == null) {
              widget.onToast('请先选择一个版本');
            } else {
              widget.onOpenVersionDetail(id, 'mods');
            }
          },
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────
// 以下组件均按 HomePage.qml 中的对应 Rectangle 逐项翻译
// ─────────────────────────────────────────────────────────────

/// 账号卡片：64×64 精致圆形头像（边框+阴影）+ 右侧名字/账号类型，
/// 点击弹出账号管理小窗口。按下 scale 0.92。
class _AccountCard extends StatefulWidget {
  const _AccountCard({
    required this.avatarBytes,
    required this.playerName,
    required this.accountLabel,
    required this.onTap,
  });

  final Uint8List? avatarBytes;
  final String playerName;
  final String accountLabel;
  final VoidCallback onTap;

  @override
  State<_AccountCard> createState() => _AccountCardState();
}

class _AccountCardState extends State<_AccountCard> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '打开账号管理：查看账号信息、切换或退出登录',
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
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.card,
                borderRadius: BorderRadius.circular(AppTheme.radiusLG),
                border: Border.all(
                  width: 1.5,
                  color: _hover ? AppColors.primary : AppColors.cardHover,
                ),
                boxShadow: const <BoxShadow>[
                  BoxShadow(
                    color: Colors.black12,
                    blurRadius: 10,
                    offset: Offset(0, 3),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  // 64×64 方形头像（圆角小、接近 MC 皮肤原味）
                  Container(
                    width: 64,
                    height: 64,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius:
                          BorderRadius.circular(AppTheme.radiusSM),
                      border: Border.all(
                        width: 2,
                        color:
                            _hover ? AppColors.primary : AppColors.cardHover,
                      ),
                    ),
                    child: _AccountFace(
                      avatarBytes: widget.avatarBytes,
                      size: 58,
                    ),
                  ),
                  const SizedBox(width: AppTheme.spacingSM),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        widget.playerName,
                        style: TextStyle(
                          fontSize: AppTheme.fontMD,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.accountLabel,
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
          ),
        ),
      ),
    );
  }
}

/// 账号头像脸：有本地头像画整张，否则画 default_skin 头部 8×8 区域。
/// [size] 为脸部显示边长（直径内径）。
class _AccountFace extends StatelessWidget {
  const _AccountFace({required this.avatarBytes, required this.size});

  final Uint8List? avatarBytes;
  final double size;

  @override
  Widget build(BuildContext context) {
    final Uint8List? bytes = avatarBytes;
    if (bytes != null && bytes.isNotEmpty) {
      return Image.memory(
        bytes,
        width: size,
        height: size,
        fit: BoxFit.fill,
        filterQuality: FilterQuality.none,
        gaplessPlayback: true,
      );
    }
    // 头部 8px 区域铺满 size：皮肤缩放 size/8，头起始 8px → 偏移 -size
    final double img = size * 8;
    return Stack(
      clipBehavior: Clip.hardEdge,
      children: <Widget>[
        Positioned(
          left: -size,
          top: -size,
          child: Image.asset(
            'assets/images/default_skin.png',
            width: img,
            height: img,
            fit: BoxFit.fill,
            filterQuality: FilterQuality.none,
          ),
        ),
      ],
    );
  }
}

/// 版本下拉：300×44、card 底、radius 10、1px cardHover 边框，
/// 文本 fontMD 粗体 textPrimary；非「原版」分类追加 " · 分类"。
class _VersionComboBox extends StatelessWidget {
  const _VersionComboBox({
    required this.versions,
    required this.selectedId,
    required this.onChanged,
  });

  final List<InstalledVersion> versions;
  final String selectedId;
  final ValueChanged<String> onChanged;

  String _label(InstalledVersion v) =>
      v.category == '原版' ? v.name : '${v.name} · ${v.category}';

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '选择要启动的已安装版本',
      child: Container(
        width: 280,
        height: 44,
        padding: const EdgeInsets.only(left: 12, right: 10),
        // 已在版本卡片内，自身不再画底色
        decoration: const BoxDecoration(),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            value: selectedId,
            isExpanded: true,
            isDense: true,
            icon: Transform.rotate(
              angle: -math.pi / 2, // QML ComboBox 的向下箭头
              child: AclIcon(
                name: 'back',
                size: 14,
                color: AppColors.textMuted,
              ),
            ),
            iconSize: 14,
            dropdownColor: AppColors.surface,
            borderRadius: BorderRadius.circular(AppTheme.radiusMD),
            focusColor: Colors.transparent,
            items: versions
                .map(
                  (InstalledVersion v) => DropdownMenuItem<String>(
                    value: v.id,
                    child: SizedBox(
                      height: 40,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          (v.favorite ? '★ ' : '') + v.name,
                          style: TextStyle(
                            fontSize: AppTheme.fontMD,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                    ),
                  ),
                )
                .toList(),
            selectedItemBuilder: (BuildContext context) => versions
                .map(
                  (InstalledVersion v) => Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      _label(v),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppTheme.fontMD,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                )
                .toList(),
            onChanged: (String? id) {
              if (id != null) onChanged(id);
            },
          ),
        ),
      ),
    );
  }
}

/// 44×44 方形按钮（齿轮）。按下 scale 0.9。
class _SquareButton extends StatefulWidget {
  const _SquareButton({
    required this.size,
    required this.radius,
    required this.icon,
    required this.iconSize,
    required this.iconColor,
    required this.pressedScale,
    required this.tooltip,
    required this.onTap,
  });

  final double size;
  final double radius;
  final String icon;
  final double iconSize;
  final Color iconColor;
  final double pressedScale;
  final String tooltip;
  final VoidCallback onTap;

  @override
  State<_SquareButton> createState() => _SquareButtonState();
}

class _SquareButtonState extends State<_SquareButton> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.tooltip,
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
            scale: _pressed ? widget.pressedScale : 1.0,
            child: AnimatedContainer(
              duration: AppTheme.animFast,
              width: widget.size,
              height: widget.size,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: _hover ? AppColors.cardHover : AppColors.card,
                borderRadius: BorderRadius.circular(widget.radius),
              ),
              child: AclIcon(
                name: widget.icon,
                size: widget.iconSize,
                color: widget.iconColor,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 快捷文件夹：40×40、radius 6，悬停 cardHover 底 + 主色图标。
class _QuickFolder extends StatefulWidget {
  const _QuickFolder({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final String icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  State<_QuickFolder> createState() => _QuickFolderState();
}

class _QuickFolderState extends State<_QuickFolder> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: AppTheme.animFast,
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _hover ? AppColors.cardHover : Colors.transparent,
              borderRadius: BorderRadius.circular(AppTheme.radiusSM),
            ),
            child: AclIcon(
              name: widget.icon,
              size: 20,
              color: _hover ? AppColors.primary : AppColors.textMuted,
            ),
          ),
        ),
      ),
    );
  }
}

/// 主页副按钮：与开始游戏同款主色实心样式，稍细（高 40）。
class _PrimaryMiniButton extends StatefulWidget {
  const _PrimaryMiniButton({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.onTap,
  });

  final String icon;
  final String label;
  final String tooltip;
  final VoidCallback onTap;

  @override
  State<_PrimaryMiniButton> createState() => _PrimaryMiniButtonState();
}

class _PrimaryMiniButtonState extends State<_PrimaryMiniButton> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final Color color = _pressed
        ? AppColors.primaryDark
        : (_hover ? AppColors.primaryLight : AppColors.primary);
    return Tooltip(
      message: widget.tooltip,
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
            scale: _pressed ? 0.96 : 1.0,
            child: AnimatedContainer(
              duration: AppTheme.animFast,
              height: 40,
              alignment: Alignment.center,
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
      ),
    );
  }
}

/// 大启动按钮：320×64、radius 16；
/// 不可用 cardHover，按下 primaryDark，悬停 primaryLight，默认 primary；
/// scale 按下 0.94、悬停 1.02，220ms OutBack。
class _LaunchButton extends StatefulWidget {
  const _LaunchButton({
    required this.hasVersions,
    required this.running,
    required this.versionLabel,
    required this.onTap,
  });

  final bool hasVersions;
  final bool running;
  final String versionLabel;
  final VoidCallback onTap;

  @override
  State<_LaunchButton> createState() => _LaunchButtonState();
}

class _LaunchButtonState extends State<_LaunchButton> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final bool canLaunch = widget.hasVersions && !widget.running;
    final Color color = !canLaunch
        ? AppColors.cardHover
        : (_pressed
            ? AppColors.primaryDark
            : (_hover ? AppColors.primaryLight : AppColors.primary));
    final Color foreground =
        canLaunch ? AppColors.textOnPrimary : AppColors.textMuted;

    final String text =
        widget.running ? '运行中…' : (widget.hasVersions ? '开始游戏' : '请先安装版本');

    return Tooltip(
      message: canLaunch ? '启动当前选中的版本' : '请先安装版本后再启动游戏',
      child: MouseRegion(
        cursor: canLaunch ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapCancel: () => setState(() => _pressed = false),
          onTapUp: (_) => setState(() => _pressed = false),
          onTap: canLaunch ? widget.onTap : null,
          child: AnimatedScale(
            duration: AppTheme.animNormal,
            curve: AppTheme.easingType,
            scale: _pressed ? 0.94 : (_hover ? 1.02 : 1.0),
            child: AnimatedContainer(
              duration: AppTheme.animFast,
              width: 320,
              height: 64,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(AppTheme.radiusLG),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      AclIcon(name: 'play', size: 22, color: foreground),
                      const SizedBox(width: AppTheme.spacingSM),
                      Text(
                        text,
                        style: TextStyle(
                          fontSize: AppTheme.fontLG,
                          fontWeight: FontWeight.w700,
                          color: foreground,
                        ),
                      ),
                    ],
                  ),
                  // 当前版本号：显示在按钮框内，淡色小字
                  if (widget.hasVersions) ...<Widget>[
                    const SizedBox(height: 2),
                    Text(
                      widget.versionLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppTheme.fontXS,
                        color: foreground.withValues(alpha: 0.65),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// M2：账号菜单 / 微软登录对话框（逐项翻译 HomePage.qml 的两个 Popup）
// ─────────────────────────────────────────────────────────────

/// 账号菜单：300 宽、surface 底、radius 10、1px cardHover 边框、padding 16。
class _AccountMenu extends StatefulWidget {
  const _AccountMenu({
    required this.accountManager,
    required this.onToast,
  });

  final AccountManager accountManager;
  final ValueChanged<String> onToast;

  @override
  State<_AccountMenu> createState() => _AccountMenuState();
}

class _AccountMenuState extends State<_AccountMenu> {
  late final TextEditingController _nameController = TextEditingController(
    text: widget.accountManager.accountType == 'offline'
        ? widget.accountManager.playerName
        : '',
  );

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _saveName() {
    final bool ok = widget.accountManager.setPlayerName(_nameController.text);
    if (ok) {
      Navigator.of(context).pop();
    } else {
      widget.onToast('玩家名不合法：仅限字母/数字/下划线，1-16 位');
    }
  }

  /// 打开第三方皮肤站登录对话框。
  Future<void> _openYggLoginDialog(BuildContext context) async {
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '第三方皮肤站登录',
      barrierColor: Colors.black54,
      pageBuilder: (
        BuildContext context,
        Animation<double> animation,
        Animation<double> secondary,
      ) {
        return Center(
          child: Material(
            type: MaterialType.transparency,
            child: _YggLoginDialog(accountManager: widget.accountManager),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.accountManager,
      builder: (BuildContext context, Widget? _) {
        final AccountManager account = widget.accountManager;
        final bool isMs = account.accountType == 'ms';
        final bool isYgg = account.accountType == 'yggdrasil';
        final bool loggedIn = isMs || isYgg;
        return Container(
          width: 320,
          padding: const EdgeInsets.all(AppTheme.spacingLG),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (loggedIn) ...<Widget>[
                // ── 已登录：特大头像 + 名字 + 状态标签 ──
                Center(
                  child: Container(
                    width: 96,
                    height: 96,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: AppColors.card,
                      borderRadius:
                          BorderRadius.circular(AppTheme.radiusSM),
                      border: Border.all(
                        width: 2,
                        color: AppColors.primary.withOpacity(0.6),
                      ),
                      boxShadow: <BoxShadow>[
                        BoxShadow(
                          color: AppColors.primary.withOpacity(0.25),
                          blurRadius: 16,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: _AccountFace(
                      avatarBytes: account.avatarBytes,
                      size: 90,
                    ),
                  ),
                ),
                const SizedBox(height: AppTheme.spacingMD),
                Center(
                  child: Text(
                    account.playerName,
                    style: TextStyle(
                      fontSize: AppTheme.fontXL,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(height: AppTheme.spacingSM),
                Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppTheme.spacingMD,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withOpacity(0.18),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: AppColors.primary.withOpacity(0.5),
                      ),
                    ),
                    child: Text(
                      isMs ? '微软正版' : '第三方皮肤站',
                      style: TextStyle(
                        fontSize: AppTheme.fontXS,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                ),
                if (account.msError.isNotEmpty) ...<Widget>[
                  const SizedBox(height: AppTheme.spacingSM),
                  Text(
                    account.msError,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: AppTheme.fontXS,
                      color: AppColors.warning,
                    ),
                  ),
                ],
                const SizedBox(height: AppTheme.spacingLG),
                Row(
                  children: <Widget>[
                    // 切换账号：青绿色线框
                    Expanded(
                      child: _PopupButton(
                        filled: false,
                        label: '切换账号',
                        onTap: () => Navigator.of(context).pop(true),
                      ),
                    ),
                    const SizedBox(width: AppTheme.spacingSM),
                    // 退出登录：主色填充
                    Expanded(
                      child: _PopupButton(
                        filled: true,
                        label: '退出登录',
                        onTap: () {
                          account.logoutMs();
                          _nameController.text = account.playerName;
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppTheme.spacingSM),
                Center(
                  child: Text(
                    '退出登录后可切换为离线模式',
                    style: TextStyle(
                      fontSize: AppTheme.fontXS,
                      color: AppColors.textMuted,
                    ),
                  ),
                ),
              ] else ...<Widget>[
                // ── 未登录（离线模式）：两个大登录入口 ──
                Center(
                  child: Text(
                    '账号',
                    style: TextStyle(
                      fontSize: AppTheme.fontLG,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(height: AppTheme.spacingXS),
                Center(
                  child: Text(
                    '当前为离线模式，可登录微软正版或直接改离线名',
                    style: TextStyle(
                      fontSize: AppTheme.fontXS,
                      color: AppColors.textMuted,
                    ),
                  ),
                ),
                if (account.msError.isNotEmpty) ...<Widget>[
                  const SizedBox(height: AppTheme.spacingSM),
                  Text(
                    account.msError,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: AppTheme.fontXS,
                      color: AppColors.warning,
                    ),
                  ),
                ],
                const SizedBox(height: AppTheme.spacingLG),
                // 微软正版登录：主色填充大按钮
                _PopupButton(
                  filled: true,
                  icon: 'user',
                  label: '微软正版登录',
                  onTap: () => Navigator.of(context).pop(true),
                ),
                const SizedBox(height: AppTheme.spacingMD),
                // 离线登录：先填名字，点大按钮即以该名字进入离线模式
                Row(
                  children: <Widget>[
                    _OfflineNameField(controller: _nameController),
                    const SizedBox(width: AppTheme.spacingXS),
                    _FlatButton(
                      width: 56,
                      height: 36,
                      radius: AppTheme.radiusSM,
                      tooltip: '保存离线模式玩家名',
                      onTap: _saveName,
                      child: Text(
                        '保存',
                        style: TextStyle(
                          fontSize: AppTheme.fontSM,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textOnPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppTheme.spacingSM),
                _PopupButton(
                  filled: true,
                  icon: 'folder',
                  label: '离线登录（使用上方玩家名）',
                  onTap: _saveName,
                ),
                const SizedBox(height: AppTheme.spacingMD),
                // 第三方皮肤站登录（LittleSkin 等 Yggdrasil 服务器）
                _PopupButton(
                  filled: false,
                  icon: 'user',
                  label: '第三方皮肤站登录',
                  onTap: () => _openYggLoginDialog(context),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// 弹窗按钮：主色填充 / 青绿色线框两种风格。
class _PopupButton extends StatefulWidget {
  const _PopupButton({
    required this.filled,
    required this.label,
    required this.onTap,
    this.icon,
  });

  final bool filled;
  final String label;
  final String? icon;
  final VoidCallback onTap;

  @override
  State<_PopupButton> createState() => _PopupButtonState();
}

class _PopupButtonState extends State<_PopupButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapCancel: () => setState(() => _pressed = false),
        onTapUp: (_) => setState(() => _pressed = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          duration: AppTheme.animNormal,
          curve: AppTheme.easingType,
          scale: _pressed ? 0.95 : 1.0,
          child: AnimatedContainer(
            duration: AppTheme.animFast,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: widget.filled ? AppColors.primary : Colors.transparent,
              borderRadius: BorderRadius.circular(AppTheme.radiusMD),
              border: widget.filled
                  ? null
                  : Border.all(
                      color: AppColors.primary,
                      width: 1.5,
                    ),
            ),
            child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    if (widget.icon != null) ...<Widget>[
                      AclIcon(
                        name: widget.icon!,
                        size: 16,
                        color: widget.filled
                            ? AppColors.textOnPrimary
                            : AppColors.primary,
                      ),
                      const SizedBox(width: AppTheme.spacingXS),
                    ],
                    Text(
                      widget.label,
                      style: TextStyle(
                        fontSize: AppTheme.fontSM,
                        fontWeight: FontWeight.w700,
                        color: widget.filled
                            ? AppColors.textOnPrimary
                            : AppColors.primary,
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

/// 第三方皮肤站登录对话框：Yggdrasil 账号密码认证。
class _YggLoginDialog extends StatefulWidget {
  const _YggLoginDialog({required this.accountManager});

  final AccountManager accountManager;

  @override
  State<_YggLoginDialog> createState() => _YggLoginDialogState();
}

class _YggLoginDialogState extends State<_YggLoginDialog> {
  // 预置国内常用皮肤站，也支持自定义 Yggdrasil API 根地址
  static const String _littleskin =
      'https://littleskin.cn/api/yggdrasil';

  final TextEditingController _rootCtrl =
      TextEditingController(text: _littleskin);
  final TextEditingController _userCtrl = TextEditingController();
  final TextEditingController _passCtrl = TextEditingController();
  bool _busy = false;

  AccountManager get _manager => widget.accountManager;

  @override
  void dispose() {
    _rootCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (_busy) return;
    final String root = _rootCtrl.text.trim();
    final String user = _userCtrl.text.trim();
    final String pass = _passCtrl.text;
    if (root.isEmpty || user.isEmpty || pass.isEmpty) {
      return;
    }
    setState(() => _busy = true);
    await _manager.loginYggdrasil(root, user, pass);
    if (!mounted) return;
    setState(() => _busy = false);
    if (_manager.accountType == 'yggdrasil') {
      Navigator.of(context).pop();
    }
  }

  Widget _field(TextEditingController ctrl,
      {bool obscure = false, String? hint}) {
    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: AppTheme.spacingSM),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(AppTheme.radiusSM),
        border: Border.all(color: AppColors.cardHover),
      ),
      child: TextField(
        controller: ctrl,
        obscureText: obscure,
        style: TextStyle(
          fontSize: AppTheme.fontSM,
          color: AppColors.textPrimary,
        ),
        cursorColor: AppColors.primary,
        decoration: InputDecoration(
          isDense: true,
          border: InputBorder.none,
          hintText: hint,
          hintStyle: TextStyle(
            fontSize: AppTheme.fontXS,
            color: AppColors.textMuted,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _manager,
      builder: (BuildContext context, Widget? _) {
        return Container(
          width: 380,
          padding: const EdgeInsets.all(AppTheme.spacingLG),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(AppTheme.radiusLG),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  AclIcon(name: 'user', size: 20, color: AppColors.primary),
                  const SizedBox(width: AppTheme.spacingSM),
                  Text(
                    '第三方皮肤站登录',
                    style: TextStyle(
                      fontSize: AppTheme.fontLG,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const Spacer(),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => Navigator.of(context).pop(),
                    child: AclIcon(
                        name: 'close', size: 18, color: AppColors.textMuted),
                  ),
                ],
              ),
              const SizedBox(height: AppTheme.spacingSM),
              Text(
                '支持 LittleSkin 等遵循 Yggdrasil 规范的皮肤站；'
                '登录后进游戏会自动显示皮肤站上的皮肤与披风。',
                style: TextStyle(
                  fontSize: AppTheme.fontXS,
                  color: AppColors.textMuted,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: AppTheme.spacingMD),
              _field(_rootCtrl, hint: 'Yggdrasil API 地址'),
              const SizedBox(height: AppTheme.spacingSM),
              _field(_userCtrl, hint: '邮箱或用户名'),
              const SizedBox(height: AppTheme.spacingSM),
              _field(_passCtrl, obscure: true, hint: '密码'),
              const SizedBox(height: AppTheme.spacingMD),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _login,
                child: Container(
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    borderRadius: BorderRadius.circular(AppTheme.radiusMD),
                  ),
                  child: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.textOnPrimary,
                          ),
                        )
                      : Text(
                          '登录',
                          style: TextStyle(
                            fontSize: AppTheme.fontMD,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textOnPrimary,
                          ),
                        ),
                ),
              ),
              if (_manager.msStatus.isNotEmpty) ...<Widget>[
                const SizedBox(height: AppTheme.spacingSM),
                Text(
                  _manager.msStatus,
                  style: TextStyle(
                    fontSize: AppTheme.fontXS,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
              if (_manager.msError.isNotEmpty) ...<Widget>[
                const SizedBox(height: AppTheme.spacingSM),
                Text(
                  _manager.msError,
                  style: TextStyle(
                    fontSize: AppTheme.fontXS,
                    color: AppColors.warning,
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// 离线玩家名输入框：200×36、card 底、radius 6；
/// 聚焦时 2px primary 边框，否则 1px cardHover（120ms 过渡）。
class _OfflineNameField extends StatefulWidget {
  const _OfflineNameField({required this.controller});

  final TextEditingController controller;

  @override
  State<_OfflineNameField> createState() => _OfflineNameFieldState();
}

class _OfflineNameFieldState extends State<_OfflineNameField> {
  final FocusNode _focusNode = FocusNode();
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChanged);
  }

  void _onFocusChanged() {
    if (_focused != _focusNode.hasFocus) {
      setState(() => _focused = _focusNode.hasFocus);
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChanged);
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '输入离线模式玩家名：字母/数字/下划线，1-16 位',
      child: AnimatedContainer(
        duration: AppTheme.animFast,
        width: 200,
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: AppTheme.spacingSM),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(AppTheme.radiusSM),
          border: Border.all(
            width: _focused ? 2 : 1,
            color: _focused ? AppColors.primary : AppColors.cardHover,
          ),
        ),
        child: TextField(
          controller: widget.controller,
          focusNode: _focusNode,
          maxLines: 1,
          style: TextStyle(
            fontSize: AppTheme.fontSM,
            color: AppColors.textPrimary,
          ),
          cursorColor: AppColors.primary,
          decoration: InputDecoration(
            isDense: true,
            border: InputBorder.none,
            contentPadding: EdgeInsets.zero,
            hintText: '字母/数字/下划线 1-16',
            hintStyle: TextStyle(
              fontSize: AppTheme.fontXS,
              color: AppColors.textMuted,
            ),
          ),
        ),
      ),
    );
  }
}

/// 微软登录对话框：420 宽、居中、surface 底、radius 16、padding 24。
class _MsLoginDialog extends StatefulWidget {
  const _MsLoginDialog({required this.accountManager});

  final AccountManager accountManager;

  @override
  State<_MsLoginDialog> createState() => _MsLoginDialogState();
}

class _MsLoginDialogState extends State<_MsLoginDialog> {
  bool _closed = false;

  AccountManager get _manager => widget.accountManager;

  @override
  void initState() {
    super.initState();
    _manager.addListener(_onAccountChanged);
  }

  @override
  void dispose() {
    _manager.removeListener(_onAccountChanged);
    super.dispose();
  }

  /// 登录成功后自动关闭（对应 QML 的 onAccountChanged）。
  void _onAccountChanged() {
    if (_closed) return;
    if (_manager.accountType == 'ms') {
      _closed = true;
      Navigator.of(context).pop();
      return;
    }
    if (mounted) setState(() {});
  }

  void _close() {
    if (_closed) return;
    _closed = true;
    _manager.cancelMsLogin();
    Navigator.of(context).pop();
  }

  /// QML closePolicy: CloseOnEscape —— 只关闭窗口，不主动取消登录。
  void _closeByEscape() {
    if (_closed) return;
    _closed = true;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final bool loggingIn = _manager.msStatus.isNotEmpty;
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): _closeByEscape,
      },
      child: Focus(
        autofocus: true,
        child: Container(
          width: 420,
          padding: const EdgeInsets.all(AppTheme.spacingLG),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(AppTheme.radiusLG),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  AclIcon(
                    name: 'user',
                    size: 20,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: AppTheme.spacingSM),
                  Text(
                    '微软正版登录',
                    style: TextStyle(
                      fontSize: AppTheme.fontLG,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const Spacer(),
                  Tooltip(
                    message: '取消登录并关闭此窗口',
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _close,
                        child: AclIcon(
                          name: 'close',
                          size: 18,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppTheme.spacingMD),
              Text(
                '点击“开始登录”后会自动打开系统浏览器，请在微软官方页面完成授权；成功后自动返回启动器。',
                style: TextStyle(
                  fontSize: AppTheme.fontXS,
                  color: AppColors.textMuted,
                ),
              ),
              if (loggingIn) ...<Widget>[
                const SizedBox(height: AppTheme.spacingMD),
                Text(
                  _manager.msStatus,
                  style: TextStyle(
                    fontSize: AppTheme.fontSM,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
              if (_manager.msError.isNotEmpty) ...<Widget>[
                const SizedBox(height: AppTheme.spacingMD),
                Text(
                  _manager.msError,
                  style: TextStyle(
                    fontSize: AppTheme.fontSM,
                    color: AppColors.warning,
                  ),
                ),
              ],
              const SizedBox(height: AppTheme.spacingMD),
              Row(
                children: <Widget>[
                  _FlatButton(
                    width: 150,
                    height: 40,
                    radius: AppTheme.radiusSM,
                    tooltip: loggingIn ? '取消本次微软登录' : '开始网页授权登录',
                    onTap: () {
                      if (loggingIn) {
                        _manager.cancelMsLogin();
                      } else {
                        _manager.startMsLogin();
                      }
                    },
                    child: Text(
                      loggingIn ? '取消登录' : '开始登录',
                      style: TextStyle(
                        fontSize: AppTheme.fontSM,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textOnPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 主色实心按钮（对应 QML 里一组 Behavior on color 的 Rectangle）：
/// 默认 primary、悬停 primaryLight、按下 primaryDark，120ms 过渡。
class _FlatButton extends StatefulWidget {
  const _FlatButton({
    required this.width,
    required this.height,
    required this.radius,
    required this.onTap,
    required this.child,
    this.tooltip,
  });

  final double width;
  final double height;
  final double radius;
  final VoidCallback onTap;
  final Widget child;
  final String? tooltip;

  @override
  State<_FlatButton> createState() => _FlatButtonState();
}

class _FlatButtonState extends State<_FlatButton> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final Widget button = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapCancel: () => setState(() => _pressed = false),
        onTapUp: (_) => setState(() => _pressed = false),
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: AppTheme.animFast,
          curve: Curves.easeInOut,
          width: widget.width,
          height: widget.height,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: _pressed
                ? AppColors.primaryDark
                : (_hover ? AppColors.primaryLight : AppColors.primary),
            borderRadius: BorderRadius.circular(widget.radius),
          ),
          child: widget.child,
        ),
      ),
    );

    final String? tooltip = widget.tooltip;
    return tooltip == null ? button : Tooltip(message: tooltip, child: button);
  }
}
