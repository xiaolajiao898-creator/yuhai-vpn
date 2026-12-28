import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuhai_vpn/app/routes.dart';
import 'package:yuhai_vpn/features/check/data/checkup.dart';
import 'package:yuhai_vpn/features/check/data/net_probes.dart';
import 'package:yuhai_vpn/features/connection/presentation/connection_controller.dart';
import 'package:yuhai_vpn/features/home/data/account_view.dart';
import 'package:yuhai_vpn/features/nodes/data/node_selection.dart';
import 'package:yuhai_vpn/platform/vpn/vpn_engine.dart';
import 'package:yuhai_vpn/preview/scenario.dart';

import 'support/harness.dart';

void main() {
  group('结论只报最要紧的一个', () {
    CheckFacts facts({
      int? internet = 20,
      bool dns = true,
      int? server = 60,
      AccessBlock? block,
      int regions = 5,
      int up = 5,
      bool canTest = true,
      int? udp = 40,
      bool needsUdp = true,
      bool tcp = false,
    }) =>
        CheckFacts(
            internet: internet,
            dns: dns,
            server: server,
            block: block,
            regions: regions,
            regionsUp: up,
            canTestLines: canTest,
            udp: udp,
            needsUdp: needsUdp,
            tcpLine: tcp ? 'e1' : null);

    test('从近到远：没网、域名、服务器、账户、线路、UDP', () {
      expect(facts(internet: null, dns: false, server: null, up: 0, udp: null).problem,
          CheckProblem.offline);
      expect(facts(dns: false, server: null).problem, CheckProblem.dns);
      expect(facts(server: null).problem, CheckProblem.server);
      expect(facts(block: AccessBlock.expired, up: 0, udp: null).problem,
          CheckProblem.account);
      expect(facts(up: 0, udp: null).problem, CheckProblem.lines);
      expect(facts(udp: null).problem, CheckProblem.udp);
      expect(facts().problem, isNull);
    });

    test('服务器连得上，就不怪公共地址或域名', () {
      expect(facts(internet: null, dns: false).problem, isNull);
    });

    test('不能测线路、线路都不走 UDP 时，不冤枉网络', () {
      expect(facts(canTest: false, up: 0).problem, isNull);
      expect(facts(udp: null, needsUdp: false).problem, isNull);
    });

    test('UDP 被拦：有 TCP 线路就给换线按钮，没有就让换网络', () {
      expect(verdictOf(facts(udp: null, tcp: true)).action, CheckAction.tcp);
      expect(verdictOf(facts(udp: null)).action, CheckAction.retry);
    });

    test('账户问题各有各的办法；停用的给客服', () {
      for (final b in AccessBlock.values) {
        final v = verdictOf(facts(block: b));
        expect(v.good, isFalse);
        expect(v.action,
            b == AccessBlock.suspended ? CheckAction.support : CheckAction.plans);
      }
    });

    test('已经连上时先看隧道，其他项不会误报', () {
      const up = CheckFacts(connected: true, tunnel: 23, server: 80);
      expect(up.problem, isNull);
      expect(verdictOf(up).action, CheckAction.home);
      const stuck = CheckFacts(connected: true, server: 80, udp: 3);
      expect(verdictOf(stuck).action, CheckAction.lines);
    });
  });

  group('STUN 报文', () {
    final id = List<int>.generate(12, (i) => i + 1);

    test('请求是 20 字节，带固定的魔数和编号', () {
      final r = stunRequest(id);
      expect(r.length, 20);
      expect(r.sublist(0, 8), [0, 1, 0, 0, 0x21, 0x12, 0xA4, 0x42]);
      expect(r.sublist(8), id);
    });

    test('只认对这次请求的成功回应', () {
      Uint8List reply({int kind = 1, List<int>? of, int magic = 0x21}) =>
          Uint8List.fromList(
              [1, kind, 0, 0, magic, 0x12, 0xA4, 0x42, ...(of ?? id)]);
      expect(isStunReply(reply(), id), isTrue);
      expect(isStunReply(reply(kind: 0x11), id), isFalse);
      expect(isStunReply(reply(magic: 0), id), isFalse);
      expect(isStunReply(reply(of: List.filled(12, 9)), id), isFalse);
      expect(isStunReply(Uint8List(4), id), isFalse);
    });
  });

  group('体检页', () {
    Future<ProviderContainer> check(WidgetTester tester, DemoNet net,
        {DemoAccount account = DemoAccount.active}) async {
      final app = await pumpApp(tester,
          scenario: DemoScenario(desktop: false, net: net, account: account));
      await openPage(tester, app, Routes.check);
      await settle(tester, 4000);
      return app;
    }

    testWidgets('都好：给「现在就连」，点了就去首页并开始连', (tester) async {
      final app = await check(tester, DemoNet.good);
      expect(find.text('都没问题'), findsOneWidget);
      expect(find.text('11 个地区有 11 个响应'), findsOneWidget);
      await tester.tap(find.text('现在就连'));
      await settle(tester, 500);
      expect(find.text('正在连接'), findsOneWidget);
      await settle(tester, 4000);
      expect(app.read(connectionControllerProvider), VpnStatus.connected);
      await closeApp(tester);
    });

    testWidgets('没网：四项都查完，只说一个原因', (tester) async {
      await check(tester, DemoNet.offline);
      expect(find.text('现在上不了网'), findsOneWidget);
      expect(find.text('问题在这个网络'), findsNothing);
      expect(find.text('再检查一遍'), findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('UDP 被拦：换 TCP 线路会选中那条线再连', (tester) async {
      final app = await check(tester, DemoNet.udp);
      expect(find.text('问题在这个网络'), findsOneWidget);
      await tester.tap(find.text('换 TCP 线路再连'));
      await settle(tester, 4500);
      expect(app.read(selectedNodeProvider), 'e1');
      expect(app.read(connectionControllerProvider), VpnStatus.connected);
      await closeApp(tester);
    });

    testWidgets('账户到期：说清是账户的事，带去续费', (tester) async {
      await check(tester, DemoNet.good, account: DemoAccount.expired);
      expect(find.text('套餐到期了'), findsOneWidget);
      await tester.tap(find.text('去续费'));
      await settle(tester);
      expect(find.text('选个时长'), findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('连着的时候查的是隧道', (tester) async {
      final app = await pumpApp(tester);
      unawaited(app.read(connectionControllerProvider.notifier).toggle());
      await settle(tester, 4500);
      await openPage(tester, app, Routes.check);
      await settle(tester, 4000);
      expect(find.text('加密隧道'), findsOneWidget);
      expect(find.text('正走新加坡，是通的'), findsOneWidget);
      expect(find.text('回首页'), findsOneWidget);
      await closeApp(tester);
    });
  });
}
