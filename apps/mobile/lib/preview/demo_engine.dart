import 'dart:async';
import 'dart:math' as math;

import '../features/check/data/net_probes.dart';
import '../platform/vpn/vpn_engine.dart';
import 'scenario.dart';

/// 演示用的引擎：按剧本走，不碰真实网络。
class DemoVpnEngine implements VpnEngine {
  DemoVpnEngine(this.scenario);
  final DemoScenario scenario;

  final _status = StreamController<VpnStatus>.broadcast();
  final _stats = StreamController<VpnStats>.broadcast();
  final _failures = StreamController<VpnFailure>.broadcast();
  final _random = math.Random(7);
  var _now = VpnStatus.disconnected;
  Timer? _ticker, _wait;
  var _round = 0, _up = 0, _down = 0, _beat = 0;
  var _gone = false, _held = false;

  @override
  Stream<VpnStatus> get status => _status.stream;
  @override
  Stream<VpnStats> get stats => _stats.stream;
  @override
  Stream<VpnFailure> get failures => _failures.stream;
  @override
  bool get canProbe => !_gone;
  @override
  bool get canRecover => scenario.engine == DemoEngine.held;
  @override
  Future<void> applyPolicy({required bool leakProtect}) async {}
  @override
  Future<bool> holdTraffic() async => _held = canRecover;
  @override
  Future<bool> holding() async => _held;
  @override
  Future<void> releaseTraffic() async => _held = false;
  @override
  bool get roams => false;

  @override
  Future<int> networkEpoch() async => 0;
  @override
  Future<bool> prepare() async => !_gone;

  @override
  Future<int?> probeTunnel() async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    return scenario.engine == DemoEngine.stuck ? null : 23;
  }

  void _set(VpnStatus s) {
    if (_gone) return;
    _now = s;
    _status.add(s);
  }

  @override
  Future<void> connect(ConnectProfile profile) async {
    if (_gone ||
        _now == VpnStatus.connecting ||
        _now == VpnStatus.connected) {
      return;
    }
    ++_round;
    _set(VpnStatus.connecting);
    if (scenario.engine == DemoEngine.slow) return; // 一直连着，等用户取消
    _wait = Timer(const Duration(milliseconds: 2600), _finish);
  }

  void _finish() {
    if (scenario.engine == DemoEngine.fail ||
        scenario.engine == DemoEngine.held) {
      _failures.add(const VpnFailure('HANDSHAKE_TIMEOUT', '这条线路没有回应，换一条试试'));
      _set(VpnStatus.error);
      return;
    }
    final since = DateTime.now();
    _up = 21 << 20;
    _down = 168 << 20;
    _set(VpnStatus.connected);
    void beat() {
      // 一条起伏自然的曲线，不是乱跳的随机数。
      final t = _beat++ / 5;
      final down = (5.2 + 3 * math.sin(t) + 1.4 * math.sin(t * 2.7) +
              _random.nextDouble()) *
          1048576;
      final up = (.7 + .4 * math.sin(t * 1.3) + _random.nextDouble() * .2) *
          1048576;
      _up += up.round();
      _down += down.round();
      _stats.add(VpnStats(
          upBytes: _up,
          downBytes: _down,
          upSpeed: up.round(),
          downSpeed: down.round(),
          since: since));
    }

    beat();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => beat());
  }

  @override
  Future<void> disconnect() async {
    if (_gone) return;
    final round = ++_round;
    _wait?.cancel();
    _ticker?.cancel();
    _ticker = null;
    if (_now == VpnStatus.disconnected) return;
    _set(VpnStatus.disconnecting);
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!_gone && round == _round) _set(VpnStatus.disconnected);
  }

  static const _ms = {
    'sg': 12,
    'my': 18,
    'th': 31,
    'hk': 38,
    'tw': 52,
    'jp': 71,
    'kr': 86,
    'au': 112,
    'fr': 169,
    'de': 176,
    'gb': 181,
    'us': 198,
  };

  @override
  Future<int?> probe(String host, int port,
      {Duration timeout = const Duration(seconds: 2)}) async {
    await Future<void>.delayed(const Duration(milliseconds: 90));
    if (_gone ||
        const {DemoNet.offline, DemoNet.lines, DemoNet.server}
            .contains(scenario.net)) {
      return null;
    }
    final m = RegExp(r'^([a-z]{2})(\d)').firstMatch(host);
    final base = _ms[m?.group(1)];
    if (base == null || m?.group(1) == 'gb') return null;
    return base + (int.parse(m!.group(2)!) - 1) * 9;
  }

  void dispose() {
    if (_gone) return;
    _gone = true;
    _wait?.cancel();
    _ticker?.cancel();
    _status.close();
    _stats.close();
    _failures.close();
  }
}

/// 演示用的网络测试。
class DemoProbes implements NetProbes {
  const DemoProbes(this.net);
  final DemoNet net;

  @override
  Future<int?> internet() async {
    await Future<void>.delayed(const Duration(milliseconds: 500));
    return net == DemoNet.offline ? null : 24;
  }

  @override
  Future<bool> dns() async =>
      net != DemoNet.offline && net != DemoNet.dns;

  @override
  Future<int?> udp() async {
    await Future<void>.delayed(const Duration(milliseconds: 700));
    return const {DemoNet.udp, DemoNet.offline}.contains(net) ? null : 41;
  }
}
