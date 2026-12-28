import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../tokens.dart';
import 'pace.dart';
import 'places.dart';
import 'planet_math.dart';
import 'sprite.dart';

/// 首页舞台：艾丽站在海图星球上。
///
/// 连接中她在跑、星球在脚下转；连上时星球转到目的地，她跳起来欢呼；断开时挥手。
/// 画面只跟着真实的连接状态走，自己不判断「连上了没有」。
enum StageMode { off, go, on, err }

/// 星球和人摆在哪里。坐标是逻辑像素。
class StageLayout {
  const StageLayout(
      {required this.cx,
      required this.limb,
      required this.radius,
      required this.foot,
      required this.person});

  /// 星球圆心的横坐标、最高点的纵坐标、半径。
  final double cx, limb, radius;
  final Offset foot;

  /// 人高。
  final double person;

  /// 手机竖屏：[top] 是文字下沿，[bottom] 是底部面板上沿。
  factory StageLayout.portrait(Size size, double top, double bottom) {
    final room = math.max(120.0, bottom - top);
    final person = (room * .624).clamp(96.0, 380.0);
    final footY = bottom - room * .289;
    final radius = math.max(470 * person / 272, size.width * 1.2);
    return StageLayout(
        cx: size.width / 2 + size.width * .028,
        limb: footY - person * .118,
        radius: radius,
        foot: Offset(size.width / 2 + size.width * .028, footY),
        person: person);
  }

  /// [top] 是面板现在的上沿。面板比平时高（多了一条提示、出错时多一排按钮），
  /// 快要盖住脚时，人往上挪、缩小一点，头顶留的空差不多不变。
  StageLayout above(double top) {
    final over = foot.dy + person * .04 - top;
    if (over <= 0) return this;
    final p = math.max(88.0, person - over * .86);
    final y = top - p * .04;
    return StageLayout(
        cx: cx,
        limb: y - (foot.dy - limb) * p / person,
        radius: radius,
        foot: Offset(foot.dx, y),
        person: p);
  }

  @override
  bool operator ==(Object other) =>
      other is StageLayout &&
      other.cx == cx &&
      other.limb == limb &&
      other.radius == radius &&
      other.foot == foot &&
      other.person == person;
  @override
  int get hashCode => Object.hash(cx, limb, radius, foot, person);
}

/// 星球着色器和海岸线图，全 App 只加载一次。
class PlanetAssets {
  PlanetAssets._(this.program, this.earth);
  final ui.FragmentProgram program;
  final ui.Image earth;

  static Future<PlanetAssets>? _once;
  static Future<PlanetAssets> load() => _once ??= _read().catchError((Object e) {
        _once = null;
        throw e;
      });

  static Future<PlanetAssets> _read() async {
    final data = await rootBundle.load('assets/images/earth.webp');
    final codec = await ui.instantiateImageCodec(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
    final earth = (await codec.getNextFrame()).image;
    codec.dispose();
    return PlanetAssets._(
        await ui.FragmentProgram.fromAsset('shaders/planet.frag'), earth);
  }
}

class StageController extends ChangeNotifier {
  StageController({required this.vsync, required this.still}) {
    _sprite = SpritePlayer(onFrame: _frame, onLoop: _looped);
    _ticker = vsync.createTicker((_) => _step());
    _watch.start();
    PlanetAssets.load().then((assets) {
      if (_gone) return;

      _shader = assets.program.fragmentShader()
        // 不能用 medium：它会按相邻像素的差距挑缩小过的图，而 180 度经线两边正好
        // 从图的右边跳到左边，挑出来的是最小的那张，海面上就多一条深色细线。
        ..setImageSampler(0, assets.earth, filterQuality: FilterQuality.low);
      _planetDirty = true;
      notifyListeners();
    }, onError: (Object _) {
      // 没有着色器的设备：天空照常显示，艾丽站在一条简单的弧线上。
      _noShader = true;
      if (!_gone) notifyListeners();
    });
  }

  final TickerProvider vsync;
  late final Ticker _ticker;
  late final SpritePlayer _sprite;
  final _watch = Stopwatch();
  Duration _last = Duration.zero;
  Timer? _timer;
  var _gone = false, _running = true, _noShader = false;

  /// 减少动画：画面直接到位，不再走动。
  bool still;

  ui.FragmentShader? _shader;

