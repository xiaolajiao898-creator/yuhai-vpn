import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuhai_vpn/app/router.dart';
import 'package:yuhai_vpn/app/shell.dart';
import 'package:yuhai_vpn/features/onboarding/presentation/onboarding_controller.dart';
import 'package:yuhai_vpn/preview/scenario.dart';
import 'package:yuhai_vpn/ui/ui.dart';

import 'support/harness.dart';

String _at(ProviderContainer app) =>
    app.read(routerProvider).state.uri.toString();

void main() {
  testWidgets('手机：三个入口来回切，搜索的内容还在；再点一次当前入口回到开头', (tester) async {
    final app = await pumpApp(tester);
    expect(_at(app), Routes.home);
    await tester.tap(labelled(RegExp('^线路\$')));
    await settle(tester);
    expect(_at(app), Routes.lines);
    await tester.enterText(find.byType(EditableText).first, '日本');
    await settle(tester);
    await tester.tap(labelled(RegExp('^我的\$')));
    await settle(tester);
    expect(_at(app), Routes.me);
    await tester.tap(labelled(RegExp('^线路\$')));
    await settle(tester);
    expect(find.text('日本'), findsWidgets);
    expect(
        tester
            .widget<EditableText>(find.byType(EditableText).first)
            .controller
            .text,
        '日本');
    await closeApp(tester);
  });

  testWidgets('手机：二级页面盖住底部入口，返回后还在原来那一页', (tester) async {
    final app = await pumpApp(tester);
    await openPage(tester, app, Routes.me);
    expect(find.byType(YhTabBar), findsOneWidget);
    await tester.tap(find.text('设备'));
    await settle(tester);
    expect(_at(app), Routes.devices);
    expect(find.byType(YhTabBar), findsNothing);
    await tester.tap(labelled('返回'));
    await settle(tester);
    expect(_at(app), Routes.me);
    expect(find.byType(YhTabBar), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('手机：直接打开二级页面时，返回键回到首页，不会退出', (tester) async {
    final app = await pumpApp(tester);
    await openPage(tester, app, Routes.plans);
    await tester.tap(labelled('返回'));
    await settle(tester);
    expect(_at(app), Routes.home);
    await closeApp(tester);
  });

  testWidgets('电脑：左侧导航一直在，哪一页就亮哪一项', (tester) async {
    final app = await pumpApp(tester,
        scenario: const DemoScenario(desktop: true),
        size: const Size(1080, 700));
    Finder on(String name) => find.byWidgetPredicate(
        (w) => w is Pressable && w.label == name && w.selected == true);
    for (final (name, path) in const [
      ('线路', Routes.lines),
      ('连接体检', Routes.check),
      ('套餐', Routes.plans),
      ('我的', Routes.me),
      ('连接', Routes.home),
    ]) {
      await tester.tap(labelled(RegExp('^$name\$')).first);
      await settle(tester);
      expect(_at(app), path);
      expect(on(name), findsOneWidget);
    }
    await openPage(tester, app, Routes.devices);
    expect(on('我的'), findsOneWidget);
    await openPage(tester, app, Routes.redeem);
    expect(on('套餐'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('电脑窗口拖窄：换成底部入口，拖宽又回来，停在同一页', (tester) async {
    final app = await pumpApp(tester,
        scenario: const DemoScenario(desktop: true),
        size: const Size(1080, 700));
    await openPage(tester, app, Routes.lines);
    expect(find.byType(YhTabBar), findsNothing);
    tester.view.physicalSize = const Size(700, 640);
    await settle(tester);
    expect(find.byType(YhTabBar), findsOneWidget);
    expect(_at(app), Routes.lines);
    tester.view.physicalSize = const Size(1280, 800);
    await settle(tester);
    expect(find.byType(YhTabBar), findsNothing);
    expect(_at(app), Routes.lines);
    await closeApp(tester);
  });

  testWidgets('地址不存在时能回首页；会话没了立刻回到欢迎页', (tester) async {
    final app = await pumpApp(tester);
    await openPage(tester, app, '/no-such-page');
    expect(find.text('没有这个页面'), findsOneWidget);
    await tester.tap(find.text('回首页'));
    await settle(tester);
    expect(_at(app), Routes.home);
    await openPage(tester, app, Routes.account);
    await app.read(sessionProvider.notifier).signOut();
    await settle(tester);
    expect(_at(app), Routes.welcome);
    await closeApp(tester);
  });
}
