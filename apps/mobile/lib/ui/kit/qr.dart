import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:qr_flutter/qr_flutter.dart' as qr;

/// 二维码，永远白底黑点（深色主题也一样，不然扫不出来），四周的白边由外面留。
/// 每一格正好占整数个屏幕像素，所有黑点合成一个图形再画，放大看也没有灰边和细缝。
class YhQr extends StatefulWidget {
  const YhQr(this.data, {super.key, required this.size, required this.label});
  final String data, label;
  final double size;

  @override
  State<YhQr> createState() => _YhQrState();
}

class _YhQrState extends State<YhQr> {
  late qr.QrImage _image = _make();

  qr.QrImage _make() => qr.QrImage(qr.QrCode.fromData(
      data: widget.data, errorCorrectLevel: qr.QrErrorCorrectLevel.M));

  @override
  void didUpdateWidget(YhQr old) {
    super.didUpdateWidget(old);
    if (old.data != widget.data) _image = _make();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        image: true,
        label: widget.label,
        child: ColoredBox(
          color: const Color(0xFFFFFFFF),
          child: CustomPaint(
            size: Size.square(widget.size),
            painter: _QrPainter(_image, MediaQuery.devicePixelRatioOf(context)),
          ),
        ),
      );
}

class _QrPainter extends CustomPainter {
  const _QrPainter(this.image, this.dpr);
  final qr.QrImage image;
  final double dpr;

  @override
  void paint(Canvas canvas, Size size) {
    final n = image.moduleCount;
    final cell = math.max(1, (size.width * dpr / n).floor()) / dpr;
    final from = ((size.width - cell * n) / 2 * dpr).roundToDouble() / dpr;
    final path = Path();
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        if (!image.isDark(y, x)) continue;
        final start = x;
        while (x + 1 < n && image.isDark(y, x + 1)) {
          x++;
        }
        path.addRect(Rect.fromLTRB(from + start * cell, from + y * cell,
            from + (x + 1) * cell, from + (y + 1) * cell));
      }
    }
    canvas.drawPath(path, Paint()..color = const Color(0xFF000000));
  }

  @override
  bool shouldRepaint(_QrPainter old) => old.image != image || old.dpr != dpr;
}