  StageMode _mode = StageMode.off;
  StageMode get mode => _mode;
  StageLayout? _layout;
  V3 _foot = const V3(0, 0, 1);

  // 星球的姿态和各种过渡量。
  Quat _q = Quat.identity;
  Quat? _target;
  V3 _place = V3.geo(1.35, 103.8);
  V3 _home = V3.geo(3.1, 101.7);
  double _t = 0, _since = 0, _landing = .9;
  double _on = 0, _go = 0, _pin = 0, _spin = 0, _trail = 0;

  /// 这一刻星球转得多快（转轴 × 弧度，按 1/45 秒的快门算），画面顺着它糊一点。
  V3 _move = const V3(0, 0, 0);

  /// 跑着的时候要换动作：等她跑完这一圈再换，腿不会突然跳到别的位置。
  double? _queueIn;
  String _queued = '';

  /// 连上之后光圈动一阵就停住，省电。画不动的机器上不动。
  static double get _pulseSeconds => StagePace.slow ? 0 : 24;

  ui.Image? _planet;
  Size? _planetSize;
  double? _planetDpr;
  bool? _planetDark;
  var _planetDirty = true;

  bool get _planetMoving =>
      _target != null ||
      _spin > .002 ||
      _trail > .002 ||
      (_mode == StageMode.on ? _on < .995 || _pin < .995 : _on > .004) ||
      (_mode == StageMode.go) ||
      (_mode == StageMode.on && _t - _since < _pulseSeconds);

  /// 只有星球转动、换动作时才需要每一帧都画。
  bool get _smooth =>
      _target != null ||
      _spin > .002 ||
      _trail > .002 ||
      _mode == StageMode.go ||
      _queueIn != null ||
      _sprite.under != null ||
      _sprite.slant != 0 ||
      (_mode == StageMode.on ? _on < .995 : _on > .004);

  void _frame() {
    if (!_gone) notifyListeners();
  }

  /// 站了两圈没什么事，就手搭凉棚往远处看一眼，再接着站。
  int _rounds = 0;
  void _looped(String name) {
    if (name != 'idle' || still) return;
    _rounds++;
    if (_rounds == 1) _sprite.prepare('look');
    if (_rounds < 2 || SpriteClip.ready('look') == null) return;
    _rounds = 0;
    _sprite.play('look',
        at: _sprite.time % _sprite.clip!.seconds, blend: false);
  }

  /// 接下来最可能要放的几段先读进内存，点下去马上就动。
  Timer? _warming;
  void _warm() {
    _warming?.cancel();
    if (still) return;
    _warming = Timer(const Duration(milliseconds: 1200), () {
      if (_mode == StageMode.go) return;
      final lead = _mode == StageMode.on ? 'bye' : 'start';
      for (final name in [lead, for (var i = 1; i <= 4; i++) '${lead}_$i']) {
        SpriteClip.load(name).ignore();
      }
    });
  }

  void start(
      {required StageMode mode,
      required V3 place,
      required V3 home,
      bool wave = false}) {
    _home = home;
    _place = place;
    _mode = mode;
    _since = _t - 100;
    _settle();
    _sprite.play(
        mode == StageMode.go
            ? 'run'
            : wave && !still
                ? 'hi'
                : 'idle',
        blend: false);
    _warm();
    _wake();
  }

  /// 不带过程，直接摆成当前状态该有的样子。
  void _settle() {
    _target = null;
    _queueIn = null;
    _spin = _trail = 0;
    _move = const V3(0, 0, 0);
    _go = 0;
    _on = _pin = _mode == StageMode.on ? 1 : 0;
    _q = _mode == StageMode.on
        ? _facing(_place, null)
        : orientPlanet(_home, headingTo(_home, V3.geo(-12, 60)), _foot);
    _planetDirty = true;
  }

  Quat _facing(V3 place, Quat? from) {
    final travel = from == null
        ? headingTo(place, V3.geo(-12, 60))
        : from.rotate(runWay(_foot));
    return orientPlanet(place, travel, _foot);
  }

  void setLayout(StageLayout layout) {
    if (layout == _layout) return;
    final first = _layout == null, before = _foot;
    _layout = layout;
    final x = (layout.foot.dx - layout.cx) / layout.radius;
    final y = (layout.limb + layout.radius - layout.foot.dy) / layout.radius;
    _foot = V3(x, y, math.sqrt(math.max(0, 1 - x * x - y * y)));
    if (first) {
      _settle();
    } else {
      // 面板变高、改窗口大小：她站的位置变了，脚下还是同一块地，星球不会突然转走。
      final turn = Quat.between(_foot, before);
      _q = _q * turn;
      if (_target != null) _target = _target! * turn;
    }
    _planetDirty = true;
  }

