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
  bool protect = true;
  bool failSameLine = false;
  bool failAll = false;

  /// 现在拦着没有。和真引擎一样：没连上就拦住，连上、断开、放开才解除。
  bool held = false;
  final log = <String>[];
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
    held = false;
    _status.add(VpnStatus.connected);
  }

  @override
  Future<void> disconnect() async {
    log.add('断开');
    held = false;
    _status.add(VpnStatus.disconnected);
  }

  @override
  Future<int?> probe(String host, int port,
          {Duration timeout = const Duration(seconds: 2)}) async =>
      10;
  @override
  Future<int?> probeTunnel() async => tunnelLatency;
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

ProviderContainer _container(
    RecoveringEngine engine, ConnectionPreferences prefs) {
  _linesDown = false;
  final container = ProviderContainer(overrides: [
    vpnDemoModeProvider.overrideWithValue(true),
    vpnEngineProvider.overrideWithValue(engine),
    nodesProvider.overrideWith((ref) async {
      if (_linesDown) throw StateError('服务端暂时连不上');
      return [_line('a'), _line('b')];
    }),
    connectionPreferencesStoreProvider.overrideWithValue(_Prefs(prefs)),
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
      async.elapse(const Duration(seconds: 70));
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
      async.elapse(const Duration(seconds: 8));
      expect(engine.profiles.length, greaterThan(1));
      expect(engine.profiles.last.nodeId, 'a');
      expect(container.read(connectionNoticeProvider), contains('网络已切换'));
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
      // 40 秒判定掉线，之后两次取线路都失败：没有停在「连接失败」，也没有放开网络。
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
