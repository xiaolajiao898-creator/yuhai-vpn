import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuhai_vpn/features/connection/presentation/connection_controller.dart';
import 'package:yuhai_vpn/features/nodes/data/node_selection.dart';
import 'package:yuhai_vpn/features/nodes/data/nodes_api.dart';
import 'package:yuhai_vpn/platform/vpn/native_vpn_engine.dart';
import 'package:yuhai_vpn/platform/vpn/vpn_engine.dart';

/// 安卓：从最近任务划掉 App，VPN 还在跑；再打开，新界面要把它接过来。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/yuhai/adopt');
  const id = '8302571644:123';
  final since = DateTime.now().subtract(const Duration(minutes: 7));
  late StreamController<dynamic> events;
  late NativeVpnEngine engine;
  late List<MethodCall> calls;
  late Map<String, Object?> native;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  Map<String, Object?> running({bool connected = true}) => {
        'tunnel': true,
        'connected': connected,
        'held': false,
        'identity': id,
        'line': 'e2',
        'since': since.millisecondsSinceEpoch,
      };

  setUp(() {
    calls = [];
    events = StreamController<dynamic>.broadcast();
    native = running();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return switch (call.method) {
        'adopt' || 'activeState' => native,
        'probeTunnel' => 35, // 接过来以后马上会探一次：隧道是通的
        _ => null,
      };
    });
    engine = NativeVpnEngine(
        methodChannel: channel, events: events.stream, onAndroid: true);
    addTearDown(() async {
      engine.dispose();
      await events.close();
      messenger.setMockMethodCallHandler(channel, null);
    });
  });

  int generation() => (calls.lastWhere((c) => c.method == 'adopt').arguments
      as Map)['generation'] as int;

  Map<String, Object> stats(int generation) => {
        'type': 'stats',
        'identity': id,
        'generation': generation,
        'upBytes': 10,
        'downBytes': 2048,
        'upSpeed': 1,
        'downSpeed': 2,
        'since': since.millisecondsSinceEpoch,
      };

  test('接过来以后，流量和时长接着收得到；旧代次的不收', () async {
    final got = await engine.adopt();
    expect(got, (tunnel: true, connected: true, held: false, lost: false, line: 'e2'));
    final seen = <VpnStats>[];
    engine.stats.listen(seen.add);
    events.add(stats(generation() - 1));
    events.add(stats(generation()));
    await pumpEventQueue();
    expect(seen, hasLength(1));
    expect(seen.single.downBytes, 2048);
    expect(DateTime.now().difference(seen.single.since).inMinutes, 7);
  });

  test('还没连上时划掉的：接过来以后，连上的消息照样收得到', () async {
    native = running(connected: false);
    await engine.adopt();
    final seen = <VpnStatus>[];
    engine.status.listen(seen.add);
    events.add({
      'type': 'status',
      'status': 'connected',
      'identity': id,
      'generation': generation(),
      'handshakeConfirmed': true,
      'handshakeAt': DateTime.now().toUtc().toIso8601String(),
    });
    await pumpEventQueue();
    expect(seen, [VpnStatus.connected]);
  });

  test('没有隧道在跑、或者原生那边答不上来：什么都不接', () async {
    native = {
      'tunnel': false,
      'connected': false,
      'held': false,
      'identity': null,
      'line': null,
      'since': 0,
    };
    expect((await engine.adopt())?.tunnel, isFalse);
    final seen = <VpnStats>[];
    engine.stats.listen(seen.add);
    events.add(stats(generation()));
    await pumpEventQueue();
    expect(seen, isEmpty);
    native = {'tunnel': 'yes'};
    expect(await engine.adopt(), isNull);
  });

  group('连着主界面', () {
    const line = NodeItem(
      id: 'e2',
      name: '香港 02',
      countryCode: 'HK',
      city: '香港',
      region: 'ASIA',
      available: true,
      isRecommended: false,
      protocols: ['VLESS'],
      probeHost: 'hk.invalid',
      probePort: 443,
    );

    Future<ProviderContainer> open() async {
      final container = ProviderContainer(overrides: [
        vpnEngineProvider.overrideWithValue(engine),
        nodesProvider.overrideWith((_) async => [line]),
      ]);
      addTearDown(container.dispose);
      container.listen(connectionControllerProvider, (_, __) {});
      await pumpEventQueue();
      return container;
    }

    test('重新打开就是「已连接」，写着原来那条线路，也不会改动用户选的「自动」', () async {
      final app = await open();
      expect(app.read(connectionControllerProvider), VpnStatus.connected);
      expect(app.read(activeLineProvider)?.id, 'e2');
      expect(app.read(selectedNodeProvider), isNull);
      // 之后掉线，新界面要知道。
      events.add({
        'type': 'error',
        'code': 'NETWORK_UNAVAILABLE',
        'identity': id,
        'generation': generation(),
      });
      await pumpEventQueue();
      expect(app.read(connectionFailureProvider)?.code, 'NETWORK_UNAVAILABLE');
    });

    test('断网保护还拦着：说清楚是哪条线路断的，给恢复的按钮', () async {
      native = {...running(connected: false), 'tunnel': false, 'held': true};
      final app = await open();
      expect(app.read(connectionControllerProvider), VpnStatus.error);
      expect(app.read(trafficHeldProvider), isTrue);
      expect(app.read(activeLineProvider)?.id, 'e2');
    });

    test('连着的时候整个 App 被清掉、VPN 也没能自己回来：说清楚，不自动连', () async {
      native = {
        'tunnel': false,
        'connected': false,
        'held': false,
        'lost': true,
        'identity': null,
        'line': null,
        'since': 0,
      };
      final app = await open();
      expect(app.read(connectionControllerProvider), VpnStatus.error);
      expect(app.read(connectionFailureProvider)?.code, 'VPN_LOST');
      expect(app.read(trafficHeldProvider), isFalse);
      expect(calls.map((c) => c.method), isNot(contains('connectXray')));
      expect(calls.map((c) => c.method), isNot(contains('holdTraffic')));
    });

    test('通知栏上点了断开：界面跟着变，不会自己又连回去', () async {
      final app = await open();
      events.add({'type': 'stopped'});
      await pumpEventQueue();
      expect(app.read(connectionControllerProvider), VpnStatus.disconnected);
      expect(app.read(activeLineProvider), isNull);
      expect(calls.map((c) => c.method), isNot(contains('connectXray')));
    });
  });
}
