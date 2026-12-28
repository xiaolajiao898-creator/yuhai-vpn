import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'app/app_version.dart';
import 'app/register_smoke.dart';
import 'features/settings/presentation/about_page.dart'
    show registerBundledLicenses;
import 'platform/windows_cpu.dart';
import 'ui/stage/pace.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.environment['YH_SMOKE_REGISTER'] == '1') {
    exit(await runRegisterSmoke());
  }
  registerBundledLicenses();
  if (Platform.isWindows) StagePace.cpu = windowsCpuTime;
  // 画面铺到状态栏和手势条底下，首页的天空才是完整的。
  if (Platform.isAndroid) {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }
  // 请求头 X-App-Version、设置页和关于页都用安装包里真实的版本号。
  final version = await readAppVersion();
  runApp(ProviderScope(
      overrides: [appVersionProvider.overrideWithValue(version)],
      child: const YuhaiApp()));
}
