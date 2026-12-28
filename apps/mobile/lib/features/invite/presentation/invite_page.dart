import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/reload.dart';
import '../../../ui/ui.dart';
import '../data/invite_api.dart';
import 'bind_sheet.dart';
import 'invite_clipboard.dart';

/// 邀请好友：自己的邀请码、成绩、填好友的码。
class InvitePage extends ConsumerWidget {
  const InvitePage({super.key});

  Future<void> _copy(
      BuildContext context, WidgetRef ref, String text, String done) async {
    try {
      await ref.read(inviteClipboardProvider).writeText(text);
      if (context.mounted) showToast(context, done, tone: ToastTone.good);
    } catch (_) {
      if (context.mounted) {
        showToast(context, '没有复制成功，请手动抄一下', tone: ToastTone.bad);
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(inviteInfoProvider);
    return YhPage(
      title: '邀请好友',
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
      backdrop: const _Backdrop(),
      onRefresh: () => ref.reload(inviteInfoProvider),
      children: [
        ExcludeSemantics(
          child: SizedBox(
            height: 214,
            child: OverflowBox(
              alignment: Alignment.topCenter,
              minWidth: 0,
              minHeight: 0,
              maxWidth: 450 * .9,
              maxHeight: 240 * .9,
              child: Transform.translate(
                offset: const Offset(30, 0),
                child: Image.asset('assets/aili/point.webp',
                    width: 450 * .9,
                    height: 240 * .9,
                    filterQuality: FilterQuality.medium,
                    gaplessPlayback: true,
                    errorBuilder: (_, __, ___) => const SizedBox()),
              ),
            ),
          ),
        ),
        YhAsync<InviteInfo>(
          value: info,
          onRetry: () => ref.invalidate(inviteInfoProvider),
          loading: const YhListSkeleton(rows: 3, avatar: false),
          errorTitle: '邀请信息没有加载出来',
          builder: (i) => _content(context, ref, i),
        ),
      ],
    );
  }

  Widget _content(BuildContext context, WidgetRef ref, InviteInfo i) {
    final skin = context.skin;
    int stat(String key) => i.stats[key] is int ? i.stats[key] as int : 0;
    final invite = i.url ?? '宇海VPN邀请码 ${i.code}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        YhCard(
          raised: true,
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('我的邀请码',
                  style: YhType.body.copyWith(fontSize: 14, color: skin.ink2)),
              const SizedBox(height: 2),
              Row(children: [
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Semantics(
                      label: i.code.split('').join(' '),
                      excludeSemantics: true,
                      child: Text(i.code,
                          style: YhType.number(36,
                              weight: FontWeight.w700,
                              color: skin.ink,
                              spacing: .09)),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                YhPill('复制',
                    icon: YhIcons.copy,
                    background: skin.card2,
                    color: skin.ink,
                    onTap: () => _copy(context, ref, i.code, '邀请码复制好了')),
              ]),
              const SizedBox(height: 16),
              YhButton(i.url == null ? '复制邀请信息' : '复制邀请链接',
                  icon: YhIcons.paperPlaneTiltFill,
                  size: YhButtonSize.medium,
                  onTap: () =>
                      _copy(context, ref, invite, '复制好了，发给朋友就行')),
            ],
          ),
        ),
        const SizedBox(height: YhSpace.gap),
        YhCard(
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 4),
          child: IntrinsicHeight(
            child: Row(children: [
              _stat(context, stat('invited'), '注册了', false),
              _stat(context, stat('paid'), '付过款', true),
              _stat(context, stat('rewards_released'), '奖励已发', true),
            ]),
          ),
        ),
        const SizedBox(height: YhSpace.gap),
        YhList(children: [
          YhRow(
              icon: YhIcons.ticket,
              title: '填好友的邀请码',
              strong: false,
              value: bindSummary(i),
              onTap: () => showBindSheet(context)),
          YhRow(
              icon: YhIcons.receipt,
              title: '奖励记录',
              strong: false,
              value: stat('rewards_pending') > 0
                  ? '${stat('rewards_pending')} 笔处理中'
                  : null,
              onTap: () => context.push(Routes.rewards)),
        ]),
        const YhSection('规则'),
        YhCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (!i.rewardsEnabled) ...[
              const YhTag('奖励还没开放，现在只记下邀请关系'),
              const SizedBox(height: 10),
            ],
            Text(i.rules.isEmpty ? '规则公布后会显示在这里。' : i.rules,
                style: YhType.body
                    .copyWith(fontSize: 14, height: 1.7, color: skin.ink2)),
          ]),
        ),
      ],
    );
  }

  Widget _stat(BuildContext context, int n, String text, bool line) {
    final skin = context.skin;
    return Expanded(
      child: MergeSemantics(
        child: Container(
          decoration: line
              ? BoxDecoration(
                  border: Border(left: BorderSide(color: skin.line)))
              : null,
          child: Column(children: [
            Text('$n',
                style: YhType.number(24,
                    weight: FontWeight.w700, color: skin.ink)),
            const SizedBox(height: 2),
            Text(text,
                textAlign: TextAlign.center,
                style: YhType.note.copyWith(color: skin.ink2)),
          ]),
        ),
      ),
    );
  }
}

class _Backdrop extends StatelessWidget {
  const _Backdrop();

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final top = skin.skyOn.colors.first;
    return Align(
      alignment: Alignment.topCenter,
      child: Container(
        height: 460,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [top, skin.bg.withValues(alpha: 0)],
          ),
        ),
      ),
    );
  }
}
