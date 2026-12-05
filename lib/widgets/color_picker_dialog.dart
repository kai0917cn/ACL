import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// 自定义颜色选择器（R/G/B 三滑块 + 实时预览 + 十六进制），零插件依赖。
/// 确定返回 Color，取消返回 null。
class ColorPickerDialog extends StatefulWidget {
  const ColorPickerDialog({
    super.key,
    required this.initial,
    this.title = '自定义颜色',
  });

  final Color initial;
  final String title;

  static Future<Color?> show(
    BuildContext context, {
    required Color initial,
    String title = '自定义颜色',
  }) {
    return showDialog<Color>(
      context: context,
      builder: (BuildContext ctx) => ColorPickerDialog(
        initial: initial,
        title: title,
      ),
    );
  }

  @override
  State<ColorPickerDialog> createState() => _ColorPickerDialogState();
}

class _ColorPickerDialogState extends State<ColorPickerDialog> {
  late int _r;
  late int _g;
  late int _b;
  final TextEditingController _hex = TextEditingController();

  @override
  void initState() {
    super.initState();
    _r = widget.initial.red;
    _g = widget.initial.green;
    _b = widget.initial.blue;
    _hex.text = _toHex(_r, _g, _b);
  }

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  Color get _current => Color.fromARGB(255, _r, _g, _b);

  static String _toHex(int r, int g, int b) =>
      '#${r.toRadixString(16).padLeft(2, '0')}'
              '${g.toRadixString(16).padLeft(2, '0')}'
              '${b.toRadixString(16).padLeft(2, '0')}'
          .toUpperCase();

  void _applyHex(String input) {
    String s = input.trim();
    if (s.startsWith('#')) s = s.substring(1);
    if (s.length == 6) {
      final int? v = int.tryParse(s, radix: 16);
      if (v != null) {
        setState(() {
          _r = (v >> 16) & 0xFF;
          _g = (v >> 8) & 0xFF;
          _b = v & 0xFF;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusLG),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppTheme.spacingLG),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              widget.title,
              style: TextStyle(
                fontSize: AppTheme.fontLG,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: AppTheme.spacingMD),
            // 预览色块
            Container(
              height: 64,
              decoration: BoxDecoration(
                color: _current,
                borderRadius: BorderRadius.circular(AppTheme.radiusMD),
                border: Border.all(color: AppColors.cardHover),
              ),
            ),
            const SizedBox(height: AppTheme.spacingMD),
            _slider('R', _r, (int v) {
              setState(() {
                _r = v;
                _hex.text = _toHex(_r, _g, _b);
              });
            }),
            _slider('G', _g, (int v) {
              setState(() {
                _g = v;
                _hex.text = _toHex(_r, _g, _b);
              });
            }),
            _slider('B', _b, (int v) {
              setState(() {
                _b = v;
                _hex.text = _toHex(_r, _g, _b);
              });
            }),
            const SizedBox(height: AppTheme.spacingSM),
            TextField(
              controller: _hex,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: AppTheme.fontMD,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
              decoration: InputDecoration(
                isDense: true,
                hintText: '#RRGGBB',
                filled: true,
                fillColor: AppColors.card,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppTheme.radiusSM),
                  borderSide: BorderSide.none,
                ),
              ),
              onSubmitted: _applyHex,
              onChanged: (String s) {
                if (s.length == 7 || s.length == 6) _applyHex(s);
              },
            ),
            const SizedBox(height: AppTheme.spacingLG),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: <Widget>[
                _btn('取消', () => Navigator.of(context).pop(), ghost: true),
                const SizedBox(width: AppTheme.spacingSM),
                _btn('确定', () => Navigator.of(context).pop(_current)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _slider(String label, int value, ValueChanged<int> onChanged) {
    return Row(
      children: <Widget>[
        SizedBox(
          width: 20,
          child: Text(
            label,
            style: TextStyle(
              fontSize: AppTheme.fontSM,
              fontWeight: FontWeight.w700,
              color: AppColors.textMuted,
            ),
          ),
        ),
        Expanded(
          child: Slider(
            value: value.toDouble(),
            min: 0,
            max: 255,
            divisions: 255,
            activeColor: AppColors.primary,
            label: '$value',
            onChanged: (double v) => onChanged(v.round()),
          ),
        ),
        SizedBox(
          width: 34,
          child: Text(
            '$value',
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: AppTheme.fontSM,
              color: AppColors.textPrimary,
            ),
          ),
        ),
      ],
    );
  }

  Widget _btn(String label, VoidCallback onTap, {bool ghost = false}) {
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
