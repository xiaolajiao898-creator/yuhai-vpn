import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'features/settings/presentation/about_page.dart'
    show registerBundledLicenses;
import 'platform/windows_cpu.dart';
import 'preview/control.dart';
import 'preview/demo.dart';
import 'preview/scenario.dart';
import 'ui/stage/pace.dart';

/// 演示入口。正式入口 main.dart 不引用 preview 目录。
///
/// 看哪种情况由参数决定：网页写在地址里，Windows 写在程序后面，
/// 例如 `yuhai_vpn.exe "account=trialEnded&theme=dark"`。
Future<void> main([List<String> args = const []]) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kIsWeb) HttpOverrides.global = _NoNetwork();
  registerBundledLicenses();
  if (!kIsWeb && Platform.isWindows) StagePace.cpu = windowsCpuTime;
  final scenario = DemoScenario.fromQuery(kIsWeb
      ? Uri.base.queryParameters
      : Uri.splitQueryString(args.firstOrNull ?? ''));
  if (!kIsWeb && Platform.isAndroid) {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }
  final app = ProviderContainer(overrides: await demoOverrides(scenario));
  if (scenario.control > 0) {
    await PreviewControl(app, scenario).open(scenario.control);
  }
  runApp(UncontrolledProviderScope(
      container: app,
      child: _PhoneEdges(
          top: scenario.top, bottom: scenario.bottom, child: const YuhaiApp())));
}

/// 演示时不碰真的服务器：检查更新这类请求一律当作断网。
/// 隧道引擎不走这里，实测台照样能连。
class _NoNetwork extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      throw const SocketException('演示版不联网');
}

/// 网页里没有状态栏和手势条，演示时按真手机的尺寸留出来。
class _PhoneEdges extends StatelessWidget {
  const _PhoneEdges(
      {required this.top, required this.bottom, required this.child});
  final double top, bottom;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (top == 0 && bottom == 0) return child;
    final edge = EdgeInsets.only(top: top, bottom: bottom);
    return MediaQuery(
        data: MediaQuery.of(context).copyWith(padding: edge, viewPadding: edge),
        child: child);
  }
}
