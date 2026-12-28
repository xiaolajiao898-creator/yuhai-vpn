import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuhai_vpn/app/app_tray.dart';
import 'package:yuhai_vpn/features/connection/presentation/connection_controller.dart';
import 'package:yuhai_vpn/platform/vpn/vpn_engine.dart';
import 'package:yuhai_vpn/preview/scenario.dart';

import 'support/harness.dart';

void main() {
  test('图标和菜单只说真实状态；连着、正在连、网络被拦着时关窗口只是收起来', () {
    TrayState of(VpnStatus s, {bool held = false, bool signedIn = true}) =>
        TrayState.of(s, place: '日本', held: held, signedIn: signedIn);
    expect(of(VpnStatus.connected),
        const TrayState('已连接 日本', '断开', on: true, keep: true));
    expect(
        of(VpnStatus.connecting), const TrayState('正在连接 日本', '取消', keep: true));
    expect(of(VpnStatus.connecting, held: true),
        const TrayState('正在连接 日本', '断开并恢复网络', keep: true));
    expect(of(VpnStatus.reconnecting, held: true),
        const TrayState('正在重连 日本', '断开并恢复网络', keep: true));
    expect(of(VpnStatus.error, held: true),
        const TrayState('没连上，网络先拦住了', '断开并恢复网络', keep: true));
    // 没有隧道要保护：关窗口就是退出。
    expect(of(VpnStatus.disconnected), const TrayState('未连接', '连接'));
    expect(of(VpnStatus.error), const TrayState('没连上', '再试一次'));
    // 没登录时菜单里没有「连接」。
    expect(of(VpnStatus.disconnected, signedIn: false).action, '');
    for (final s in VpnStatus.values) {
      expect(of(s).on, s == VpnStatus.connected, reason: '$s');
    }
  });

  group('和 Windows 窗口配合', () {
    late List<MethodCall> calls;
    late ProviderContainer app;
    VpnStatus? atQuit;

    /// 菜单里点了一下。原生那边不等结果，这里也不等。
    void fromNative(WidgetTester tester, String method) {
      const codec = StandardMethodCodec();
      unawaited(tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          AppTray.channel.name,
          codec.encodeMethodCall(MethodCall(method)),
          (_) {}));
    }

    List<Object?> trays() => [
          for (final c in calls)
            if (c.method == 'setTray') (c.arguments as Map)['status']
        ];

    Future<void> open(WidgetTester tester,
        {DemoScenario scenario = const DemoScenario(desktop: true)}) async {
      calls = [];
      atQuit = null;
      AppTray.debugSupported = true;
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(AppTray.channel, (call) async {
        calls.add(call);
        if (call.method == 'quit') {
          atQuit = app.read(connectionControllerProvider);
        }
        return null;
      });
      addTearDown(() {
        AppTray.debugSupported = null;
        tester.binding.defaultBinaryMessenger
            .setMockMethodCallHandler(AppTray.channel, null);
      });
      app = await pumpApp(tester,
          scenario: scenario, size: const Size(1080, 740));
      await settle(tester, 500);
    }

    testWidgets('从菜单连接、断开，图标上的状态跟着走，相同的不重复发', (tester) async {
      await open(tester);
      expect(trays().toSet(), {'未连接'});
      final before = trays().length;
      fromNative(tester, 'trayAction');
      await settle(tester, 6000);
      expect(trays().last, startsWith('已连接'));
      final during = trays().sublist(before);
      expect(during.toSet().length, during.length, reason: '$during');
      fromNative(tester, 'trayAction');
      await settle(tester, 3000);
      expect(trays().last, '未连接');
      expect(calls.map((c) => c.method), isNot(contains('quit')));
      await closeApp(tester);
    });

    testWidgets('连着的时候从菜单退出：先断开，再关程序', (tester) async {
      await open(tester);
      fromNative(tester, 'trayAction');
      await settle(tester, 6000);
      expect(trays().last, startsWith('已连接'));
      fromNative(tester, 'trayQuit');
      await settle(tester, 3000);
      expect(calls.where((c) => c.method == 'quit'), hasLength(1));
      expect(atQuit, VpnStatus.disconnected);
      await closeApp(tester);
    });

    testWidgets('套餐到期时点菜单里的「连接」：打开窗口说明，不去连', (tester) async {
      await open(tester,
          scenario:
              const DemoScenario(desktop: true, account: DemoAccount.expired));
      fromNative(tester, 'trayAction');
      await settle(tester, 1000);
      expect(calls.last.method, 'show');
      expect(find.text('套餐到期了'), findsOneWidget);
      expect(trays().toSet(), {'未连接'});
      await closeApp(tester);
    });
  });
}
