import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yuhai_vpn/features/connection/presentation/connection_controller.dart';
import 'package:yuhai_vpn/features/nodes/data/nodes_api.dart';
import 'package:yuhai_vpn/features/nodes/data/node_selection.dart';
import 'package:yuhai_vpn/features/settings/data/connection_preferences.dart';
import 'package:yuhai_vpn/platform/vpn/tunnel_diagnostic.dart';
import 'package:yuhai_vpn/platform/vpn/vpn_engine.dart';

class _Prefs implements ConnectionPreferencesStorage {
  _Prefs(this.value);
  ConnectionPreferences value;
  @override
  Future<ConnectionPreferences> load() async => value;
  @override
  Future<void> save(ConnectionPreferences preferences) async {
    value = preferences;
  }
}

class RecoveringEngine implements VpnEngine {
  final profiles = <ConnectProfile>[];
  int holds = 0, releases = 0;
  int? tunnelLatency = 1;
  int epoch = 1;
  @override
  bool roams = false;
  bool protect = true;
  bool failSameLine = false;
  bool failAll = false;

  /// 这些线路收下配置以后一直没有回应。
  final silent = <String>{};
  var _round = 0;

  /// 现在拦着没有。和真引擎一样：没连上就拦住，连上、断开、放开才解除。
  bool held = false;
  final log = <String>[];

  /// 探一次要多久。
  Duration probeTakes = Duration.zero;
  int probes = 0;
  final _status = StreamController<VpnStatus>.broadcast(sync: true);
  final _stats = StreamController<VpnStats>.broadcast(sync: true);
  final _failures = StreamController<VpnFailure>.broadcast(sync: true);

  @override
  bool get canProbe => true;
  @override
  bool get canRecover => true;
  @override
  Stream<VpnStatus> get status => _status.stream;
  @override
  Stream<VpnStats> get stats => _stats.stream;
  @override
  Stream<VpnFailure> get failures => _failures.stream;
  @override
  Future<bool> prepare() async => true;
  @override
  Future<void> applyPolicy({required bool leakProtect}) async {
    protect = leakProtect;
  }

  @override
  Future<void> connect(ConnectProfile profile) async {
    profiles.add(profile);
    log.add('连 ${profile.nodeId}');
    if (failAll ||
        (failSameLine && profile.nodeId != 'b' && profiles.length > 1)) {
      held = protect;
      _failures.add(const VpnFailure('NETWORK_UNAVAILABLE', '网络暂不可用，请检查网络后重试'));
      _status.add(VpnStatus.error);
      return;
    }
    final round = ++_round;
    if (silent.contains(profile.nodeId)) {
      await Future<void>.delayed(const Duration(seconds: 25));
      if (round != _round) return; // 断开了，或者已经在连别的
      held = protect;
      _failures.add(const VpnFailure('HANDSHAKE_TIMEOUT', '线路没有回应'));
      return;
    }
    held = false;
    _status.add(VpnStatus.connected);
  }

  @override
  Future<void> disconnect() async {
    log.add('断开');
    _round++;
    held = false;
    _status.add(VpnStatus.disconnected);
  }

  @override
  Future<int?> probe(String host, int port,
          {Duration timeout = const Duration(seconds: 2)}) async =>
      10 + host.codeUnitAt(0); // a 比 b 快
  @override
  Future<int?> probeTunnel() async {
    probes++;
    if (probeTakes > Duration.zero) await Future<void>.delayed(probeTakes);
    return tunnelLatency;
  }

  /// 引擎每秒报一次的流量。
  void traffic({int down = 0, int up = 0}) => _stats.add(VpnStats(
      upBytes: up,
      downBytes: down,
      upSpeed: 0,
      downSpeed: 0,
      since: DateTime(2026)));

  @override
  Future<bool> holdTraffic() async {
    holds++;
    log.add('拦住');
    return held = protect;
  }

  @override
  Future<bool> holding() async => held;

  @override
  Future<void> releaseTraffic() async {
    releases++;
    _round++;
    held = false;
  }

  @override
  Future<int> networkEpoch() async => epoch;

