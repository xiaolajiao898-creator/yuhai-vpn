import 'dart:ffi';

import 'package:ffi/ffi.dart';

/// 这个程序从启动到现在一共用了多少 CPU，几个核同时在忙就加在一起。问不到返回 null。
Duration? windowsCpuTime() {
  // 启动时刻、退出时刻、内核态、用户态，单位都是 100 纳秒。
  final t = calloc<Uint64>(4);
  try {
    if (_processTimes(-1, t, t + 1, t + 2, t + 3) == 0) return null;
    return Duration(microseconds: (t[2] + t[3]) ~/ 10);
  } catch (_) {
    return null;
  } finally {
    calloc.free(t);
  }
}

/// 第一个参数填 -1，就是问「我自己」。
final _processTimes = DynamicLibrary.open('kernel32.dll').lookupFunction<
    Int32 Function(IntPtr, Pointer<Uint64>, Pointer<Uint64>, Pointer<Uint64>,
        Pointer<Uint64>),
    int Function(int, Pointer<Uint64>, Pointer<Uint64>, Pointer<Uint64>,
        Pointer<Uint64>)>('GetProcessTimes');
