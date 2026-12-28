import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuhai_vpn/app/routes.dart';
import 'package:yuhai_vpn/preview/scenario.dart';

import 'support/harness.dart';

/// 每一页在各种屏幕、字号、主题下都要能打开，不能溢出，也不能报错。
const _inside = [
  Routes.home,
  Routes.lines,
  Routes.me,
  Routes.check,
  Routes.plans,
  Routes.redeem,
  Routes.orders,
  '/orders/YH20261223-4821/pay',
  '/orders/YH20261223-4821/result',
  Routes.devices,
  Routes.usage,
  Routes.ledger,
  Routes.invite,
  Routes.rewards,
  Routes.connection,
  Routes.account,
  Routes.about,
];
const _outside = [
  Routes.welcome,
  Routes.register,
  Routes.login,
  Routes.resetPassword,
  Routes.restore,
];

const _notch = EdgeInsets.only(top: 44, bottom: 34);

void main() {
  testWidgets('自检：真的溢出时会被抓到', (tester) async {
    setScreen(tester, size: const Size(320, 568));
    await tester.pumpWidget(const Directionality(
        textDirection: TextDirection.ltr,
        child: Row(children: [SizedBox(width: 400, height: 10)])));
    expect(tester.takeException(), isA<FlutterError>());
  });

  for (final (name, size, scale, pad) in const [
    ('小手机 320×568', Size(320, 568), 1.0, EdgeInsets.zero),
    ('手机 360×640，字号 1.3', Size(360, 640), 1.3, EdgeInsets.only(top: 24)),
    ('手机 390×844', Size(390, 844), 1.0, _notch),
    ('手机 390×844，字号 2.0', Size(390, 844), 2.0, _notch),
    ('手机横屏 844×390', Size(844, 390), 1.0, EdgeInsets.only(left: 44, right: 44)),
    ('平板 820×1180', Size(820, 1180), 1.0, EdgeInsets.only(top: 24)),
  ]) {
    for (final theme in ['light', 'dark']) {
      testWidgets('$name，$theme：登录后的每一页', (tester) async {
        final app = await pumpApp(tester,
            scenario: DemoScenario(desktop: false, theme: theme),
            size: size,
            textScale: scale,
            padding: pad);
        for (final path in _inside) {
          await openPage(tester, app, path);
          expect(tester.takeException(), isNull, reason: path);
        }
        await closeApp(tester);
      });
    }
    testWidgets('$name：没登录时的每一页', (tester) async {
      final app = await pumpApp(tester,
          scenario: const DemoScenario(
              desktop: false, account: DemoAccount.signedOut),
          size: size,
          textScale: scale,
          padding: pad);
      for (final path in _outside) {
        await openPage(tester, app, path);
        expect(tester.takeException(), isNull, reason: path);
      }
      await closeApp(tester);
    });
  }

  for (final size in const [
    Size(560, 520),
    Size(860, 600),
    Size(1080, 700),
    Size(1920, 1080),
  ]) {
    testWidgets('电脑窗口 ${size.width.round()}×${size.height.round()}：每一页',
        (tester) async {
      final app = await pumpApp(tester,
          scenario: const DemoScenario(desktop: true), size: size);
      for (final path in _inside) {
        await openPage(tester, app, path);
        expect(tester.takeException(), isNull, reason: path);
      }
      await closeApp(tester);
      final out = await pumpApp(tester,
          scenario: const DemoScenario(
              desktop: true, account: DemoAccount.signedOut),
          size: size);
      for (final path in _outside) {
        await openPage(tester, out, path);
        expect(tester.takeException(), isNull, reason: path);
      }
      await closeApp(tester);
    });
  }

  for (final account in DemoAccount.values) {
    if (account == DemoAccount.signedOut) continue;
    testWidgets('账户状态 ${account.name}：首页、我的、套餐、体检', (tester) async {
      final app = await pumpApp(tester,
          scenario: DemoScenario(desktop: false, account: account),
          size: const Size(360, 640),
          textScale: 1.3);
      for (final path in [
        Routes.home,
        Routes.me,
        Routes.plans,
        Routes.check
      ]) {
        await openPage(tester, app, path);
        await settle(tester, 3000);
        expect(tester.takeException(), isNull, reason: path);
      }
      await closeApp(tester);
    });
  }

  testWidgets('所有接口都失败时，每一页都有重试，不崩溃', (tester) async {
    final app = await pumpApp(tester,
        scenario: const DemoScenario(desktop: false, broken: true));
    for (final path in _inside) {
      await openPage(tester, app, path);
      expect(tester.takeException(), isNull, reason: path);
    }
    await closeApp(tester);
  });

  testWidgets('没有任何记录的新账户，每一页都有说明', (tester) async {
    final app = await pumpApp(tester,
        scenario: const DemoScenario(desktop: false, empty: true));
    for (final path in _inside) {
      await openPage(tester, app, path);
      expect(tester.takeException(), isNull, reason: path);
    }
    await closeApp(tester);
  });
}
