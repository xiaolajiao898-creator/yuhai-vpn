import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/format.dart';
import '../../../platform/vpn/egress_profile.dart';
import '../../../platform/vpn/vpn_engine.dart';
import '../../../ui/ui.dart';
import '../../nodes/data/countries.dart';
import '../../nodes/data/nodes_api.dart';
import '../data/account_view.dart';

/// 首页底部面板：当前线路、速度、主按钮。只负责显示，动作由首页传进来。
class ConnectPanel extends StatelessWidget {
  const ConnectPanel({
    super.key,
    required this.status,
    required this.failure,
    required this.held,
    required this.block,
    required this.view,
    required this.auto,
    required this.selectedMissing,
    required this.line,
    required this.latency,
    required this.stats,
    required this.onPower,
    required this.onRelease,
    required this.onLines,
  });

  final VpnStatus status;
  final VpnFailure? failure;

  /// 断网保护正拦着本地网络。
  final bool held;
  final AccessBlock? block;
  final AccountView? view;

  /// 没有手选线路，由 App 自动挑。
  final bool auto;
  final bool selectedMissing;
  final NodeItem? line;
  final int? latency;
  final VpnStats? stats;
  final VoidCallback onPower, onRelease, onLines;

  bool get _idle =>
      status == VpnStatus.disconnected || status == VpnStatus.error;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          YhReveal(
              show: view?.pendingOrder != null,
              child: view?.pendingOrder == null
                  ? const SizedBox.shrink()
                  : _pending(context)),
          _lineRow(context),
          // 速度和提示插在按钮上面，自己展开；按钮一直在原来的位置。
          YhReveal(
              show: status == VpnStatus.connected,
              child: _Metrics(stats: stats)),
          YhReveal(
              show: held,
              child: _HeldNote(
                  text: status == VpnStatus.error
                      ? '断网保护拦住了本地网络，点「断开并恢复网络」才会放开'
                      : '断网保护开着，流量没有漏出去')),
          // 按钮下面多出来的一行小字，从下面长出来。
          AnimatedSize(
            duration: Duration(milliseconds: context.stillMotion ? 1 : 260),
            curve: Curves.easeInOutCubic,
            alignment: Alignment.topCenter,
            child: _buttons(context),
          ),
        ],
      );

  bool get _blocked => _idle && block != null;

  Widget _pending(BuildContext context) {
    final skin = context.skin;
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 6, 0, 4),
      child: YhCard(
        onTap: () => context.push(Routes.payFor(view!.pendingOrder!)),
        color: skin.amberSoft,
        radius: 14,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(children: [
          Icon(YhIcons.timer, size: 19, color: skin.amber),
          const SizedBox(width: 9),
          Expanded(
            child: Text('有一笔订单还没付完，点这里接着付',
                style: YhType.section
                    .copyWith(fontSize: 14, color: skin.amber)),
          ),
          Icon(YhIcons.caretRight, size: 16, color: skin.amber),
        ]),
      ),
    );
  }

  Widget _lineRow(BuildContext context) {
    final skin = context.skin;
    final n = line;
    final String title, note;
    if (n != null) {
      title = countryName(n.countryCode);
      note = [
        if (auto && !_idle) '自动选择',
        if (n.name != title) n.name,
        if (n.isEgress && n.protocols.isNotEmpty)
          egressProtocolLabel(n.protocols.first),
        if (n.isEgress && n.supportsUdp == false) '不支持 UDP',
        if (_idle && !n.available) n.unavailableLabel,
      ].join(' · ');
    } else if (selectedMissing) {
      title = '选好的线路不见了';
      note = '点这里重新选一条，或改成自动选择';
    } else if (!auto) {
      title = '已选线路';
      note = '正在更新线路状态';
    } else {
      title = '自动选择';
      note = _idle ? '按你这边的延迟挑最快的线路' : '正在挑最快的线路';
    }
    final timeout = status == VpnStatus.error &&
        failure?.code == 'HANDSHAKE_TIMEOUT';
    return Pressable(
      onTap: onLines,
      radius: 16,
      scale: .99,
      hint: '换线路',
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 11),
        child: Row(children: [
          if (n != null)
            CountryFlag(n.countryCode, size: 42)
          else
            const RoundIcon(YhIcons.lightningFill),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: YhType.title.copyWith(height: 1.3, color: skin.ink)),
                Text(note.isEmpty ? '点这里换线路' : note,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: YhType.note.copyWith(color: skin.ink2)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          if (timeout)
            Text('超时',
                style: YhType.section.copyWith(color: skin.coral))
          else if (latency != null && n != null)
            Measure('$latency', 'ms', size: 14.5),
          const SizedBox(width: 8),
          Icon(YhIcons.caretRight, size: 18, color: skin.ink3),
        ]),
      ),
    );
  }

  Widget _buttons(BuildContext context) {
    final b = block;
    if (_blocked) return _blockButtons(context, b!);
    switch (status) {
      case VpnStatus.disconnected:
        return YhButton('连接',
            icon: YhIcons.power, haptic: true, onTap: onPower);
      case VpnStatus.connecting:
      case VpnStatus.reconnecting:
        return YhButton(held ? '断开并恢复网络' : '取消',
            kind: YhButtonKind.quiet, onTap: held ? onRelease : onPower);
      case VpnStatus.connected:
        return YhButton('断开',
            icon: YhIcons.power,
            kind: YhButtonKind.quiet,
            haptic: true,
            onTap: onPower);
      case VpnStatus.disconnecting:
        return const YhButton('正在断开',
            kind: YhButtonKind.quiet, busy: true, onTap: null);
      case VpnStatus.error:
        return _errorButtons(context);
    }
  }

  /// 出错：左边是最可能解决问题的那条路，右边再试一次。
  Widget _errorButtons(BuildContext context) {
    final (text, act) = held
        ? ('断开并恢复网络', onRelease)
        : switch (failure?.code) {
            'DEVICE_LIMIT' => ('看设备', () => context.push(Routes.devices)),
            'PROTOCOL_UNSUPPORTED' => (
                '改协议',
                () => context.push(Routes.connection)
              ),
            // 手机老把 App 清掉：去看怎么不让它清（「锁屏后老是断开」）。
            'VPN_LOST' => ('怎么防止', () => context.push(Routes.connection)),
            _ => ('换线路', onLines),
          };
    return Column(children: [
      Row(children: [
        Expanded(
            child: YhButton(text, kind: YhButtonKind.quiet, onTap: act)),
        const SizedBox(width: 10),
        Expanded(child: YhButton('再试一次', onTap: onPower)),
      ]),
      const SizedBox(height: 2),
      YhLink('查一下是哪里不通',
          icon: YhIcons.heartbeat, onTap: () => context.push(Routes.check)),
    ]);
  }

  Widget _blockButtons(BuildContext context, AccessBlock b) {
    final main = switch (b) {
      AccessBlock.noPlan => '免费用 24 小时',
      AccessBlock.trialEnded => '选个套餐',
      AccessBlock.expired => '去续费',
      AccessBlock.quota => '买流量包',
      AccessBlock.suspended => '看看怎么办',
    };
    final direct = b == AccessBlock.trialEnded ||
        b == AccessBlock.expired ||
        b == AccessBlock.quota;
    return Column(children: [
      YhButton(main,
          onTap: direct ? () => context.push(Routes.plans) : onPower),
      // 连着的时候套餐到期、流量用完：线路停了，断网保护还拦着，得有地方放开。
      if (held) ...[
        const SizedBox(height: 10),
        YhButton('断开并恢复网络', kind: YhButtonKind.quiet, onTap: onRelease),
      ],
      if (b != AccessBlock.suspended) ...[
        const SizedBox(height: 2),
        Wrap(alignment: WrapAlignment.center, spacing: 14, children: [
          if (b == AccessBlock.noPlan)
            YhLink('看套餐', onTap: () => context.push(Routes.plans)),
          YhLink('我有兑换码', onTap: () => context.push(Routes.redeem)),
        ]),
      ],
    ]);
  }
}