  void setMode(StageMode mode, V3 place) {
    final was = _mode;
    if (was == mode) {
      if (mode == StageMode.on && (place + _place * -1).length > .01) {
        _place = place;
        _land(.9);
      }
      return;
    }
    _mode = mode;
    _place = place;
    _since = _t;
    _queueIn = null;
    _rounds = 0;
    _warm();
    if (still) {
      _settle();
      _sprite.play(mode == StageMode.go ? 'run' : 'idle', blend: false);
      notifyListeners();
      return;
    }
    final clip = _sprite.clip?.name;
    final running = clip == 'run' || (clip == 'start' && _sprite.time > .25);
    void act(String name) {
      if (!running) {
        _sprite.play(name, standing: true);
        return;
      }
      _queued = name;
      _queueIn = clip == 'start'
          ? math.max(0.0, _sprite.clip!.seconds - _sprite.time)
          : _sprite.untilLoop;
      _sprite.prepare(name);
    }

    switch (mode) {
      case StageMode.go:
        _target = null;
        _leave('start');
        // 接下来不是连上就是没连上，先读进来。
        for (final name in const ['run', 'arrive', 'oops', 'stop']) {
          SpriteClip.load(name).ignore();
        }
      case StageMode.on:
        act('arrive');
        _land(math.max(.86, (_queueIn ?? 0) + .28));
      case StageMode.off:
        _target = null;
        if (was == StageMode.on) {
          _leave('bye');
        } else if (running) {
          act('stop');
        } else {
          _sprite.play('idle');
        }
      case StageMode.err:
        _target = null;
        act('oops');
    }
    _wake();
  }

  /// 从待机出发时，重心和头的位置每一刻都不一样：待机的文件里写着这一刻接几号开头
  /// 最顺，剩下的一点差别用很短的淡入盖过去。
  void _leave(String name) {
    final c = _sprite.clip, table = c?.name == 'idle' ? c!.leave : '';
    final i = (_sprite.time * 10).floor();
    final best = table.isEmpty ? '0' : table[i % table.length];
    _sprite.play(best == '0' ? name : '${name}_$best');
  }

  void _land(double seconds) {
    _landing = seconds;
    _since = _t;
    _target = _facing(_place, _q);
    _wake();
  }

  /// 点到艾丽：挥挥手。
  void greet() {
    if (still || !const {'idle', 'look'}.contains(_sprite.clip?.name)) return;
    _rounds = 0;
    _sprite.play('hi');
    _wake();
  }

  bool hits(Offset p) {
    final l = _layout;
    if (l == null) return false;
    return (p.dx - l.foot.dx).abs() < l.person * .3 &&
        p.dy < l.foot.dy + 8 &&
        p.dy > l.foot.dy - l.person;
  }

  /// 页面看不见、App 在后台时停下来。
  void setRunning(bool value) {
    if (_running == value) return;
    _running = value;
    if (value) {
      _last = _watch.elapsed;
      _wake();
    } else {
      _ticker.stop();
      _timer?.cancel();
      _timer = null;
    }
  }

  void _wake() {
    if (_gone || !_running) return;
    if (still) {
      // 只解一帧，不走时间。
      _sprite.advance(0);
      return;
    }
    if (_smooth) {
      _timer?.cancel();
      _timer = null;
      if (!_ticker.isActive) {
        _last = _watch.elapsed;
        _ticker.start();
      }
    } else {
      if (_ticker.isActive) _ticker.stop();
      if (StagePace.slow && _sprite.shown?.clip.name == 'idle') return; // 停在这一格
      _timer ??= Timer(const Duration(milliseconds: 25), () {
        _timer = null;
        _step();
      });
    }
  }

  void _step() {
    if (_gone || !_running) return;
    final now = _watch.elapsed;
    final dt = math.min((now - _last).inMicroseconds / 1e6, .1);
    _last = now;
    tick(dt);
    _wake();
  }

