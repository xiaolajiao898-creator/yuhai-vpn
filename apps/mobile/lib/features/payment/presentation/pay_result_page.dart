import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/format.dart';
import '../../../ui/stage/scene.dart';
import '../../../ui/stage/stage.dart';
import '../../../ui/ui.dart';
import '../../home/data/account_view.dart';
import '../data/orders_api.dart';

/// 付款结果：开通了、用到哪天，下一步去连。
class PayResultPage extends ConsumerStatefulWidget {
  const PayResultPage({super.key, required this.orderNo, this.order});
  final String orderNo;
  final OrderView? order;

  @override
  ConsumerState<PayResultPage> createState() => _PayResultPageState();
}

class _PayResultPageState extends ConsumerState<PayResultPage> {
  var _cheer = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(milliseconds: 420), () {
      if (mounted) setState(() => _cheer = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final credited =
        widget.order?.fulfillmentResult == 'CREDITED_TO_BALANCE';
    final view = ref.watch(accountViewProvider).valueOrNull;
    final name = view?.planName.isNotEmpty == true
        ? view!.planName
        : widget.order?.planName ?? '套餐';
    final end = view?.expireAt;
    final Widget note;
    if (credited) {
      note = const Text('这时候没法直接开通套餐，钱已经放进余额，随时能拿来买。');
    } else {
      note = Text.rich(TextSpan(children: [
        TextSpan(text: end == null ? '$name，现在就能用' : '$name，用到 '),
        if (end != null)
          TextSpan(
              text: dateText(end),
              style: YhType.number(16, color: skin.ink, height: 1.5)),
      ]));
    }
    return AiliScene(
      mode: credited || !_cheer ? StageMode.off : StageMode.on,
      sky: !credited,
      title: credited ? '钱进了余额' : '开通了',
      note: note,
      label: credited ? '艾丽站在星球上' : '艾丽跳起来庆祝',
      panel: Column(mainAxisSize: MainAxisSize.min, children: [
        YhButton(credited ? '回首页' : '现在就连',
            icon: credited ? null : YhIcons.power,
            onTap: () => context.go(Routes.home)),
        const SizedBox(height: 4),
        YhLink('看付款记录', onTap: () {
          context.go(Routes.home);
          context.push(Routes.orders);
        }),
      ]),
    );
  }
}
