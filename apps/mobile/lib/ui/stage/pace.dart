import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// 这台设备画得动吗。
///
/// 没有显卡加速的电脑（虚拟机、远程桌面、很旧的机器），画面全靠 CPU 一点点算，一帧要将近 100 毫秒：
/// 艾丽只是站着，也要一直占掉两个核。量出来是这种机器，就只在换动作时动，站着的时候停住。
///
/// 舞台真的画出来以后才开始量。刚打开时星球和人都还没有，画得飞快，量了不算数。
class StagePace {
  StagePace._();

  /// 画不动。
  static bool get slow => _slow ?? false;
  static bool? _slow;

  /// 一轮量 30 帧，看中间那一帧。头几帧要准备着色器、解图片，慢是正常的，不算。
  static const _skip = 10, _enough = 30;
  static const _limit = Duration(milliseconds: 45);

  /// 连着三轮都不慢，才算画得动，不再量。
  static const _rounds = 3;

  static final _took = <Duration>[];
  static var _seen = 0, _fine = 0, _on = false;

  /// 舞台每画一次都可以调，已经在量、或者已经有结论就什么都不做。
  static void start() {
    if (_slow != null || _on) return;
    _on = true;
    _seen = 0;
    _took.clear();
    SchedulerBinding.instance.addTimingsCallback(_timings);
  }

  static void stop() {
    if (!_on) return;
    _on = false;
    SchedulerBinding.instance.removeTimingsCallback(_timings);
  }

  static void _timings(List<FrameTiming> frames) =>
      note([for (final f in frames) f.rasterDuration]);

  /// 每一帧画了多久。
  static void note(List<Duration> raster) {
    for (final d in raster) {
      if (_slow != null) return;
      if (++_seen > _skip) _took.add(d);
      if (_took.length < _enough) continue;
      _took.sort();
      final slow = _took[_enough ~/ 2] > _limit;
      _took.clear();
      if (!slow && ++_fine < _rounds) continue;
      _slow = slow;
      stop();
    }
  }

  @visibleForTesting
  static void reset([bool? slow]) {
    stop();
    _slow = slow;
    _seen = _fine = 0;
    _took.clear();
  }
}
