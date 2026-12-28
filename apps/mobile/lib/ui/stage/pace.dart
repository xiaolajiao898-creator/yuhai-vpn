import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// 这台设备画得动吗。
///
/// 没有显卡加速的电脑（虚拟机、远程桌面、很旧的机器），画面全靠 CPU 一点点算：艾丽只是站着，
/// 窗口每秒重画二十几次，就要一直占掉一个半核。量出来是这种机器，就只在换动作时动，站着的时候停住。
///
/// 舞台真的画出来以后才开始量。刚打开时星球和人都还没有，画得飞快，量了不算数。
class StagePace {
  StagePace._();

  /// 画不动。
  static bool get slow => _slow ?? false;
  static bool? _slow;

  /// 这个程序到现在用了多少 CPU，Windows 上由入口给。给了就看每画一帧用掉多少 CPU：替显卡干活的是
  /// 系统另外开的线程，Flutter 报的画图时间里看不到，只有几毫秒。没给就看画图时间。
  static Duration? Function()? cpu;

  /// 一轮量 30 帧。头几帧要准备着色器、解图片，慢是正常的，不算。
  static const _skip = 10, _enough = 30;

  /// 看画图时间：一帧超过这么久就是画不动。
  static const _limit = Duration(milliseconds: 45);

  /// 看 CPU：没有显卡时实测一帧用掉 60～90 毫秒，有显卡时几毫秒。
  static const _cpuLimit = Duration(milliseconds: 35);

  /// 连着三轮都不慢，才算画得动，不再量。
  static const _rounds = 3;

  static final _took = <Duration>[];
  static var _seen = 0, _fine = 0, _heavy = 0, _on = false;
  static Duration? _last;
  static var _used = Duration.zero;

  /// 舞台每画一次都可以调，已经在量、或者已经有结论就什么都不做。
  static void start() {
    if (_slow != null || _on) return;
    _on = true;
    _clear();
    SchedulerBinding.instance.addTimingsCallback(_timings);
  }

  static void stop() {
    if (!_on) return;
    _on = false;
    SchedulerBinding.instance.removeTimingsCallback(_timings);
  }

  static void _clear() {
    _seen = 0;
    _took.clear();
    _last = null;
    _used = Duration.zero;
  }

  static void _timings(List<FrameTiming> frames) {
    final total = cpu?.call();
    total == null
        ? note([for (final f in frames) f.rasterDuration])
        : noteCpu(frames.length, total);
  }

  /// 每一帧画了多久。
  static void note(List<Duration> raster) {
    for (final d in raster) {
      if (_slow != null) return;
      if (++_seen > _skip) _took.add(d);
      if (_took.length < _enough) continue;
      _took.sort();
      final slow = _took[_enough ~/ 2] > _limit;
      _took.clear();
      _judge(slow, slow ? 1 : _rounds);
    }
  }

  /// 又画了 [frames] 帧，到现在一共用了 [total] 的 CPU。启动时别的事也在用 CPU，所以慢也要连着三轮才算。
  static void noteCpu(int frames, Duration total) {
    if (_slow != null) return;
    final last = _last;
    _last = total;
    if (last == null) return;
    _seen += frames;
    _used += total - last;
    if (_seen < _enough) return;
    final slow = _used > _cpuLimit * _seen;
    _seen = 0;
    _used = Duration.zero;
    _judge(slow, _rounds);
  }

  static void _judge(bool slow, int rounds) {
    slow ? _fine = 0 : _heavy = 0;
    if ((slow ? ++_heavy : ++_fine) < rounds) return;
    _slow = slow;
    stop();
  }

  @visibleForTesting
  static void reset([bool? slow]) {
    stop();
    _slow = slow;
    _fine = _heavy = 0;
    _clear();
  }
}
