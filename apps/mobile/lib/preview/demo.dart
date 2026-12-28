import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/providers.dart';
import '../app/router.dart';
import '../core/storage/durable_id_store.dart';
import '../features/check/data/net_probes.dart';
import '../features/connection/presentation/connection_controller.dart';
import '../features/nodes/data/node_shortcuts.dart';
import '../features/nodes/data/nodes_api.dart';
import '../features/payment/presentation/pay_page.dart';
import '../features/settings/data/connection_preferences.dart';
import '../features/settings/data/device_removal_auth.dart';
import 'demo_engine.dart';
import 'preview_api.dart';
import 'scenario.dart';

class _DemoAuth extends DeviceRemovalAuthenticator {
  @override
  Future<bool> confirmIdentity() async => true;
}

/// 用示例数据跑真正的 App：页面、路由、连接逻辑都是正式的那一套，
/// 只把网络、存储和 VPN 引擎换成假的。
Future<List<Override>> demoOverrides(DemoScenario scenario) async {
  final store =
      PreviewSessionStore(signedIn: scenario.account != DemoAccount.signedOut);
  final key = await DemoFundKey.create();
  final api = PreviewApi(store, scenario, fundKey: key);
  final desktop =
      scenario.desktop ?? defaultTargetPlatform == TargetPlatform.windows;
  return [
    appVersionProvider.overrideWithValue('2.0.0+200'),
    desktopUiProvider.overrideWithValue(desktop),
    // 实测台用正式的隧道引擎和网络测试，别的情况都是假的。
    if (scenario.lab == null) ...[
      nodeDemoModeProvider.overrideWithValue(true),
      vpnDemoModeProvider.overrideWithValue(true),
      vpnEngineProvider.overrideWith((ref) {
        final engine = DemoVpnEngine(scenario);
        ref.onDispose(engine.dispose);
        return engine;
      }),
      netProbesProvider.overrideWithValue(DemoProbes(scenario.net)),
    ],
    fundKeysProvider.overrideWithValue({DemoFundKey.id: key.publicKey}),
    sessionStoreProvider.overrideWithValue(store),
    durableIdStoreProvider.overrideWithValue(MemoryDurableIdStore()),
    apiClientProvider.overrideWithValue(api),
    deviceKeyProvider.overrideWithValue(PreviewDeviceKey()),
    connectionPreferencesStoreProvider.overrideWithValue(
        PreviewPreferencesStorage(ConnectionPreferences(
            appearance: switch (scenario.theme) {
      'dark' => AppearancePreference.dark,
      'light' => AppearancePreference.light,
      _ => AppearancePreference.system,
    }))),
    nodeShortcutsStoreProvider
        .overrideWithValue(MemoryNodeShortcutsStorage()),
    deviceRemovalAuthProvider.overrideWithValue(_DemoAuth()),
  ];
}
