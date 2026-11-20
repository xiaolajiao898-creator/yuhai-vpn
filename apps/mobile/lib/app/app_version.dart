import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// 当前安装包的版本「版本名+构建号」，比如 1.0.5+160。
/// main() 启动时用 PackageInfo 读出来覆盖这个 provider；读不到时是 unknown。
/// 以前这里写死 1.0.0+100，服务端日志和连接诊断里所有客户端都像同一个版本。
final appVersionProvider = Provider<String>((_) => unknownAppVersion);

const unknownAppVersion = 'unknown';

/// 读安装包自己的版本号（Android 读 versionName/versionCode，Windows 读 exe 的版本资源）。
Future<String> readAppVersion() async {
  try {
    final info = await PackageInfo.fromPlatform();
    return formatAppVersion(info.version, info.buildNumber);
  } catch (_) {
    return unknownAppVersion;
  }
}

/// 拼成「版本名+构建号」，只留可打印 ASCII，最多 32 个字符（服务端也按这个截）。
String formatAppVersion(String version, String build) {
  final v = version.trim();
  final b = build.trim();
  final raw = b.isEmpty ? v : '$v+$b';
  final clean = raw.replaceAll(RegExp(r'[^\x21-\x7e]'), '');
  if (clean.isEmpty) return unknownAppVersion;
  return clean.length > 32 ? clean.substring(0, 32) : clean;
}

/// 版本串里的构建号；没有或不是数字时为 0。
int buildNumberOf(String appVersion) =>
    int.tryParse(appVersion.split('+').last) ?? 0;
