import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:yuhai_vpn/app/app.dart';
import 'package:yuhai_vpn/app/router.dart';
import 'package:yuhai_vpn/preview/demo.dart';
import 'package:yuhai_vpn/preview/scenario.dart';
import 'package:yuhai_vpn/ui/material.dart';
import 'package:yuhai_vpn/ui/stage/stage.dart';
import 'package:yuhai_vpn/ui/theme.dart';
import 'package:yuhai_vpn/ui/ui.dart';
import 'package:yuhai_vpn/ui/zh.dart';

/// 按读屏的名字找按钮。
Finder labelled(Pattern label) => find.byWidgetPredicate((w) =>
    w is Pressable && w.label != null && w.label!.contains(label));

/// 设定窗口大小、字号，并要求少动画（转圈和呼吸灯会停住，pumpAndSettle 才等得到头）。
void setScreen(WidgetTester tester,
    {Size size = const Size(390, 844),
    double textScale = 1,
    bool still = true,
    EdgeInsets padding = EdgeInsets.zero}) {
  PlanetStage.debugStill = true;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.view.padding = FakeViewPadding(
      left: padding.left,
      top: padding.top,
      right: padding.right,
      bottom: padding.bottom);
  tester.view.viewPadding = tester.view.padding;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      FakeAccessibilityFeatures(disableAnimations: still);
  addTearDown(() {
    tester.view.reset();
    tester.platformDispatcher
      ..clearTextScaleFactorTestValue()
      ..clearAccessibilityFeaturesTestValue();
  });
}

/// 单独一页，带主题和路由。别的地址打开后只显示地址本身，方便检查跳到了哪里。
Widget host(
  Widget page, {
  List<Override> overrides = const [],
  YhSkin skin = YhSkin.light,
}) =>
    ProviderScope(
      overrides: overrides,
      child: _Host(page: page, skin: skin),
    );

const _known = [
  Routes.welcome,
  Routes.register,
  Routes.login,
  Routes.resetPassword,
  Routes.restore,
  Routes.home,
  Routes.lines,
  Routes.me,
  Routes.check,
  Routes.plans,
  Routes.orders,
  Routes.pay,
  Routes.payResult,
  Routes.redeem,
  Routes.devices,
  Routes.usage,
  Routes.ledger,
  Routes.invite,
  Routes.rewards,
  Routes.connection,
  Routes.account,
  Routes.about,
];

class _Host extends StatefulWidget {
  const _Host({required this.page, required this.skin});
  final Widget page;
  final YhSkin skin;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  late final _router = GoRouter(
    initialLocation: '/under-test',
    routes: [
      GoRoute(path: '/under-test', builder: (_, __) => widget.page),
      for (final r in _known)
        GoRoute(
            path: r,
            builder: (_, s) => ColoredBox(
                color: widget.skin.bg,
                child: Center(child: Text('到了 ${s.uri}')))),
    ],
  );

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
        theme: buildYhTheme(widget.skin),
        localizationsDelegates: const [ZhLocalizations()],
        routerConfig: _router,
      );
}

final _open = <ProviderContainer>[];

/// 用演示数据跑完整的 App，返回容器，可以直接换页面和读状态。用完要 [closeApp]。
Future<ProviderContainer> pumpApp(
  WidgetTester tester, {
  DemoScenario scenario = const DemoScenario(desktop: false),
  Size size = const Size(390, 844),
  double textScale = 1,
  EdgeInsets padding = EdgeInsets.zero,
}) async {
  setScreen(tester, size: size, textScale: textScale, padding: padding);
  final overrides =
      (await tester.runAsync(() => demoOverrides(scenario)))!;
  final container = ProviderContainer(overrides: overrides);
  _open.add(container);
  await tester.pumpWidget(UncontrolledProviderScope(
      container: container, child: const YuhaiApp()));
  await settle(tester);
  return container;
}

Future<void> openPage(
    WidgetTester tester, ProviderContainer container, String path) async {
  container.read(routerProvider).go(path);
  await settle(tester);
}

/// 演示接口有一点延迟，动画也要走完。不用 pumpAndSettle：付款页每 3 秒会查一次订单。
Future<void> settle(WidgetTester tester, [int ms = 900]) async {
  for (var t = 0; t < ms; t += 60) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

/// 收尾：把页面拆掉，让剩下的定时器都停住。
Future<void> closeApp(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 5));
  for (final c in _open) {
    c.dispose();
  }
  _open.clear();
  await tester.pump(const Duration(seconds: 1));
}
