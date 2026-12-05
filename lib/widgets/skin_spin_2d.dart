import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'skin_avatar.dart';

/// 纯 Flutter 原生 2D 伪 3D 自动旋转组件（零第三方库、零 WebView）：
/// 正面小人 + Matrix4.rotationY 持续 360° 循环；拖拽按横向距离改角度，
/// 松手恢复自动转；侧面时叠加变暗渐变增加立体感。
class SkinSpin2D extends StatefulWidget {
  const SkinSpin2D({
    super.key,
    required this.skinBytes,
    this.width = 200,
    this.speed = const Duration(seconds: 4),
  });

  final Uint8List? skinBytes;
  final double width;

  /// 一圈的时长（自动旋转速度）。
  final Duration speed;

  @override
  State<SkinSpin2D> createState() => _SkinSpin2DState();
}

class _SkinSpin2DState extends State<SkinSpin2D>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  double _angle = 0;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: widget.speed)..repeat();
    _ctrl.addListener(() {
      if (!_dragging && mounted) {
        setState(() => _angle = _ctrl.value * 2 * math.pi);
      }
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _onPanStart(DragStartDetails _) {
    _dragging = true;
    _ctrl.stop();
  }

  void _onPanUpdate(DragUpdateDetails d) {
    setState(() => _angle += d.delta.dx * 0.012);
  }

  void _onPanEnd(DragEndDetails _) {
    _dragging = false;
    _ctrl.value = (_angle / (2 * math.pi)) % 1;
    _ctrl.repeat();
  }

  @override
  Widget build(BuildContext context) {
    // 侧面时变暗：亮度 = |cos(angle)|，0.35~1.0
    final double shade = 0.35 + 0.65 * math.cos(_angle).abs();
    return MouseRegion(
      cursor: SystemMouseCursors.move,
      child: GestureDetector(
        onPanStart: _onPanStart,
        onPanUpdate: _onPanUpdate,
        onPanEnd: _onPanEnd,
        child: SizedBox(
          width: widget.width,
          height: widget.width * 2 + 12,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: <Widget>[
              Stack(
                alignment: Alignment.center,
                children: <Widget>[
                  // 底部阴影椭圆
                  Container(
                    margin: EdgeInsets.only(top: widget.width * 2 - 8),
                    width: widget.width * 0.5,
                    height: 10,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(
                          alpha: 0.18 + 0.12 * math.cos(_angle).abs()),
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                  // 旋转的人物
                  Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.rotationY(_angle),
                    child: SkinAvatar(
                        skinBytes: widget.skinBytes, width: widget.width),
                  ),
                  // 侧面变暗遮罩（固定不旋转，不拦截拖拽）
                  IgnorePointer(
                    child: Container(
                      width: widget.width,
                      height: widget.width * 2,
                      color: Colors.black.withValues(alpha: (1 - shade) * 0.55),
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
