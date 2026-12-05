import 'dart:io';

import 'package:flutter/material.dart';

import '../core/platform/native_file_dialog.dart';
import '../core/storage/app_config.dart';
import '../theme/app_theme.dart';
import '../widgets/acl_icon.dart';
import '../widgets/color_picker_dialog.dart';

/// 个性化：主色（预设+自定义）、背景色/背景图、遮罩、字体大小与粗细。
class PersonalizePage extends StatefulWidget {
  const PersonalizePage({
    super.key,
    required this.onChanged,
  });

  /// 配置变化后调用，触发根组件重建以应用（颜色 / 字体 / 背景）。
  final VoidCallback onChanged;

  @override
  State<PersonalizePage> createState() => _PersonalizePageState();
}

class _PersonalizePageState extends State<PersonalizePage> {
  late double _scale;
  late int _weightLevel;
  late double _mask;

  /// 背景色板（首项空 = 跟随主色）。
  static final List<Color?> _bgSwatches = <Color?>[
    null, // 跟随主色
    const Color(0xFF000000),
    const Color(0xFFFFFFFF),
    const Color(0xFF1E1E2E),
    const Color(0xFF2B2B2B),
    const Color(0xFF0F3460),
    const Color(0xFF1A1A2E),
    const Color(0xFF16213E),
    const Color(0xFF533483),
    const Color(0xFF1B1B2F),
  ];

  @override
  void initState() {
    super.initState();
    _scale = AppConfig.instance.fontScale;
    _weightLevel = AppConfig.instance.fontWeightLevel;
    _mask = AppConfig.instance.maskOpacity;
  }

  void _notify() => widget.onChanged();

  // ── 主色 ──
  void _setAccent(Color c) {
    AppColors.setAccent(c);
    AppConfig.instance.saveAccent(c);
    _notify();
  }

  Future<void> _openAccentPicker() async {
    final Color? c = await ColorPickerDialog.show(
      context,
      initial: AppColors.primary,
      title: '自定义主色',
    );
    if (c != null) _setAccent(c);
  }

  // ── 背景色 ──
  Color get _backgroundColor {
    final Color? c = _parseHex(AppConfig.instance.backgroundColor);
    return c ?? AppColors.background;
  }

  void _setBgColor(Color? c) {
    AppConfig.instance.saveBackgroundColor(c == null ? '' : _toHex(c));
    _notify();
  }

  Future<void> _openBgColorPicker() async {
    final Color? c = await ColorPickerDialog.show(
      context,
      initial: _backgroundColor,
      title: '自定义背景色',
    );
    if (c != null) _setBgColor(c);
  }

  // ── 背景图 ──
  Future<void> _pickBgImage() async {
    final String? path = await NativeFileDialog.pickFile(
      title: '选择背景图片',
      filterName: '图片文件',
      extensions: <String>['png', 'jpg', 'jpeg'],
    );
    if (path == null || path.isEmpty) return;
    AppConfig.instance.saveBgImage(path);
    _notify();
  }

  void _clearBgImage() {
    AppConfig.instance.saveBgImage('');
    _notify();
  }

  // ── 恢复默认 ──
  void _resetAll() {
    _setAccent(AppColors.defaultAccent);
    AppConfig.instance.saveBackgroundColor('');
    AppConfig.instance.saveBgImage('');
    AppConfig.instance.saveMaskOpacity(0.5);
    AppConfig.instance.saveFontScale(1.0);
    AppConfig.instance.saveFontWeightLevel(1);
    setState(() {
      _scale = 1.0;
      _weightLevel = 1;
      _mask = 0.5;
    });
    AppTheme.setFontScale(1.0);
    FontBus.fire(); // 字体回到默认也即时刷新（不关窗口）
    _notify();
  }

  static Color? _parseHex(String? s) {
    if (s == null || s.isEmpty) return null;
    final String v = s.startsWith('#') ? s.substring(1) : s;
    if (v.length != 6) return null;
    final int? n = int.tryParse(v, radix: 16);
    return n == null ? null : Color(0xFF000000 | n);
  }

  static String _toHex(Color c) =>
      '#${c.value.toRadixString(16).substring(2).toUpperCase()}';

