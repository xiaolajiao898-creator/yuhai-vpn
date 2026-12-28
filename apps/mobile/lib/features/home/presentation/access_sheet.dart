import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/network/api_client.dart';
import '../../../core/support_config.dart';
import '../../../ui/ui.dart';
import '../../account/data/trial_api.dart';
import '../../account/presentation/support_sheet.dart';
import '../data/account_view.dart';
import '../data/me_api.dart';

/// 领 24 小时试用。返回 true 表示现在能用了。
Future<bool> claimTrial(BuildContext context, WidgetRef ref) async {
  try {
    final grant = await ref.read(trialApiProvider).claim();
    ref.invalidate(meProvider);
    if (!context.mounted) return grant.active;
    if (grant.active) {
      final t = grant.expireAt.toLocal();
      String two(int n) => n.toString().padLeft(2, '0');
      showToast(context,
          '试用开通了，用到 ${t.month} 月 ${t.day} 日 ${two(t.hour)}:${two(t.minute)}',
          tone: ToastTone.good);
    } else {
      showToast(context, '试用已经领过了');
    }
    return grant.active;
  } on ApiException catch (e) {
    if (context.mounted) showToast(context, e.message, tone: ToastTone.bad);
  } catch (_) {
    if (context.mounted) {
      showToast(context, '没能开通试用，请重试', tone: ToastTone.bad);
    }
  }
  return false;
}

/// 账户不能用时弹出的面板：说清原因，给出能走的路。
Future<void> showAccessSheet(
    BuildContext context, WidgetRef ref, AccessBlock block) {
  return showYhSheet<void>(context,
      builder: (sheet) => _AccessSheet(block: block, page: context, ref: ref));
}

class _AccessSheet extends StatefulWidget {
  const _AccessSheet(
      {required this.block, required this.page, required this.ref});
  final AccessBlock block;
  final BuildContext page;
  final WidgetRef ref;

  @override
  State<_AccessSheet> createState() => _AccessSheetState();
}

class _AccessSheetState extends State<_AccessSheet> {
  var _busy = false;

  void _go(String path) {
    final router = GoRouter.of(widget.page);
    Navigator.of(context).pop();
    router.push(path);
  }

  Future<void> _trial() async {
    setState(() => _busy = true);
    final navigator = Navigator.of(context);
    await claimTrial(widget.page, widget.ref);
    if (mounted) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final (title, body) = switch (widget.block) {
      AccessBlock.noPlan => ('先免费用一天', '从现在开始算 24 小时，流量不限，最多 3 台设备，不用付款。'),
      AccessBlock.trialEnded => ('试用用完了', '24 小时的试用已经结束。选个套餐或用兑换码，马上能接着连。'),
      AccessBlock.expired => ('套餐到期了', '续费或用兑换码之后，马上能接着连。'),
      AccessBlock.quota => ('流量用完了', '补充流量之后，马上能接着连。'),
      AccessBlock.suspended => ('账户停用了', '换线路解决不了。请联系客服处理。'),
    };
    final buy = widget.block == AccessBlock.quota
        ? '买流量包'
        : widget.block == AccessBlock.expired
            ? '去续费'
            : '看套餐';
    final gap = const SizedBox(height: 10);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetTitle(title, note: body),
        if (widget.block == AccessBlock.noPlan) ...[
          YhButton('免费用 24 小时', busy: _busy, onTap: _trial),
          gap,
          YhButton('看套餐',
              kind: YhButtonKind.quiet,
              size: YhButtonSize.medium,
              onTap: () => _go(Routes.plans)),
          gap,
          YhLink('我有兑换码', onTap: () => _go(Routes.redeem)),
        ] else if (widget.block == AccessBlock.suspended) ...[
          if (kSupportAvailable)
            YhButton('联系客服', onTap: () => showSupportSheet(context))
          else
            YhButton('知道了',
                kind: YhButtonKind.quiet,
                onTap: () => Navigator.of(context).pop()),
        ] else ...[
          YhButton(buy, onTap: () => _go(Routes.plans)),
          gap,
          YhButton('用兑换码',
              kind: YhButtonKind.quiet,
              size: YhButtonSize.medium,
              onTap: () => _go(Routes.redeem)),
          if (kSupportAvailable) ...[
            gap,
            YhLink('联系客服', onTap: () => showSupportSheet(context)),
          ],
        ],
      ],
    );
  }
}
