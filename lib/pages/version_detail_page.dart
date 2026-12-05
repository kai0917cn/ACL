import 'dart:io';

import 'package:flutter/material.dart';

import '../core/minecraft/mod_manager.dart';
import '../core/minecraft/version_manager.dart';
import '../core/platform/platform_shell.dart';
import '../theme/app_theme.dart';
import '../widgets/acl_icon.dart';

/// 版本详情页：进入某个已安装版本进行管理。
/// 三个标签：概览（信息 + 打开目录）、Mod 管理、版本设置。
class VersionDetailPage extends StatefulWidget {
  const VersionDetailPage({
    super.key,
    required this.versionId,
    required this.manager,
    required this.onBack,
    required this.onToast,
    required this.onGoDownload,
    required this.onLaunch,
    this.initialTab = 'overview',
  });

  final String versionId;
  final VersionManager manager;
  final VoidCallback onBack;
  final ValueChanged<String> onToast;
  final VoidCallback onGoDownload;
  final ValueChanged<String> onLaunch;

  /// 进入时默认选中的标签：overview / mods / settings。
  final String initialTab;

  @override
  State<VersionDetailPage> createState() => _VersionDetailPageState();
}

class _VersionDetailPageState extends State<VersionDetailPage> {
  late String _tab; // overview / mods / settings
  bool _confirmDelete = false;
  bool _copyDialog = false;

  // Mod 管理
  late final ModManager _mods = ModManager(widget.manager.gameDir);
  List<ModItem> _modList = <ModItem>[];
  final TextEditingController _modSearch = TextEditingController();
  String _pendingModDelete = '';

  // 版本设置
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _iconCtrl = TextEditingController();
  final TextEditingController _maxMemCtrl = TextEditingController();
  final TextEditingController _minMemCtrl = TextEditingController();
  final TextEditingController _javaCtrl = TextEditingController();
  final TextEditingController _jvmCtrl = TextEditingController();
  final TextEditingController _gameCtrl = TextEditingController();
  String _category = '原版';
  bool _isolated = false;
  String? _activeCopyName;

  static final List<String> _categories = <String>[
    '原版',
    'Fabric',
    'Quilt',
    'Forge',
    'NeoForge',
    '整合包',
  ];

