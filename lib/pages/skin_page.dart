import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/platform/native_file_dialog.dart';
import '../core/platform/platform_paths.dart';
import '../theme/app_theme.dart';
import '../widgets/acl_icon.dart';
import '../widgets/skin_avatar.dart';

/// 皮肤页：四视角 2D 预览（正面/背面/左侧/右侧）。
/// 上传的皮肤持久化到 %APPDATA%/ACL/skin.png，切页/重启后不丢。
class Skin3DViewer extends StatefulWidget {
  const Skin3DViewer({
    super.key,
    required this.onToast,
    this.initialSkinFile,
    this.accountSkinBytes,
  });

  final ValueChanged<String> onToast;

  /// 默认皮肤占位图（本地 png 路径）。
  final String? initialSkinFile;

  /// 登录账号自动下载的皮肤（登录成功后实时传入）。
  final Uint8List? accountSkinBytes;

  @override
  State<Skin3DViewer> createState() => _Skin3DViewerState();
}

class _Skin3DViewerState extends State<Skin3DViewer> {
  Uint8List? _skinBytes;

  /// 上传皮肤的持久化路径：%APPDATA%/ACL/skin.png
  File get _savedSkin =>
      File('${PlatformPaths.configDir.path}/skin.png');

  @override
  void initState() {
    super.initState();
    _loadDefault();
  }

  @override
  void didUpdateWidget(covariant Skin3DViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 账号皮肤下载完成（或换账号）后自动刷新显示
    if (!identical(oldWidget.accountSkinBytes, widget.accountSkinBytes)) {
      _loadDefault();
    }
  }

  Future<void> _loadDefault() async {
    // 优先级：已上传的皮肤 > 登录账号皮肤 > 占位路径 > 内置默认皮肤
    if (_savedSkin.existsSync()) {
      _skinBytes = await _savedSkin.readAsBytes();
    } else if (widget.accountSkinBytes != null &&
        widget.accountSkinBytes!.isNotEmpty) {
      _skinBytes = widget.accountSkinBytes;
    } else if (widget.initialSkinFile != null &&
        File(widget.initialSkinFile!).existsSync()) {
      _skinBytes = await File(widget.initialSkinFile!).readAsBytes();
    } else {
      final ByteData d = await rootBundle.load('assets/default_skin.png');
      _skinBytes = d.buffer.asUint8List();
    }
    if (mounted) setState(() {});
  }

  Future<void> _pickSkin() async {
    final String? path = await NativeFileDialog.pickFile(
      title: '选择皮肤 PNG',
      filterName: '皮肤图片',
      extensions: <String>['png'],
    );
    if (path == null || path.isEmpty) return;
    final Uint8List bytes = await File(path).readAsBytes();
    // 持久化，切页/重启后仍生效
    try {
      await _savedSkin.parent.create(recursive: true);
      await _savedSkin.writeAsBytes(bytes, flush: true);
    } catch (_) {}
    setState(() => _skinBytes = bytes);
    widget.onToast('皮肤已保存');
  }

  @override
  Widget build(BuildContext context) {
    // 与其他页面的 ListView padding(all: 24) 对齐（标题齐平）
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppTheme.spacingLG),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              AclIcon(name: 'image', size: 28, color: AppColors.primary),
              const SizedBox(width: AppTheme.spacingSM),
              Text(
                '皮肤',
                style: TextStyle(
                  fontSize: AppTheme.fontXL,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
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
                Center(
                  child: _skinBytes == null
                      ? const SizedBox(
                          width: 180,
                          height: 36,
                          child: Center(
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      : Wrap(
                          alignment: WrapAlignment.center,
                          spacing: AppTheme.spacingLG,
                          runSpacing: AppTheme.spacingMD,
                          children: <Widget>[
                            for (final (SkinView v, String label)
                                in const <(SkinView, String)>[
                              (SkinView.front, '正面'),
                              (SkinView.back, '背面'),
                              (SkinView.left, '左侧'),
                              (SkinView.right, '右侧'),
                            ])
                              Column(
                                children: <Widget>[
                                  SkinAvatar(
                                    skinBytes: _skinBytes,
                                    width: 110,
                                    view: v,
                                  ),
                                  const SizedBox(height: AppTheme.spacingXS),
                                  Text(
                                    label,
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
                const SizedBox(height: AppTheme.spacingLG),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    _btn('上传皮肤 PNG', _pickSkin, ghost: true),
                  ],
                ),
                const SizedBox(height: AppTheme.spacingXS),
                Center(
                  child: Text(
                    '正面 / 背面 / 左侧 / 右侧 四视角预览；64x64 / 64x32 皮肤均支持',
                    style: TextStyle(
                      fontSize: AppTheme.fontXS,
                      color: AppColors.textMuted,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _btn(String label, VoidCallback onTap, {bool ghost = false}) {    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: AppTheme.spacingLG),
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
            fontWeight: FontWeight.w700,
            color: ghost ? AppColors.primary : AppColors.textOnPrimary,
          ),
        ),
      ),
    );
  }
}

