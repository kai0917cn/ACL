import 'dart:io';

import 'package:flutter/material.dart';

import '../core/minecraft/version_manager.dart';
import '../core/minecraft/space_cleaner.dart' show SpaceCleaner, SpaceItem;
import '../core/minecraft/version_config.dart';
import '../theme/app_theme.dart';
import '../widgets/acl_icon.dart';

/// 存档转移页：把源版本 saves 下的全部世界复制到目标版本的 saves。
/// 存档目录跟随版本隔离配置：isolated=true 时存 versions/<id>/saves，
/// 否则存公共 .minecraft/saves。
class SaveManagerPage extends StatefulWidget {
  const SaveManagerPage({
    super.key,
    required this.manager,
    required this.onToast,
  });

  final VersionManager manager;
  final ValueChanged<String> onToast;

  @override
  State<SaveManagerPage> createState() => _SaveManagerPageState();
}

class _SaveManagerPageState extends State<SaveManagerPage> {
  String _source = '';
  String _target = '';
  bool _running = false;

  // ── 空间清理大师 ──
  List<SpaceItem> _space = <SpaceItem>[];
  bool _spaceLoading = true;

  @override
  void initState() {
    super.initState();
    final List<InstalledVersion> info = widget.manager.installedInfo;
    if (info.isNotEmpty) {
      _source = info.first.id;
      _target = info.length > 1 ? info[1].id : info.first.id;
    }
    _refreshSpace();
  }

  Future<void> _refreshSpace() async {
    setState(() => _spaceLoading = true);
    final List<SpaceItem> items = await Future<List<SpaceItem>>.delayed(
      Duration.zero,
      () => SpaceCleaner.report(widget.manager.gameDir),
    );
    if (mounted) {
      setState(() {
        _space = items;
        _spaceLoading = false;
      });
    }
  }

  void _cleanJunk() {
    final int freed = SpaceCleaner.cleanJunk(widget.manager.gameDir);
    widget.onToast('清理完成，释放 ${SpaceCleaner.fmt(freed)}');
    _refreshSpace();
  }

  /// 版本的存档目录（跟随隔离配置）。
  Directory _savesDir(String versionId) {
    final Directory mcDir = widget.manager.gameDir;
    final bool isolated = VersionConfig.load(mcDir, versionId)['isolated'] == true;
    if (isolated) {
      return Directory(
        '${mcDir.path}${Platform.pathSeparator}versions'
        '${Platform.pathSeparator}$versionId'
        '${Platform.pathSeparator}saves',
      );
    }
    return Directory('${mcDir.path}${Platform.pathSeparator}saves');
  }

  List<Directory> _worlds(Directory saves) {
    if (!saves.existsSync()) return <Directory>[];
    return saves
        .listSync(followLinks: false)
        .whereType<Directory>()
        .where((Directory d) =>
            File('${d.path}${Platform.pathSeparator}level.dat').existsSync())
        .toList();
  }

  /// 源比目标新 = 存档降级（老版本读新存档会炸方块数据）。
  bool get _isDowngrade {
    if (_source.isEmpty || _target.isEmpty) return false;
    final String src = widget.manager.baseGameVersion(_source);
    final String tgt = widget.manager.baseGameVersion(_target);
    if (src == tgt) return false;
    return VersionConfig.compareVersionDesc(src, tgt) > 0;
  }

  /// 同名世界冲突（目标已有），转移时会跳过。
  List<String> get _conflicts {
    final Set<String> exist = _worlds(_savesDir(_target))
        .map((Directory d) => d.path.split(Platform.pathSeparator).last)
        .toSet();
    return _worlds(_savesDir(_source))
        .map((Directory d) => d.path.split(Platform.pathSeparator).last)
        .where(exist.contains)
        .toList();
  }

