import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuhai_vpn/app/routes.dart';
import 'package:yuhai_vpn/features/onboarding/presentation/login_page.dart';
import 'package:yuhai_vpn/preview/preview_api.dart';
import 'package:yuhai_vpn/preview/scenario.dart';
import 'package:yuhai_vpn/ui/ui.dart';

import 'support/harness.dart';

/// 打开一个确认框，返回它的结果。
Future<List<bool>> _ask(WidgetTester tester, {bool danger = false}) async {
  final answers = <bool>[];
  setScreen(tester);
  await tester.pumpWidget(host(Builder(
    builder: (context) => YhButton('打开', onTap: () async {
      answers.add(await confirmYh(context,
          title: '换到日本？',
          body: '会先断开再连上新线路。',
          confirm: '换过去',
          cancel: '先不换',
          danger: danger));
    }),
  )));
  await tester.pumpAndSettle();
  await tester.tap(find.text('打开'));
  await tester.pumpAndSettle();
  expect(find.text('换到日本？'), findsOneWidget);
  return answers;
}

void main() {
  testWidgets('确认框：回车就是点主按钮', (tester) async {
    final answers = await _ask(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(answers, [true]);
    expect(find.text('换到日本？'), findsNothing);
  });

  testWidgets('确认框：Esc 是取消', (tester) async {
    final answers = await _ask(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(answers, [false]);
  });

  testWidgets('确认框：删除这类事，回车不算数', (tester) async {
    final answers = await _ask(tester, danger: true);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(answers, isEmpty);
    expect(find.text('换到日本？'), findsOneWidget);
    await tester.tap(find.text('先不换'));
    await tester.pumpAndSettle();
    expect(answers, [false]);
  });

  testWidgets('确认框：用 Tab 选到「先不换」再回车，就是不换', (tester) async {
    final answers = await _ask(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(answers, [false]);
  });

  /// 窗口矮，注册页第三格被底下的按钮挡住一半。
  Future<ProviderContainer> lowRegister(WidgetTester tester) async {
    final app = await pumpApp(tester,
        size: const Size(1072, 640),
        scenario: const DemoScenario(
            account: DemoAccount.signedOut, desktop: true));
    await openPage(tester, app, Routes.register);
    return app;
  }

  testWidgets('注册：窗口矮的时候，Tab 还是先到第三格，再到按钮', (tester) async {
    await lowRegister(tester);
    final fields = find.byType(EditableText);
    await tester.tap(fields.at(1));
    await settle(tester, 200);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab); // 显示密码的小眼睛
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await settle(tester, 300);
    expect(tester.widget<EditableText>(fields.at(2)).focusNode.hasFocus, isTrue);
    await closeApp(tester);
  });

  testWidgets('注册：被挡住的那一格出错时，会滚到看得见的地方', (tester) async {
    await lowRegister(tester);
    final fields = find.byType(EditableText);
    await tester.enterText(fields.at(0), PreviewApi.address);
    await tester.enterText(fields.at(1), 'Passw0rd1');
    await settle(tester, 200);
    await tester.tap(find.text('注册并登录'));
    await settle(tester, 600);
    final error = find.text('两次输入的密码不一样');
    expect(error, findsOneWidget);
    expect(tester.getRect(error).bottom,
        lessThan(tester.getRect(find.widgetWithText(YhButton, '注册并登录')).top));
    await closeApp(tester);
  });

  testWidgets('登录：电脑上打开就能直接输入，手机上不自动弹键盘', (tester) async {
    for (final (platform, focused) in [
      (TargetPlatform.windows, true),
      (TargetPlatform.android, false),
    ]) {
      debugDefaultTargetPlatformOverride = platform;
      final app = await pumpApp(tester,
          scenario: const DemoScenario(account: DemoAccount.signedOut));
      await openPage(tester, app, Routes.login);
      expect(find.byType(LoginPage), findsOneWidget);
      final first =
          tester.widget<EditableText>(find.byType(EditableText).first);
      expect(first.focusNode.hasFocus, focused, reason: '$platform');
      await closeApp(tester);
      debugDefaultTargetPlatformOverride = null;
    }
  }, skip: kIsWeb);
}
