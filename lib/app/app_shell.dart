import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../core/auth/account_manager.dart';
import '../core/minecraft/mod_dependency_checker.dart';
import '../core/minecraft/optimize_service.dart';
import '../pages/save_manager_page.dart';
import '../widgets/acl_icon.dart';
import '../core/download/download_center.dart';
import '../core/minecraft/launch/game_launcher.dart';
import '../core/minecraft/version_manager.dart';
import '../core/storage/app_config.dart';
import '../pages/download_page.dart';
import '../pages/help_page.dart';
import '../pages/home_page.dart';
import '../pages/personalize_page.dart';
import '../pages/settings_page.dart';
import '../pages/skin_page.dart';
import '../pages/version_detail_page.dart';
import '../pages/versions_page.dart';
import '../theme/app_theme.dart';
import '../widgets/app_sidebar.dart';

/// 逐行翻译 Main.qml 的主框架：
/// 背景 = Theme.background（主色），左侧固定 240 宽侧边栏，
/// 右侧内容区留 16 边距、radius 16、白色 surface 并裁剪，
/// 切页动画 = 淡入 120ms + 0.96→1 的 OutBack Q 弹（220ms），
/// 底部 Todo 轻提示 = 40 高、radius 10、#E61F3B38、1800ms 自动消失。
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  String _page = 'home';
  String? _versionDetailId;
  String _detailTab = 'overview';

  String _toast = '';
  Timer? _toastTimer;

  late final AccountManager _account;
  late final VersionManager _versions;
  late final DownloadCenter _downloads;
  late final GameLauncher _launcher;
  late final void Function() _fontListener;

  @override
  void initState() {
    super.initState();
    // 启动时恢复用户上次选的主题主色
    AppColors.setAccent(AppConfig.instance.accent);
    // 字体大小变化 → 本壳整体重建（页面 Text 直接读 AppTheme 字号 getter）
    _fontListener = () {
      if (mounted) setState(() {});
    };
    FontBus.add(_fontListener);
    _account = AccountManager();
    _account.onErrorToast = _notifyTodo;
    _account.addListener(_onAccountChanged);
    // 版本管理器：构造时扫描一次已安装版本（对齐 VersionManager.__init__）
    _versions = VersionManager();
    // 下载中心：共享 VersionManager（游戏目录 + 已安装版本列表）
    _downloads = DownloadCenter(_versions);
    // 游戏启动器：复用版本与账号信息
    _launcher = GameLauncher(_versions, _account);
    // 对应 Main.qml：Component.onCompleted → accountManager.refreshMsToken()
    unawaited(_account.refreshMsToken());
  }

  void _onAccountChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    FontBus.remove(_fontListener);
    _toastTimer?.cancel();
    _account.removeListener(_onAccountChanged);
    _account.dispose();
    _downloads.dispose();
    _versions.dispose();
    super.dispose();
  }

  /// 对应 Main.qml 的 notifyTodo：点了必有响应。
  void _notifyTodo([String message = '功能开发中，敬请期待']) {
    _toastTimer?.cancel();
    setState(() => _toast = message.isEmpty ? '功能开发中，敬请期待' : message);
    _toastTimer = Timer(const Duration(milliseconds: 1800), () {
      if (mounted) setState(() => _toast = '');
    });
  }

  /// 跳到下载页（版本列表/详情里的「去下载」入口共用）。
  void _goDownload() {
    setState(() {
      _versionDetailId = null;
      _page = 'download';
    });
  }

  /// 打开版本详情页，并指定初始标签（overview / mods / settings）。
  void _openDetail(String id, String tab) {
    setState(() {
      _versionDetailId = id;
      _detailTab = tab;
      _page = 'version-detail';
    });
  }

  /// 启动指定版本：先做 Mod 缺失前置检测，命中则弹红色警告，
  /// 玩家可选取消或强制启动；状态通过 toast 反馈。
  Future<void> _launchGame(String versionId) async {
    try {
      final ModScanResult result = await ModDependencyChecker.check(
        _versions.gameDir,
        versionId,
      );
      if (result.hasMissing && mounted) {
        final bool? force = await _showMissingDepsDialog(result);
        if (force != true) return;
      }
    } catch (_) {
      // 检测本身出错不拦启动
    }
    unawaited(_launcher.launch(versionId, onStatus: _notifyTodo));
  }

  /// 一键极速优化：自动下载三件套到当前版本 mods，完成弹窗提示。
  Future<void> _optimize() async {
    final String? id = _versions.selectedVersionId;
    if (id == null || id.isEmpty) {
      _notifyTodo('请先选择一个版本');
      return;
    }
    _notifyTodo('正在优化 $id，自动下载优化 Mod…');
    final OptimizeResult result;
    try {
      result = await OptimizeService.optimize(
        mcDir: _versions.gameDir,
        manager: _versions,
        versionId: id,
      );
    } catch (error) {
      _notifyTodo('优化失败：$error');
      return;
    }
    if (!mounted) return;
    final List<String> lines = <String>[
      if (result.downloaded.isNotEmpty)
        '已安装：${result.downloaded.join('、')}',
      if (result.failed.isNotEmpty)
        '下载失败：${result.failed.join('、')}（请检查网络或手动安装）',
      ...result.messages,
    ];
    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => Dialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusLG),
        ),
        child: Container(
          width: 460,
          padding: const EdgeInsets.all(AppTheme.spacingLG),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  AclIcon(
                    name: 'wrench',
                    size: 22,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: AppTheme.spacingSM),
                  Text(
                    '优化 Mod 已安装完毕',
                    style: TextStyle(
                      fontSize: AppTheme.fontLG,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppTheme.spacingMD),
              Text(
                lines.isEmpty
                    ? '没有可安装的优化 Mod'
                    : lines.join('\n'),
                style: TextStyle(
                  fontSize: AppTheme.fontSM,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: AppTheme.spacingSM),
              Text(
                '请启动游戏体验极速帧率！',
                style: TextStyle(
                  fontSize: AppTheme.fontSM,
                  fontWeight: FontWeight.w600,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(height: AppTheme.spacingMD),
              Align(
                alignment: Alignment.centerRight,
                child: _WarnBtn(
                  label: '好的',
                  danger: false,
                  onTap: () => Navigator.of(ctx).pop(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 缺失前置红色警告框：取消启动 / 强制启动。
  Future<bool?> _showMissingDepsDialog(ModScanResult result) {
    return showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => Dialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusLG),
        ),
        child: Container(
          width: 460,
          padding: const EdgeInsets.all(AppTheme.spacingLG),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const AclIcon(
                    name: 'warning',
                    size: 22,
                    color: AppColors.warning,
                  ),
                  const SizedBox(width: AppTheme.spacingSM),
                  Text(
                    '检测到 Mod 缺失前置！',
                    style: TextStyle(
                      fontSize: AppTheme.fontLG,
                      fontWeight: FontWeight.w700,
                      color: AppColors.warning,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppTheme.spacingMD),
              Text(
                '缺少的前置 Mod ID 为：${result.missingIds.join('、')}。'
                '直接启动很可能崩溃退出。',
                style: TextStyle(
                  fontSize: AppTheme.fontSM,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: AppTheme.spacingLG),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: <Widget>[
                  _WarnBtn(
                    label: '取消启动',
                    danger: false,
                    onTap: () => Navigator.of(ctx).pop(false),
                  ),
                  const SizedBox(width: AppTheme.spacingSM),
                  _WarnBtn(
                    label: '强制启动',
                    danger: true,
                    onTap: () => Navigator.of(ctx).pop(true),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPage() {
    switch (_page) {
      case 'home':
        return HomePage(
          onToast: _notifyTodo,
          accountManager: _account,
          versionManager: _versions,
          onLaunch: _launchGame,
          onOpenVersionDetail: _openDetail,
          onOpenVersions: () => setState(() => _page = 'versions'),
          onOptimize: _optimize,
        );
      case 'versions':
        return VersionsPage(
          manager: _versions,
          onToast: _notifyTodo,
          onManageVersion: (String id) => setState(() {
            _versionDetailId = id;
            _detailTab = 'overview';
            _page = 'version-detail';
          }),
          onGoDownload: _goDownload,
          onLaunch: _launchGame,
        );
      case 'version-detail':
        final String? id = _versionDetailId;
        if (id == null) {
          return VersionsPage(
            manager: _versions,
            onToast: _notifyTodo,
            onManageVersion: (String v) => setState(() {
              _versionDetailId = v;
              _detailTab = 'overview';
              _page = 'version-detail';
            }),
            onGoDownload: _goDownload,
            onLaunch: _launchGame,
          );
        }
        return VersionDetailPage(
          versionId: id,
          manager: _versions,
          onBack: () => setState(() {
            _versionDetailId = null;
            _page = 'versions';
          }),
          onToast: _notifyTodo,
          onGoDownload: _goDownload,
          onLaunch: _launchGame,
          initialTab: _detailTab,
        );
      case 'download':
        return DownloadPage(
          manager: _versions,
          center: _downloads,
          onToast: _notifyTodo,
        );
      case 'skin':
        return Skin3DViewer(
          onToast: _notifyTodo,
          accountSkinBytes: _account.skinBytes,
        );
      case 'saves':
        return SaveManagerPage(
          manager: _versions,
          onToast: _notifyTodo,
        );
      case 'settings':
        return SettingsPage(
          manager: _versions,
          onToast: _notifyTodo,
        );
      case 'personalize':
        return PersonalizePage(
          onChanged: () => setState(() {}),
        );
      case 'help':
        return HelpPage(
          onToast: _notifyTodo,
        );
      default:
        return const SizedBox.shrink();
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppConfig cfg = AppConfig.instance;
    // 背景色：自定义优先，否则跟随主色
    Color bgColor = AppColors.background;
    final String bgHex = cfg.backgroundColor;
    if (bgHex.isNotEmpty) {
      final String v = bgHex.startsWith('#') ? bgHex.substring(1) : bgHex;
      if (v.length == 6) {
        final int? n = int.tryParse(v, radix: 16);
        if (n != null) bgColor = Color(0xFF000000 | n);
      }
    }
    final String bgImage = cfg.bgImage;
    final double mask = cfg.maskOpacity;
    final bool hasImage = bgImage.isNotEmpty;

    return Container(
      color: bgColor,
      child: Stack(
        children: <Widget>[
          // 背景图（铺满）
          if (hasImage)
            Positioned.fill(
              child: Image.file(
                File(bgImage),
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
          // 背景遮罩（黑色半透明，保证文字可读）
          if (mask > 0)
            Positioned.fill(
              child: Container(
                color: Colors.black.withValues(alpha: mask),
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              AppSidebar(
                currentPage: _page,
                onSelect: (String key) => setState(() => _page = key),
                playerName: _account.playerName,
                sidebarColor:
                    hasImage ? AppColors.sidebar.withValues(alpha: 0.94) : null,
              ),
              // contentArea：anchors.margins = 16、radius 16、Theme.surface、clip
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(AppTheme.spacingMD),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(AppTheme.radiusLG),
                    child: Container(
                      // 有背景图时内容区半透明，让背景透出来
                      color: hasImage
                          ? AppColors.surface.withValues(alpha: 0.88)
                          : AppColors.surface,
                      child: AnimatedSwitcher(
                        duration: AppTheme.animNormal,
                        switchInCurve: Curves.linear,
                        switchOutCurve: Curves.linear,
                        transitionBuilder:
                            (Widget child, Animation<double> animation) {
                          // 淡入 120ms（总时长 220ms 的 0~55%）
                          final Animation<double> fade = CurvedAnimation(
                            parent: animation,
                            curve: const Interval(0.0, 0.55,
                                curve: Curves.easeOut),
                          );
                          // 0.96 → 1 的 OutBack 回弹（220ms）
                          final Animation<double> scale = Tween<double>(
                            begin: 0.96,
                            end: 1.0,
                          ).animate(CurvedAnimation(
                            parent: animation,
                            curve: AppTheme.easingType,
                          ));
                          return FadeTransition(
                            opacity: fade,
                            child: ScaleTransition(scale: scale, child: child),
                          );
                        },
                        child: KeyedSubtree(
                          key: ValueKey<String>(_page),
                          // 短页面（皮肤/存档）内容不满一屏时顶对齐：
                          // AnimatedSwitcher 默认 center，会把整页压到中间偏下
                          child: Align(
                            alignment: Alignment.topLeft,
                            child: _buildPage(),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          // todoToast：底部居中、40 高、radius 10、宽 = 文本 + 32
          Positioned(
            left: 0,
            right: 0,
            bottom: AppTheme.spacingLG,
            child: IgnorePointer(
              child: Center(
                child: AnimatedOpacity(
                  duration: AppTheme.animFast,
                  opacity: _toast.isEmpty ? 0 : 1,
                  child: Container(
                    height: 40,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppTheme.spacingMD,
                    ),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppColors.toast,
                      borderRadius: BorderRadius.circular(AppTheme.radiusMD),
                    ),
                    child: Text(
                      _toast,
                      style: TextStyle(
                        fontSize: AppTheme.fontSM,
                        color: AppColors.textOnPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 缺失前置警告弹窗按钮：danger=true 为红底。
class _WarnBtn extends StatelessWidget {
  const _WarnBtn({
    required this.label,
    required this.danger,
    required this.onTap,
  });

  final String label;
  final bool danger;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: danger ? AppColors.warning : AppColors.cardHover,
            borderRadius: BorderRadius.circular(AppTheme.radiusMD),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: AppTheme.fontSM,
              fontWeight: FontWeight.w700,
              color: danger ? Colors.white : AppColors.textMuted,
            ),
          ),
        ),
      ),
    );
  }
}
