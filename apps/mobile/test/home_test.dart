import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuhai_vpn/app/routes.dart';
import 'package:yuhai_vpn/app/shell.dart' show sideNavWidth;
import 'package:yuhai_vpn/features/connection/presentation/connection_controller.dart';
import 'package:yuhai_vpn/features/home/data/account_view.dart';
import 'package:yuhai_vpn/features/home/data/home_text.dart';
import 'package:yuhai_vpn/features/home/data/me_api.dart';
import 'package:yuhai_vpn/features/home/presentation/connect_panel.dart';
import 'package:yuhai_vpn/features/home/presentation/home_page.dart';
import 'package:yuhai_vpn/features/nodes/data/node_selection.dart';
import 'package:yuhai_vpn/features/nodes/data/nodes_api.dart';
import 'package:yuhai_vpn/platform/vpn/vpn_engine.dart';
import 'package:yuhai_vpn/preview/scenario.dart';
import 'package:yuhai_vpn/ui/stage/stage.dart';

import 'support/harness.dart';

class _Fixed extends ConnectionController {
  _Fixed(this.status);
  final VpnStatus status;
  var toggles = 0, releases = 0;

  @override
  VpnStatus build() => status;
  @override
  Future<void> toggle() async => toggles++;
  @override
  Future<void> release() async => releases++;
}

const _active = {
  'account_no': '10001',
  'entitlement': {
    'plan_name': '月卡',
    'tier': 1,
    'device_count': 1,
    'device_limit': 3,
    'expire_at': '2099-12-01T00:00:00Z',
  },
};

