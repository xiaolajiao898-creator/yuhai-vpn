import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/connection/presentation/connection_controller.dart';
import '../features/nodes/data/node_selection.dart';
import '../features/settings/data/connection_preferences.dart';
import '../features/update/update_flow.dart';
import '../platform/window_chrome.dart';
import '../ui/material.dart';
import '../ui/theme.dart';
import '../ui/ui.dart';
import '../ui/zh.dart';
import 'app_tray.dart';
import 'router.dart';

class YuhaiApp extends ConsumerWidget {
  const YuhaiApp({super.key});

  static final _light = buildYhTheme(YhSkin.light);
  static final _dark = buildYhTheme(YhSkin.darkSkin);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 把上次选的线路读回来。
    ref.watch(selectedNodeHydrationProvider);
    return MaterialApp.router(
      title: '宇海VPN',
      theme: _light,
      darkTheme: _dark,
      themeMode: switch (ref.watch(appearanceProvider)) {
        AppearancePreference.system => ThemeMode.system,
        AppearancePreference.light => ThemeMode.light,
        AppearancePreference.dark => ThemeMode.dark,
      },
      localizationsDelegates: const [ZhLocalizations()],
      routerConfig: ref.watch(routerProvider),
      debugShowCheckedModeBanner: false,
      builder: (context, child) => UpdateScheduler(
        navigator: ref.watch(rootNavigatorKeyProvider),
        engine: ref.watch(vpnEngineProvider),
        child: WindowChrome(
            child: AppTray(child: child ?? const SizedBox.shrink())),
      ),
    );
  }
}
