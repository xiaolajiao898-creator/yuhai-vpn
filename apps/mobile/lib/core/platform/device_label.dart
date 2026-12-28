import 'dart:io';

import 'package:flutter/services.dart';

/// 以前登记的设备只报了系统名，看不出是哪一台，换成能看懂的说法。
const _bare = {'android', 'windows', 'macos', 'ios', 'linux', 'unknown', ''};

/// 一台设备在界面上叫什么。
String deviceLabel({String? name, String? model, String? platform}) {
  for (final v in [name, model]) {
    final t = v?.trim() ?? '';
    if (!_bare.contains(t.toLowerCase())) return t;
  }
  return switch (platform?.toUpperCase()) {
    'ANDROID' => '安卓手机',
    'WINDOWS' => 'Windows 电脑',
    'MACOS' => 'Mac',
    'IOS' => 'iPhone',
    _ => '我的设备',
  };
}

/// 登记设备时报的型号，例如「Redmi K70」「Windows 11」。
/// 只用来让用户在「设备」里认出是哪一台，不含电脑名、用户名和序列号。
Future<String> readDeviceModel() async {
  if (Platform.isWindows) return windowsName(Platform.operatingSystemVersion);
  if (Platform.isAndroid) {
    try {
      final model = await const MethodChannel('yuhai/window')
          .invokeMethod<String>('deviceModel');
      final t = model?.trim() ?? '';
      // 服务端最多收 64 个字节。
      if (t.isNotEmpty) return t.length > 40 ? t.substring(0, 40) : t;
    } catch (_) {
      // 旧的原生外壳没有这个方法：和以前一样只报系统名。
    }
  }
  return Platform.operatingSystem;
}

/// `"Windows 11 Pro" 10.0 (Build 22631)` → `Windows 11`。
String windowsName(String version) =>
    RegExp(r'Windows (?:Server )?\d+').firstMatch(version)?[0] ?? 'Windows';

/// 登记用的系统版本。Windows 上是 `10.0.22631`，别的系统取第一段。
String systemVersion(String version) {
  final win = RegExp(r'(\d+\.\d+) \(Build (\d+)').firstMatch(version);
  final v = win == null ? version.split(' ').first : '${win[1]}.${win[2]}';
  return v.length > 32 ? v.substring(0, 32) : v;
}
