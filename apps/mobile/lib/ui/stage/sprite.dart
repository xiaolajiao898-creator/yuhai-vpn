import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

/// 艾丽的一段动作：一串透明画面打包成一个文件。
///
/// 文件格式（tool/design/pack_sprites.py 生成）：
/// 4 字节小端长度 + JSON 头 + 每一帧的 WebP 依次相接。
/// 头里有 fps、loop、人物比例、每帧长度，以及播完接哪一段、从第几秒接。
///
/// 时间按「格」走，一秒 fps 格。动得快的地方每格一帧，动得慢的地方几格才一帧：
/// `t` 是每一帧从第几格开始，`total` 是一共几格；没有这两项就是一格一帧。
class SpriteClip {
  SpriteClip._(this.name, this._data, Map<String, dynamic> h, int start)
      : fps = (h['fps'] as num).toDouble(),
        loop = h['loop'] as bool,
        width = (h['w'] as num).toDouble(),
        height = (h['h'] as num).toDouble(),
        footX = (h['fx'] as num).toDouble(),
        footY = (h['fy'] as num).toDouble(),
        person = (h['ph'] as num).toDouble(),
        next = h['next'] as String?,
        nextAt = (h['at'] as num?)?.toDouble() ?? 0,
        fromStanding = (h['stand'] as num?)?.toDouble() ?? 0,
        leave = h['leave'] as String? ?? '',
        _speedRate = (h['vr'] as num?)?.toDouble() ?? (h['fps'] as num).toDouble(),
        _speed = [for (final v in h['v'] as List? ?? const []) (v as num).toDouble()],
        _feet = (h['feet'] as List? ?? const []).cast<int>(),
        _lean = (h['lean'] as List? ?? const []).cast<int>() {
    var p = start;
    for (final n in (h['sizes'] as List).cast<int>()) {
      _offsets.add(p);
      p += n;
    }
    _offsets.add(p);
    final starts = (h['t'] as List?)?.cast<int>();
    ticks = (h['total'] as int?) ?? count;
    _frames = Uint16List(ticks);
    for (var tick = 0, i = 0; tick < ticks; tick++) {
      while (i + 1 < count && (starts?[i + 1] ?? i + 1) <= tick) {
        i++;
      }
      _frames[tick] = i;
    }
  }

  final String name;
  final ByteData _data;
  final double fps;
  final bool loop;

  /// 一共几格，和每一格该看到第几帧。
  late final int ticks;
  late final Uint16List _frames;

  /// 播到 [t] 秒是第几格。屏幕刷新的时刻有零点几毫秒的误差，正好卡在换帧那一刻
  /// 会一帧停、一帧跳，往后让一点。
  int tickAt(double t) => (t * fps + .15).floor();

  /// 播到 [t] 秒该看到第几帧；不循环的动作播完停在最后一帧。
  int frameAt(double t) {
    final tick = tickAt(t);
    return _frames[loop ? tick % ticks : tick.clamp(0, ticks - 1)];
  }

  /// 待机时每 0.1 秒一个数字：这一刻要起跑或者挥手，用几号开头接得最顺。
  final String leave;

  /// 画布大小、脚在画布里的位置、人高，单位都是画面像素。
  final double width, height, footX, footY, person;

  /// 播完自动接的下一段，以及从它的第几秒开始。
  final String? next;
  final double nextAt;

  /// 这一段默认从跑步的姿势接过来；站着的时候要播，就从这一秒开始。
  final double fromStanding;

  final double _speedRate;
  final List<double> _speed;
  final List<int> _feet, _lean;

  /// 第 [index] 帧里胸口比站的位置偏左还是偏右多少（人高的倍数，右为正）。
  double leanAt(int index) =>
      index < _lean.length ? _lean[index] / person : 0;

  /// 播到 [t] 秒时地面该往后走多快（人高/秒）。星球照这个速度转，脚就不会打滑。
  double speedAt(double t) {
    if (_speed.isEmpty) return 0;
    final x = (t * _speedRate).clamp(0.0, _speed.length - 1.0);
    final i = x.floor();
    final j = i + 1 < _speed.length ? i + 1 : i;
    return _speed[i] + (_speed[j] - _speed[i]) * (x - i);
  }

  /// 第 [index] 帧里两只脚的影子：画在哪、脚离地多高（画面像素）。
  Iterable<(double x, double y, double lift)> feetAt(int index) sync* {
    for (var i = index * 6; i < index * 6 + 6 && i + 2 < _feet.length; i += 3) {
      yield (_feet[i].toDouble(), _feet[i + 1].toDouble(), _feet[i + 2].toDouble());
    }
  }

  final _offsets = <int>[];
  int get count => _offsets.length - 1;
  double get seconds => ticks / fps;