  /// 往前走 [dt] 秒。
  void tick(double dt) {
    final moving = _planetMoving || _move.length > 0;
    final from = _q;
    _t += dt;
    double ease(double from, double to, double rate) =>
        from + (to - from) * (1 - math.exp(-dt * rate));
    final on = _mode == StageMode.on, go = _mode == StageMode.go;
    _on = ease(_on, on ? 1 : 0, 2.6);
    _go = ease(_go, go ? 1 : 0, 5.2);
    _pin = ease(_pin, on && _t - _since > .5 ? 1 : 0, 5.2);
    // 她的脚往后蹬多快，地面就走多快；去目的地的路上由下面那段转过去。
    final l = _layout;
    _spin = _target == null && l != null
        ? (_sprite.clip?.speedAt(_sprite.time) ?? 0) * l.person / l.radius
        : ease(_spin, 0, 3.2);
    _trail = ease(_trail, go ? 1.35 : 0, go ? 1.6 : 2.2);
    if (!on && _on < .004) _on = 0;
    if (!go && _trail < .003) _trail = 0;
    if (_spin < .002) _spin = 0;

    if (_spin > 0) {
      _q = _q * Quat.axis(_foot.cross(runWay(_foot)).unit, _spin * dt);
    }
    final target = _target;
    if (target != null) {
      // 一边减速一边转向目的地，速度没有突变。
      final e = (_t - _since) / _landing;
      final before = smooth(0, 1, (e - dt / _landing).clamp(0.0, 1.0));
      final after = smooth(0, 1, e);
      final part = before >= 1 ? 1.0 : (after - before) / (1 - before);
      _q = Quat.slerp(_q, target, part.clamp(0.0, 1.0));
      if (e >= 1) {
        _q = target;
        _target = null;
        _spin = 0;
      }
    }
    final turn = from.inverse * _q;
    _move = dt <= 0
        ? const V3(0, 0, 0)
        : V3(turn.x, turn.y, turn.z) * ((turn.w < 0 ? -2 : 2) / dt / 45);
    if (_move.length < .002) _move = const V3(0, 0, 0);
    final queue = _queueIn;
    if (queue != null) {
      final left = queue - dt;
      _queueIn = left <= 0 ? null : left;
      if (left <= 0) _sprite.play(_queued, blend: false);
    }
    _sprite.advance(dt);
    if (moving) {
      _planetDirty = true;
      notifyListeners();
    }
  }

  void _uniforms(double dpr, bool dark) {
    final s = _shader!, l = _layout!;
    final (x, y, z) = _q.basis;
    var i = 0;
    void put(double v) => s.setFloat(i++, v);
    void vec(V3 v) {
      put(v.x);
      put(v.y);
      put(v.z);
    }

    put(l.cx * dpr);
    put((l.limb + l.radius) * dpr);
    put(l.radius * dpr);
    put(_t % 1000);
    put(_on);
    put(_go);
    put(dark ? 1 : 0);
    put(_trail);
    put(_pin);
    put(dpr);
    vec(_move);
    vec(x);
    vec(y);
    vec(z);
    vec(_place);
    vec(_foot);
    vec(runWay(_foot) * -1);
  }

  void paint(Canvas canvas, Size size, double dpr, bool dark, double bottom) {
    final l = _layout;
    if (l == null) return;
    final top = math.max(0.0, l.limb - 130);
    final area = Rect.fromLTRB(0, top, size.width, math.min(size.height, bottom));
    if (area.height > 0) {
      if (_shader != null) {
        _paintPlanet(canvas, area, size, dpr, dark);
      } else if (_noShader) {
        canvas.drawCircle(
            Offset(l.cx, l.limb + l.radius),
            l.radius,
            Paint()
              ..color = dark ? const Color(0xFF0B3148) : const Color(0xFF2B82B0));
      }
    }
    _paintAili(canvas, l, dpr);
    if (_shader != null && _sprite.shown != null && !still) StagePace.start();
  }