  static final List<String> _icons = <String>[
    'gamepad',
    'pickaxe',
    'box',
    'puzzle',
    'sun',
    'palette',
    'star',
    'image',
    'home',
    'wrench',
    'java',
    'memory',
    'user',
    'clock',
    'folder',
  ];

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab;
    _loadConfig();
    _refreshMods();
  }

  @override
  void dispose() {
    _modSearch.dispose();
    _nameCtrl.dispose();
    _iconCtrl.dispose();
    _maxMemCtrl.dispose();
    _minMemCtrl.dispose();
    _javaCtrl.dispose();
    _jvmCtrl.dispose();
    _gameCtrl.dispose();
    super.dispose();
  }

  void _loadConfig() {
    final Map<String, dynamic> cfg =
        widget.manager.versionConfig(widget.versionId);
    _nameCtrl.text = (cfg['name'] as String?) ?? '';
    _iconCtrl.text = (cfg['icon'] as String?) ?? '';
    _maxMemCtrl.text = (cfg['maxMemoryMb'] as int?)?.toString() ?? '';
    _minMemCtrl.text = (cfg['minMemoryMb'] as int?)?.toString() ?? '';
    _javaCtrl.text = (cfg['javaPath'] as String?) ?? '';
    _jvmCtrl.text = (cfg['jvmArgs'] as String?) ?? '';
    _gameCtrl.text = (cfg['gameArgs'] as String?) ?? '';
    _category = (cfg['category'] as String?) ?? '原版';
    _isolated = cfg['isolated'] == true;
  }

  void _refreshMods() {
    setState(() => _modList = _mods.listMods(widget.versionId));
  }

  InstalledVersion? get _info {
    for (final InstalledVersion v in widget.manager.installedInfo) {
      if (v.id == widget.versionId) return v;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.manager,
      builder: (BuildContext context, Widget? _) {
        final InstalledVersion? info = _info;
        // 版本被删除后回退到列表
        if (info == null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) widget.onBack();
          });
          return const SizedBox.shrink();
        }
        final String baseVersion =
            widget.manager.baseGameVersion(widget.versionId);
        return Stack(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.all(AppTheme.spacingLG),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _buildHeader(info),
                  const SizedBox(height: AppTheme.spacingSM),
                  _buildTabs(),
                  const SizedBox(height: AppTheme.spacingMD),
                  Expanded(child: _buildTabContent(info, baseVersion)),
                ],
              ),
            ),
            if (_confirmDelete) _buildDeleteDialog(),
            if (_copyDialog) _buildCopyDialog(),
            if (_pendingModDelete.isNotEmpty) _buildModDeleteDialog(),
          ],
        );
      },
    );
  }

  // ── 页头：返回 + 图标 + 名称 + 收藏 + 复制/删除 ──
  Widget _buildHeader(InstalledVersion info) {
    return Row(
      children: <Widget>[
        _BackButton(onTap: widget.onBack),
        const SizedBox(width: AppTheme.spacingSM),
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Container(
            width: 48,
            height: 48,
            color: AppColors.card,
            alignment: Alignment.center,
            child: AclIcon(
              name: info.icon.isNotEmpty ? info.icon : 'gamepad',
              size: 28,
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
                  fontSize: AppTheme.fontXL,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Row(
                children: <Widget>[
                  Text(
                    '${info.category} · 基于 ${widget.manager.baseGameVersion(widget.versionId)}',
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
          color: info.favorite ? AppColors.warning : AppColors.cardHover,
          hoverColor: AppColors.warning,
          tooltip: info.favorite ? '取消收藏' : '收藏该版本',
          onTap: () => widget.manager.toggleFavorite(widget.versionId),
        ),
        const SizedBox(width: 4),
        _GhostButton(
          label: '复制',
          icon: 'plus',
          onTap: () => setState(() {
            _activeCopyName = '${widget.versionId}-副本';
            _copyDialog = true;
          }),
        ),
        const SizedBox(width: 8),
        _GhostButton(
          label: '删除',
          icon: 'trash',
          danger: true,
          onTap: () => setState(() => _confirmDelete = true),
        ),
      ],
    );
  }

  static final List<List<String>> _tabs = <List<String>>[
    <String>['overview', '概览'],
    <String>['mods', 'Mod 管理'],
    <String>['settings', '版本设置'],
  ];

  Widget _buildTabs() {
    return _TabBar(
      tabs: _tabs,
      selected: _tab,
      onTap: (String key) => setState(() => _tab = key),
    );
  }

  Widget _buildTabContent(InstalledVersion info, String baseVersion) {
    final Widget content;
    switch (_tab) {
      case 'mods':
        content = _buildModsTab();
        break;
      case 'settings':
        content = _buildSettingsTab();
        break;
      case 'overview':
      default:
        content = _buildOverviewTab(info, baseVersion);
    }
    // 标签切换：旧内容淡出，新内容从下方 12px 淡入上移（iOS 风）
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      switchInCurve: AppTheme.easingType,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (Widget child, Animation<double> anim) {
        final Animation<double> fade = CurvedAnimation(
          parent: anim,
          curve: const Interval(0.0, 0.7, curve: Curves.easeOut),
        );
        final Animation<Offset> slide = Tween<Offset>(
          begin: const Offset(0, 12),
          end: Offset.zero,
        ).animate(CurvedAnimation(parent: anim, curve: AppTheme.easingType));
        return FadeTransition(
          opacity: fade,
          child: SlideTransition(position: slide, child: child),
        );
      },
      child: KeyedSubtree(
        key: ValueKey<String>(_tab),
        child: content,
      ),
    );
  }

  // ── 概览 ─────────────────────────────────
  Widget _buildOverviewTab(InstalledVersion info, String baseVersion) {
    final bool isolated =
        widget.manager.versionConfig(widget.versionId)['isolated'] == true;
    final int enabled = _modList.where((ModItem m) => m.enabled).length;
    final String mcDir = widget.manager.gameDir.path;
    return ListView(
      padding: const EdgeInsets.only(bottom: AppTheme.spacingLG),
      children: <Widget>[
        _InfoCard(rows: <_InfoRow>[
          _InfoRow('版本 ID', widget.versionId),
          _InfoRow('显示名', info.name.isNotEmpty ? info.name : widget.versionId),
          _InfoRow('分类', info.category),
          _InfoRow('底层 MC 版本', baseVersion),
          _InfoRow('版本隔离', isolated ? '已开启（独立 mods/存档）' : '未开启（共享根目录）'),
          _InfoRow('Mod', '$enabled 个已启用 / ${_modList.length} 个总计'),
        ]),
        const SizedBox(height: AppTheme.spacingMD),
        const _SectionTitle('快捷打开'),
        const SizedBox(height: AppTheme.spacingSM),
        Wrap(
          spacing: AppTheme.spacingSM,
          runSpacing: AppTheme.spacingSM,
          children: <Widget>[
            _FolderButton(
              label: '游戏目录 .minecraft',
              icon: 'folder',
              onTap: () => _open(mcDir),
            ),
            _FolderButton(
              label: '版本目录',
              icon: 'box',
              onTap: () =>
                  _open(widget.manager.versionDir(widget.versionId).path),
            ),
            _FolderButton(
              label: 'Mods 目录',
              icon: 'puzzle',
              onTap: () => _open(_mods.modsDir(widget.versionId).path),
            ),
            _FolderButton(
              label: '日志目录',
              icon: 'log',
              onTap: () => _open('$mcDir${Platform.pathSeparator}logs'),
            ),
          ],
        ),
        const SizedBox(height: AppTheme.spacingMD),
        Wrap(
          spacing: AppTheme.spacingSM,
          runSpacing: AppTheme.spacingSM,
          children: <Widget>[
            _PillButton(
              label: '启动游戏',
              icon: 'play',
              onTap: () => widget.onLaunch(widget.versionId),
            ),
            _PillButton(
              label: '管理 Mod',
              icon: 'puzzle',
              ghost: true,
              onTap: () => setState(() => _tab = 'mods'),
            ),
            _PillButton(
              label: '修改设置',
              icon: 'settings',
              ghost: true,
              onTap: () => setState(() => _tab = 'settings'),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _open(String path) async {
    final bool ok = await PlatformShell.openFolder(path);
    if (!ok && mounted) widget.onToast('目录不存在或无法打开');
  }

  // ── Mod 管理 ────────────────────────────
  Widget _buildModsTab() {
    final String q = _modSearch.text.toLowerCase();
    final List<ModItem> filtered = q.isEmpty
        ? _modList
        : _modList
            .where((ModItem m) => m.display.toLowerCase().contains(q))
            .toList();
    final int enabled = _modList.where((ModItem m) => m.enabled).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: SizedBox(
                height: 40,
                child: TextField(
                  controller: _modSearch,
                  onChanged: (_) => setState(() {}),
                  style: TextStyle(
                    fontSize: AppTheme.fontSM,
                    color: AppColors.textPrimary,
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    filled: true,
                    fillColor: AppColors.card,
                    hintText: '搜索 Mod…',
                    prefixIcon: Padding(
                      padding: const EdgeInsets.only(left: 10, right: 6),
                      child: AclIcon(
                        name: 'search',
                        size: 16,
                        color: AppColors.textMuted,
                      ),
                    ),
                    contentPadding: const EdgeInsets.symmetric(vertical: 11),
                    enabledBorder: _border(AppColors.cardHover),
                    focusedBorder: _border(AppColors.primary),
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppTheme.spacingSM),
            _GhostButton(
              label: '刷新',
              icon: 'refresh',
              onTap: _refreshMods,
            ),
            const SizedBox(width: 8),
            _GhostButton(
              label: '打开文件夹',
              icon: 'folder',
              onTap: () async {
                final bool ok = await _mods.openFolder(widget.versionId);
                if (!ok && mounted) widget.onToast('mods 目录不存在');
              },
            ),
          ],
        ),
        const SizedBox(height: AppTheme.spacingXS),
        Row(
          children: <Widget>[
            Text(
              '已启用 $enabled / 共 ${_modList.length}',
              style: TextStyle(
                fontSize: AppTheme.fontXS,
                color: AppColors.textMuted,
              ),
            ),
            const Spacer(),
            TextButton(
              onPressed: widget.onGoDownload,
              child: const Text('去下载更多 Mod →'),
            ),
          ],
        ),
        const SizedBox(height: AppTheme.spacingXS),
        Expanded(
          child: _modList.isEmpty
              ? _emptyMods()
              : filtered.isEmpty
                  ? Center(
                      child: Text(
                        '没有匹配的 Mod',
                        style: TextStyle(color: AppColors.textMuted),
                      ),
                    )
                  : ListView.separated(
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) =>
                          const SizedBox(height: AppTheme.spacingXS),
                      itemBuilder: (BuildContext context, int index) => _ModRow(
                        item: filtered[index],
                        onToggle: (bool v) async {
                          await _mods.setEnabled(
                            widget.versionId,
                            filtered[index].fileName,
                            v,
                          );
                          _refreshMods();
                        },
                        onDelete: () => setState(
                          () => _pendingModDelete = filtered[index].fileName,
                        ),
                      ),
                    ),
        ),
      ],
    );
  }

  Widget _emptyMods() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          AclIcon(name: 'puzzle', size: 48, color: AppColors.textMuted),
          const SizedBox(height: AppTheme.spacingSM),
          Text(
            '这个版本还没有 Mod',
            style: TextStyle(
              fontSize: AppTheme.fontMD,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: AppTheme.spacingXS),
          Text(
            '到「下载」页搜索并安装 Mod',
            style: TextStyle(
              fontSize: AppTheme.fontXS,
              color: AppColors.textMuted,
            ),
          ),
          const SizedBox(height: AppTheme.spacingMD),
          _PillButton(
            label: '去下载',
            icon: 'download',
            onTap: widget.onGoDownload,
          ),
        ],
      ),
    );
  }

  // ── 版本设置 ────────────────────────────
  Widget _buildSettingsTab() {
    return ListView(
      padding: const EdgeInsets.only(bottom: AppTheme.spacingLG),
      children: <Widget>[
        _Field(
          label: '显示名',
          child: _textField(_nameCtrl, '留空则使用版本 ID'),
        ),
        const SizedBox(height: AppTheme.spacingMD),
        _Field(
          label: '分类',
          child: _Dropdown(
            value: _category,
            items: _categories,
            onChanged: (String v) => setState(() => _category = v),
          ),
        ),
        const SizedBox(height: AppTheme.spacingMD),
        _Field(
          label: '图标',
          child: _Dropdown(
            value: _iconCtrl.text.isEmpty ? 'gamepad' : _iconCtrl.text,
            items: _icons,
            showIcon: true,
            onChanged: (String v) {
              _iconCtrl.text = v;
              setState(() {});
            },
          ),
        ),
        const SizedBox(height: AppTheme.spacingMD),
        _Field(
          label: '版本隔离',
          child: Row(
            children: <Widget>[
              Switch(
                value: _isolated,
                activeColor: AppColors.primary,
                onChanged: (bool v) => setState(() => _isolated = v),
              ),
              const SizedBox(width: AppTheme.spacingSM),
              Expanded(
                child: Text(
                  '开启后 mods / 存档 / 配置独立存放在 versions/<版本>/ 下',
                  style: TextStyle(
                    fontSize: AppTheme.fontXS,
                    color: AppColors.textMuted,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppTheme.spacingMD),
        Row(
          children: <Widget>[
            Expanded(
              child: _Field(
                label: '最大内存 (MB)',
                child: _textField(
                  _maxMemCtrl,
                  '0 = 使用全局默认',
                  numeric: true,
                ),
              ),
            ),
            const SizedBox(width: AppTheme.spacingMD),
            Expanded(
              child: _Field(
                label: '最小内存 (MB)',
                child: _textField(
                  _minMemCtrl,
                  '0 = 使用全局默认',
                  numeric: true,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppTheme.spacingMD),
        _Field(
          label: 'Java 路径',
          child: _textField(_javaCtrl, '留空则自动选择 Java'),
        ),
        const SizedBox(height: AppTheme.spacingMD),
        _Field(
          label: 'JVM 参数',
          child: _textField(_jvmCtrl, '例如 -XX:+UseG1GC'),
        ),
        const SizedBox(height: AppTheme.spacingMD),
        _Field(
          label: '游戏参数',
          child: _textField(_gameCtrl, '例如 --width 1280'),
        ),
        const SizedBox(height: AppTheme.spacingXL),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: <Widget>[
            _PillButton(
              label: '保存设置',
              icon: 'plus',
              onTap: _saveConfig,
            ),
          ],
        ),
      ],
    );
  }

  void _saveConfig() {
    widget.manager.saveVersionConfig(widget.versionId, <String, dynamic>{
      'name': _nameCtrl.text,
      'icon': _iconCtrl.text,
      'category': _category,
      'isolated': _isolated,
      'maxMemoryMb': int.tryParse(_maxMemCtrl.text) ?? 0,
      'minMemoryMb': int.tryParse(_minMemCtrl.text) ?? 0,
      'javaPath': _javaCtrl.text,
      'jvmArgs': _jvmCtrl.text,
      'gameArgs': _gameCtrl.text,
    });
    _refreshMods(); // 隔离开关可能改变 mods 目录
    widget.onToast('版本设置已保存');
  }

  // ── 弹窗 ─────────────────────────────────
  Widget _buildDeleteDialog() => _ConfirmDialog(
        icon: 'trash',
        iconColor: AppColors.warning,
        title: '确定删除版本 ${widget.versionId} ？',
        desc: '将删除 versions 下该版本文件夹（含设置与隔离 mods），可重新安装。',
        confirmLabel: '删除',
        danger: true,
        onConfirm: () {
          setState(() => _confirmDelete = false);
          widget.manager.deleteVersion(widget.versionId);
        },
        onCancel: () => setState(() => _confirmDelete = false),
      );

  Widget _buildModDeleteDialog() => _ConfirmDialog(
        icon: 'trash',
        iconColor: AppColors.warning,
        title: '删除 Mod $_pendingModDelete ？',
        desc: '将从 mods 目录删除该文件，无法恢复。',
        confirmLabel: '删除',
        danger: true,
        onConfirm: () async {
          final String name = _pendingModDelete;
          setState(() => _pendingModDelete = '');
          await _mods.remove(widget.versionId, name);
          _refreshMods();
        },
        onCancel: () => setState(() => _pendingModDelete = ''),
      );

  Widget _buildCopyDialog() {
    final TextEditingController nameCtrl = TextEditingController(
        text: _activeCopyName ?? '${widget.versionId}-副本');
    return Positioned.fill(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _copyDialog = false),
        child: Container(
          color: const Color(0x80000000),
          alignment: Alignment.center,
          child: GestureDetector(
            onTap: () {},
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
                  Center(
                    child: AclIcon(
                      name: 'plus',
                      size: 36,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(height: AppTheme.spacingMD),
                  Text(
                    '复制版本',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: AppTheme.fontMD,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: AppTheme.spacingSM),
                  TextField(
                    controller: nameCtrl,
                    autofocus: true,
                    decoration: InputDecoration(
                      hintText: '新版本名称',
                      filled: true,
                      fillColor: AppColors.card,
                      enabledBorder: _border(AppColors.cardHover),
                      focusedBorder: _border(AppColors.primary),
                    ),
                  ),
                  const SizedBox(height: AppTheme.spacingMD),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      _DialogBtn(
                        label: '取消',
                        onTap: () => setState(() => _copyDialog = false),
                      ),
                      const SizedBox(width: AppTheme.spacingMD),
                      _DialogBtn(
                        label: '复制',
                        primary: true,
                        onTap: () async {
                          final String newId = nameCtrl.text.trim();
                          setState(() => _copyDialog = false);
                          await widget.manager.duplicateVersion(
                            widget.versionId,
                            newId,
                          );
                          if (mounted) {
                            final String err = widget.manager.error;
                            widget.onToast(
                              err.isEmpty ? '已复制为 $newId' : err,
                            );
                          }
                        },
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

  OutlineInputBorder _border(Color color) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        borderSide: BorderSide(color: color),
      );
}

// ── 通用小组件 ────────────────────────────
class _BackButton extends StatefulWidget {
  const _BackButton({required this.onTap});

  final VoidCallback onTap;

  @override
  State<_BackButton> createState() => _BackButtonState();
}

class _BackButtonState extends State<_BackButton> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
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
          scale: _pressed ? 0.9 : 1.0,
          child: Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _hover ? AppColors.cardHover : AppColors.card,
              borderRadius: BorderRadius.circular(AppTheme.radiusMD),
            ),
            child: const AclIcon(
              name: 'back',
              size: 20,
              color: AppColors.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

class _TopTab extends StatefulWidget {
  const _TopTab({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_TopTab> createState() => _TopTabState();
}

class _TopTabState extends State<_TopTab> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final bool selected = widget.selected;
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
            height: 34,
            padding: const EdgeInsets.symmetric(
              horizontal: AppTheme.spacingLG / 2,
            ),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected
                  ? AppColors.primary
                  : (_hover ? AppColors.cardHover : AppColors.card),
              borderRadius: BorderRadius.circular(AppTheme.radiusMD),
            ),
            child: Text(
              widget.label,
              style: TextStyle(
                fontSize: AppTheme.fontSM,
                fontWeight: FontWeight.w700,
                color: selected ? AppColors.textOnPrimary : AppColors.textMuted,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 标签栏：胶囊选中态 + 底部圆角滑动指示器（指示器跟随选中项平滑滑动）。
class _TabBar extends StatefulWidget {
  const _TabBar({
    required this.tabs,
    required this.selected,
    required this.onTap,
  });

  /// 每项为 [key, label]。
  final List<List<String>> tabs;
  final String selected;
  final ValueChanged<String> onTap;

  @override
  State<_TabBar> createState() => _TabBarState();
}

class _TabBarState extends State<_TabBar> {
  final GlobalKey _barKey = GlobalKey();
  late final List<GlobalKey> _itemKeys = List<GlobalKey>.generate(
    widget.tabs.length,
    (_) => GlobalKey(),
  );
  double _indLeft = 0;
  double _indWidth = 0;

  @override
  void initState() {
    super.initState();
    _measure();
  }

  @override
  void didUpdateWidget(covariant _TabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected) _measure();
  }

  /// 测量选中标签相对整条栏的位置，驱动指示器滑动。
  void _measure() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final int idx =
          widget.tabs.indexWhere((List<String> t) => t[0] == widget.selected);
      if (idx < 0) return;
      final RenderObject? barObj = _barKey.currentContext?.findRenderObject();
      final RenderObject? itemObj =
          _itemKeys[idx].currentContext?.findRenderObject();
      if (barObj is! RenderBox || itemObj is! RenderBox) return;
      final Offset pos = itemObj.localToGlobal(Offset.zero, ancestor: barObj);
      setState(() {
        _indLeft = pos.dx;
        _indWidth = itemObj.size.width;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        Container(
          key: _barKey,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              for (int i = 0; i < widget.tabs.length; i++) ...<Widget>[
                _TopTab(
                  key: _itemKeys[i],
                  label: widget.tabs[i][1],
                  selected: widget.selected == widget.tabs[i][0],
                  onTap: () => widget.onTap(widget.tabs[i][0]),
                ),
                if (i != widget.tabs.length - 1)
                  const SizedBox(width: AppTheme.spacingXS),
              ],
            ],
          ),
        ),
        AnimatedPositioned(
          duration: const Duration(milliseconds: 280),
          curve: AppTheme.easingType,
          left: _indLeft,
          width: _indWidth,
          bottom: -2,
          child: Container(
            height: 3,
            decoration: BoxDecoration(
              color: AppColors.primary,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
      ],
    );
  }
}

class _IconAction extends StatefulWidget {
  const _IconAction({
    required this.icon,
    required this.color,
    required this.hoverColor,
    required this.tooltip,
    required this.onTap,
  });

  final String icon;
  final Color color;
  final Color hoverColor;
  final String tooltip;
  final VoidCallback onTap;

  @override
  State<_IconAction> createState() => _IconActionState();
}

class _IconActionState extends State<_IconAction> {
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
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: AclIcon(
              name: widget.icon,
              size: 20,
              color: _hover ? widget.hoverColor : widget.color,
            ),
          ),
        ),
      ),
    );
  }
}

class _GhostButton extends StatefulWidget {
  const _GhostButton({
    required this.label,
    required this.icon,
    required this.onTap,
    this.danger = false,
  });

  final String label;
  final String icon;
  final VoidCallback onTap;
  final bool danger;

  @override
  State<_GhostButton> createState() => _GhostButtonState();
}

class _GhostButtonState extends State<_GhostButton> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final Color fg = widget.danger
        ? (_hover ? const Color(0xFFB84343) : const Color(0xFFD95C5C))
        : (_hover ? AppColors.primaryDark : AppColors.primary);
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
          child: Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _hover ? AppColors.cardHover : AppColors.card,
              borderRadius: BorderRadius.circular(AppTheme.radiusMD),
              border: Border.all(
                color:
                    widget.danger ? const Color(0xFFD95C5C) : AppColors.primary,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                AclIcon(name: widget.icon, size: 15, color: fg),
                const SizedBox(width: 5),
                Text(
                  widget.label,
                  style: TextStyle(
                    fontSize: AppTheme.fontXS,
                    fontWeight: FontWeight.w700,
                    color: fg,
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
    this.ghost = false,
  });

  final String label;
  final String icon;
  final VoidCallback onTap;
  final bool ghost;

  @override
  State<_PillButton> createState() => _PillButtonState();
}

class _PillButtonState extends State<_PillButton> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final Color bg = widget.ghost
        ? (_hover ? AppColors.cardHover : AppColors.card)
        : (_pressed
            ? AppColors.primaryDark
            : (_hover ? AppColors.primaryLight : AppColors.primary));
    final Color fg = widget.ghost ? AppColors.primary : AppColors.textOnPrimary;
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
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(AppTheme.radiusMD),
              border:
                  widget.ghost ? Border.all(color: AppColors.primary) : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                AclIcon(name: widget.icon, size: 16, color: fg),
                const SizedBox(width: 6),
                Text(
                  widget.label,
                  style: TextStyle(
                    fontSize: AppTheme.fontSM,
                    fontWeight: FontWeight.w700,
                    color: fg,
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

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontSize: AppTheme.fontSM,
        fontWeight: FontWeight.w700,
        color: AppColors.textPrimary,
      ),
    );
  }
}

class _InfoRow {
  _InfoRow(this.label, this.value);

  final String label;
  final String value;
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.rows});

  final List<_InfoRow> rows;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppTheme.spacingMD),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
      ),
      child: Column(
        children: <Widget>[
          for (int i = 0; i < rows.length; i++) ...<Widget>[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: <Widget>[
                  SizedBox(
                    width: 110,
                    child: Text(
                      rows[i].label,
                      style: TextStyle(
                        fontSize: AppTheme.fontXS,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      rows[i].value,
                      style: TextStyle(
                        fontSize: AppTheme.fontSM,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (i != rows.length - 1)
              Divider(height: 1, color: AppColors.cardHover),
          ],
        ],
      ),
    );
  }
}

class _FolderButton extends StatefulWidget {
  const _FolderButton({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final String icon;
  final VoidCallback onTap;

  @override
  State<_FolderButton> createState() => _FolderButtonState();
}

class _FolderButtonState extends State<_FolderButton> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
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
          scale: _pressed ? 0.95 : 1.0,
          child: Container(
            width: 200,
            padding: const EdgeInsets.all(AppTheme.spacingMD),
            decoration: BoxDecoration(
              color: _hover ? AppColors.cardHover : AppColors.card,
              borderRadius: BorderRadius.circular(AppTheme.radiusMD),
              border: Border.all(color: AppColors.cardHover),
            ),
            child: Row(
              children: <Widget>[
                AclIcon(
                  name: widget.icon,
                  size: 22,
                  color: AppColors.primary,
                ),
                const SizedBox(width: AppTheme.spacingSM),
                Expanded(
                  child: Text(
                    widget.label,
                    style: TextStyle(
                      fontSize: AppTheme.fontXS,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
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

// ── Mod 行 ────────────────────────────────
class _ModRow extends StatefulWidget {
  const _ModRow({
    required this.item,
    required this.onToggle,
    required this.onDelete,
  });

  final ModItem item;
  final ValueChanged<bool> onToggle;
  final VoidCallback onDelete;

  @override
  State<_ModRow> createState() => _ModRowState();
}

class _ModRowState extends State<_ModRow> {
  bool _hover = false;

  String get _sizeText {
    final int kb = widget.item.sizeBytes ~/ 1024;
    if (kb >= 1024) return '${(kb / 1024).toStringAsFixed(1)} MB';
    return '$kb KB';
  }

  @override
  Widget build(BuildContext context) {
    final ModItem item = widget.item;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: AppTheme.animFast,
        padding: const EdgeInsets.symmetric(
          horizontal: AppTheme.spacingMD,
          vertical: 10,
        ),
        decoration: BoxDecoration(
          color: _hover ? AppColors.cardHover : AppColors.card,
          borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        ),
        child: Row(
          children: <Widget>[
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: item.enabled ? AppColors.primary : AppColors.textMuted,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: AppTheme.spacingSM),
            Expanded(
              child: Text(
                item.display,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppTheme.fontSM,
                  fontWeight: FontWeight.w600,
                  color: item.enabled
                      ? AppColors.textPrimary
                      : AppColors.textMuted,
                  decoration: item.enabled
                      ? TextDecoration.none
                      : TextDecoration.lineThrough,
                ),
              ),
            ),
            const SizedBox(width: AppTheme.spacingSM),
            Text(
              _sizeText,
              style: TextStyle(
                fontSize: AppTheme.fontXS,
                color: AppColors.textMuted,
              ),
            ),
            const SizedBox(width: AppTheme.spacingMD),
            _Switch(value: item.enabled, onChanged: widget.onToggle),
            const SizedBox(width: 4),
            _IconAction(
              icon: 'trash',
              color: AppColors.textMuted,
              hoverColor: AppColors.warning,
              tooltip: '删除该 Mod',
              onTap: widget.onDelete,
            ),
          ],
        ),
      ),
    );
  }
}

class _Switch extends StatefulWidget {
  const _Switch({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  State<_Switch> createState() => _SwitchState();
}

class _SwitchState extends State<_Switch> {
  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => widget.onChanged(!widget.value),
        child: AnimatedContainer(
          duration: AppTheme.animNormal,
          curve: AppTheme.easingType,
          width: 40,
          height: 22,
          padding: const EdgeInsets.all(2),
          alignment:
              widget.value ? Alignment.centerRight : Alignment.centerLeft,
          decoration: BoxDecoration(
            color: widget.value ? AppColors.primary : AppColors.cardHover,
            borderRadius: BorderRadius.circular(11),
          ),
          child: AnimatedContainer(
            duration: AppTheme.animNormal,
            curve: AppTheme.easingType,
            width: 18,
            height: 18,
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
            ),
          ),
        ),
      ),
    );
  }
}

// ── 设置表单 ──────────────────────────────
class _Field extends StatelessWidget {
  const _Field({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        SizedBox(
          width: 120,
          child: Text(
            label,
            style: TextStyle(
              fontSize: AppTheme.fontSM,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
        ),
        Expanded(child: child),
      ],
    );
  }
}

Widget _textField(
  TextEditingController ctrl,
  String hint, {
  bool numeric = false,
}) {
  return SizedBox(
    height: 40,
    child: TextField(
      controller: ctrl,
      keyboardType: numeric ? TextInputType.number : TextInputType.text,
      style: TextStyle(
        fontSize: AppTheme.fontSM,
        color: AppColors.textPrimary,
      ),
      decoration: InputDecoration(
        isDense: true,
        filled: true,
        fillColor: AppColors.card,
        hintText: hint,
        contentPadding: const EdgeInsets.symmetric(vertical: 11),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusMD),
          borderSide: BorderSide(color: AppColors.cardHover),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusMD),
          borderSide: BorderSide(color: AppColors.primary),
        ),
      ),
    ),
  );
}

class _Dropdown extends StatelessWidget {
  const _Dropdown({
    required this.value,
    required this.items,
    required this.onChanged,
    this.showIcon = false,
  });

  final String value;
  final List<String> items;
  final ValueChanged<String> onChanged;
  final bool showIcon;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 40,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(AppTheme.radiusMD),
          border: Border.all(color: AppColors.cardHover),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            value: items.contains(value) ? value : null,
            isExpanded: true,
            isDense: true,
            icon: Icon(
              Icons.expand_more,
              size: 18,
              color: AppColors.textMuted,
            ),
            items: <DropdownMenuItem<String>>[
              for (final String item in items)
                DropdownMenuItem<String>(
                  value: item,
                  child: Row(
                    children: <Widget>[
                      if (showIcon) ...<Widget>[
                        AclIcon(name: item, size: 15, color: AppColors.primary),
                        const SizedBox(width: 6),
                      ],
                      Text(
                        item,
                        style: TextStyle(
                          fontSize: AppTheme.fontXS,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
            onChanged: (String? picked) {
              if (picked != null) onChanged(picked);
            },
          ),
        ),
      ),
    );
  }
}

// ── 确认弹窗 ──────────────────────────────
class _ConfirmDialog extends StatelessWidget {
  const _ConfirmDialog({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.desc,
    required this.confirmLabel,
    required this.onConfirm,
    required this.onCancel,
    this.danger = false,
  });

  final String icon;
  final Color iconColor;
  final String title;
  final String desc;
  final String confirmLabel;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onCancel,
        child: Container(
          color: const Color(0x80000000),
          alignment: Alignment.center,
          child: GestureDetector(
            onTap: () {},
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
                  Center(
                    child: AclIcon(
                      name: icon,
                      size: 36,
                      color: iconColor,
                    ),
                  ),
                  const SizedBox(height: AppTheme.spacingMD),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: AppTheme.fontMD,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: AppTheme.spacingMD),
                  Text(
                    desc,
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
                      _DialogBtn(label: '取消', onTap: onCancel),
                      const SizedBox(width: AppTheme.spacingMD),
                      _DialogBtn(
                        label: confirmLabel,
                        primary: true,
                        danger: danger,
                        onTap: onConfirm,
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

class _DialogBtn extends StatefulWidget {
  const _DialogBtn({
    required this.label,
    required this.onTap,
    this.primary = false,
    this.danger = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool primary;
  final bool danger;

  @override
  State<_DialogBtn> createState() => _DialogBtnState();
}

class _DialogBtnState extends State<_DialogBtn> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final Color bg;
    final Color fg;
    if (widget.danger) {
      bg = _pressed
          ? const Color(0xFFB84343)
          : (_hover ? const Color(0xFFE47575) : const Color(0xFFD95C5C));
      fg = Colors.white;
    } else if (widget.primary) {
      bg = _pressed
          ? AppColors.primaryDark
          : (_hover ? AppColors.primaryLight : AppColors.primary);
      fg = AppColors.textOnPrimary;
    } else {
      bg = _hover ? AppColors.cardHover : AppColors.surface;
      fg = AppColors.textPrimary;
    }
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
              border: !widget.primary && !widget.danger
                  ? Border.all(color: AppColors.textMuted)
                  : null,
            ),
            child: Text(
              widget.label,
              style: TextStyle(
                fontSize: AppTheme.fontMD,
                fontWeight: widget.primary || widget.danger
                    ? FontWeight.w700
                    : FontWeight.w400,
                color: fg,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
