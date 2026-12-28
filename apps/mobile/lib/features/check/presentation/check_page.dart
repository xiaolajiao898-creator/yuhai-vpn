import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/support_config.dart';
import '../../../platform/vpn/vpn_engine.dart';
import '../../../ui/stage/bust.dart';
import '../../../ui/ui.dart';
import '../../account/presentation/support_sheet.dart';
import '../../connection/presentation/connection_controller.dart';
import '../../nodes/data/node_selection.dart';
import '../data/check_controller.dart';
import '../data/checkup.dart';

/// 连接体检：连不上的时候，几秒钟查清楚卡在哪一段，给一个能点的办法。
class CheckPage extends ConsumerStatefulWidget {
  const CheckPage({super.key});
  @override
  ConsumerState<CheckPage> createState() => _CheckPageState();
}

class _CheckPageState extends ConsumerState<CheckPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(checkControllerProvider.notifier).run();
    });
  }

  void _again() => ref.read(checkControllerProvider.notifier).run();

  Future<void> _do(CheckAction action) async {
    switch (action) {
      case CheckAction.home:
        context.go(Routes.home);
      case CheckAction.connect:
        final controller = ref.read(connectionControllerProvider.notifier);
        final status = ref.read(connectionControllerProvider);
        context.go(Routes.home);
        if (status == VpnStatus.disconnected || status == VpnStatus.error) {
          await controller.toggle();
        }
      case CheckAction.tcp:
        final line = ref.read(checkControllerProvider).facts?.tcpLine;
        if (line == null) return _again();
        final controller = ref.read(connectionControllerProvider.notifier);
        ref.read(selectedNodeProvider.notifier).state = line;
        context.go(Routes.home);
        if (ref.read(connectionControllerProvider) != VpnStatus.disconnected) {
          await controller.release();
        }
        await controller.toggle();
      case CheckAction.plans:
        context.push(Routes.plans);
      case CheckAction.lines:
        context.go(Routes.lines);
      case CheckAction.support:
        kSupportAvailable ? await showSupportSheet(context) : _again();
      case CheckAction.retry:
        _again();
    }
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final view = ref.watch(checkControllerProvider);
    final facts = view.facts;
    final verdict = facts == null ? null : verdictOf(facts);
    final retry = verdict?.action == CheckAction.retry;
    // 屏幕矮的时候人小一点，保证不用滚动就能看到结论。
    final tall = MediaQuery.sizeOf(context).height;
    return YhPage(
      title: '连接体检',
      backdrop: const _CheckSky(),
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      footer: Column(mainAxisSize: MainAxisSize.min, children: [
        YhButton(verdict?.button ?? '正在检查',
            busy: verdict == null,
            onTap: verdict == null ? null : () => _do(verdict.action)),
        if (verdict != null && !retry) ...[
          const SizedBox(height: 4),
          YhLink('再检查一遍', onTap: _again),
        ],
      ]),
      children: [
        // 她站在卡片后面。
        AiliBust('think',
            height: tall >= 800
                ? 214
                : tall >= 690
                    ? 140
                    : tall >= 620
                        ? 96
                        : 0,
            label: '艾丽托着下巴在想'),
        YhList(raised: true, children: [
          _row(view, CheckItem.net, view.connected ? '加密隧道' : '你的网络'),
          _row(view, CheckItem.server, '宇海服务器'),
          _row(view, CheckItem.lines, '线路'),
          _row(view, CheckItem.udp, 'UDP 通道'),
        ]),
        AnimatedSize(
          duration: Duration(milliseconds: context.stillMotion ? 1 : 240),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: verdict == null
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Semantics(
                    liveRegion: true,
                    child: YhCard(
                      color: verdict.good ? skin.limeSoft : skin.coralSoft,
                      padding: const EdgeInsets.fromLTRB(18, 15, 18, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(verdict.title,
                              style: YhType.title.copyWith(color: skin.ink)),
                          const SizedBox(height: 4),
                          Text(verdict.body,
                              style: YhType.body.copyWith(
                                  fontSize: 14,
                                  height: 1.6,
                                  color: skin.ink2)),
                        ],
                      ),
                    ),
                  ),
                ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
          child: Text('会连几个公共服务器试网络，不带账户信息。',
              style: YhType.note.copyWith(fontSize: 12.5, color: skin.ink3)),
        ),
      ],
    );
  }

  Widget _row(CheckView view, CheckItem item, String title) {
    final skin = context.skin;
    final line = view[item];
    final icon = switch (line.state) {
      CheckState.ok =>
        const Icon(YhIcons.checkCircleFill, size: 25, color: YhSkin.good),
      CheckState.bad =>
        Icon(YhIcons.warningCircleFill, size: 25, color: skin.coral),
      CheckState.skipped => Icon(YhIcons.minus, size: 20, color: skin.ink3),
      CheckState.running => const YhSpinner(size: 21),
      CheckState.waiting => Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                  width: 2.6, color: skin.ink.withValues(alpha: .1)))),
    };
    return YhRow(
      title: title,
      subtitle: line.note,
      minHeight: 63,
      leading: SizedBox(width: 26, height: 26, child: Center(child: icon)),
      trailing: line.ms == null ? null : Measure('${line.ms}', 'ms'),
    );
  }
}

class _CheckSky extends StatelessWidget {
  const _CheckSky();

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Align(
      alignment: Alignment.topCenter,
      child: Container(
        height: 430,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              skin.dark ? const Color(0xFF0D2A3B) : const Color(0xFFCFE2EC),
              skin.bg.withValues(alpha: 0),
            ],
          ),
        ),
      ),
    );
  }
}
