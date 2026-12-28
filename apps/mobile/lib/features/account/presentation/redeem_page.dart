import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/format.dart';
import '../../../core/network/api_client.dart';
import '../../../ui/ui.dart';
import '../../home/data/me_api.dart';
import '../data/redeem_api.dart';

class RedeemPage extends ConsumerStatefulWidget {
  const RedeemPage({super.key});

  @override
  ConsumerState<RedeemPage> createState() => _RedeemPageState();
}

class _RedeemPageState extends ConsumerState<RedeemPage> {
  final _code = TextEditingController();
  var _busy = false;
  String? _error;
  RedeemResult? _done;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final code = _code.text.trim();
    if (code.isEmpty || _busy) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await ref.read(redeemApiProvider).redeem(code);
      ref.invalidate(meProvider);
      try {
        await ref.read(meProvider.future);
      } catch (_) {
        // 兑换已经成功。账户信息没刷新出来时，仍然显示开通结果。
      }
      if (!mounted) return;
      setState(() {
        _done = result;
        _code.clear();
      });
    } on ApiException catch (e) {
      if (e.message == '已使用') ref.invalidate(meProvider);
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = '没有兑换成功，请稍后再试');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final done = _done;
    if (done != null) {
      return YhPage(
        title: '兑换码',
        footer: Column(mainAxisSize: MainAxisSize.min, children: [
          YhButton('现在就连',
              icon: YhIcons.power, onTap: () => context.go(Routes.home)),
          const SizedBox(height: 4),
          YhLink('再兑换一张', onTap: () => setState(() => _done = null)),
        ]),
        children: [
          const SizedBox(height: 36),
          Center(
              child: RoundIcon(YhIcons.checkCircleFill,
                  size: 76, color: skin.limeText)),
          const SizedBox(height: 20),
          Text(done.extended ? '加了 ${done.days} 天' : '${done.cardName}开通了',
              textAlign: TextAlign.center,
              style: YhType.h1.copyWith(fontSize: 28, color: skin.ink)),
          if (done.expireAt != null) ...[
            const SizedBox(height: 6),
            Text('现在用到 ${dateTimeText(done.expireAt!)}',
                textAlign: TextAlign.center,
                style: YhType.body.copyWith(color: skin.ink2)),
          ],
          const SizedBox(height: 24),
          YhList(children: [
            YhRow(
                icon: YhIcons.arrowsClockwise,
                title: '流量',
                strong: false,
                value: done.unlimited ? '不限量' : '按卡面'),
            if (done.deviceLimit > 0)
              YhRow(
                  icon: YhIcons.devices,
                  title: '设备',
                  strong: false,
                  value: '最多 ${done.deviceLimit} 台'),
          ]),
        ],
      );
    }
    return YhPage(
      title: '兑换码',
      footer: YhButton('兑换',
          busy: _busy,
          onTap: _code.text.trim().isEmpty ? null : _submit),
      children: [
        const YhHeadline('用兑换码开通',
            note: '周卡、月卡、年卡都行。已经有套餐的，天数会接在到期日后面，不会变短。'),
        YhField(
          label: '兑换码',
          controller: _code,
          hint: 'ABCD-EFGH-JKLM-NPQR',
          autofocus: hasKeyboard,
          mono: true,
          error: _error,
          enabled: !_busy,
          capital: TextCapitalization.characters,
          action: TextInputAction.done,
          onChanged: (_) => setState(() => _error = null),
          onSubmitted: (_) => _submit(),
          trailing: _code.text.isEmpty
              ? YhLink('粘贴', size: 14, onTap: () async {
                  final data = await Clipboard.getData(Clipboard.kTextPlain);
                  final t = data?.text?.trim() ?? '';
                  if (!mounted || t.isEmpty || t.length > 64) return;
                  setState(() {
                    _code.text = t;
                    _error = null;
                  });
                })
              : null,
        ),
      ],
    );
  }
}
