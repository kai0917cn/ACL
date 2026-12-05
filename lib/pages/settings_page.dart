import 'dart:io';

import 'package:flutter/material.dart';

import '../core/java/java_locator.dart';
import '../core/minecraft/version_manager.dart';
import '../core/platform/native_file_dialog.dart';
import '../core/platform/platform_shell.dart';
import '../core/storage/app_config.dart';
import '../theme/app_theme.dart';
import '../widgets/acl_icon.dart';

/// 全局设置：游戏目录 / 默认 Java / 内存 / 启动参数。
/// 这里改的是「全局默认值」，单个版本可在版本详情的「版本设置」里覆盖。
class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.manager,
    required this.onToast,
  });

  final VersionManager manager;
  final ValueChanged<String> onToast;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final TextEditingController _maxMem = TextEditingController();
  final TextEditingController _minMem = TextEditingController();
  final TextEditingController _jvm = TextEditingController();
  final TextEditingController _game = TextEditingController();

  String _selectedJava = '';
  Future<List<JavaRuntime>>? _javaFuture;

  @override
  void initState() {
    super.initState();
    final Map<String, dynamic> def = AppConfig.instance.launchDefaults();
    _maxMem.text = '${def['maxMemoryMb']}';
    _minMem.text = '${def['minMemoryMb']}';
    _jvm.text = '${def['jvmArgs']}';
    _game.text = '${def['gameArgs']}';
    _selectedJava = '${def['javaPath']}';
    _javaFuture = JavaLocator.discover();
  }

  @override
  void dispose() {
    _maxMem.dispose();
    _minMem.dispose();
    _jvm.dispose();
    _game.dispose();
    super.dispose();
  }

  void _saveAll() {
    AppConfig.instance.saveLaunchDefaults(<String, dynamic>{
      'javaPath': _selectedJava,
      'maxMemoryMb': int.tryParse(_maxMem.text) ?? 0,
      'minMemoryMb': int.tryParse(_minMem.text) ?? 0,
      'jvmArgs': _jvm.text,
      'gameArgs': _game.text,
    });
    widget.onToast('设置已保存');
  }

  Future<void> _pickGameDir() async {
    final String? path =
        await NativeFileDialog.pickFolder(title: '选择游戏根目录（.minecraft 所在目录）');
    if (path == null || path.isEmpty) return;
    widget.manager.setGameDir(Directory(path));
    if (mounted) setState(() {});
    widget.onToast('游戏目录已切换为 $path');
  }

  Future<void> _pickJavaExe() async {
    final String? path = await NativeFileDialog.pickFile(
      title: '选择 java.exe',
      filterName: 'Java 可执行文件',
      extensions: <String>['exe'],
    );
    if (path == null || path.isEmpty) return;
    _selectedJava = path;
    _saveAll();
  }

  void _useAutoJava() {
    _selectedJava = '';
    _saveAll();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(AppTheme.spacingLG),
      children: <Widget>[
        _section(
          'folder',
          '游戏目录',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(AppTheme.spacingSM),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(AppTheme.radiusSM),
                ),
                child: SelectableText(
                  widget.manager.gameDir.path,
                  style: TextStyle(
                    fontSize: AppTheme.fontSM,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(height: AppTheme.spacingSM),
              Row(
                children: <Widget>[
                  _actionButton('选择目录', _pickGameDir),
                  const SizedBox(width: AppTheme.spacingSM),
                  _actionButton(
                    '打开',
                    () async {
                      final bool ok = await PlatformShell.openFolder(
                        widget.manager.gameDir.path,
                      );
                      if (!ok && mounted) {
                        widget.onToast('目录不存在或无法打开');
                      }
                    },
                    ghost: true,
                  ),
                ],
              ),
              const SizedBox(height: AppTheme.spacingXS),
              Text(
                '切换后版本列表会立即重扫；启动时以此目录为准。',
                style: TextStyle(
                  fontSize: AppTheme.fontXS,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ),
        ),
        _section(
          'java',
          '默认 Java',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  _actionButton(
                    '重新扫描',
                    () => setState(
                      () => _javaFuture = JavaLocator.discover(refresh: true),
                    ),
                    ghost: true,
                  ),
                  const SizedBox(width: AppTheme.spacingSM),
                  _actionButton('手动选择 java.exe', _pickJavaExe, ghost: true),
                  const SizedBox(width: AppTheme.spacingSM),
                  _actionButton('自动选择', _useAutoJava, ghost: true),
                ],
              ),
              const SizedBox(height: AppTheme.spacingSM),
              FutureBuilder<List<JavaRuntime>>(
                future: _javaFuture,
                builder: (BuildContext context,
                    AsyncSnapshot<List<JavaRuntime>> snap) {
                  if (!snap.hasData) {
                    return Text(
                      '正在扫描本机 Java…',
                      style: TextStyle(color: AppColors.textMuted),
                    );
                  }
                  final List<JavaRuntime> list = snap.data!;
                  if (list.isEmpty) {
                    return Text(
                      '未检测到 Java，请点「手动选择 java.exe」',
                      style: TextStyle(color: AppColors.textMuted),
                    );
                  }
                  return Column(
                    children: <Widget>[
                      for (final JavaRuntime r in list) _javaTile(r),
                    ],
                  );
                },
              ),
              if (_selectedJava.isNotEmpty) ...<Widget>[
                const SizedBox(height: AppTheme.spacingSM),
                Text(
                  '当前：$_selectedJava',
                  style: TextStyle(
                    fontSize: AppTheme.fontXS,
                    color: AppColors.primary,
                  ),
                ),
              ],
            ],
          ),
        ),
        _section(
          'memory',
          '内存与启动参数（全局默认）',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: _numField(_maxMem, '最大内存 MB（0 = 不限制）'),
                  ),
                  const SizedBox(width: AppTheme.spacingMD),
                  Expanded(
                    child: _numField(_minMem, '最小内存 MB（0 = 不限制）'),
                  ),
                ],
              ),
              const SizedBox(height: AppTheme.spacingMD),
              _textField(_jvm, 'JVM 参数，例如 -XX:+UseG1GC', maxLines: 2),
              const SizedBox(height: AppTheme.spacingMD),
              _textField(_game, '游戏参数，例如 --width 1280 --height 720',
                  maxLines: 2),
              const SizedBox(height: AppTheme.spacingLG),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: <Widget>[_actionButton('保存设置', _saveAll)],
              ),
              const SizedBox(height: AppTheme.spacingXS),
              Text(
                '单个版本可在「版本详情 → 版本设置」里单独覆盖；留空或 0 表示用这里的全局默认。',
                style: TextStyle(
                  fontSize: AppTheme.fontXS,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _javaTile(JavaRuntime r) {
    final bool selected = r.path == _selectedJava;
    return GestureDetector(
      onTap: () {
        _selectedJava = r.path;
        _saveAll();
        setState(() {});
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: AppTheme.spacingXS),
        padding: const EdgeInsets.symmetric(
          horizontal: AppTheme.spacingSM,
          vertical: AppTheme.spacingSM,
        ),
        decoration: BoxDecoration(
          color: selected ? AppColors.cardHover : AppColors.surface,
          borderRadius: BorderRadius.circular(AppTheme.radiusSM),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.cardHover,
          ),
        ),
        child: Row(
          children: <Widget>[
            Container(
              width: 22,
              height: 22,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected ? AppColors.primary : Colors.transparent,
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.primary),
              ),
              child: selected
                  ? const AclIcon(
                      name: 'plus', size: 14, color: AppColors.textOnPrimary)
                  : null,
            ),
            const SizedBox(width: AppTheme.spacingSM),
            Expanded(
              child: Text(
                r.path,
                style: TextStyle(
                  fontSize: AppTheme.fontSM,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppTheme.spacingSM,
                vertical: 2,
              ),
              decoration: BoxDecoration(
                color: AppColors.primary,
                borderRadius: BorderRadius.circular(AppTheme.radiusSM),
              ),
              child: Text(
                'Java ${r.major}',
                style: TextStyle(
                  fontSize: AppTheme.fontXS,
                  color: AppColors.textOnPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _section(String icon, String title, Widget child) {
    return Container(
      margin: const EdgeInsets.only(bottom: AppTheme.spacingMD),
      padding: const EdgeInsets.all(AppTheme.spacingMD),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              AclIcon(name: icon, size: 18, color: AppColors.primary),
              const SizedBox(width: AppTheme.spacingSM),
              Text(
                title,
                style: TextStyle(
                  fontSize: AppTheme.fontLG,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTheme.spacingMD),
          child,
        ],
      ),
    );
  }

  Widget _numField(TextEditingController ctrl, String hint) {
    return TextField(
      controller: ctrl,
      keyboardType: TextInputType.number,
      decoration: _inputDecoration(hint),
    );
  }

  Widget _textField(TextEditingController ctrl, String hint,
      {int maxLines = 1}) {
    return TextField(
      controller: ctrl,
      maxLines: maxLines,
      decoration: _inputDecoration(hint),
    );
  }

  InputDecoration _inputDecoration(String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(
        fontSize: AppTheme.fontSM,
        color: AppColors.textMuted,
      ),
      filled: true,
      fillColor: AppColors.surface,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: AppTheme.spacingSM,
        vertical: 10,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusSM),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusSM),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusSM),
        borderSide: BorderSide(color: AppColors.primary),
      ),
    );
  }

  Widget _actionButton(String label, VoidCallback onTap, {bool ghost = false}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: AppTheme.spacingMD),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: ghost ? Colors.transparent : AppColors.primary,
          borderRadius: BorderRadius.circular(AppTheme.radiusMD),
          border: ghost ? Border.all(color: AppColors.primary) : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: AppTheme.fontSM,
            fontWeight: FontWeight.w600,
            color: ghost ? AppColors.primary : AppColors.textOnPrimary,
          ),
        ),
      ),
    );
  }
}
