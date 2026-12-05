import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// 内嵌 3D 皮肤渲染（纯 Flutter 软 3D，零插件零窗口）：
/// 头/帽子层/身体/双臂/双腿 六个贴图盒体，透视投影 + 背面剔除 + 深度排序。
/// 拖动旋转（水平=偏航 垂直=俯仰）、滚轮缩放、无操作时自动慢转。
class Skin3DInline extends StatefulWidget {
  const Skin3DInline({
    super.key,
    required this.skinBytes,
    this.height = 320,
  });

  final Uint8List? skinBytes;
  final double height;

  @override
  State<Skin3DInline> createState() => _Skin3DInlineState();
}

class _Skin3DInlineState extends State<Skin3DInline>
    with SingleTickerProviderStateMixin {
  ui.Image? _image;
  late final Ticker _ticker;
  double _yaw = 0.6;
  double _pitch = 0.28;
  double _zoom = 1.0;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    _load(widget.skinBytes);
    _ticker = createTicker((Duration elapsed) {
      if (!_dragging && mounted) {
        setState(() => _yaw += 0.0007 * elapsed.inMilliseconds.clamp(1, 40));
      }
    });
    _ticker.start();
  }

  @override
  void didUpdateWidget(covariant Skin3DInline oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.skinBytes, widget.skinBytes)) {
      _load(widget.skinBytes);
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  Future<void> _load(Uint8List? bytes) async {
    if (bytes == null || bytes.isEmpty) return;
    final Completer<ui.Image> c = Completer<ui.Image>();
    ui.decodeImageFromList(bytes, (ui.Image img) => c.complete(img));
    final ui.Image img = await c.future;
    if (mounted) setState(() => _image = img);
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.move,
      child: GestureDetector(
        onPanStart: (_) => _dragging = true,
        onPanEnd: (_) => _dragging = false,
        onPanUpdate: (DragUpdateDetails d) {
          setState(() {
            _yaw += d.delta.dx * 0.012;
            _pitch = (_pitch - d.delta.dy * 0.008).clamp(0.02, 1.2);
          });
        },
        child: Listener(
          onPointerSignal: (PointerSignalEvent e) {
            if (e is PointerScrollEvent) {
              setState(() {
                _zoom = (_zoom * (e.scrollDelta.dy < 0 ? 1.12 : 0.89))
                    .clamp(0.5, 2.5);
              });
            }
          },
          child: SizedBox(
            width: double.infinity,
            height: widget.height,
            child: _image == null
                ? const Center(
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : CustomPaint(
                    painter: _Skin3DPainter(_image!, _yaw, _pitch, _zoom),
                  ),
          ),
        ),
      ),
    );
  }
}

class _Face {
  const _Face(this.normal, this.pts, this.src);
  final List<double> normal; // 外法线（世界坐标）
  final List<List<double>> pts; // 4 角（顺序=纹理 左上/右上/右下/左下）
  final Rect src;
}

class _Skin3DPainter extends CustomPainter {
  _Skin3DPainter(this.image, this.yaw, this.pitch, this.zoom);

  final ui.Image image;
  final double yaw, pitch, zoom;
  final Paint p = Paint()..filterQuality = FilterQuality.none;
  final bool legacy = false; // 64x32 由 _src 内部兜底

  Rect _src(double x, double y, double w, double h) =>
      Rect.fromLTWH(x, y, w, h);

