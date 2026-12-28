import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// 这台设备画得动吗。
///
/// 没有显卡加速的电脑（虚拟机、远程桌面、很旧的机器），画面全靠 CPU 一点点算，一帧要将近 100 毫秒：
/// 艾丽只是站着，也要一直占掉两个核。量出来是这种机器，就只在换动作时动，站着的时候停住。
///
/// 只量舞台开着的时候画的头几十帧，量完就不再量。
class StagePace {
  StagePace._();

  /// 画不动。
  static bool get slow => _slow ?? false;
  static bool? _slow;

  /// 头几帧要准备着色器、解图片，慢是正常的，不算。
  static const _skip = 10, _enough = 30;
  static const _limit = Duration(milliseconds: 45);

  static final _took = <Duration>[];
  static var _seen = 0, _watching = 0;

  static void start() {
    if (_slow != null || _watching++ > 0) return;
    SchedulerBinding.instance.addTimingsCallback(_timings);
  }

  static void stop() {
    if (_watching == 0 || --_watching > 0) return;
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
      _slow = _took[_enough ~/ 2] > _limit;
      _took.clear();
      if (_watching > 0) {
        _watching = 0;
        SchedulerBinding.instance.removeTimingsCallback(_timings);
      }
    }
  }

  @visibleForTesting
  static void reset([bool? slow]) {
    _slow = slow;
    _seen = 0;
    _took.clear();
  }
}
