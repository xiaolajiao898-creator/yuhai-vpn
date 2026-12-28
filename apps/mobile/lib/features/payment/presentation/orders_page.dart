import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/format.dart';
import '../../../ui/ui.dart';
import '../data/orders_api.dart';
import 'order_text.dart';

/// 付款记录。没付完的能点进去接着付，付过的能复制交易哈希。
class OrdersPage extends ConsumerWidget {
  const OrdersPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = context.skin;
    return YhPagedPage<OrderView>(
      title: '付款记录',
      load: (cursor) => ref.read(ordersApiProvider).list(cursor: cursor),
      idOf: (o) => o.orderNo,
      empty: YhEmpty(
          icon: YhIcons.receipt,
          title: '还没有付过款',
          body: '买了套餐之后，每一笔都会记在这里。',
          action: '看看套餐',
          onAction: () => context.push(Routes.plans)),
      row: (context, o) {
        final (label, fg, bg) = orderStatus(o, skin);
        final open = orderOpen(o);
        final hash = o.txHash;
        final row = Padding(
          padding: const EdgeInsets.fromLTRB(16, 13, 16, 13),
          child: Row(children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 3,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                          o.orderType == 'TOPUP'
                              ? '充值余额'
                              : (o.planName ?? '套餐'),
                          style: YhType.item.copyWith(color: skin.ink)),
                      YhTag(label, color: fg, background: bg),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(dateTimeText(o.createdAt),
                      style: YhType.number(12.5,
                          weight: FontWeight.w500,
                          color: skin.ink2,
                          height: 1.5)),
                  if (hash != null)
                    YhLink('复制交易哈希',
                        size: 13,
                        dense: true,
                        icon: YhIcons.copy, onTap: () async {
                      await Clipboard.setData(ClipboardData(text: hash));
                      if (context.mounted) {
                        showToast(context, '交易哈希复制好了',
                            tone: ToastTone.good);
                      }
                    }),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Measure(moneyText(o.payAmount), 'USDT',
                size: 17, unitSize: 11.5, weight: FontWeight.w700),
            if (open) ...[
              const SizedBox(width: 6),
              Icon(YhIcons.caretRight, size: 17, color: skin.ink3),
            ],
          ]),
        );
        if (!open) return row;
        return Pressable(
            onTap: () => context.push(Routes.payFor(o.orderNo)),
            scale: 1,
            child: row);
      },
    );
  }
}