  void _paintPlanet(
      Canvas canvas, Rect area, Size size, double dpr, bool dark) {
    void draw(Canvas c) {
      _uniforms(dpr, dark);
      c.save();
      c.scale(1 / dpr);
      c.drawRect(
          Rect.fromLTRB(area.left * dpr, area.top * dpr, area.right * dpr,
              area.bottom * dpr),
          Paint()..shader = _shader);
      c.restore();
    }

    if (_planetMoving && !still) {
      _planet?.dispose();
      _planet = null;
      // 画不动的机器上按一半的大小画，再放大：反正在动，看不出来。
      StagePace.slow ? _coarse(canvas, area, dpr, dark) : draw(canvas);
      return;
    }
    // 星球不动时只画一次，之后每帧直接贴图。
    final fresh = _planet != null &&
        !_planetDirty &&
        _planetSize == size &&
        _planetDpr == dpr &&
        _planetDark == dark;
    if (!fresh) {
      _planet?.dispose();
      _planet = null;
      final rec = ui.PictureRecorder();
      final c = Canvas(rec)
        ..scale(dpr)
        ..translate(-area.left, -area.top);
      draw(c);
      final picture = rec.endRecording();
      try {
        _planet = picture.toImageSync(
            math.max(1, (area.width * dpr).ceil()),
            math.max(1, (area.height * dpr).ceil()));
        _planetSize = size;
        _planetDpr = dpr;
        _planetDark = dark;
        _planetDirty = false;
      } catch (_) {
        draw(canvas);
        return;
      } finally {
        picture.dispose();
      }
    }
    final image = _planet!;
    canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        Rect.fromLTWH(area.left, area.top, image.width / dpr, image.height / dpr),
        Paint());
  }

  void _coarse(Canvas canvas, Rect area, double dpr, bool dark) {
    final k = dpr / 2;
    final w = (area.width * k).ceil(), h = (area.height * k).ceil();
    if (w < 1 || h < 1) return;
    _uniforms(k, dark);
    final rec = ui.PictureRecorder();
    Canvas(rec)
      ..translate(-area.left * k, -area.top * k)
      ..drawRect(
          Rect.fromLTRB(area.left * k, area.top * k, area.right * k,
              area.bottom * k),
          Paint()..shader = _shader);
    final picture = rec.endRecording();
    final image = picture.toImageSync(w, h);
    picture.dispose();
    canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
        Rect.fromLTWH(area.left, area.top, w / k, h / k),
        Paint()..filterQuality = FilterQuality.low);
    image.dispose();
  }

  /// 影子由这里画，不放进动作画面里：边缘才够柔，也能跟着每只脚的高低变淡。
  static const _shadow = ui.Color(0xFF061C2C);
  final _shade = Paint()
    ..shader = ui.Gradient.radial(Offset.zero, 1, [
      for (final a in const [1.0, .80, .46, .17, .04, 0.0])
        _shadow.withValues(alpha: a)
    ], const [0, .25, .5, .75, .9, 1]);

  void _paintShadow(Canvas canvas, StageLayout l) {
    final f = _sprite.shown;
    if (f == null) return;
    final k = l.person / f.clip.person, h = l.person;
    void spot(double x, double y, double rx, double ry, double alpha) {
      canvas
        ..save()
        ..translate(l.foot.dx + (x - f.clip.footX) * k,
            l.foot.dy + (y - f.clip.footY) * k)
        ..scale(rx, ry)
        ..drawCircle(Offset.zero, 1,
            _shade..color = Color.fromRGBO(0, 0, 0, alpha.clamp(0.0, 1.0)))
        ..restore();
    }

    var x = 0.0, y = 0.0, low = double.infinity, n = 0;
    for (final (fx, fy, lift) in f.clip.feetAt(f.index)) {
      final up = lift * k / h;
      spot(fx, fy, h * (.062 + up * .22), h * (.021 + up * .07),
          .50 / (1 + up * 16));
      x += fx;
      y += fy;
      low = math.min(low, up);
      n++;
    }
    if (n > 0) {
      spot(x / n, y / n, h * (.175 + low * .3), h * (.046 + low * .08),
          .24 / (1 + low * 6));
    }
  }

  void _paintAili(Canvas canvas, StageLayout l, double dpr) {
    final now = _sprite.clip;
    if (now != null) _sprite.scale = l.person / now.person * dpr;
    _paintShadow(canvas, l);
    void draw(SpriteFrame? f, double alpha, [double slant = 0]) {
      if (f == null || alpha <= 0) return;
      final k = l.person / f.clip.person;
      canvas.save();
      if (slant != 0) {
        canvas
          ..translate(0, l.foot.dy)
          ..skew(-slant, 0)
          ..translate(0, -l.foot.dy);
      }
      canvas.drawImageRect(
          f.image,
          Rect.fromLTWH(
              0, 0, f.image.width.toDouble(), f.image.height.toDouble()),
          Rect.fromLTWH(l.foot.dx - f.clip.footX * k,
              l.foot.dy - f.clip.footY * k, f.clip.width * k, f.clip.height * k),
          Paint()
            ..filterQuality = FilterQuality.medium
            ..color = Color.fromRGBO(255, 255, 255, alpha));
      canvas.restore();
    }

    // 换动作：新的先盖上来，旧的再退掉，中间没有变淡的一瞬间。
    final k = _sprite.under == null ? 1.0 : _sprite.cover;
    draw(_sprite.under, 1 - smooth(.45, 1, k));
    draw(_sprite.shown, smooth(0, .6, k), _sprite.slant);
  }

  @override
  void dispose() {
    _gone = true;
    _ticker.dispose();
    _timer?.cancel();
    _warming?.cancel();
    _sprite.dispose();
    _planet?.dispose();
    _shader?.dispose();
    super.dispose();
  }
}

