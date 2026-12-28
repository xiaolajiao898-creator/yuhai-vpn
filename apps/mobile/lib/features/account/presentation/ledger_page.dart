import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format.dart';
import '../../../ui/ui.dart';
import '../../home/data/account_view.dart';
import '../data/ledger_api.dart';

/// 余额和账单：钱的进出、套餐时长的增减，分两栏看。
class LedgerPage extends ConsumerStatefulWidget {
  const LedgerPage({super.key});
  @override
  ConsumerState<LedgerPage> createState() => _LedgerPageState();
}

class _LedgerPageState extends ConsumerState<LedgerPage> {
  var _plan = false;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final view = ref.watch(accountViewProvider).valueOrNull;
    return YhPagedPage<LedgerEntry>(
      title: '余额和账单',
      token: _plan,
      load: (cursor) async {
        final batch =
            await ref.read(ledgerApiProvider).list(_plan, cursor: cursor);
        return (batch.items, batch.nextCursor);
      },
      idOf: (e) => e.id,
      header: [
        YhCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('余额', style: YhType.note.copyWith(color: skin.ink2)),
            const SizedBox(height: 2),
            view == null
                ? const Skeleton(width: 120, height: 34)
                : Measure(moneyText(view.balance), 'USDT',
                    size: 34, unitSize: 15, weight: FontWeight.w700),
            const SizedBox(height: 6),
            Text('付款多转的、退回的和邀请奖励都会进余额，买套餐时可以用。',
                style: YhType.note.copyWith(color: skin.ink2)),
          ]),
        ),
        const SizedBox(height: 16),
        Row(children: [
          YhPill('余额变动',
              selected: !_plan, onTap: () => setState(() => _plan = false)),
          const SizedBox(width: 8),
          YhPill('套餐变动',
              selected: _plan, onTap: () => setState(() => _plan = true)),
        ]),
        const SizedBox(height: 14),
      ],
      empty: YhEmpty(
          icon: YhIcons.receipt,
          title: '还没有记录',
          body: _plan ? '开通、续费之后，这里会记下时长的变化。' : '余额有进出时，这里会一笔一笔记下来。'),
      row: (context, e) {
        final up = _isUp(e);
        return YhRow(
          title: ledgerTitle(e.kind),
          subtitle: [
            dateTimeText(e.createdAt),
            if (e.note?.isNotEmpty ?? false) e.note!,
          ].join('\n'),
          trailing: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 150),
            child: Text(ledgerValue(e),
                textAlign: TextAlign.end,
                style: YhType.number(15,
                    color: up ? skin.limeText : skin.ink, height: 1.35)),
          ),
        );
      },
    );
  }

  bool _isUp(LedgerEntry e) =>
      (e.amount != null && !e.amount!.startsWith('-')) ||
      (e.seconds ?? 0) > 0 ||
      (e.bytes ?? 0) > 0 ||
      (e.devices ?? 0) > 0;
}

const _titles = {
  'DEPOSIT': '充值到账',
  'PURCHASE': '买套餐',
  'RENEW': '续费',
  'TIER_CHANGE': '换套餐',
  'TRAFFIC_PACK': '流量包',
  'DEVICE_ADDON': '加设备',
  'INVITE_REWARD': '邀请奖励',
  'EXCEPTION_CREDIT': '付款差额退到余额',
  'FULFILL_FALLBACK': '转入余额',
  'ADMIN_CREDIT': '客服加款',
  'ADMIN_DEBIT': '客服扣款',
  'ADMIN_ADJUST': '客服调整',
  'EXPIRE': '套餐到期',
  'REVOKE': '套餐收回',
  'PERIOD_RESET': '流量重新计',
  'TRAFFIC_CONSUME_OVERFLOW': '流量扣减',
};

String ledgerTitle(String kind) => _titles[kind] ?? '账户变动';

/// 变动的数字：钱用 USDT，时长用天或小时，流量用 GB。
String ledgerValue(LedgerEntry e) {
  String sign(num n) => n > 0 ? '+' : '−';
  if (e.amount != null) {
    final a = moneyText(e.amount!);
    return a.startsWith('-') ? '−${a.substring(1)} USDT' : '+$a USDT';
  }
  final parts = <String>[];
  final s = e.seconds ?? 0;
  if (s != 0) {
    final d = Duration(seconds: s.abs());
    parts.add(d.inHours >= 24 && d.inHours % 24 == 0
        ? '${sign(s)}${d.inDays} 天'
        : d.inHours >= 48
            ? '${sign(s)}${(d.inHours / 24).toStringAsFixed(1)} 天'
            : d.inMinutes >= 60
                ? '${sign(s)}${d.inHours} 小时'
                : '${sign(s)}${d.inMinutes} 分钟');
  }
  final b = e.bytes ?? 0;
  if (b != 0) parts.add('${sign(b)}${bytesText(b.abs())}');
  final n = e.devices ?? 0;
  if (n != 0) parts.add('${sign(n)}${n.abs()} 台设备');
  return parts.isEmpty ? '已更新' : parts.join('\n');
}
