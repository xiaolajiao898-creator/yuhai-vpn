import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format.dart';
import '../../../ui/ui.dart';
import '../data/invite_api.dart';
import 'reward_format.dart';

class RewardsPage extends ConsumerWidget {
  const RewardsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = context.skin;
    final now = ref.watch(inviteNowProvider)();
    final info = ref.watch(inviteInfoProvider).valueOrNull;
    return YhPagedPage<InviteReward>(
      title: '奖励记录',
      load: (cursor) => ref.read(inviteApiProvider).rewards(cursor: cursor),
      idOf: (r) => r.id,
      header: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 2, 4, 16),
          child: Text(
              info != null && !info.rewardsEnabled
                  ? '奖励还没开放，以前的记录还能看。'
                  : '「已发放」的才算到账，其余还在处理。',
              style: YhType.body.copyWith(fontSize: 14, color: skin.ink2)),
        ),
      ],
      empty: const YhEmpty(
          icon: YhIcons.gift,
          title: '还没有奖励',
          body: '朋友用你的邀请码注册并符合规则之后，进度会显示在这里。'),
      row: (context, r) {
        final (fg, bg) = switch (r.status) {
          'RELEASED' => (skin.limeText, skin.limeSoft),
          'PENDING' => (skin.amber, skin.amberSoft),
          'REJECTED' => (skin.ink2, skin.card2),
          _ => (skin.sea, skin.seaSoft),
        };
        return Padding(
          key: ValueKey('invite-reward-${r.id}'),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Expanded(
                    child: Text(inviteRewardValue(r),
                        style: YhType.number(19,
                            weight: FontWeight.w700, color: skin.ink)),
                  ),
                  YhTag(inviteRewardStatus(r, now), color: fg, background: bg),
                ]),
                const SizedBox(height: 5),
                Text(inviteRewardHint(r),
                    style: YhType.note.copyWith(color: skin.ink2)),
                const SizedBox(height: 2),
                Text(
                    '${r.isExample ? '示例，' : ''}${dateTimeText(r.createdAt)}',
                    style: YhType.note
                        .copyWith(fontSize: 12.5, color: skin.ink3)),
              ],
            ),
          ),
        );
      },
    );
  }
}
