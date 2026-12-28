import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import 'windows_system_tools.dart';

/// 网卡名换成系统内部编号（NET_LUID）。没有这张网卡返回 null。
int? windowsInterfaceLuid(String alias) {
  if (!Platform.isWindows || alias.isEmpty) return null;
  final name = alias.toNativeUtf16();
  final luid = calloc<Uint64>();
  try {
    return _ipHelper.luidOf(name, luid) == 0 && luid.value != 0
        ? luid.value
        : null;
  } catch (_) {
    return null;
  } finally {
    calloc.free(name);
    calloc.free(luid);
  }
}

/// 隧道网卡收了多少、发了多少。rx 是系统从网卡收到的（下行），tx 是系统送进网卡的（上行）。
/// 连着的时候每秒读一次，所以直接问系统，不另外开程序，也不开本机 API 端口。
/// 网卡不在了返回 null。
Future<({int rx, int tx})?> readWindowsAdapterStats(String name) async {
  final luid = windowsInterfaceLuid(name);
  if (luid == null) return null;
  // 按 8 字节对齐分配。开头 8 个字节填网卡编号，系统照它查这一张。
  final row = calloc<Uint64>(_rowBytes ~/ 8)..value = luid;
  try {
    if (_ipHelper.entry(row.cast()) != 0) return null;
    return (rx: row[_inOctets ~/ 8], tx: row[_outOctets ~/ 8]);
  } catch (_) {
    return null;
  } finally {
    calloc.free(row);
  }
}

/// 64 位 Windows 上 `MIB_IF_ROW2` 的长度，和其中 InOctets、OutOctets 的位置。
const _rowBytes = 1352, _inOctets = 1208, _outOctets = 1280;

final _ipHelper = _IpHelper(
    DynamicLibrary.open('${windowsSystemRoot()}\\System32\\iphlpapi.dll'));

class _IpHelper {
  _IpHelper(DynamicLibrary dll)
      : luidOf = dll.lookupFunction<
            Uint32 Function(Pointer<Utf16>, Pointer<Uint64>),
            int Function(Pointer<Utf16>, Pointer<Uint64>)>(
            'ConvertInterfaceAliasToLuid'),
        entry = dll.lookupFunction<Uint32 Function(Pointer<Void>),
            int Function(Pointer<Void>)>('GetIfEntry2');

  final int Function(Pointer<Utf16>, Pointer<Uint64>) luidOf;
  final int Function(Pointer<Void>) entry;
}