  void revoked() {
    _failures
        .add(const VpnFailure('VPN_REVOKED', 'VPN 已被系统或其他 VPN 应用接管，请重新连接'));
    _status.add(VpnStatus.error);
  }

  void dispose() {
    unawaited(_status.close());
    unawaited(_stats.close());
    unawaited(_failures.close());
  }
}

/// 会报告握手结果的引擎（Windows 是这样）：线路都没有回应。
class _ReportingEngine extends RecoveringEngine implements HandshakeReporter {
  _ReportingEngine() {
    failAll = true;
  }
  @override
  bool get reportsHandshake => true;
  @override
  TunnelDiagnostic? get tunnelDiagnostic => null;
}

NodeItem _line(String id) => NodeItem(
      id: id,
      name: id,
      countryCode: 'SG',
      city: '新加坡',
      region: 'ASIA',
      available: true,
      isRecommended: id == 'a',
      protocols: const ['MOCK'],
      probeHost: '$id.invalid',
      probePort: 443,
    );

/// 置为 true 时线路列表读取失败（模拟重连途中服务端暂时连不上）。
var _linesDown = false;

/// 设备自己有没有网；null 是分不清（Windows）。
bool? _online;

ProviderContainer _container(
    RecoveringEngine engine, ConnectionPreferences prefs) {
  _linesDown = false;
  _online = null;
  final container = ProviderContainer(overrides: [
    vpnDemoModeProvider.overrideWithValue(true),
    vpnEngineProvider.overrideWithValue(engine),
    nodesProvider.overrideWith((ref) async {
      if (_linesDown) throw StateError('服务端暂时连不上');
      return [_line('a'), _line('b')];
    }),
    connectionPreferencesStoreProvider.overrideWithValue(_Prefs(prefs)),
    onlineProvider.overrideWithValue(() async => _online),
  ]);
  container.read(selectedNodeProvider.notifier).state = 'a';
  return container;
}