  @override
  Widget build(BuildContext context) {
    final String bgImage = AppConfig.instance.bgImage;
    return ListView(
      padding: const EdgeInsets.all(AppTheme.spacingLG),
      children: <Widget>[
        // 主色
        _section(
          'palette',
          '主题主色',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Wrap(
                spacing: AppTheme.spacingMD,
                runSpacing: AppTheme.spacingMD,
                children: <Widget>[
                  for (final Color c in AppColors.presets)
                    _swatch(c, selected: c.value == AppColors.primary.value),
                ],
              ),
              const SizedBox(height: AppTheme.spacingMD),
              Row(
                children: <Widget>[
                  _actionButton('自定义…', _openAccentPicker, ghost: true),
                  const SizedBox(width: AppTheme.spacingSM),
                  Text(
                    '当前 ${_toHex(AppColors.primary)}',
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
        // 背景色
        _section(
          'image',
          '背景颜色',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Wrap(
                spacing: AppTheme.spacingSM,
                runSpacing: AppTheme.spacingSM,
                children: <Widget>[
                  for (final Color? c in _bgSwatches) _bgSwatch(c),
                ],
              ),
              const SizedBox(height: AppTheme.spacingMD),
              _actionButton('自定义背景色…', _openBgColorPicker, ghost: true),
            ],
          ),
        ),
        // 背景图
        _section(
          'folder',
          '背景图片',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  _actionButton('选择本地图片', _pickBgImage),
                  const SizedBox(width: AppTheme.spacingSM),
                  if (bgImage.isNotEmpty)
                    _actionButton('清除', _clearBgImage, ghost: true),
                ],
              ),
              if (bgImage.isNotEmpty) ...<Widget>[
                const SizedBox(height: AppTheme.spacingSM),
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppTheme.radiusMD),
                  child: Image.file(
                    File(bgImage),
                    height: 120,
                    width: 200,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                  ),
                ),
                const SizedBox(height: AppTheme.spacingXS),
                Text(
                  bgImage,
                  style: TextStyle(
                    fontSize: AppTheme.fontXS,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
              const SizedBox(height: AppTheme.spacingXS),
              Text(
                '支持 PNG / JPG，建议分辨率 ≥ 1920×1080。',
                style: TextStyle(
                  fontSize: AppTheme.fontXS,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ),
        ),
        // 背景遮罩
        _section(
          'sun',
          '背景遮罩',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Slider(
                value: _mask,
                min: 0,
                max: 0.9,
                divisions: 18,
                activeColor: AppColors.primary,
                label: '${(_mask * 100).round()}%',
                onChanged: (double v) => setState(() => _mask = v),
                onChangeEnd: (double v) {
                  AppConfig.instance.saveMaskOpacity(v);
                  _notify();
                },
              ),
              Text(
                '遮罩浓度 ${(_mask * 100).round()}%（让背景更暗，突出界面文字）',
                style: TextStyle(
                  fontSize: AppTheme.fontXS,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ),
        ),
        // 字体
        _section(
          'user',
          '字体',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '大小',
                style: TextStyle(
                  fontSize: AppTheme.fontSM,
                  color: AppColors.textPrimary,
                ),
              ),
              Slider(
                value: _scale,
                min: 0.8,
                max: 1.4,
                divisions: 12,
                activeColor: AppColors.primary,
                label: '${(_scale * 100).round()}%',
                onChanged: (double v) => setState(() => _scale = v),
                onChangeEnd: (double v) {
                  // 松手即时生效：更新缩放系数 + 全局刷新（不关窗口）
                  AppConfig.instance.saveFontScale(v);
                  AppTheme.setFontScale(v);
                  FontBus.fire();
                },
              ),
              const SizedBox(height: AppTheme.spacingSM),
              Text(
                '粗细',
                style: TextStyle(
                  fontSize: AppTheme.fontSM,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: AppTheme.spacingXS),
              Wrap(
                spacing: AppTheme.spacingSM,
                children: <Widget>[
                  for (int i = 0; i < AppConfig.fontWeightLabels.length; i++)
                    _weightChip(i),
                ],
              ),
              const SizedBox(height: AppTheme.spacingXS),
              Text(
                '全局文字缩放 ${(_scale * 100).round()}% · 当前 ${AppConfig.fontWeightLabels[_weightLevel]} · 松手即时生效',
                style: TextStyle(
                  fontSize: AppTheme.fontXS,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ),
        ),
        // 恢复默认
        Padding(
          padding: const EdgeInsets.only(top: AppTheme.spacingSM),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: <Widget>[
              _actionButton('恢复全部默认', _resetAll, ghost: true),
            ],
          ),
        ),
      ],
    );
  }

  Widget _weightChip(int level) {
    final bool selected = level == _weightLevel;
    return GestureDetector(
      onTap: () {
        setState(() => _weightLevel = level);
        // 点击即时生效（主题字重走 AclApp setState 刷新）
        AppConfig.instance.saveFontWeightLevel(level);
        FontBus.fire();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppTheme.spacingMD,
          vertical: 6,
        ),
        decoration: BoxDecoration(
          color: selected ? AppColors.primary : AppColors.card,
          borderRadius: BorderRadius.circular(AppTheme.radiusSM),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.cardHover,
          ),
        ),
        child: Text(
          AppConfig.fontWeightLabels[level],
          style: TextStyle(
            fontSize: AppTheme.fontSM,
            fontWeight: AppConfig.fontWeights[level],
            color: selected ? AppColors.textOnPrimary : AppColors.textPrimary,
          ),
        ),
      ),
    );
  }

  Widget _swatch(Color color, {required bool selected}) {
    return GestureDetector(
      onTap: () => _setAccent(color),
      child: _swatchBox(color, selected: selected, check: true),
    );
  }

  Widget _bgSwatch(Color? color) {
    final bool selected = color == null
        ? AppConfig.instance.backgroundColor.isEmpty
        : _toHex(color) == AppConfig.instance.backgroundColor.toUpperCase();
    return GestureDetector(
      onTap: () => _setBgColor(color),
      child: color == null
          ? Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: <Color>[
                    AppColors.primary,
                    AppColors.primaryLight,
                  ],
                ),
                borderRadius: BorderRadius.circular(AppTheme.radiusSM),
                border: Border.all(
                  color: selected ? AppColors.textPrimary : Colors.transparent,
                  width: 2,
                ),
              ),
              child: const AclIcon(
                name: 'plus',
                size: 18,
                color: AppColors.textOnPrimary,
              ),
            )
          : _swatchBox(color, selected: selected, check: false),
    );
  }

  Widget _swatchBox(Color color,
      {required bool selected, required bool check}) {
    return Container(
      width: check ? 56 : 44,
      height: check ? 56 : 44,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        border: Border.all(
          color: selected ? AppColors.textPrimary : Colors.transparent,
          width: check ? 3 : 2,
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: color.withValues(alpha: 0.35),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: check && selected
          ? const AclIcon(
              name: 'plus', size: 26, color: AppColors.textOnPrimary)
          : null,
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
