import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../platform/vpn/windows_system_tools.dart';
import 'support_config.dart';

/// 打开客服的 Telegram 对话。装了 Telegram 就直接进对话，没装就用浏览器打开。
/// 打不开返回 false，由界面改成复制链接。
Future<bool> openSupport() async {
  if (kIsWeb || !kSupportAvailable) return false;
  try {
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return await const MethodChannel('yuhai/vpn')
                .invokeMethod<bool>('openTelegram', {'user': kSupportUser}) ??
            false;
      case TargetPlatform.windows:
        // App 以管理员身份运行。交给已经开着的资源管理器去打开，浏览器就还是普通权限。
        await Process.start('${windowsSystemRoot()}\\explorer.exe', [kSupportUrl]);
        return true;
      default:
        return false;
    }
  } catch (_) {
    return false;
  }
}