void _finish(
    dynamic async, ProviderContainer container, RecoveringEngine engine) {
  container.dispose();
  engine.dispose();
  async.elapse(const Duration(milliseconds: 20));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('卡死两次后重连当前线路，只有断开才放开网络', () {
    fakeAsync((async) {
      final engine = RecoveringEngine();
      final container = _container(engine, const ConnectionPreferences());
      container.read(connectionPreferencesProvider.future);
      container.read(connectionControllerProvider.notifier).toggle();
      async.elapse(const Duration(milliseconds: 50));
      expect(container.read(connectionControllerProvider), VpnStatus.connected);
      engine.tunnelLatency = null;
      async.elapse(const Duration(seconds: 43));
      expect(engine.profiles.length, greaterThan(1));
      expect(engine.profiles.last.nodeId, 'a');
      expect(engine.holds, greaterThan(0));
      expect(container.read(connectionNoticeProvider), contains('重连中'));
      expect(container.read(trafficHeldProvider), isTrue);
      container.read(connectionControllerProvider.notifier).release();
      async.elapse(const Duration(milliseconds: 20));
      expect(engine.releases, greaterThan(0));
      expect(
          container.read(connectionControllerProvider), VpnStatus.disconnected);
      expect(container.read(trafficHeldProvider), isFalse);
      _finish(async, container, engine);
    });
  });

  test('同一线路连续失败后切到同一国家的另一条', () {
    fakeAsync((async) {
      final engine = RecoveringEngine()..failSameLine = true;
      final container = _container(engine, const ConnectionPreferences());
      container.read(connectionControllerProvider.notifier).toggle();
      async.elapse(const Duration(milliseconds: 50));
      engine.tunnelLatency = null;
      async.elapse(const Duration(seconds: 39));
      expect(engine.profiles.last.nodeId, 'b');
      expect(container.read(selectedNodeProvider), 'b');
      expect(container.read(connectionControllerProvider), VpnStatus.connected);
      expect(container.read(connectionNoticeProvider), contains('已切换线路'));
      expect(container.read(connectionFailureProvider)?.code,
          isNot('SELECTION_CHANGED'));
      _finish(async, container, engine);
    });
  });

  test('网络切换先重连当前线路', () {
    fakeAsync((async) {
      final engine = RecoveringEngine();
      final container = _container(engine, const ConnectionPreferences());
      container.read(connectionControllerProvider.notifier).toggle();
      async.elapse(const Duration(seconds: 4));
      engine.epoch = 2;
      final said = <String?>[];
      container.listen(connectionNoticeProvider, (_, now) => said.add(now));
      async.elapse(const Duration(seconds: 8));
      expect(engine.profiles.length, greaterThan(1));
      expect(engine.profiles.last.nodeId, 'a');
      expect(said.first, contains('网络已切换'));
      expect(container.read(connectionControllerProvider), VpnStatus.connected);
      // 连上了就不再写着「重连中」。
      expect(container.read(connectionNoticeProvider), isNull);
      _finish(async, container, engine);
    });
  });

  test('关闭自动重连时只拦住流量，不自己重连', () {
    fakeAsync((async) {
      final engine = RecoveringEngine();
      final container =
          _container(engine, const ConnectionPreferences(autoRecover: false));
      container.read(connectionPreferencesProvider.future);
      async.elapse(const Duration(milliseconds: 50));
      container.read(connectionControllerProvider.notifier).toggle();
      async.elapse(const Duration(milliseconds: 50));
      expect(container.read(connectionControllerProvider), VpnStatus.connected);
      engine.tunnelLatency = null;
      async.elapse(const Duration(seconds: 43));
      expect(engine.profiles, hasLength(1));
      expect(
          container.read(connectionControllerProvider), VpnStatus.reconnecting);
      expect(container.read(connectionNoticeProvider), contains('已保护'));
      expect(engine.holds, greaterThan(0));
      _finish(async, container, engine);
    });
  });

  test('重连时取线路失败也按退避继续重试，服务端恢复后连上，期间一直拦着', () {
    fakeAsync((async) {
      final engine = RecoveringEngine();
      final container = _container(engine, const ConnectionPreferences());
      container.read(connectionControllerProvider.notifier).toggle();
      async.elapse(const Duration(milliseconds: 50));
      expect(container.read(connectionControllerProvider), VpnStatus.connected);
      engine.tunnelLatency = null;
      _linesDown = true;
      async.elapse(const Duration(seconds: 47));
      // 二十几秒判定掉线，之后几次取线路都失败：没有停在「连接失败」，也没有放开网络。
      expect(engine.profiles, hasLength(1));
      expect(engine.holds, greaterThan(1));
      expect(engine.releases, 0);
      expect(container.read(trafficHeldProvider), isTrue);
      _linesDown = false;
      engine.tunnelLatency = 1;
      async.elapse(const Duration(seconds: 20));
      expect(engine.profiles.length, greaterThan(1));
      expect(
          container.read(connectionControllerProvider), VpnStatus.connected);
      expect(engine.releases, 0);
      _finish(async, container, engine);
    });
  });

  /// 连上以后交给 [body]。
  void live(void Function(FakeAsync, RecoveringEngine, ProviderContainer) body,
      [ConnectionPreferences prefs = const ConnectionPreferences()]) {
    fakeAsync((async) {
      final engine = RecoveringEngine();
      final container = _container(engine, prefs);
      container.read(connectionPreferencesProvider.future);
      async.elapse(const Duration(milliseconds: 50));
      container.read(connectionControllerProvider.notifier).toggle();
      async.elapse(const Duration(milliseconds: 50));
      expect(container.read(connectionControllerProvider), VpnStatus.connected);
      engine.log.clear();
      body(async, engine, container);
      _finish(async, container, engine);
    });
  }

  test('有一次没通，三秒后再探：通了就当没事，还不通就重连', () {
    live((async, engine, container) {
      engine.tunnelLatency = null;
      async.elapse(const Duration(seconds: 21));
      expect(engine.probes, 1);
      engine.tunnelLatency = 30;
      async.elapse(const Duration(seconds: 3));
      expect(engine.probes, 2);
      expect(engine.log, isEmpty);
      expect(container.read(connectionControllerProvider), VpnStatus.connected);
      // 下一轮连着两次不通：不用再等一个 20 秒。
      engine.tunnelLatency = null;
      async.elapse(const Duration(seconds: 20));
      expect(engine.log.first, '拦住');
    });
  });

  test('正在下大文件，探测排不上队：不算断', () {
    live((async, engine, container) {
      engine.tunnelLatency = null;
      engine.probeTakes = const Duration(seconds: 8);
      var down = 0;
      final flow = Timer.periodic(const Duration(seconds: 1),
          (_) => engine.traffic(down: down += 300 << 10));
      async.elapse(const Duration(minutes: 3));
      expect(engine.probes, greaterThan(5));
      expect(engine.log, isEmpty);
      // 流量也停了：这回真的断了。
      flow.cancel();
      async.elapse(const Duration(seconds: 42));
      expect(engine.log.first, '拦住');
    });
  });

  test('手机自己没网：隧道留着等，网络回来马上接着用，不重连', () {
    live((async, engine, container) {
      engine.tunnelLatency = null;
      _online = false;
      async.elapse(const Duration(seconds: 21)); // 探一次不通，直接连服务器也不通，就够了
      expect(
          container.read(connectionControllerProvider), VpnStatus.reconnecting);
      expect(container.read(connectionNoticeProvider), contains('连不上网'));
      async.elapse(const Duration(minutes: 2));
      expect(engine.log, isEmpty); // 没有拆，也没有白白重连
      _online = true;
      engine.tunnelLatency = 40;
      async.elapse(const Duration(seconds: 4));
      expect(container.read(connectionControllerProvider), VpnStatus.connected);
      expect(container.read(connectionNoticeProvider), isNull);
      expect(engine.log, isEmpty);
    });
  });

  test('网络刚回来那一下还没探通，下一下通了：界面改回已连接', () {
    live((async, engine, container) {
      engine.tunnelLatency = null;
      _online = false;
      async.elapse(const Duration(minutes: 1));
      expect(
          container.read(connectionControllerProvider), VpnStatus.reconnecting);
      _online = true; // 直接连服务器已经通了，隧道里的旧连接还要一会儿才醒过来
      async.elapse(const Duration(seconds: 3));
      engine.tunnelLatency = 40;
      async.elapse(const Duration(seconds: 2));
      expect(container.read(connectionControllerProvider), VpnStatus.connected);
      expect(container.read(connectionNoticeProvider), isNull);
      expect(engine.log, isEmpty);
    });
  });

  test('网络回来了，线路还是不通：这时才重连', () {
    live((async, engine, container) {
      engine.tunnelLatency = null;
      _online = false;
      async.elapse(const Duration(minutes: 1));
      _online = true;
      async.elapse(const Duration(seconds: 3));
      expect(engine.log, isEmpty); // 刚有网，再给隧道一次机会
      async.elapse(const Duration(seconds: 4));
      expect(engine.log.take(2), ['拦住', '连 a']);
      expect(container.read(connectionControllerProvider), VpnStatus.connected);
    });
  });

  test('换了网络，隧道自己接得上（安卓）：马上探一次，不拆不重连', () {
    live((async, engine, container) {
      engine.roams = true;
      async.elapse(const Duration(seconds: 5));
      final before = engine.probes;
      engine.epoch++;
      async.elapse(const Duration(seconds: 4));
      expect(engine.probes, before + 1);
      expect(engine.log, isEmpty);
      expect(container.read(connectionControllerProvider), VpnStatus.connected);
      // 换过去以后真的不通，几秒就重连，不用等下一个 20 秒。
      _online = true;
      engine
        ..tunnelLatency = null
        ..epoch += 1;
      async.elapse(const Duration(seconds: 8));
      expect(engine.log.first, '拦住');
    });
  });

  test('网络整个没了再回来（安卓）：隧道一直留着，回来就接着用', () {
    live((async, engine, container) {
      engine.roams = true;
      async.elapse(const Duration(seconds: 5));
      engine
        ..epoch += 1
        ..tunnelLatency = null;
      _online = false;
      async.elapse(const Duration(minutes: 3));
      expect(
          container.read(connectionControllerProvider), VpnStatus.reconnecting);
      engine
        ..epoch += 1
        ..tunnelLatency = 40;
      _online = true;
      async.elapse(const Duration(seconds: 4));
      expect(container.read(connectionControllerProvider), VpnStatus.connected);
      expect(engine.log, isEmpty);
    });
  });

  test('重连的时候手机没网：不白试，不换线路；网一回来马上连原来那条', () {
    live((async, engine, container) {
      async.elapse(const Duration(seconds: 5));
      engine.epoch++; // 网络没了，系统会说
      _online = false;
      engine.tunnelLatency = null;
      async.elapse(const Duration(seconds: 50));
      expect(engine.log, ['拦住']);
      expect(container.read(connectionNoticeProvider), contains('连不上网'));
      expect(container.read(connectionNoticeProvider), contains('已保护'));
      expect(container.read(trafficHeldProvider), isTrue);
      _online = true;
      engine.tunnelLatency = 40;
      async.elapse(const Duration(seconds: 3));
      expect(engine.log.last, '连 a');
      expect(container.read(connectionControllerProvider), VpnStatus.connected);
      expect(container.read(selectedNodeProvider), 'a');
    });
  });

  test('退避等到一半换了网络：不等了，马上连', () {
    live((async, engine, container) {
      _linesDown = true;
      engine.tunnelLatency = null;
      async.elapse(const Duration(seconds: 60)); // 已经等到十几秒一次
      final before = engine.profiles.length;
      _linesDown = false;
      engine.tunnelLatency = 40;
      engine.epoch++;
      async.elapse(const Duration(seconds: 3));
      expect(engine.profiles.length, before + 1);
      expect(container.read(connectionControllerProvider), VpnStatus.connected);
    });
  });

  test('我们的服务器没回应，不怪线路：不换；一直连不上服务器，每分钟还是试一次', () {
    live((async, engine, container) {
      _online = true;
      _linesDown = true;
      engine.tunnelLatency = null;
      async.elapse(const Duration(minutes: 3));
      expect(container.read(selectedNodeProvider), 'a');
      expect(engine.profiles, hasLength(1));
      _online = false;
      _linesDown = false;
      async.elapse(const Duration(seconds: 130));
      expect(engine.profiles.length, greaterThan(1));
      expect(engine.profiles.last.nodeId, 'a');
    });
  });

  test('手机有网，重连一次还是不通：换同一国家的下一条', () {
    live((async, engine, container) {
      _online = true;
      engine.failSameLine = true;
      engine.tunnelLatency = null;
      async.elapse(const Duration(seconds: 33));
      expect(engine.profiles.map((p) => p.nodeId), ['a', 'a', 'b']);
      expect(container.read(connectionControllerProvider), VpnStatus.connected);
    });
  });

  /// 自动选择：最快的是 a。
  void auto(
      void Function(FakeAsync, RecoveringEngine, ProviderContainer) body) {
    fakeAsync((async) {
      final engine = RecoveringEngine();
      final container = _container(engine, const ConnectionPreferences());
      container.read(selectedNodeProvider.notifier).state = null;
      container.read(connectionPreferencesProvider.future);
      async.elapse(const Duration(milliseconds: 50));
      body(async, engine, container);
      _finish(async, container, engine);
    });
  }

  test('自动选择：最快的那条没有回应，自己换一条，不用再点', () {
    auto((async, engine, container) {
      engine.silent.add('a');
      container.read(connectionControllerProvider.notifier).toggle();
      async.elapse(const Duration(seconds: 1));
      expect(engine.profiles.single.nodeId, 'a');
      async.elapse(const Duration(seconds: 25));
      expect(engine.profiles.map((p) => p.nodeId), ['a', 'b']);
      expect(container.read(connectionControllerProvider), VpnStatus.connected);
      expect(container.read(activeLineProvider)?.id, 'b');
      expect(container.read(selectedNodeProvider), isNull); // 还是自动选择
      expect(container.read(connectionFailureProvider), isNull);
    });
  });

  test('自动选择：哪条都没有回应，试三次就停下来说清楚', () {
    auto((async, engine, container) {
      engine.silent.addAll(['a', 'b']);
      container.read(connectionControllerProvider.notifier).toggle();
      async.elapse(const Duration(minutes: 3));
      expect(engine.profiles, hasLength(3));
      expect(container.read(connectionControllerProvider), VpnStatus.error);
      expect(container.read(connectionFailureProvider)?.code,
          'HANDSHAKE_TIMEOUT');
      expect(container.read(trafficHeldProvider), isTrue);
      // 再点一次，又有三次机会。
      container.read(connectionControllerProvider.notifier).toggle();
      async.elapse(const Duration(minutes: 3));
      expect(engine.profiles, hasLength(6));
    });
  });

  test('自动选择换到一半点了取消：停下，网络放开', () {
    auto((async, engine, container) {
      engine.silent.addAll(['a', 'b']);
      final controller = container.read(connectionControllerProvider.notifier);
      controller.toggle();
      async.elapse(const Duration(seconds: 30));
      expect(container.read(connectionControllerProvider), VpnStatus.connecting);
      controller.toggle();
      async.elapse(const Duration(minutes: 1));
      expect(
          container.read(connectionControllerProvider), VpnStatus.disconnected);
      expect(engine.held, isFalse);
      expect(engine.profiles, hasLength(2));
    });
  });

  test('自动选择：用着的那条没了回应，直接换下一条；过一会儿换了网络再从头挑', () {
    auto((async, engine, container) {
      _online = true;
      container.read(connectionControllerProvider.notifier).toggle();
      async.elapse(const Duration(milliseconds: 50));
      expect(container.read(activeLineProvider)?.id, 'a');
      engine.tunnelLatency = null;
      async.elapse(const Duration(seconds: 26));
      expect(container.read(activeLineProvider)?.id, 'b');
      engine.tunnelLatency = 30;
      async.elapse(const Duration(seconds: 8));
      expect(container.read(connectionControllerProvider), VpnStatus.connected);
      engine.epoch++;
      async.elapse(const Duration(seconds: 8));
      expect(container.read(activeLineProvider)?.id, 'a');
    });
  });

  test('自己点的线路没有回应：不擅自换', () {
    fakeAsync((async) {
      final engine = RecoveringEngine()..silent.add('a');
      final container = _container(engine, const ConnectionPreferences());
      container.read(connectionControllerProvider.notifier).toggle();
      async.elapse(const Duration(minutes: 2));
      expect(engine.profiles, hasLength(1));
      expect(container.read(connectionControllerProvider), VpnStatus.error);
      _finish(async, container, engine);
    });
  });

  test('回到前台马上探一次；没连着的时候不探', () {
    live((async, engine, container) {
      final controller = container.read(connectionControllerProvider.notifier);
      controller.checkNow();
      async.elapse(const Duration(milliseconds: 20));
      expect(engine.probes, 1);
      controller.release();
      async.elapse(const Duration(milliseconds: 20));
      controller.checkNow();
      async.elapse(const Duration(minutes: 1));
      expect(engine.probes, 1);
    });
  });

  test('系统撤掉 VPN 后不自动重连', () {
    fakeAsync((async) {
      final engine = RecoveringEngine();
      final container = _container(engine, const ConnectionPreferences());
      container.read(connectionControllerProvider.notifier).toggle();
      async.elapse(const Duration(milliseconds: 50));
      engine.revoked();
      async.elapse(const Duration(seconds: 60));
      expect(engine.profiles, hasLength(1));
      expect(container.read(connectionFailureProvider)?.code, 'VPN_REVOKED');
      _finish(async, container, engine);
    });
  });

  test('连着换线：先拦住再连新的，中间没有断开过', () {
    fakeAsync((async) {
      final engine = RecoveringEngine();
      final container = _container(engine, const ConnectionPreferences());
      final controller = container.read(connectionControllerProvider.notifier);
      controller.toggle();
      async.elapse(const Duration(milliseconds: 50));
      engine.log.clear();
      final seen = <VpnStatus>[];
      container.listen(connectionControllerProvider, (_, now) => seen.add(now));
      controller.switchTo('b');
      expect(container.read(selectedNodeProvider), 'b');
      async.elapse(const Duration(milliseconds: 50));
      expect(engine.log, ['拦住', '连 b']);
      expect(seen, [VpnStatus.connecting, VpnStatus.connected]);
      // 连上了就不用再说「拦着」。
      expect(container.read(trafficHeldProvider), isFalse);
      expect(container.read(connectionFailureProvider), isNull);
      // 换完以后掉线，照样自动重连。
      engine.tunnelLatency = null;
      async.elapse(const Duration(seconds: 43));
      expect(engine.profiles.last.nodeId, 'b');
      expect(engine.profiles.length, greaterThan(2));
      _finish(async, container, engine);
    });
  });

  test('换线没连上：接着拦，也照实说，点断开才放开', () {
    fakeAsync((async) {
      final engine = RecoveringEngine();
      final container = _container(engine, const ConnectionPreferences());
      final controller = container.read(connectionControllerProvider.notifier);
      controller.toggle();
      async.elapse(const Duration(milliseconds: 50));
      engine.log.clear();
      _linesDown = true; // 新线路的资料取不到
      controller.switchTo('b');
      async.elapse(const Duration(seconds: 1));
      expect(container.read(connectionControllerProvider), VpnStatus.error);
      expect(engine.log, ['拦住']);
      expect(container.read(trafficHeldProvider), isTrue);
      // 再试一次还是不行：网络还拦着，不能当成没事。
      controller.toggle();
      async.elapse(const Duration(seconds: 1));
      expect(container.read(connectionControllerProvider), VpnStatus.error);
      expect(engine.held, isTrue);
      expect(container.read(trafficHeldProvider), isTrue);
      controller.release();
      async.elapse(const Duration(milliseconds: 50));
      expect(engine.held, isFalse);
      expect(container.read(trafficHeldProvider), isFalse);
      expect(
          container.read(connectionControllerProvider), VpnStatus.disconnected);
      _finish(async, container, engine);
    });
  });

  test('换线途中点了断开：不留下拦截', () {
    fakeAsync((async) {
      final engine = RecoveringEngine();
      final container = _container(engine, const ConnectionPreferences());
      final controller = container.read(connectionControllerProvider.notifier);
      controller.toggle();
      async.elapse(const Duration(milliseconds: 50));
      controller.switchTo('b');
      controller.toggle(); // 正在换，主按钮是「取消」
      async.elapse(const Duration(seconds: 1));
      expect(engine.held, isFalse);
      expect(container.read(trafficHeldProvider), isFalse);
      expect(
          container.read(connectionControllerProvider), VpnStatus.disconnected);
      expect(engine.profiles, hasLength(1));
      _finish(async, container, engine);
    });
  });

  test('断网保护关着时换线：先断开再连', () {
    fakeAsync((async) {
      final engine = RecoveringEngine();
      final container =
          _container(engine, const ConnectionPreferences(leakProtect: false));
      container.read(connectionPreferencesProvider.future);
      async.elapse(const Duration(milliseconds: 50));
      final controller = container.read(connectionControllerProvider.notifier);
      controller.toggle();
      async.elapse(const Duration(milliseconds: 50));
      engine.log.clear();
      controller.switchTo('b');
      async.elapse(const Duration(milliseconds: 50));
      expect(engine.log, ['断开', '连 b']);
      expect(container.read(connectionControllerProvider), VpnStatus.connected);
      _finish(async, container, engine);
    });
  });

  test('引擎没连上时替用户拦住了流量：界面要知道', () async {
    final engine = _ReportingEngine();
    final container = _container(engine, const ConnectionPreferences());
    addTearDown(engine.dispose);
    addTearDown(container.dispose);
    await container.read(connectionControllerProvider.notifier).toggle();
    expect(container.read(connectionControllerProvider), VpnStatus.error);
    expect(engine.held, isTrue);
    expect(container.read(trafficHeldProvider), isTrue);
  });

  test('还没连上就失败时不会进入重连循环', () {
    fakeAsync((async) {
      final engine = RecoveringEngine()..failAll = true;
      final container = _container(engine, const ConnectionPreferences());
      container.read(connectionControllerProvider.notifier).toggle();
      async.elapse(const Duration(seconds: 30));
      expect(engine.profiles, hasLength(1));
      expect(container.read(connectionControllerProvider), VpnStatus.error);
      _finish(async, container, engine);
    });
  });
}
