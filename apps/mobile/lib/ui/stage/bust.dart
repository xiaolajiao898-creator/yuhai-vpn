import 'dart:async';

import 'package:flutter/widgets.dart';

import '../tokens.dart';
import 'pace.dart';
import 'sprite.dart';
import 'stage.dart';

/// 艾丽的半身画面，放在二级页面顶上。目前只有「托着下巴想」这一段。
class AiliBust extends StatefulWidget {
  const AiliBust(this.clip, {super.key, required this.height, this.label});
  final String clip;
  final double height;
  final String? label;

  @override
  State<AiliBust> createState() => _AiliBustState();
}

class _AiliBustState extends State<AiliBust> {
  late final _player = SpritePlayer(onFrame: () => _paint.value++);
  final _paint = ValueNotifier(0);
  final _watch = Stopwatch()..start();
  Timer? _timer;
  var _last = Duration.zero;

  @override
  void initState() {
    super.initState();
    _player.play(widget.clip, blend: false);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final run = TickerMode.valuesOf(context).enabled &&
        !context.stillMotion &&
        !StagePace.slow &&
        !PlanetStage.debugStill;
    _timer?.cancel();
    _timer = null;
    if (run) {
      _last = _watch.elapsed;
      _timer = Timer.periodic(const Duration(milliseconds: 42), (_) {
        final now = _watch.elapsed;
        final dt = (now - _last).inMicroseconds / 1e6;
        _last = now;
        _player.advance(dt > .2 ? .2 : dt);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _player.dispose();
    _paint.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        image: true,
        label: widget.label,
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size(double.infinity, widget.height),
            painter: _BustPainter(
                _player, _paint, MediaQuery.devicePixelRatioOf(context)),
          ),
        ),
      );
}

class _BustPainter extends CustomPainter {
  _BustPainter(this.player, Listenable repaint, this.dpr)
      : super(repaint: repaint);
  final SpritePlayer player;
  final double dpr;

  @override
  void paint(Canvas canvas, Size size) {
    final f = player.shown;
    if (f == null) return;
    final k = size.height / f.clip.height;
    player.scale = k * dpr;
    final w = f.clip.width * k;
    canvas.drawImageRect(
        f.image,
        Rect.fromLTWH(
            0, 0, f.image.width.toDouble(), f.image.height.toDouble()),
        Rect.fromLTWH((size.width - w) / 2, 0, w, size.height),
        Paint()..filterQuality = FilterQuality.medium);
  }

  @override
  bool shouldRepaint(_BustPainter old) =>
      old.player != player || old.dpr != dpr;
}