  Future<void> _transfer() async {
    if (_source.isEmpty || _target.isEmpty || _source == _target) {
      widget.onToast('请先选择不同的源版本与目标版本');
      return;
    }
    final List<Directory> worlds = _worlds(_savesDir(_source));
    if (worlds.isEmpty) {
      widget.onToast('源版本下没有找到任何世界存档');
      return;
    }
    final bool? confirmed = await _confirmDialog(worlds.length);
    if (confirmed != true) return;

    setState(() => _running = true);
    int copied = 0;
    int skipped = 0;
    try {
      final Directory destSaves = _savesDir(_target);
      await destSaves.create(recursive: true);
      final Set<String> exist = _worlds(destSaves)
          .map((Directory d) => d.path.split(Platform.pathSeparator).last)
          .toSet();
      for (final Directory world in worlds) {
        final String name = world.path.split(Platform.pathSeparator).last;
        if (exist.contains(name)) {
          skipped++; // 防覆盖：目标已有同名世界，跳过
          continue;
        }
        await _copyDir(
          world,
          Directory('${destSaves.path}${Platform.pathSeparator}$name'),
        );
        copied++;
      }
      widget.onToast('转移完成：复制 $copied 个世界'
          '${skipped > 0 ? '，跳过 $skipped 个同名世界' : ''}');
    } catch (error) {
      widget.onToast('转移失败：$error');
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  /// 红色警告弹窗：降级检测 + 防覆盖提示。
  Future<bool?> _confirmDialog(int worldCount) {
    final List<String> conflicts = _conflicts;
    final bool downgrade = _isDowngrade;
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
                    '确认转移存档',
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
                '将把「$_source」下的 $worldCount 个世界复制到「$_target」',
                style: TextStyle(
                  fontSize: AppTheme.fontSM,
                  color: AppColors.textPrimary,
                ),
              ),
              if (downgrade) ...<Widget>[
                const SizedBox(height: AppTheme.spacingSM),
                Container(
                  padding: const EdgeInsets.all(AppTheme.spacingSM),
                  decoration: BoxDecoration(
                    color: AppColors.warning.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(AppTheme.radiusMD),
                    border: Border.all(color: AppColors.warning),
                  ),
                  child: Text(
                    '警告：目标版本（${widget.manager.baseGameVersion(_target)}）'
                    '低于源版本（${widget.manager.baseGameVersion(_source)}），'
                    '属于存档降级！老版本读取新存档可能导致方块丢失、数据损坏，请务必提前备份。',
                    style: TextStyle(
                      fontSize: AppTheme.fontXS,
                      fontWeight: FontWeight.w600,
                      color: AppColors.warning,
                    ),
                  ),
                ),
              ],
              if (conflicts.isNotEmpty) ...<Widget>[
                const SizedBox(height: AppTheme.spacingSM),
                Text(
                  '以下 ${conflicts.length} 个同名世界已存在于目标版本，将被跳过（不覆盖）：',
                  style: TextStyle(
                    fontSize: AppTheme.fontXS,
                    color: AppColors.textMuted,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  conflicts.take(6).join('、') +
                      (conflicts.length > 6 ? ' 等' : ''),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppTheme.fontXS,
                    color: AppColors.warning,
                  ),
                ),
              ],
              const SizedBox(height: AppTheme.spacingLG),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: <Widget>[
                  _DialogBtn(
                    label: '取消',
                    danger: false,
                    onTap: () => Navigator.of(ctx).pop(false),
                  ),
                  const SizedBox(width: AppTheme.spacingSM),
                  _DialogBtn(
                    label: downgrade ? '仍然转移' : '开始转移',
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

  Future<int> _copyDir(Directory src, Directory dst) async {
    int count = 0;
    await dst.create(recursive: true);
    await for (final FileSystemEntity e in src.list(followLinks: false)) {
      final String name = e.path.split(Platform.pathSeparator).last;
      final String destPath =
          '${dst.path}${Platform.pathSeparator}$name';
      if (e is Directory) {
        count += await _copyDir(e, Directory(destPath));
      } else if (e is File) {
        await File(destPath).parent.create(recursive: true);
        await e.copy(destPath);
        count++;
      }
    }
    return count;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.manager,
      builder: (BuildContext context, Widget? _) {
        final List<Directory> worlds = _source.isEmpty
            ? <Directory>[]
            : _worlds(_savesDir(_source));
        return SingleChildScrollView(
          padding: const EdgeInsets.all(AppTheme.spacingLG),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  AclIcon(name: 'clock', size: 28, color: AppColors.primary),
                  const SizedBox(width: AppTheme.spacingSM),
                  Text(
                    '存档管理',
                    style: TextStyle(
                      fontSize: AppTheme.fontXL,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(width: AppTheme.spacingSM),
                  Text(
                    '把一个版本的 Minecraft 世界转移到另一个版本',
                    style: TextStyle(
                      fontSize: AppTheme.fontXS,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppTheme.spacingLG),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(AppTheme.spacingLG),
                decoration: BoxDecoration(
                  color: AppColors.card,
                  borderRadius: BorderRadius.circular(AppTheme.radiusMD),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: _versionPicker(
                            label: '源版本（从哪转移）',
                            value: _source,
                            onChanged: (String v) =>
                                setState(() => _source = v),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: AppTheme.spacingSM),
                          child: AclIcon(
                            name: 'back',
                            size: 18,
                            color: AppColors.textMuted,
                          ),
                        ),
                        Expanded(
                          child: _versionPicker(
                            label: '目标版本（转到哪）',
                            value: _target,
                            onChanged: (String v) =>
                                setState(() => _target = v),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppTheme.spacingMD),
                    Text(
                      worlds.isEmpty
                          ? '源版本下没有找到世界存档'
                          : '检测到 ${worlds.length} 个世界：'
                              '${worlds.take(8).map((Directory d) => d.path.split(Platform.pathSeparator).last).join('、')}'
                              '${worlds.length > 8 ? ' 等' : ''}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppTheme.fontXS,
                        color: AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: AppTheme.spacingLG),
                    Center(child: _bigButton()),
                    const SizedBox(height: AppTheme.spacingXS),
                    Center(
                      child: Text(
                        '同名世界不会被覆盖 · 版本降级会弹出红色警告',
                        style: TextStyle(
                          fontSize: AppTheme.fontXS,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              // ── 空间清理大师 ──
              const SizedBox(height: AppTheme.spacingLG),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(AppTheme.spacingLG),
                decoration: BoxDecoration(
                  color: AppColors.card,
                  borderRadius: BorderRadius.circular(AppTheme.radiusMD),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        AclIcon(
                          name: 'trash',
                          size: 22,
                          color: AppColors.primary,
                        ),
                        const SizedBox(width: AppTheme.spacingSM),
                        Text(
                          '空间清理大师',
                          style: TextStyle(
                            fontSize: AppTheme.fontLG,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const Spacer(),
                        if (_spaceLoading)
                          const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        else
                          _DialogBtn(
                            label: '一键清理垃圾',
                            danger: false,
                            onTap: _cleanJunk,
                          ),
                      ],
                    ),
                    const SizedBox(height: AppTheme.spacingSM),
                    for (final SpaceItem item in _space)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                item.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: AppTheme.fontXS,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ),
                            Text(
                              SpaceCleaner.fmt(item.bytes),
                              style: TextStyle(
                                fontSize: AppTheme.fontXS,
                                color: item.label.contains('崩溃') ||
                                        item.label.contains('日志')
                                    ? AppColors.warning
                                    : AppColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: AppTheme.spacingXS),
                    Text(
                      '一键清理只删除日志与崩溃报告的内容（保留文件夹），存档绝不触碰',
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
        );
      },
    );
  }

  Widget _versionPicker({
    required String label,
    required String value,
    required ValueChanged<String> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          style: TextStyle(
            fontSize: AppTheme.fontXS,
            fontWeight: FontWeight.w600,
            color: AppColors.textMuted,
          ),
        ),
        const SizedBox(height: AppTheme.spacingXS),
        Container(
          height: 44,
          padding: const EdgeInsets.only(left: 12, right: 10),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(AppTheme.radiusMD),
            border: Border.all(color: AppColors.cardHover),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: value,
              isExpanded: true,
              isDense: true,
              dropdownColor: AppColors.surface,
              borderRadius: BorderRadius.circular(AppTheme.radiusMD),
              items: <DropdownMenuItem<String>>[
                for (final InstalledVersion v in widget.manager.installedInfo)
                  DropdownMenuItem<String>(
                    value: v.id,
                    child: Text(
                      v.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppTheme.fontSM,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
              ],
              onChanged: (String? id) {
                if (id != null) onChanged(id);
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _bigButton() {
    final bool enabled = !_running &&
        _source.isNotEmpty &&
        _target.isNotEmpty &&
        _source != _target;
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? _transfer : null,
        child: AnimatedContainer(
          duration: AppTheme.animFast,
          width: 320,
          height: 56,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: enabled ? AppColors.primary : AppColors.cardHover,
            borderRadius: BorderRadius.circular(AppTheme.radiusLG),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (_running)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      AppColors.textOnPrimary,
                    ),
                  ),
                )
              else
                const AclIcon(
                  name: 'clock',
                  size: 20,
                  color: AppColors.textOnPrimary,
                ),
              const SizedBox(width: AppTheme.spacingSM),
              Text(
                _running ? '正在转移…' : '一键转移存档',
                style: TextStyle(
                  fontSize: AppTheme.fontLG,
                  fontWeight: FontWeight.w700,
                  color: enabled
                      ? AppColors.textOnPrimary
                      : AppColors.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 警告弹窗按钮：danger=true 为红底。
class _DialogBtn extends StatelessWidget {
  const _DialogBtn({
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
              color:
                  danger ? Colors.white : AppColors.textMuted,
            ),
          ),
        ),
      ),
    );
  }
}