void main() {
  Future<_Fixed> open(
    WidgetTester tester, {
    Map<String, dynamic> me = _active,
    VpnStatus status = VpnStatus.disconnected,
    VpnFailure? failure,
    bool held = false,
    List<NodeItem> nodes = const [],
  }) async {
    setScreen(tester);
    final controller = _Fixed(status);
    await tester.pumpWidget(host(const HomePage(), overrides: [
      meProvider.overrideWith((_) async => me),
      nodesProvider.overrideWith((_) async => nodes),
      connectionControllerProvider.overrideWith(() => controller),
      if (failure != null)
        connectionFailureProvider.overrideWith((_) => failure),
      if (held) trafficHeldProvider.overrideWith((_) => true),
    ]));
    await settle(tester, 500);
    return controller;
  }

  StageMode stage(WidgetTester tester) =>
      tester.widget<PlanetStage>(find.byType(PlanetStage)).mode;

  testWidgets('还没开通：主按钮是免费试用，不说成线路故障，也不去连', (tester) async {
    final c = await open(tester,
        me: const {
          'entitlement': {'blocked_reason': 'NO_PLAN'}
        },
        status: VpnStatus.error,
        failure: const VpnFailure('NO_PLAN', '没有可用套餐'));
    // 标题和右上角都说「还没开通」。
    expect(find.text('还没开通'), findsNWidgets(2));
    expect(find.text('没连上'), findsNothing);
    expect(find.text('换线路'), findsNothing);
    expect(find.text('再试一次'), findsNothing);
    expect(stage(tester), StageMode.off);
    await tester.tap(find.text('免费用 24 小时'));
    await settle(tester, 500);
    expect(c.toggles, 0);
    expect(find.text('先免费用一天'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('试用到期：直接说试用完了，给套餐和兑换码，不提换线路', (tester) async {
    final c = await open(tester, me: const {
      'entitlement': {
        'blocked_reason': 'EXPIRED',
        'plan_name': '免费试用',
        'expire_at': '2026-11-01T00:00:00Z',
      }
    });
    expect(find.text('试用用完了'), findsOneWidget);
    expect(find.text('试用已结束'), findsOneWidget);
    expect(find.text('我有兑换码'), findsOneWidget);
    expect(find.textContaining('换线路'), findsNothing);
    await tester.tap(find.text('选个套餐'));
    await settle(tester, 500);
    expect(c.toggles, 0);
    await closeApp(tester);
  });

  testWidgets('真的没连上：说原因，给再试、换线路、体检三条路', (tester) async {
    final c = await open(tester,
        status: VpnStatus.error,
        failure: const VpnFailure('HANDSHAKE_TIMEOUT', '线路没有响应'));
    expect(find.text('没连上'), findsOneWidget);
    expect(find.text('线路没有响应'), findsOneWidget);
    expect(stage(tester), StageMode.err);
    await tester.tap(find.text('再试一次'));
    await settle(tester, 200);
    expect(c.toggles, 1);
    await tester.tap(find.text('查一下是哪里不通'));
    await settle(tester, 500);
    expect(find.text('到了 ${Routes.check}'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('断网保护拦着的时候：说清网络被拦住了，断开才放开', (tester) async {
    final c = await open(tester,
        status: VpnStatus.error,
        held: true,
        failure: const VpnFailure('HANDSHAKE_TIMEOUT', '线路没有响应'));
    expect(find.text('网络先拦住了'), findsOneWidget);
    await tester.tap(find.text('断开并恢复网络'));
    await settle(tester, 200);
    expect(c.releases, 1);
    await closeApp(tester);
  });

  testWidgets('连着的时候套餐到期：网络还拦着，要有地方放开', (tester) async {
    final c = await open(tester,
        me: const {
          'entitlement': {
            'blocked_reason': 'EXPIRED',
            'plan_name': '月卡',
            'expire_at': '2026-11-01T00:00:00Z',
          }
        },
        status: VpnStatus.error,
        held: true,
        failure: const VpnFailure('NO_PLAN', '没有可用套餐'));
    expect(find.text('去续费'), findsOneWidget);
    expect(find.textContaining('断网保护拦住了本地网络'), findsOneWidget);
    await tester.tap(find.text('断开并恢复网络'));
    await settle(tester, 200);
    expect(c.releases, 1);
    await closeApp(tester);
  });

  for (final (name, size, left) in [
    ('手机', const Size(390, 844), 0.0),
    ('小手机', const Size(360, 640), 0.0),
    ('平板', const Size(820, 1180), 0.0),
    ('电脑', const Size(1072, 706), sideNavWidth),
    ('电脑最小窗口', const Size(720, 600), sideNavWidth),
  ]) {
    testWidgets('$name：没连上又有没付完的订单，面板最高的时候也不挡住艾丽的脚', (tester) async {
      setScreen(tester, size: size, padding: EdgeInsets.only(left: left));
      await tester.pumpWidget(host(const HomePage(), overrides: [
        meProvider.overrideWith((_) async => const {
              ..._active,
              'pending_order': {'order_no': 'YH261223AAAAAAAA'},
            }),
        nodesProvider.overrideWith((_) async => const <NodeItem>[]),
        connectionControllerProvider.overrideWith(() => _Fixed(VpnStatus.error)),
        connectionFailureProvider.overrideWith(
            (_) => const VpnFailure('HANDSHAKE_TIMEOUT', '线路没有响应')),
      ]));
      await settle(tester, 800);
      expect(find.text('查一下是哪里不通'), findsOneWidget);
      final box = tester.getRect(find.byType(PlanetStage));
      final at = tester
          .widget<PlanetStage>(find.byType(PlanetStage))
          .layout(box.size);
      final panel = tester.getRect(find.byType(ConnectPanel));
      expect(box.top + at.foot.dy, lessThan(panel.top));
      expect(at.person, greaterThanOrEqualTo(88));
      await closeApp(tester);
    });
  }

  testWidgets('已连接但还没有数据时，不编速度和流量', (tester) async {
    await open(tester, status: VpnStatus.connected);
    expect(find.text('已连接'), findsOneWidget);
    expect(find.text('00:00:00'), findsOneWidget);
    expect(find.textContaining(RegExp(r'\d+(\.\d+)? (KB|MB)/s')), findsNothing);
    expect(stage(tester), StageMode.on);
    await closeApp(tester);
  });

  testWidgets('选好的线路下架了：不悄悄换别的，让用户自己选', (tester) async {
    final container = await pumpApp(tester);
    container.read(selectedNodeProvider.notifier).state = 'gone';
    await settle(tester, 300);
    expect(find.text('选好的线路不见了'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('整条流程：连接、已连接、断开，画面和文字一起走', (tester) async {
    final app = await pumpApp(tester);
    expect(find.text('未连接'), findsOneWidget);
    await tester.tap(find.text('连接').first);
    await settle(tester, 300);
    expect(find.text('正在连接'), findsOneWidget);
    expect(stage(tester), StageMode.go);
    await settle(tester, 4500);
    expect(find.text('已连接'), findsOneWidget);
    expect(find.text('新加坡'), findsOneWidget);
    expect(stage(tester), StageMode.on);
    expect(app.read(connectionControllerProvider), VpnStatus.connected);
    await tester.tap(find.text('断开'));
    await settle(tester, 900);
    expect(find.text('未连接'), findsOneWidget);
    expect(stage(tester), StageMode.off);
    await closeApp(tester);
  });

  testWidgets('连接中点取消，马上停下来', (tester) async {
    final app = await pumpApp(tester,
        scenario:
            const DemoScenario(desktop: false, engine: DemoEngine.slow));
    await tester.tap(find.text('连接').first);
    await settle(tester, 2500);
    expect(find.text('正在连接'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await settle(tester, 1200);
    expect(app.read(connectionControllerProvider), VpnStatus.disconnected);
    await closeApp(tester);
  });

  testWidgets('切到别的页再回来，连接不断，动画停着省电', (tester) async {
    final app = await pumpApp(tester);
    unawaited(app.read(connectionControllerProvider.notifier).toggle());
    await settle(tester, 4500);
    await tester.tap(find.text('我的').last);
    await settle(tester, 500);
    expect(TickerMode.valuesOf(tester.element(find.byType(PlanetStage, skipOffstage: false))).enabled,
        isFalse);
    await tester.tap(find.text('连接').last);
    await settle(tester, 500);
    expect(find.text('已连接'), findsOneWidget);
    await closeApp(tester);
  });

  test('首页文字：每种状态只说真实情况', () {
    HomeText t(VpnStatus s, {VpnFailure? f, AccessBlock? b, String? place, bool held = false, String? notice}) =>
        homeText(status: s, failure: f, block: b, place: place, held: held, notice: notice);
    expect(t(VpnStatus.connecting).note, '正在挑最快的线路');
    expect(t(VpnStatus.connecting, place: '日本').note, '正在和日本建立加密隧道');
    expect(t(VpnStatus.connected).note, isNull);
    expect(t(VpnStatus.reconnecting, notice: '正在换线路').note, '正在换线路');
    // 连着的时候账户状态变了，不提前说断了。
    expect(t(VpnStatus.connected, b: AccessBlock.expired).title, '已连接');
    expect(t(VpnStatus.error, b: AccessBlock.expired).title, '套餐到期了');
    expect(t(VpnStatus.error, f: const VpnFailure('DEVICE_LIMIT', '最多 3 台')).title, '设备满了');
    expect(t(VpnStatus.error, f: const VpnFailure('PERMISSION_DENIED', '')).title, '需要你允许');
    expect(t(VpnStatus.error, held: true, f: const VpnFailure('X', '线路断了')).note, '线路断了');
  });
}