  /// [scale]：画到屏幕上时，素材的一个像素对应几个屏幕像素。
  /// 比素材小不少的时候（多半是电脑），解码时就直接缩到要用的大小：
  /// 边缘干净，内存和显存也只用几分之一。
  Future<ui.Image> decode(int index, {double scale = 1}) async {
    final bytes = _data.buffer.asUint8List(
        _data.offsetInBytes + _offsets[index],
        _offsets[index + 1] - _offsets[index]);
    final small = !kIsWeb && scale > 0 && scale < .85;
    final codec = await ui.instantiateImageCodec(bytes,
        targetWidth: small ? math.max(1, (width * scale).round()) : null,
        targetHeight: small ? math.max(1, (height * scale).round()) : null);
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  static final _cache = <String, Future<SpriteClip>>{};
  static final _loaded = <String, SpriteClip>{};

  /// 已经读进内存的那一段；还没读好就是空。
  static SpriteClip? ready(String name) => _loaded[name];

  static Future<SpriteClip> load(String name, {AssetBundle? bundle}) =>
      _cache[name] ??= _read(name, bundle ?? rootBundle).catchError((Object e) {
        _cache.remove(name);
        throw e;
      });

  static Future<SpriteClip> _read(String name, AssetBundle bundle) async {
    final data = await bundle.load('assets/aili/$name.bin');
    final n = data.getUint32(0, Endian.little);
    final head = jsonDecode(utf8.decode(
            data.buffer.asUint8List(data.offsetInBytes + 4, n)))
        as Map<String, dynamic>;
    return _loaded[name] = SpriteClip._(name, data, head, 4 + n);
  }
}

/// 一帧画面，和它来自哪一段（每段画布大小不同）。
class SpriteFrame {
  const SpriteFrame(this.clip, this.image, this.index);
  final SpriteClip clip;
  final int index;
  final ui.Image image;
}

/// 按时间放动作：提前解好后面几帧，解码慢了就停在上一帧，不会闪空。
class SpritePlayer {
  SpritePlayer({required this.onFrame, this.onLoop});

  /// 画面换了一帧，需要重画。
  final void Function() onFrame;

  /// 循环的动作走完一遍、正好回到开头。
  final void Function(String name)? onLoop;

  /// 往后多解几帧备着：跑步一秒 60 帧，解慢一两帧也不会卡。
  static const _ahead = 5;

  /// 现在画多大：素材的一个像素对应几个屏幕像素。每次画的时候告诉它，之后解码就按这个大小。
  double scale = 1;

  SpriteClip? _clip;
  double _time = 0;
  int _token = 0;
  bool _disposed = false;

  SpriteFrame? _shown;
  int _shownIndex = -1;

  /// 新动作的第一帧还没到，先留着旧画面。
  var _waiting = true, _blend = false, _align = false;

  /// 换动作时，旧画面垫在下面，新画面很快盖上来。
  SpriteFrame? _under;
  double _cover = 1;

  /// 换动作的一刻，新旧两个姿势身体偏的位置差多少；新画面先歪到旧的位置，再慢慢回正，
  /// 这样看起来是她自己挪过去的，不是两张图叠在一起。
  double _shift = 0, _shiftTime = 0;
  static const _shiftSeconds = .32, _chest = .74;

  /// 现在要把画面往右斜多少（每一份身高对应的横移），脚下不动。
  double get slant {
    if (_shift == 0) return 0;
    final x = (_shiftTime / _shiftSeconds).clamp(0.0, 1.0);
    return _shift * (1 - x * x * (3 - 2 * x)) / _chest;
  }

  final _ready = SplayTreeMap<int, ui.Image>();
  final _pending = <int>{};

  SpriteClip? get clip => _clip;
  double get time => _time;
  SpriteFrame? get shown => _shown;
  SpriteFrame? get under => _under;
  double get cover => _cover;

  /// 下一次循环回到开头还要多久；不是循环动作返回 0。
  double get untilLoop {
    final c = _clip;
    if (c == null || !c.loop) return 0;
    final left = c.seconds - _time % c.seconds;
    return left == c.seconds ? 0 : left;
  }

  /// [cut]：两个姿势已经很接近，直接换，不叠着淡入。
  /// [standing]：现在站着没跑，跳过这一段开头「从跑步接过来」的部分。
  Future<void> play(String name,
      {double at = 0,
      bool blend = true,
      bool cut = false,
      bool standing = false}) async {
    final token = ++_token;
    var clip = SpriteClip.ready(name);
    if (clip == null) {
      try {
        clip = await SpriteClip.load(name);
      } catch (_) {
        return; // 素材缺失时保持原来的画面，不影响连接。
      }
      if (_disposed || token != _token) return;
    }
    _swap(clip, standing ? clip.fromStanding : at,
        blend: blend && !cut, align: blend);
  }

  /// 接下来多半要放的那一段：先把头几帧解好，换过去的时候才不会停一下。
  SpriteClip? _spareClip;
  int _spareFrom = 0;
  final _spare = <int, ui.Image>{};

  Future<void> prepare(String name, {double at = 0}) async {
    final SpriteClip clip;
    try {
      clip = SpriteClip.ready(name) ?? await SpriteClip.load(name);
    } catch (_) {
      return;
    }
    final from = clip.frameAt(at);
    if (_disposed || (identical(clip, _spareClip) && from == _spareFrom)) {
      return;
    }
    _dropSpare();
    _spareClip = clip;
    _spareFrom = from;
    for (var i = from; i < from + _ahead && i < clip.count; i++) {
      final index = i;
      clip.decode(index, scale: scale).then((image) {
        final wanted = !_disposed &&
            identical(clip, _spareClip) &&
            from == _spareFrom &&
            !_spare.containsKey(index);
        wanted ? _spare[index] = image : image.dispose();
      }, onError: (_) {});
    }
  }