class _HeldNote extends StatelessWidget {
  const _HeldNote({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 0, 6, 12),
      child: Row(children: [
        Icon(YhIcons.shieldCheckFill, size: 18, color: skin.limeText),
        const SizedBox(width: 8),
        Expanded(
            child: Text(text, style: YhType.note.copyWith(color: skin.ink2))),
      ]),
    );
  }
}

/// 下载、上传、本次流量。
class _Metrics extends StatelessWidget {
  const _Metrics({required this.stats});
  final VpnStats? stats;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final s = stats;
    final cells = [
      ('下载', splitRate(s?.downSpeed ?? 0)),
      ('上传', splitRate(s?.upSpeed ?? 0)),
      ('本次流量', splitBytes((s?.downBytes ?? 0) + (s?.upBytes ?? 0))),
    ];
    return Container(
      decoration:
          BoxDecoration(border: Border(top: BorderSide(color: skin.line))),
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 14),
      child: IntrinsicHeight(
        child: Row(children: [
          for (var i = 0; i < cells.length; i++)
            Expanded(
              child: MergeSemantics(
                child: Container(
                  padding: EdgeInsets.only(left: i == 0 ? 6 : 14),
                  decoration: i == 0
                      ? null
                      : BoxDecoration(
                          border:
                              Border(left: BorderSide(color: skin.line))),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(cells[i].$1,
                          style: YhType.note
                              .copyWith(fontSize: 12, color: skin.ink3)),
                      const SizedBox(height: 1),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Measure(cells[i].$2.$1,
                            cells[i].$2.$2,
                            size: 20, unitSize: 12),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}