  @override
  void paint(Canvas canvas, Size size) {
    final bool old32 = image.height == 32;
    const double cy = 16; // 角色竖直中点（0..32）
    final double k = size.height * 0.035 * zoom; // 像素/单位（含透视基准）
    const double camDist = 40;
    final double cosY = math.cos(yaw), sinY = math.sin(yaw);
    final double cosP = math.cos(pitch), sinP = math.sin(pitch);

    List<double> rot(List<double> v) => <double>[
          v[0] * cosY - v[2] * sinY,
          v[1] * cosP - (v[0] * sinY + v[2] * cosY) * sinP,
          v[1] * sinP + (v[0] * sinY + v[2] * cosY) * cosP,
        ];

    Offset proj(List<double> v) {
      final double z = camDist + v[2];
      return Offset(
        size.width / 2 + v[0] * k * camDist / z,
        size.height / 2 + (v[1] - cy) * k * camDist / z,
      );
    }

    // 盒体面（世界坐标，y 向上；src 为皮肤矩形）
    List<_Face> boxFaces({
      required double cx,
      required double cy,
      required double cz,
      required double w,
      required double h,
      required double d,
      required Rect front,
      required Rect back,
      required Rect right,
      required Rect left,
    }) {
      final double x0 = cx - w / 2, x1 = cx + w / 2;
      final double y0 = cy - h / 2, y1 = cy + h / 2;
      final double z0 = cz - d / 2, z1 = cz + d / 2;
      return <_Face>[
        _Face(<double>[
          0,
          0,
          -1
        ], <List<double>>[
          <double>[x0, y1, z0],
          <double>[x1, y1, z0],
          <double>[x1, y0, z0],
          <double>[x0, y0, z0],
        ], front),
        _Face(<double>[
          0,
          0,
          1
        ], <List<double>>[
          <double>[x1, y1, z1],
          <double>[x0, y1, z1],
          <double>[x0, y0, z1],
          <double>[x1, y0, z1],
        ], back),
        _Face(<double>[
          -1,
          0,
          0
        ], <List<double>>[
          <double>[x0, y1, z1],
          <double>[x0, y1, z0],
          <double>[x0, y0, z0],
          <double>[x0, y0, z1],
        ], right),
        _Face(<double>[
          1,
          0,
          0
        ], <List<double>>[
          <double>[x1, y1, z0],
          <double>[x1, y1, z1],
          <double>[x1, y0, z1],
          <double>[x1, y0, z0],
        ], left),
      ];
    }

    // 纹理矩形仿射映射到投影四边形（三角形三点定仿射）
    void drawTex(_Face f) {
      final List<Offset> q = f.pts.map(rot).map(proj).toList();
      final double w = f.src.width, h = f.src.height;
      final double ax = (q[1].dx - q[0].dx) / w;
      final double ay = (q[1].dy - q[0].dy) / w;
      final double bx = (q[3].dx - q[0].dx) / h;
      final double by = (q[3].dy - q[0].dy) / h;
      final Float64List m = Float64List.fromList(<double>[
        ax,
        ay,
        0,
        0,
        bx,
        by,
        0,
        0,
        0,
        0,
        1,
        0,
        q[0].dx,
        q[0].dy,
        0,
        1,
      ]);
      canvas.save();
      canvas.transform(m);
      canvas.drawImageRect(
        image,
        f.src,
        Rect.fromLTWH(0, 0, w, h),
        p,
      );
      canvas.restore();
    }

    // 组装角色（y 向上，脚底 0，头顶 32；proj 里以 cy=16 垂直居中）
    final List<_Face> faces = <_Face>[];

    // 双腿（y 0..12）
    faces.addAll(boxFaces(
      cx: -2,
      cy: 6,
      cz: 0,
      w: 4,
      h: 12,
      d: 4,
      front: _src(4, 20, 4, 12),
      back: _src(12, 20, 4, 12),
      right: _src(0, 20, 4, 12),
      left: _src(8, 20, 4, 12),
    ));
    faces.addAll(boxFaces(
      cx: 2,
      cy: 6,
      cz: 0,
      w: 4,
      h: 12,
      d: 4,
      front: old32 ? _src(4, 20, 4, 12) : _src(20, 52, 4, 12),
      back: old32 ? _src(12, 20, 4, 12) : _src(28, 52, 4, 12),
      right: old32 ? _src(0, 20, 4, 12) : _src(16, 52, 4, 12),
      left: old32 ? _src(8, 20, 4, 12) : _src(24, 52, 4, 12),
    ));
    // 身体（y 12..24）
    faces.addAll(boxFaces(
      cx: 0,
      cy: 18,
      cz: 0,
      w: 8,
      h: 12,
      d: 4,
      front: _src(20, 20, 8, 12),
      back: _src(32, 20, 8, 12),
      right: _src(16, 20, 4, 12),
      left: _src(28, 20, 4, 12),
    ));
    // 双臂（y 12..24）
    faces.addAll(boxFaces(
      cx: -6,
      cy: 18,
      cz: 0,
      w: 4,
      h: 12,
      d: 4,
      front: _src(44, 20, 4, 12),
      back: _src(52, 20, 4, 12),
      right: _src(40, 20, 4, 12),
      left: _src(48, 20, 4, 12),
    ));
    faces.addAll(boxFaces(
      cx: 6,
      cy: 18,
      cz: 0,
      w: 4,
      h: 12,
      d: 4,
      front: old32 ? _src(44, 20, 4, 12) : _src(36, 52, 4, 12),
      back: old32 ? _src(52, 20, 4, 12) : _src(44, 52, 4, 12),
      right: old32 ? _src(40, 20, 4, 12) : _src(40, 52, 4, 12),
      left: old32 ? _src(48, 20, 4, 12) : _src(48, 52, 4, 12),
    ));
    // 头（y 24..32）
    faces.addAll(boxFaces(
      cx: 0,
      cy: 28,
      cz: 0,
      w: 8,
      h: 8,
      d: 8,
      front: _src(8, 8, 8, 8),
      back: _src(24, 8, 8, 8),
      right: _src(0, 8, 8, 8),
      left: _src(16, 8, 8, 8),
    ));
    // 帽子层（头部面 x+32，最后画叠加在上面）
    final List<_Face> hat = boxFaces(
      cx: 0,
      cy: 28,
      cz: 0,
      w: 9,
      h: 9,
      d: 9,
      front: _src(40, 8, 8, 8),
      back: _src(56, 8, 8, 8),
      right: _src(32, 8, 8, 8),
      left: _src(48, 8, 8, 8),
    );

    // 背面剔除 + 深度排序（远→近）
    final List<_Face> visible = <_Face>[];
    void addVisible(List<_Face> fs) {
      for (final _Face f in fs) {
        final List<double> n = rot(f.normal);
        if (n[2] < 0) visible.add(f);
      }
    }

    addVisible(faces);
    visible.sort((_Face a, _Face b) {
      final double za = rot(a.pts.reduce((List<double> p, List<double> e) =>
              <double>[p[0] + e[0], p[1] + e[1], p[2] + e[2]]))
          .fold<double>(0, (double s, double e) => s + e / 3);
      final double zb = rot(b.pts.reduce((List<double> p, List<double> e) =>
              <double>[p[0] + e[0], p[1] + e[1], p[2] + e[2]]))
          .fold<double>(0, (double s, double e) => s + e / 3);
      return zb.compareTo(za);
    });
    for (final _Face f in visible) {
      drawTex(f);
    }
    addVisible(hat);
    for (final _Face f in hat) {
      final List<double> n = rot(f.normal);
      if (n[2] < 0) drawTex(f);
    }
  }

  @override
  bool shouldRepaint(covariant _Skin3DPainter old) =>
      old.yaw != yaw ||
      old.pitch != pitch ||
      old.zoom != zoom ||
      !identical(old.image, image);
}
