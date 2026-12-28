import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/format.dart';
import '../../../core/network/api_client.dart';
import '../../../ui/ui.dart';
import '../../home/data/me_api.dart';
import '../../payment/data/orders_api.dart';
import '../data/plans_api.dart';

/// 付款前的确认：先向服务端要报价，写清楚付多少、用到哪天、怎么付，再下单。
Future<void> showCheckout(BuildContext context, PlanItem plan) =>
    showYhSheet<void>(context,
        builder: (_) => _Checkout(plan: plan, router: GoRouter.of(context)));

class _Checkout extends ConsumerStatefulWidget {
  const _Checkout({required this.plan, required this.router});
  final PlanItem plan;
  final GoRouter router;

  @override
  ConsumerState<_Checkout> createState() => _CheckoutState();
}

class _CheckoutState extends ConsumerState<_Checkout> {
  static const _usdt = 'USDT_TRC20', _balance = 'BALANCE';

  QuoteResult? _quote;
  var _method = _usdt;
  var _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final q = await ref.read(plansApiProvider).quote(widget.plan.code);
      if (mounted) setState(() => _quote = q);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = '网络不通，请稍后再试');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit() async {
    final q = _quote;
    if (q == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final order = await ref
          .read(plansApiProvider)
          .createOrder(quoteId: q.quoteId, payMethod: _method);
      ref.invalidate(meProvider);
      if (!mounted) return;
      final no = order['order_no'] as String;
      Navigator.of(context).pop();
      if (order['status'] == 'COMPLETED') {
        widget.router
            .go(Routes.resultFor(no), extra: OrderView.fromJson(order));
      } else {
        widget.router.go(Routes.home);
        widget.router.push(Routes.payFor(no), extra: order);
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 41001 || e.code == 42202) {
        await _load();
        if (mounted) setState(() => _error = '价格刚更新过，请看一眼再付款');
        return;
      }
      setState(() {
        if (e.code == 40201) {
          _error = '余额不够，改用 USDT 付款吧';
          _method = _usdt;
        } else if (e.code == 40906) {
          _error = '没付完的订单太多了，先到「付款记录」里付完或取消';
        } else {
          _error = e.message;
        }
      });
    } catch (_) {
      if (mounted) setState(() => _error = '网络不通，请稍后再试');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 只用来决定「余额」这一项能不能点，够不够以服务端为准。
  static bool _enough(QuoteResult q) =>
      (double.tryParse(q.balanceAvailable) ?? 0) >=
      (double.tryParse(q.baseAmount) ?? double.infinity);

  static String _note(QuoteResult q) => switch (q.changeType) {
        'RENEW' => '天数接在现在的到期日后面',
        'TIER_CHANGE' => '换套餐，剩下的价值已经折算进去',
        'ADDON' => '按现在套餐剩下的天数算钱',
        'TRAFFIC_PACK' => '单独计算有效期，套餐不限流量时不会动它',
        _ => '付款到账那一刻开始算',
      };

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final q = _quote;
    if (q == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetTitle(widget.plan.name),
          if (_error == null)
            const Padding(
                padding: EdgeInsets.symmetric(vertical: 34),
                child: Center(child: YhSpinner(size: 26)))
          else ...[
            Text(_error!,
                style: YhType.body.copyWith(color: skin.coral)),
            const SizedBox(height: 18),
            YhButton('重试', kind: YhButtonKind.quiet, onTap: _load),
          ],
        ],
      );
    }
    final enough = _enough(q);
    Widget line(String a, String b, {bool strong = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
                child: Text(a,
                    style: YhType.body.copyWith(
                        fontSize: 14, color: skin.ink2))),
            const SizedBox(width: 12),
            Text(b,
                textAlign: TextAlign.end,
                style: YhType.number(strong ? 17 : 14.5,
                    weight: strong ? FontWeight.w700 : FontWeight.w600,
                    color: skin.ink,
                    height: 1.45)),
          ]),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetTitle(q.planName, note: _note(q)),
        YhCard(
          color: skin.card2,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Column(children: [
            if (q.newExpireAt != null)
              line('用到', dateTimeText(q.newExpireAt!)),
            // 只有一行时就是套餐原价，不重复写。
            if (q.lines.length > 1)
              for (final l in q.lines) line(l.label, moneyText(l.amount)),
            line('要付', '${priceText(q.baseAmount)} USDT', strong: true),
          ]),
        ),
        const YhSection('怎么付'),
        _MethodTile(
          title: 'USDT（TRC20）',
          note: '从钱包或交易所转账，到账自动开通',
          icon: YhIcons.currencyCircleDollar,
          selected: _method == _usdt,
          onTap: () => setState(() => _method = _usdt),
        ),
        const SizedBox(height: 8),
        _MethodTile(
          title: '余额',
          note: enough
              ? '有 ${moneyText(q.balanceAvailable)} USDT，马上开通'
              : '有 ${moneyText(q.balanceAvailable)} USDT，不够',
          icon: YhIcons.wallet,
          selected: _method == _balance,
          onTap: enough ? () => setState(() => _method = _balance) : null,
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Semantics(
              liveRegion: true,
              child: Text(_error!,
                  style: YhType.body
                      .copyWith(fontSize: 14, color: skin.coral))),
        ],
        const SizedBox(height: 18),
        YhButton(_method == _balance ? '用余额开通' : '去付款',
            busy: _busy, onTap: _submit),
        if (_method == _usdt)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text('下一页会给出准确数量，尾数用来认出是你付的。',
                textAlign: TextAlign.center,
                style: YhType.note.copyWith(color: skin.ink3)),
          ),
      ],
    );
  }
}

class _MethodTile extends StatelessWidget {
  const _MethodTile(
      {required this.title,
      required this.note,
      required this.icon,
      required this.selected,
      required this.onTap});
  final String title, note;
  final IconData icon;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Pressable(
      onTap: onTap,
      selected: selected,
      radius: YhRadius.field,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: selected ? skin.limeSoft : skin.card2,
          borderRadius: BorderRadius.circular(YhRadius.field),
          border: Border.all(
              width: 1.6,
              color:
                  selected ? YhSkin.limeEdge : skin.card2.withValues(alpha: 0)),
        ),
        child: Row(children: [
          Icon(icon, size: 24, color: selected ? skin.limeText : skin.ink2),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: YhType.item.copyWith(color: skin.ink)),
                  Text(note, style: YhType.note.copyWith(color: skin.ink2)),
                ]),
          ),
          const SizedBox(width: 8),
          YhRadio(selected: selected, size: 21),
        ]),
      ),
    );
  }
}
