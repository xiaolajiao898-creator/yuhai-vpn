
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuhai_vpn/app/routes.dart';
import 'package:yuhai_vpn/core/safe_link.dart';
import 'package:yuhai_vpn/features/settings/data/connection_preferences.dart';
import 'package:yuhai_vpn/features/settings/presentation/connection_settings_page.dart';
import 'package:yuhai_vpn/ui/ui.dart';

import 'support/harness.dart';

class _Store implements ConnectionPreferencesStorage {
  ConnectionPreferences value = const ConnectionPreferences();
  bool failLoad = false, failSave = false;

  @override
  Future<ConnectionPreferences> load() async {
    if (failLoad) throw StateError('storage');
    return value;
  }

  @override
  Future<void> save(ConnectionPreferences preferences) async {
    if (failSave) throw StateError('storage');
    value = preferences;
  }
}

void main() {
  Future<void> open(WidgetTester tester, _Store store) async {
    setScreen(tester, size: const Size(390, 1000));
    await tester.pumpWidget(host(const ConnectionSettingsPage(), overrides: [
      connectionPreferencesStoreProvider.overrideWithValue(store),
    ]));
    await settle(tester, 300);
  }

  bool on(WidgetTester tester, String key) =>
      tester.widget<YhSwitchRow>(find.byKey(ValueKey(key))).value;

  testWidgets('读不出来可以重试；断网保护和自动重连默认开着', (tester) async {
    final store = _Store()..failLoad = true;
    await open(tester, store);
    expect(find.text('设置没有读出来'), findsOneWidget);
    store.failLoad = false;
    await tester.tap(find.text('重试'));
    await settle(tester, 300);
    expect(on(tester, 'leak-protect'), isTrue);
    expect(on(tester, 'auto-recover'), isTrue);
    expect(on(tester, 'automatic-connect'), isFalse);
    await closeApp(tester);
  });

  testWidgets('点整行都能切换，存好了才变；没存上就保持原样并提示', (tester) async {
    final store = _Store();
    await open(tester, store);
    await tester.tap(find.text('打开就连'));
    await settle(tester, 300);
    expect(store.value.autoConnect, isTrue);
    expect(on(tester, 'automatic-connect'), isTrue);
    store.failSave = true;
    await tester.tap(find.text('减少动画'));
    await settle(tester, 300);
    expect(on(tester, 'reduce-connection-motion'), isFalse);
    expect(find.textContaining('没有保存'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('安卓上有「锁屏后老是断开」：说清楚去哪里改，打不开系统设置时也有话说', (tester) async {
    final asked = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('yuhai/vpn'), (call) async {
      asked.add(call.method);
      return false; // 这台手机没有这个设置页
    });
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await open(tester, _Store());
      await tester.tap(find.text('锁屏后老是断开'));
      await settle(tester, 400);
      expect(find.text('省电策略'), findsOneWidget);
      expect(find.text('自启动'), findsOneWidget);
      await tester.tap(find.text('去应用设置'));
      await settle(tester, 300);
      expect(asked, ['openAppSettings']);
      expect(find.textContaining('没能打开'), findsOneWidget);
      await closeApp(tester);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('选协议：矮屏幕上滚到最后一个也能选', (tester) async {
    final store = _Store();
    await open(tester, store);
    tester.view.physicalSize = const Size(360, 520);
    await settle(tester, 200);
    await tester.ensureVisible(find.text('协议'));
    await settle(tester, 200);
    await tester.tap(find.text('协议'));
    await settle(tester, 400);
    final last = find.byKey(const ValueKey('protocol-WIREGUARD'));
    await tester.ensureVisible(last);
    await settle(tester, 200);
    await tester.tap(last);
    await settle(tester, 400);
    expect(store.value.protocol, ProtocolPreference.wireguard);
    expect(find.text('WireGuard'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('切到深色，整个 App 马上变，重开还是深色', (tester) async {
    final app = await pumpApp(tester);
    await openPage(tester, app, Routes.connection);
    await tester.tap(find.text('深色'));
    await settle(tester, 500);
    expect(YhSkin.of(tester.element(find.text('连接设置'))).dark, isTrue);
    expect(app.read(connectionPreferencesProvider).value?.appearance,
        AppearancePreference.dark);
    await closeApp(tester);
  });

  test('编进包里的网址只认普通的 HTTPS', () {
    expect(safeLink('https://yhvpn.io/privacy'), isNotNull);
    for (final bad in [
      'http://yhvpn.io',
      'javascript:alert(1)',
      'https://user:password@example/app',
      'https:///',
      '',
      null,
      3,
    ]) {
      expect(safeLink(bad), isNull);
    }
  });
}
