import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuhai_vpn/app/routes.dart';
import 'package:yuhai_vpn/features/connection/presentation/connection_controller.dart';
import 'package:yuhai_vpn/features/account/data/trial_api.dart';
import 'package:yuhai_vpn/features/home/data/me_api.dart';
import 'package:yuhai_vpn/features/nodes/data/line_groups.dart';
import 'package:yuhai_vpn/features/nodes/data/node_selection.dart';
import 'package:yuhai_vpn/features/nodes/data/node_shortcuts.dart';
import 'package:yuhai_vpn/features/nodes/data/nodes_api.dart';
import 'package:yuhai_vpn/features/nodes/presentation/line_browser.dart';
import 'package:yuhai_vpn/platform/vpn/mock_vpn_engine.dart';
import 'package:yuhai_vpn/platform/vpn/vpn_engine.dart';
import 'package:yuhai_vpn/preview/demo.dart';
import 'package:yuhai_vpn/preview/scenario.dart';
import 'package:yuhai_vpn/ui/material.dart' show TextField;
import 'package:yuhai_vpn/ui/ui.dart' show YhCanvas;

import 'support/harness.dart';

NodeItem line(String id, String country,
        {String? name,
        String city = '',
        bool up = true,
        String? reason,
        bool best = false,
        int? online,
        int? cap}) =>
    NodeItem(
        id: id,
        name: name ?? '$country $id',
        countryCode: country,
        city: city,
        region: 'ASIA',
        available: up,
        lockedReason: up ? null : (reason ?? 'OFFLINE'),
        isRecommended: best,
        probeHost: up ? '$id.invalid' : null,
        probePort: up ? 443 : null,
        protocols: up ? const ['WIREGUARD'] : const [],
        onlineCount: online,
        capacityUsers: cap);

class ProbeEngine extends MockVpnEngine {
  final pending = <Completer<int?>>[];
  @override
  Future<int?> probe(String host, int port,
      {Duration timeout = const Duration(seconds: 2)}) {
    final c = Completer<int?>();
    pending.add(c);
    return c.future;
  }
}

class _Connected extends ConnectionController {
  final log = <String>[];
  @override
  VpnStatus build() => VpnStatus.connected;
  @override
  Future<void> switchTo(String? id) async => log.add('switchTo $id');
}

/// 断网保护拦得住流量的设备（安卓、Windows）。
class _GuardedEngine extends MockVpnEngine {
  @override
  bool get canRecover => true;
}