  void _dropSpare() {
    for (final image in _spare.values) {
      image.dispose();
    }
    _spare.clear();
    _spareClip = null;
  }

  void _swap(SpriteClip clip, double at,
      {required bool blend, bool align = false}) {
    _clip = clip;
    _time = at;
    for (final image in _ready.values) {
      image.dispose();
    }
    _ready.clear();
    _pending.clear();
    _waiting = true;
    _blend = blend;
    _align = align;
    _shownIndex = -1;
    if (identical(clip, _spareClip)) {
      _ready.addAll(_spare);
      _spare.clear();
      _spareClip = null;
    }
    _pull();
    if (_ready.isNotEmpty) _show();
    final next = clip.next;
    if (next != null) prepare(next, at: clip.nextAt);
  }

  int get _index => _clip!.frameAt(_time);

  void advance(double dt) {
    final c = _clip;
    if (c == null || _disposed) return;
    // 新动作的第一帧还没解出来时先等着，免得一上来就跳帧。
    if (!_waiting) {
      final turn = c.loop ? c.tickAt(_time) ~/ c.ticks : 0;
      _time += dt;
      if (c.loop && c.tickAt(_time) ~/ c.ticks > turn) {
        onLoop?.call(c.name);
        // 在回到开头的这一刻换了别的动作：剩下的交给新动作。
        if (!identical(c, _clip)) return;
      }
    }
    if (_shift != 0 && !_waiting) {
      _shiftTime += dt;
      if (_shiftTime >= _shiftSeconds) _shift = 0;
      onFrame();
    }
    if (_under != null) {
      _cover += dt / .1;
      if (_cover >= 1) {
        _cover = 1;
        _under!.image.dispose();
        _under = null;
      }
      onFrame();
    }
    if (!c.loop && c.next != null && c.tickAt(_time) >= c.ticks) {
      final over = math.max(0.0, _time - c.seconds);
      final next = c.next!, at = c.nextAt + over;
      _time = c.seconds - 1e-3;
      final clip = SpriteClip.ready(next);
      if (clip != null) {
        _token++;
        _swap(clip, at, blend: false);
        return;
      }
      final token = ++_token;
      SpriteClip.load(next).then((clip) {
        if (!_disposed && token == _token) _swap(clip, at, blend: false);
      }, onError: (_) {});
    }
    _show();
    _pull();
  }

  void _show() {
    final c = _clip!;
    final want = _index;
    if (want == _shownIndex) return;
    // 正好那一帧还没解出来时，用最近的前一帧顶上：慢的手机画面会少几帧，但不会停住。
    int age(int i) => c.loop ? (want - i) % c.count : want - i;
    final shownAge = _waiting ? 9 : age(_shownIndex);
    int? pick;
    for (final i in _ready.keys) {
      final a = age(i);
      if (a >= 0 && a < shownAge && (pick == null || a < age(pick))) pick = i;
    }
    final image = pick == null ? null : _ready.remove(pick);
    if (image == null) return;
    final old = _shown;
    if (_waiting && _align && old != null) {
      _shift = old.clip.leanAt(old.index) + slant * _chest - c.leanAt(pick!);
      _shiftTime = 0;
    }
    if (_waiting && _blend && old != null) {
      _under?.image.dispose();
      _under = old;
      _cover = 0;
    } else {
      old?.image.dispose();
    }
    _waiting = false;
    _shown = SpriteFrame(c, image, pick!);
    _shownIndex = pick;
    // 已经过去的帧扔掉。
    _ready.removeWhere((i, img) {
      final ahead = c.loop ? (i - pick!) % c.count : i - pick!;
      final stale = ahead < 0 || ahead > _ahead + 1;
      if (stale) img.dispose();
      return stale;
    });
    onFrame();
  }

  void _pull() {
    final c = _clip;
    if (c == null) return;
    final from = _index;
    for (var k = 0; k < _ahead; k++) {
      final i = c.loop ? (from + k) % c.count : from + k;
      // 解码跟不上时不再往上堆。
      if (i >= c.count || _pending.length >= _ahead) break;
      if (i == _shownIndex || _ready.containsKey(i) || !_pending.add(i)) {
        continue;
      }
      final owner = c;
      c.decode(i, scale: scale).then((image) {
        _pending.remove(i);
        if (_disposed || !identical(owner, _clip) || _ready.containsKey(i)) {
          image.dispose();
          return;
        }
        _ready[i] = image;
        if (_waiting) _show();
      }, onError: (_) {
        _pending.remove(i);
      });
    }
  }

  void dispose() {
    _disposed = true;
    _token++;
    for (final image in _ready.values) {
      image.dispose();
    }
    _ready.clear();
    _dropSpare();
    _shown?.image.dispose();
    _under?.image.dispose();
    _shown = _under = null;
  }
}
