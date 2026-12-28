import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../platform/vpn/vpn_engine.dart';
import '../../connection/presentation/connection_controller.dart';
import '../../home/data/account_view.dart';
import '../../home/data/me_api.dart';
import '../../nodes/data/auto_select.dart';
import '../../nodes/data/countries.dart';
import '../../nodes/data/node_probe.dart';
import '../../nodes/data/node_selection.dart';
import '../../nodes/data/nodes_api.dart';
import 'checkup.dart';
import 'net_probes.dart';

class CheckView {
  const CheckView({required this.lines, this.facts, this.connected = false});
  final Map<CheckItem, CheckLine> lines;

  /// 全部查完才有。
  final CheckFacts? facts;
  final bool connected;

  bool get done => facts != null;
  CheckLine operator [](CheckItem item) => lines[item] ?? CheckLine.waiting;
}

final checkControllerProvider =
    NotifierProvider.autoDispose<CheckController, CheckView>(
        CheckController.new);

/// 一项一项往下查。前一项不通时后面的照样查，这样能分清是哪一段的问题。
class CheckController extends AutoDisposeNotifier<CheckView> {
  var _round = 0;

  @override
  CheckView build() {
    ref.onDispose(() => _round++);
    return const CheckView(lines: {});
  }

  void _put(CheckItem item, CheckLine line) {
    state = CheckView(
        lines: {...state.lines, item: line}, connected: state.connected);
  }

  Future<void> run() async {
    final round = ++_round;
    bool current() => round == _round;
    final engine = ref.read(vpnEngineProvider);
    final probes = ref.read(netProbesProvider);
    final connected =
        ref.read(connectionControllerProvider) == VpnStatus.connected;
    state = CheckView(
        lines: const {CheckItem.net: CheckLine.running}, connected: connected);

    // 1. 你的网络；已经连上时看隧道。
    int? internet, tunnel;
    var dns = false;
    if (connected) {
      tunnel = await engine.probeTunnel();
      if (!current()) return;
      final line = ref.read(activeLineProvider);
      _put(
          CheckItem.net,
          tunnel == null
              ? const CheckLine(CheckState.bad, '连着，但没有回应')
              : CheckLine(
                  CheckState.ok,
                  line == null
                      ? '是通的'
                      : '正走${countryName(line.countryCode)}，是通的',
                  // 1 只表示会话有效，不是真的延迟。
                  tunnel > 1 ? tunnel : null));
    } else {
      final results =
          await Future.wait<Object?>([probes.internet(), probes.dns()]);
      if (!current()) return;
      internet = results[0] as int?;
      dns = results[1]! as bool;
      _put(
          CheckItem.net,
          internet == null
              ? const CheckLine(CheckState.bad, '上不了网')
              : dns
                  ? CheckLine(CheckState.ok, '能正常上网', internet)
                  : const CheckLine(CheckState.bad, '能上网，但查不到网址'));
    }

    // 2. 宇海服务器和账户。
    _put(CheckItem.server, CheckLine.running);
    int? server;
    AccessBlock? block;
    final watch = Stopwatch()..start();
    try {
      final me = await ref.refresh(meProvider.future);
      server = watch.elapsedMilliseconds;
      block = AccountView(me).block;
    } on ApiException {
      // 有回应就说明服务器是通的。
      server = watch.elapsedMilliseconds;
    } catch (_) {
      server = null;
    }
    if (!current()) return;
    _put(
        CheckItem.server,
        server == null
            ? const CheckLine(CheckState.bad, '连不上')
            : block == null
                ? CheckLine(CheckState.ok, '可以访问，账户正常', server)
                : CheckLine(CheckState.bad, _blockNote(block), server));

    // 3. 线路。
    _put(CheckItem.lines, CheckLine.running);
    var regions = 0, up = 0;
    var canTest = !connected && engine.canProbe;
    String? tcp;
    List<NodeItem> nodes = const [];
    try {
      nodes = await ref.read(nodesProvider.future);
    } catch (_) {
      nodes = const [];
    }
    if (!current()) return;
    tcp = preferredEgress(nodes)?.id;
    // 全是走 TCP 的线路时，UDP 被拦也不影响连接。
    final needsUdp = nodes.isEmpty || nodes.any((n) => n.available && !n.isEgress);
    final targets = selectProbeTargets(nodes, perCountry: 2);
    if (canTest && targets.isNotEmpty) {
      final result = await probeNodes(targets, engine.probe,
          isCurrent: current);
      if (!current()) return;
      final by = <String, int?>{};
      for (final n in targets) {
        final ms = result[n.id], old = by[n.countryCode];
        by[n.countryCode] =
            ms == null ? old : (old == null || ms < old ? ms : old);
      }
      regions = by.length;
      up = by.values.whereType<int>().length;
      final best = by.values.whereType<int>().fold<int?>(
          null, (a, b) => a == null || b < a ? b : a);
      ref.read(latencyProvider.notifier).update((old) =>
          {...old, ...result});
      _put(
          CheckItem.lines,
          up == 0
              ? CheckLine(CheckState.bad, '$regions 个地区都没有响应')
              : CheckLine(CheckState.ok, '$regions 个地区有 $up 个响应', best));
    } else {
      canTest = false;
      _put(
          CheckItem.lines,
          CheckLine(
              CheckState.skipped,
              connected
                  ? '已经连上，不用再测'
                  : nodes.isEmpty
                      ? '没有拿到线路列表'
                      : '这些线路不能单独测'));
    }

    // 4. UDP。
    _put(CheckItem.udp, CheckLine.running);
    int? udp;
    try {
      udp = await probes.udp();
    } catch (_) {
      udp = null;
    }
    if (!current()) return;
    _put(
        CheckItem.udp,
        udp == null
            ? connected || !needsUdp
                ? const CheckLine(CheckState.skipped, '没有回应，不影响现在的线路')
                : const CheckLine(CheckState.bad, '当前网络把它挡住了')
            : CheckLine(CheckState.ok, '没有被拦', udp));

    state = CheckView(
        lines: state.lines,
        connected: connected,
        facts: CheckFacts(
            internet: internet,
            dns: dns,
            server: server,
            block: block,
            connected: connected,
            tunnel: tunnel,
            regions: regions,
            regionsUp: up,
            canTestLines: canTest,
            udp: udp,
            needsUdp: needsUdp,
            tcpLine: tcp));
  }

  static String _blockNote(AccessBlock block) => switch (block) {
        AccessBlock.noPlan => '可以访问，账户还没开通',
        AccessBlock.trialEnded => '可以访问，试用已结束',
        AccessBlock.expired => '可以访问，套餐已到期',
        AccessBlock.quota => '可以访问，流量已用完',
        AccessBlock.suspended => '可以访问，账户已停用',
      };
}