void main() {
  Future<ProviderContainer> open(
    WidgetTester tester,
    List<NodeItem> Function() nodes, {
    VpnEngine? engine,
    List<Override> more = const [],
    NodeShortcutsStorage? store,
    Map<String, dynamic> access = const {'can_connect': true, 'tier': 1},
  }) async {
    setScreen(tester, size: const Size(390, 1600));
    late ProviderContainer container;
    await tester.pumpWidget(host(
        Builder(builder: (context) {
          container = ProviderScope.containerOf(context);
          return const YhCanvas(child: LineBrowser());
        }),
        overrides: [
          nodesProvider.overrideWith((_) async => nodes()),
          meProvider.overrideWith((_) async => {'entitlement': access}),
          nodeShortcutsStoreProvider
              .overrideWithValue(store ?? MemoryNodeShortcutsStorage()),
          if (engine != null) vpnEngineProvider.overrideWithValue(engine),
          ...more,
        ]));
    await settle(tester, 300);
    return container;
  }

  group('分组和排序', () {
    final nodes = [
      line('u1', 'US'),
      line('u2', 'US'),
      line('u3', 'US'),
      line('s1', 'SG'),
      line('j1', 'JP', up: false),
      line('h1', 'hk '),
    ];

    test('没测过延迟：能用的在前，线路多的在前，用不了的放最后', () {
      expect(groupByCountry(nodes, {}).map((g) => g.code),
          ['US', 'HK', 'SG', 'JP']);
    });

    test('测过延迟：按快慢排，没响应的靠后', () {
      final g = groupByCountry(nodes, {'u1': 200, 's1': 12, 'h1': null});
      expect(g.map((g) => g.code), ['SG', 'US', 'HK', 'JP']);
      expect(g[1].best({'u1': 200, 'u2': 150}), 150);
      expect(g[2].best({'h1': null}), isNull);
    });

    test('点国家：先挑没满的，再比延迟，再看推荐', () {
      final g = CountryGroup('SG', [
        line('a', 'SG', online: 10, cap: 10),
        line('b', 'SG'),
        line('c', 'SG', best: true),
        line('d', 'SG', up: false),
      ]);
      expect(g.pick({'a': 1, 'b': 30, 'c': 40})!.id, 'b');
      expect(g.pick({})!.id, 'c');
      expect(CountryGroup('X', [line('d', 'X', up: false)]).pick({}), isNull);
    });

    test('「离你近」只按时区估；地区太少就不分', () {
      final groups = groupByCountry([
        for (final c in ['SG', 'HK', 'JP', 'US', 'DE', 'KR']) line(c, c)
      ], {});
      final (near, rest) =
          splitNearby(groups, offset: const Duration(hours: 8));
      expect(near.map((g) => g.code), ['SG', 'HK', 'JP']);
      expect(rest.map((g) => g.code).toSet(), {'US', 'DE', 'KR'});
      final few = groupByCountry([line('1', 'SG'), line('2', 'US')], {});
      expect(splitNearby(few, offset: const Duration(hours: 8)).$1, isEmpty);
    });
  });

  testWidgets('点国家就选中里面最快的一条；用不了的点不动', (tester) async {
    final c = await open(tester,
        () => [line('s1', 'SG'), line('s2', 'SG'), line('j1', 'JP', up: false)]);
    c.read(latencyProvider.notifier).state = {'s1': 40, 's2': 12};
    await settle(tester, 200);
    expect(find.text('现在最快：新加坡，12 毫秒'), findsOneWidget);
    await tester.tap(find.text('日本'), warnIfMissed: false);
    await settle(tester, 200);
    expect(c.read(selectedNodeProvider), isNull);
    expect(find.text('线路暂时离线'), findsOneWidget);
    await tester.tap(find.text('新加坡'));
    await settle(tester, 200);
    expect(c.read(selectedNodeProvider), 's2');
    await tester.tap(find.text('自动选择'));
    await settle(tester, 200);
    expect(c.read(selectedNodeProvider), isNull);
    await closeApp(tester);
  });

  testWidgets('搜索：国家、城市、英文名都行；没有就说没有', (tester) async {
    await open(
        tester,
        () => [
              line('1', 'HK', name: '香港 01', city: '香港'),
              line('2', 'JP', name: '东京 01', city: '东京'),
              line('3', 'US', name: '洛杉矶 01', city: '洛杉矶'),
            ]);
    final box = find.byType(TextField);
    await tester.enterText(box, '东京');
    await settle(tester, 200);
    expect(find.text('日本'), findsOneWidget);
    expect(find.text('中国香港'), findsNothing);
    await tester.enterText(box, 'united');
    await settle(tester, 200);
    expect(find.text('美国'), findsOneWidget);
    await tester.enterText(box, '火星');
    await settle(tester, 200);
    expect(find.text('没有找到「火星」'), findsOneWidget);
    await tester.tap(labelled('清空'));
    await settle(tester, 200);
    expect(find.text('中国香港'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('收藏会保存，并出现在「常用」', (tester) async {
    final store = MemoryNodeShortcutsStorage();
    await open(tester, () => [line('1', 'SG'), line('2', 'SG'), line('3', 'JP')],
        store: store);
    expect(find.text('常用'), findsNothing);
    await tester.tap(labelled('展开新加坡的线路'));
    await settle(tester, 200);
    await tester.tap(labelled('收藏').first);
    await settle(tester, 300);
    expect((await store.load()).favorites, hasLength(1));
    expect(find.text('常用'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('刷新之后，迟到的测速结果不算数；加载失败能重试', (tester) async {
    var list = [line('1', 'HK')];
    var fail = false;
    final engine = ProbeEngine();
    addTearDown(engine.dispose);
    final c = await open(tester, () {
      if (fail) throw StateError('offline');
      return list;
    }, engine: engine);
    c.read(selectedNodeProvider.notifier).state = '1';
    await tester.tap(find.text('测延迟'));
    await tester.pump();
    expect(engine.pending, hasLength(1));
    expect(find.text('正在测'), findsOneWidget);
    list = [line('1', 'HK', up: false)];
    await tester.drag(find.text('自动选择'), const Offset(0, 320));
    await settle(tester, 600);
    expect(find.text('之前选的线路现在用不了：线路暂时离线。'), findsOneWidget);
    engine.pending.single.complete(88);
    await settle(tester, 300);
    expect(c.read(latencyProvider), isEmpty);
    fail = true;
    c.invalidate(nodesProvider);
    await settle(tester, 300);
    // 已经有旧列表时，出错不清空；重新打开才显示出错页。
    expect(find.text('中国香港'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('第一次就加载失败：有重试', (tester) async {
    var fail = true;
    await open(tester, () {
      if (fail) throw StateError('offline');
      return [line('1', 'HK')];
    });
    expect(find.text('线路没有加载出来'), findsOneWidget);
    fail = false;
    await tester.tap(find.text('重试'));
    await settle(tester, 300);
    expect(find.text('中国香港'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('看着这一页时每 30 秒核对一次，关掉就停', (tester) async {
    var reads = 0;
    await open(tester, () {
      reads++;
      return [line('1', 'HK')];
    });
    final first = reads;
    await tester.pump(const Duration(seconds: 31));
    await settle(tester, 200);
    expect(reads, first + 1);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 65));
    expect(reads, first + 1);
    await closeApp(tester);
  });

  testWidgets('连着的时候换线路，先问一声，确认了才换', (tester) async {
    final controller = _Connected();
    final c = await open(tester, () => [line('1', 'SG'), line('2', 'JP')],
        more: [connectionControllerProvider.overrideWith(() => controller)]);
    c.read(selectedNodeProvider.notifier).state = '1';
    await settle(tester, 200);
    await tester.tap(find.text('日本'));
    await settle(tester, 400);
    expect(find.text('换到日本？'), findsOneWidget);
    expect(find.textContaining('中间有几秒网络不加密'), findsOneWidget);
    await tester.tap(find.text('先不换'));
    await settle(tester, 400);
    expect(c.read(selectedNodeProvider), '1');
    expect(controller.log, isEmpty);
    await tester.tap(find.text('日本'));
    await settle(tester, 400);
    await tester.tap(find.text('换过去'));
    await settle(tester, 400);
    expect(controller.log, ['switchTo 2']);
    await closeApp(tester);
  });

  testWidgets('断网保护开着时换线路：说清楚流量会先拦住', (tester) async {
    final engine = _GuardedEngine();
    addTearDown(engine.dispose);
    final c = await open(tester, () => [line('1', 'SG'), line('2', 'JP')],
        engine: engine,
        more: [connectionControllerProvider.overrideWith(_Connected.new)]);
    c.read(selectedNodeProvider.notifier).state = '1';
    await settle(tester, 200);
    await tester.tap(find.text('日本'));
    await settle(tester, 400);
    expect(find.textContaining('不会漏出去'), findsOneWidget);
    expect(find.textContaining('不加密'), findsNothing);
    await closeApp(tester);
  });

  testWidgets('需要更高套餐的线路，点了去套餐页', (tester) async {
    await open(tester,
        () => [line('1', 'SG'), line('2', 'JP', up: false, reason: 'TIER')]);
    await tester.tap(find.text('日本'));
    await settle(tester, 400);
    expect(find.text('到了 ${Routes.plans}'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('还没开通时不说「升级」：写开通后就能用，点了给出试用入口', (tester) async {
    await open(
        tester,
        () => [
              line('1', 'SG', up: false, reason: 'TIER'),
              line('2', 'JP', up: false, reason: 'OFFLINE'),
            ],
        access: const {'can_connect': false, 'blocked_reason': 'NO_PLAN', 'tier': 0});
    expect(find.text('开通后就能用'), findsOneWidget);
    expect(find.text('开通后自动挑最快的线路'), findsOneWidget);
    expect(find.text('线路暂时离线'), findsOneWidget);
    expect(find.text('升级'), findsNothing);
    await tester.tap(find.text('新加坡'));
    await settle(tester, 400);
    expect(find.text('先免费用一天'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('套餐到期时写续费后就能用', (tester) async {
    await open(tester, () => [line('1', 'SG', up: false, reason: 'TIER')],
        access: const {'can_connect': false, 'blocked_reason': 'EXPIRED', 'tier': 0});
    expect(find.text('续费后就能用'), findsOneWidget);
    await tester.tap(find.text('新加坡'));
    await settle(tester, 400);
    expect(find.text('套餐到期了'), findsOneWidget);
    await closeApp(tester);
  });

  test('领了试用之后，线路马上重新取，不等下一次定时刷新', () async {
    final app = ProviderContainer(
        overrides:
            await demoOverrides(const DemoScenario(account: DemoAccount.noPlan)));
    addTearDown(app.dispose);
    var loaded = 0;
    app.listen(nodesProvider, (_, now) {
      if (!now.isLoading && now.hasValue) loaded++;
    });
    await app.read(nodesProvider.future);
    await app.read(meProvider.future);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(loaded, 1);
    // 只是重新看了一眼账户，套餐没变，不用重取。
    app.invalidate(meProvider);
    await app.read(meProvider.future);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(loaded, 1);
    await app.read(trialApiProvider).claim();
    app.invalidate(meProvider);
    await app.read(meProvider.future);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(loaded, 2);
  });
}
