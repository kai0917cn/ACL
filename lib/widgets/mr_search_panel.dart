import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../core/download/download_center.dart';
import '../core/download/modrinth_repository.dart';
import '../core/download/zip_pack_importer.dart';
import '../core/minecraft/pack_fixer.dart';
import '../core/minecraft/version_manager.dart';
import '../core/platform/native_file_dialog.dart';
import '../theme/app_theme.dart';
import 'acl_icon.dart';
import 'mod_version_picker.dart';

/// Modrinth 搜索面板：对应 MrSearchPanel.qml。
/// 复用于 Mod / 整合包 / 资源包 / 光影包 四个标签，仅 [type] 不同。
class MrSearchPanel extends StatefulWidget {
  const MrSearchPanel({
    super.key,
    required this.center,
    required this.type,
    required this.onToast,
  });

  final DownloadCenter center;
  final String type;
  final ValueChanged<String> onToast;

  @override
  State<MrSearchPanel> createState() => _MrSearchPanelState();
}

class _MrSearchPanelState extends State<MrSearchPanel> {
  final TextEditingController _query = TextEditingController();
  String _gameVersion = ''; // 空 = 不限
  String _targetVersion = '';
  bool _searched = false;

  @override
  void initState() {
    super.initState();
    // 切换到该标签时自动拉一次热门结果
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _doSearch();
    });
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  String get _typeLabel {
    switch (widget.type) {
      case 'modpack':
        return '整合包';
      case 'resourcepack':
        return '资源包';
      case 'shader':
        return '光影包';
      default:
        return 'Mod';
    }
  }

  Future<void> _doSearch() {
    setState(() => _searched = true);
    return widget.center.search(_query.text, widget.type, _gameVersion);
  }

  /// 痛点 2：拖拽/导入任意深度的整合包 zip。
  /// （Flutter Windows 无插件收不了系统拖拽，用原生文件对话框接收，
  ///  核心逻辑与拖拽入口一致：拿到路径后走 ZipPackImporter。）
  Future<void> _importZipPack(DownloadCenter center) async {
    if (_targetVersion.isEmpty) {
      widget.onToast('请先选择「安装到」的底版本');
      return;
    }
    final String? path = await NativeFileDialog.pickFile(
      title: '选择整合包压缩包（.zip）',
      filterName: '整合包压缩包',
      extensions: <String>['zip'],
    );
    if (path == null || path.isEmpty) return;
    try {
      final String newId = await ZipPackImporter.import(
        mcDir: center.mcDir,
        manager: center.manager,
        zipPath: path,
        baseVersionId: _targetVersion,
      );
      widget.onToast('整合包已导入为新版本：$newId');
    } catch (error) {
      widget.onToast('导入失败：$error');
    }
  }

  /// 痛点 1：扫描 shaderpacks / resourcepacks 的套娃 zip 并修复。
  Future<void> _fixNestedPacks(DownloadCenter center) async {
    final List<File> nested = <File>[];
    for (final String name in <String>['shaderpacks', 'resourcepacks']) {
      nested.addAll(
        await PackFixer.scanNested(Directory(p.join(center.mcDir.path, name))),
      );
    }
    if (!mounted) return;
    if (nested.isEmpty) {
      widget.onToast('没有检测到套娃压缩包，全部正常');
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusLG),
        ),
        title: Text(
          '检测到 ${nested.length} 个错误嵌套的压缩包',
          style: TextStyle(
            fontSize: AppTheme.fontLG,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        content: SizedBox(
          width: 420,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: nested.length,
            itemBuilder: (BuildContext c, int i) => ListTile(
              dense: true,
              title: Text(
                p.basename(nested[i].path),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppTheme.fontSM,
                  color: AppColors.textPrimary,
                ),
              ),
              trailing: TextButton(
                onPressed: () async {
                  try {
                    final String dir = await PackFixer.fix(nested[i]);
                    widget.onToast('已修复：${p.basename(dir)}');
                  } catch (error) {
                    widget.onToast('修复失败：$error');
                  }
                },
                child: const Text('修复'),
              ),
            ),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  Future<void> _download(ModrinthProject project) async {
    if (_targetVersion.isEmpty) {
      widget.onToast('请先选择「安装到」的目标版本');
      return;
    }
    // 拉取该项目全部发布版本，弹窗让用户选（与下载游戏版本流程一致）
    final List<ModrinthVersion> versions =
        await widget.center.listProjectVersions(project.id);
    if (!mounted) return;
    if (versions.isEmpty) {
      widget.onToast('未找到 ${project.title} 的任何版本文件');
      return;
    }
    final ModrinthVersion? picked = await showModVersionPicker(
      context,
      project.title,
      versions,
    );
    if (picked == null || !mounted) return;
    await widget.center.downloadPicked(widget.type, _targetVersion, picked);
    if (!mounted) return;
    if (widget.center.error.isEmpty) {
      widget.onToast('已下载：${picked.name} → $_targetVersion');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.center,
      builder: (BuildContext context, Widget? _) {
        final DownloadCenter center = widget.center;
        final List<InstalledVersion> installed = center.installedVersions;
        // 修正目标版本下拉的有效性
        final Set<String> ids =
            installed.map((InstalledVersion v) => v.id).toSet();
        if (_targetVersion.isNotEmpty && !ids.contains(_targetVersion)) {
          _targetVersion = '';
        }
        if (_targetVersion.isEmpty && installed.isNotEmpty) {
          // 默认目标 = 主界面当前选中的版本（找不到才回退第一个）
          final String? pref = center.preferredVersionId;
          _targetVersion =
              (pref != null && ids.contains(pref)) ? pref : installed.first.id;
        }

        final List<String> baseVersions = <String>[];
        final Set<String> seen = <String>{};
        for (final InstalledVersion v in installed) {
          final String b = center.baseGameVersion(v.id);
          if (seen.add(b)) baseVersions.add(b);
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _buildFilterBar(center, baseVersions),
            const SizedBox(height: AppTheme.spacingSM),
            _buildTargetBar(installed),
            const SizedBox(height: AppTheme.spacingSM),
            Expanded(child: _buildResults(center)),
            const SizedBox(height: AppTheme.spacingXS),
            _buildStatusBar(center),
          ],
        );
      },
    );
  }

  // ── 顶部：搜索框 + 适配版本 + 搜索按钮（整合包多一个本地导入） ──
  Widget _buildFilterBar(DownloadCenter center, List<String> baseVersions) {
    return Row(
      children: <Widget>[
        Expanded(
          child: SizedBox(
            height: 40,
            child: TextField(
              controller: _query,
              enabled: !center.busy,
              onSubmitted: (_) => _doSearch(),
              style: TextStyle(
                fontSize: AppTheme.fontSM,
                color: AppColors.textPrimary,
              ),
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: AppColors.card,
                hintText: '搜索$_typeLabel，留空看热门',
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
                disabledBorder: _border(AppColors.cardHover),
              ),
            ),
          ),
        ),
        const SizedBox(width: AppTheme.spacingSM),
        _MiniDropdown(
          width: 150,
          value: _gameVersion,
          hint: '适配版本：不限',
          enabled: !center.busy,
          items: <_MiniItem>[
            _MiniItem(value: '', label: '不限'),
            for (final String v in baseVersions) _MiniItem(value: v, label: v),
          ],
          onChanged: (String v) => setState(() => _gameVersion = v),
        ),
        const SizedBox(width: AppTheme.spacingSM),
        if (widget.type == 'modpack') ...<Widget>[
          _PillButton(
            label: '导入本地 .mrpack',
            icon: 'folder',
            busy: false,
            onTap: center.busy ? null : center.importMrpackLocal,
          ),
          const SizedBox(width: AppTheme.spacingSM),
          _PillButton(
            label: '导入压缩包(.zip)',
            icon: 'plus',
            busy: false,
            onTap: center.busy ? null : () => _importZipPack(center),
          ),
          const SizedBox(width: AppTheme.spacingSM),
          _PillButton(
            label: '套娃检测修复',
            icon: 'wrench',
            busy: false,
            onTap: center.busy ? null : () => _fixNestedPacks(center),
          ),
          const SizedBox(width: AppTheme.spacingSM),
        ],
        _PillButton(
          label: '搜索',
          icon: 'search',
          busy: center.busy && center.busyKind == 'search',
          onTap: center.busy ? null : () => _doSearch(),
        ),
      ],
    );
  }

  Widget _buildTargetBar(List<InstalledVersion> installed) {
    return Row(
      children: <Widget>[
        Text(
          '安装到：',
          style: TextStyle(
            fontSize: AppTheme.fontXS,
            fontWeight: FontWeight.w600,
            color: AppColors.textMuted,
          ),
        ),
        const SizedBox(width: 6),
        _MiniDropdown(
          width: 220,
          value: _targetVersion,
          hint: '选择目标版本',
          enabled: true,
          items: <_MiniItem>[
            for (final InstalledVersion v in installed)
              _MiniItem(value: v.id, label: v.name),
          ],
          onChanged: (String v) => setState(() => _targetVersion = v),
        ),
        const Spacer(),
        if (_searched)
          Text(
            '共 ${widget.center.results.length} 个结果',
            style: TextStyle(
              fontSize: AppTheme.fontXS,
              color: AppColors.textMuted,
            ),
          ),
      ],
    );
  }

  Widget _buildResults(DownloadCenter center) {
    if (center.busy && center.busyKind == 'search') {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(
                valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),
              ),
            ),
            const SizedBox(height: AppTheme.spacingSM),
            Text(
              '正在搜索…',
              style: TextStyle(color: AppColors.textMuted),
            ),
          ],
        ),
      );
    }
    final List<ModrinthProject> results = center.results;
    if (results.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            AclIcon(
              name: 'box',
              size: 40,
              color: AppColors.textMuted,
            ),
            const SizedBox(height: AppTheme.spacingSM),
            Text(
              _searched ? '没有找到相关$_typeLabel' : '输入关键词开始搜索',
              style: TextStyle(color: AppColors.textMuted),
            ),
          ],
        ),
      );
    }
    return GridView.builder(
      padding: const EdgeInsets.only(bottom: AppTheme.spacingXS),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 320,
        mainAxisExtent: 168,
        crossAxisSpacing: AppTheme.spacingSM,
        mainAxisSpacing: AppTheme.spacingSM,
      ),
      itemCount: results.length,
      itemBuilder: (BuildContext context, int index) =>
          _ProjectCard(project: results[index], onDownload: _download),
    );
  }

  Widget _buildStatusBar(DownloadCenter center) {
    if (center.error.isNotEmpty) {
      return GestureDetector(
        onTap: center.clearError,
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: AppTheme.spacingMD),
          decoration: BoxDecoration(
            color: AppColors.warning.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(AppTheme.radiusSM),
          ),
          alignment: Alignment.centerLeft,
          child: Row(
            children: <Widget>[
              const AclIcon(
                name: 'warning',
                size: 16,
                color: AppColors.warning,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  center.error,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppTheme.fontXS,
                    color: AppColors.warning,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    final bool showProgress = center.busy && center.progressTotal > 0;
    return SizedBox(
      height: 28,
      child: Row(
        children: <Widget>[
          if (center.busy) ...<Widget>[
            SizedBox(
              width: 12,
              height: 12,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),
              ),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Text(
              center.status,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: AppTheme.fontXS,
                color: AppColors.textMuted,
              ),
            ),
          ),
          if (showProgress) ...<Widget>[
            const SizedBox(width: 12),
            SizedBox(
              width: 160,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppTheme.radiusSM),
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(
                    begin: 0,
                    end: (center.progressDone / center.progressTotal)
                        .clamp(0.0, 1.0),
                  ),
                  duration: AppTheme.animNormal,
                  curve: AppTheme.easingType,
                  builder: (BuildContext context, double value, Widget? _) {
                    return LinearProgressIndicator(
                      minHeight: 5,
                      value: value.clamp(0.0, 1.0),
                      backgroundColor: AppColors.cardHover,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        AppColors.primary,
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  OutlineInputBorder _border(Color color) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        borderSide: BorderSide(color: color),
      );
}

// ── 项目卡片 ─────────────────────────────
class _ProjectCard extends StatefulWidget {
  const _ProjectCard({required this.project, required this.onDownload});

  final ModrinthProject project;
  final Future<void> Function(ModrinthProject) onDownload;

  @override
  State<_ProjectCard> createState() => _ProjectCardState();
}

class _ProjectCardState extends State<_ProjectCard> {
  bool _hover = false;
  bool _pressed = false;
  bool _downloading = false;

  Future<void> _tap() async {
    if (_downloading) return;
    setState(() => _downloading = true);
    try {
      await widget.onDownload(widget.project);
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  String get _downloadsText {
    final int n = widget.project.downloads;
    if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(1)}M';
    if (n >= 1000) return '${(n / 1000).toStringAsFixed(1)}K';
    return '$n';
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedScale(
        scale: _pressed ? 0.98 : (_hover ? 1.01 : 1.0),
        duration: AppTheme.animNormal,
        curve: AppTheme.easingType,
        child: GestureDetector(
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          onTap: () {},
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
                      borderRadius: BorderRadius.circular(8),
                      child: SizedBox(
                        width: 48,
                        height: 48,
                        child: widget.project.iconUrl != null
                            ? Image.network(
                                widget.project.iconUrl!,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => _iconHolder(),
                                loadingBuilder: (BuildContext c, Widget child,
                                    ImageChunkEvent? p) {
                                  if (p == null) return child;
                                  return _iconHolder();
                                },
                              )
                            : _iconHolder(),
                      ),
                    ),
                    const SizedBox(width: AppTheme.spacingSM),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            widget.project.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: AppTheme.fontMD,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'by ${widget.project.author} · $_downloadsText 下载',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: AppTheme.fontXS,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppTheme.spacingSM),
                Expanded(
                  child: Text(
                    widget.project.description,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppTheme.fontXS,
                      height: 1.4,
                      color: AppColors.textMuted,
                    ),
                  ),
                ),
                const SizedBox(height: AppTheme.spacingSM),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        children: <Widget>[
                          for (final String cat
                              in widget.project.categories.take(3))
                            _Tag(text: cat),
                        ],
                      ),
                    ),
                    _PillButton(
                      label: _downloading ? '下载中' : '下载',
                      icon: 'download',
                      busy: _downloading,
                      onTap: _tap,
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

  Widget _iconHolder() => Container(
        color: AppColors.surface,
        alignment: Alignment.center,
        child: AclIcon(
          name: 'box',
          size: 22,
          color: AppColors.textMuted,
        ),
      );
}

class _Tag extends StatelessWidget {
  const _Tag({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(AppTheme.radiusSM),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: AppColors.primary,
        ),
      ),
    );
  }
}

// ── 通用小组件 ───────────────────────────
class _PillButton extends StatefulWidget {
  const _PillButton({
    required this.label,
    required this.icon,
    required this.busy,
    required this.onTap,
  });

  final String label;
  final String icon;
  final bool busy;
  final VoidCallback? onTap;

  @override
  State<_PillButton> createState() => _PillButtonState();
}

class _PillButtonState extends State<_PillButton> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final bool enabled = widget.onTap != null && !widget.busy;
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _pressed ? 0.94 : 1.0,
          duration: AppTheme.animNormal,
          curve: AppTheme.easingType,
          child: AnimatedContainer(
            duration: AppTheme.animFast,
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: !enabled
                  ? AppColors.cardHover
                  : (_pressed
                      ? AppColors.primaryDark
                      : (_hover ? AppColors.primaryLight : AppColors.primary)),
              borderRadius: BorderRadius.circular(AppTheme.radiusMD),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                widget.busy
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            AppColors.textOnPrimary,
                          ),
                        ),
                      )
                    : AclIcon(
                        name: widget.icon,
                        size: 16,
                        color: enabled
                            ? AppColors.textOnPrimary
                            : AppColors.textMuted,
                      ),
                const SizedBox(width: 6),
                Text(
                  widget.label,
                  style: TextStyle(
                    fontSize: AppTheme.fontXS,
                    fontWeight: FontWeight.w700,
                    color:
                        enabled ? AppColors.textOnPrimary : AppColors.textMuted,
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

class _MiniItem {
  _MiniItem({required this.value, required this.label});

  final String value;
  final String label;
}

class _MiniDropdown extends StatelessWidget {
  const _MiniDropdown({
    required this.width,
    required this.value,
    required this.hint,
    required this.items,
    required this.onChanged,
    required this.enabled,
  });

  final double width;
  final String value;
  final String hint;
  final List<_MiniItem> items;
  final ValueChanged<String> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final bool valid = items.any((_MiniItem e) => e.value == value);
    return SizedBox(
      width: width,
      height: 40,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: enabled ? AppColors.card : AppColors.cardHover,
          borderRadius: BorderRadius.circular(AppTheme.radiusMD),
          border: Border.all(color: AppColors.cardHover),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            value: valid ? value : null,
            isExpanded: true,
            isDense: true,
            hint: Text(
              hint,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: AppTheme.fontXS,
                color: AppColors.textMuted,
              ),
            ),
            icon: Icon(
              Icons.expand_more,
              size: 18,
              color: AppColors.textMuted,
            ),
            items: <DropdownMenuItem<String>>[
              for (final _MiniItem item in items)
                DropdownMenuItem<String>(
                  value: item.value,
                  child: Text(
                    item.label,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppTheme.fontXS,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
            ],
            onChanged: enabled
                ? (String? picked) {
                    if (picked != null) onChanged(picked);
                  }
                : null,
          ),
        ),
      ),
    );
  }
}
