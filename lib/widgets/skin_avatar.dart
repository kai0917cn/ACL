import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// 从皮肤纹理渲染 2D 人物立绘（参考 PCL2 等启动器的四视角预览）：
/// 正面 / 背面 / 左侧 / 右侧。
/// 左肢一律取右肢贴图水平镜像——大量 64x32 老皮/转换皮左肢区域是空的，
/// 直接读会"断臂"，镜像右肢是各启动器的通用兜底。
enum SkinView { front, back, left, right }

class SkinAvatar extends StatefulWidget {
  const SkinAvatar({
    super.key,
    required this.skinBytes,
    this.width = 120,
    this.view = SkinView.front,
  });

  final Uint8List? skinBytes;
  final double width;
  final SkinView view;

  @override
  State<SkinAvatar> createState() => _SkinAvatarState();
}

class _SkinAvatarState extends State<SkinAvatar> {
  ui.Image? _image;

  @override
  void initState() {
    super.initState();
    _load(widget.skinBytes);
  }

  @override
  void didUpdateWidget(covariant SkinAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.skinBytes, widget.skinBytes)) {
      _load(widget.skinBytes);
    }
  }

  Future<void> _load(Uint8List? bytes) async {
    if (bytes == null || bytes.isEmpty) return;
    final Completer<ui.Image> c = Completer<ui.Image>();
    ui.decodeImageFromList(bytes, (ui.Image img) => c.complete(img));
    final ui.Image img = await c.future;
    if (!mounted) return;
    setState(() => _image = img);
  }

  @override
  Widget build(BuildContext context) {
    if (_image == null) return const SizedBox.shrink();
    return CustomPaint(
      size: Size(widget.width, widget.width * 2),
      painter: _SkinPainter(_image!, widget.view),
    );
  }
}

class _SkinPainter extends CustomPainter {
  _SkinPainter(this.image, this.view);

  final ui.Image image;
  final SkinView view;

  @override
  void paint(Canvas canvas, Size size) {
    final double u = size.width / 16; // 1 像素纹理 = u（画布 16u 宽）
    final Paint p = Paint()..filterQuality = FilterQuality.none;

    // 贴一块纹理；flip=true 时水平镜像（用于左肢 = 右肢镜像）
    void tex(double sx, double sy, double sw, double sh,
        double dx, double dy, double dw, double dh,
        {bool flip = false}) {
      final Rect src = Rect.fromLTWH(sx, sy, sw, sh);
      final Rect dst = Rect.fromLTWH(dx * u, dy * u, dw * u, dh * u);
      if (flip) {
        canvas.save();
        canvas.translate(dst.left + dst.width, 0);
        canvas.scale(-1, 1);
        canvas.drawImageRect(image, src, Rect.fromLTWH(0, dst.top, dst.width, dst.height), p);
        canvas.restore();
      } else {
        canvas.drawImageRect(image, src, dst, p);
      }
    }

    switch (view) {
      case SkinView.front:
        tex(8, 8, 8, 8, 4, 0, 8, 8); // 头
        tex(40, 8, 8, 8, 4, 0, 8, 8); // 帽层
        tex(20, 20, 8, 12, 4, 8, 8, 12); // 身
        tex(44, 20, 4, 12, 0, 8, 4, 12); // 右臂（画面左）
        tex(44, 20, 4, 12, 12, 8, 4, 12, flip: true); // 左臂 = 右臂镜像
        tex(4, 20, 4, 12, 4, 20, 4, 12); // 右腿
        tex(4, 20, 4, 12, 8, 20, 4, 12, flip: true); // 左腿 = 右腿镜像
      case SkinView.back:
        tex(24, 8, 8, 8, 4, 0, 8, 8);
        tex(56, 8, 8, 8, 4, 0, 8, 8);
        tex(32, 20, 8, 12, 4, 8, 8, 12);
        tex(52, 20, 4, 12, 12, 8, 4, 12); // 右臂背（画面右）
        tex(52, 20, 4, 12, 0, 8, 4, 12, flip: true); // 左臂背
        tex(12, 20, 4, 12, 8, 20, 4, 12); // 右腿背
        tex(12, 20, 4, 12, 4, 20, 4, 12, flip: true); // 左腿背
      case SkinView.right: // 看角色右侧：右臂/右腿的 right 面
        tex(0, 8, 8, 8, 4, 0, 8, 8);
        tex(32, 8, 8, 8, 4, 0, 8, 8);
        tex(16, 20, 4, 12, 6, 8, 4, 12); // 身体侧面
        tex(40, 20, 4, 12, 6, 8, 4, 12); // 右臂外侧叠上层
        tex(0, 20, 4, 12, 6, 20, 4, 12); // 右腿外侧
      case SkinView.left: // 看角色左侧：right 面镜像
        tex(16, 8, 8, 8, 4, 0, 8, 8);
        tex(48, 8, 8, 8, 4, 0, 8, 8);
        tex(16, 20, 4, 12, 6, 8, 4, 12, flip: true);
        tex(40, 20, 4, 12, 6, 8, 4, 12, flip: true);
        tex(0, 20, 4, 12, 6, 20, 4, 12, flip: true);
    }
  }

  @override
  bool shouldRepaint(covariant _SkinPainter oldDelegate) =>
      !identical(oldDelegate.image, image) || oldDelegate.view != view;
}