class _StagePainter extends CustomPainter {
  _StagePainter(this.stage, this.dpr, this.dark, this.bottom)
      : super(repaint: stage);
  final StageController stage;
  final double dpr, bottom;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) =>
      stage.paint(canvas, size, dpr, dark, bottom);

  @override
  bool shouldRepaint(_StagePainter old) =>
      old.stage != stage ||
      old.dpr != dpr ||
      old.dark != dark ||
      old.bottom != bottom;
}

/// 用户大致在哪里：只看时区，不定位、不联网。
V3 homeByTimeZone(Duration offset) {
  final h = offset.inMinutes / 60;
  if (h >= 6.5 && h <= 9) return V3.geo(3.1, 101.7);
  return V3.geo(22, (h * 15).clamp(-179.0, 179.0));
}

V3 placeOf(String? country) {
  final p = countryPlaces[country?.trim().toUpperCase()];
  return p == null ? V3.geo(1.35, 103.8) : V3.geo(p.$1, p.$2);
}

class PlanetStage extends StatefulWidget {
  const PlanetStage({
    super.key,
    required this.mode,
    required this.layout,
    this.country,
    this.bottom,
    this.greet = false,
    this.label,
  });

  final StageMode mode;
  final StageLayout Function(Size size) layout;

  /// 目的地国家代码。
  final String? country;

  /// 这条线以下被面板挡住，不用画。
  final double? bottom;

  /// 一进来先挥手。
  final bool greet;
  final String? label;

  /// 测试里固定不动，免得定时器一直跑。
  static bool debugStill = false;

  @override
  State<PlanetStage> createState() => _PlanetStageState();
}

class _PlanetStageState extends State<PlanetStage>
    with SingleTickerProviderStateMixin {
  StageController? _stage;
  late final AppLifecycleListener _life;
  var _front = true;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onStateChange: (s) {
      _front = s == AppLifecycleState.resumed || s == AppLifecycleState.inactive;
      _sync();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = context.stillMotion || PlanetStage.debugStill;
    if (_stage == null) {
      _stage = StageController(vsync: this, still: still)
        ..start(
            mode: widget.mode,
            place: placeOf(widget.country),
            home: homeByTimeZone(DateTime.now().timeZoneOffset),
            wave: widget.greet);
    } else if (_stage!.still != still) {
      _stage!
        ..still = still
        .._settle()
        .._wake();
    }
    _sync();
  }

  void _sync() =>
      _stage?.setRunning(_front && mounted && TickerMode.valuesOf(context).enabled);

  @override
  void didUpdateWidget(PlanetStage old) {
    super.didUpdateWidget(old);
    _stage!.setMode(widget.mode, placeOf(widget.country));
  }

  @override
  void dispose() {
    StagePace.stop();
    _life.dispose();
    _stage?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final dark = context.skin.dark;
    return Semantics(
      image: true,
      label: widget.label,
      child: LayoutBuilder(builder: (context, box) {
        final size = box.biggest;
        _stage!.setLayout(widget.layout(size));
        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          excludeFromSemantics: true,
          onTapUp: (d) {
            if (_stage!.hits(d.localPosition)) _stage!.greet();
          },
          child: RepaintBoundary(
            child: CustomPaint(
              size: size,
              isComplex: true,
              willChange: true,
              painter: _StagePainter(
                  _stage!, dpr, dark, widget.bottom ?? size.height),
            ),
          ),
        );
      }),
    );
  }
}
