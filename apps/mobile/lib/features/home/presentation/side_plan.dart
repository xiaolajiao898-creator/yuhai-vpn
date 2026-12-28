import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/format.dart';
import '../../../ui/ui.dart';
import '../data/account_view.dart';

/// 电脑版左侧导航底下的套餐卡：还剩多久，一个按钮续费。
class SidePlanCard extends ConsumerWidget {
  const SidePlanCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = context.skin;
    final view = ref.watch(accountViewProvider).valueOrNull;
    if (view == null) return const SizedBox.shrink();
    final end = view.expireAt;
    final live = view.block == null && end != null;
    return YhCard(
      padding: const EdgeInsets.fromLTRB(15, 13, 15, 15),
      color: skin.card.withValues(alpha: skin.dark ? .8 : .86),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(live ? (view.trial ? '免费试用' : view.planName) : view.chip(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: YhType.section.copyWith(
                  fontSize: 14, color: live ? skin.ink2 : skin.amber)),
          if (live) ...[
            const SizedBox(height: 1),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text('${leftUntil(end).$1}',
                    style: YhType.number(28,
                        weight: FontWeight.w700, color: skin.ink)),
                const SizedBox(width: 5),
                Expanded(
                  child: Text('${leftUntil(end).$2}后到期',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: YhType.note.copyWith(color: skin.ink2)),
                ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          YhButton(live && !view.trial ? '续费' : '选套餐',
              size: YhButtonSize.small,
              onTap: () => context.go(Routes.plans)),
        ],
      ),
    );
  }
}
