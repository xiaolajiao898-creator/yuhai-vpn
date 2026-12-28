import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/providers.dart';
import '../../../app/routes.dart';
import '../../../core/format.dart';
import '../../../core/support_config.dart';
import '../../../ui/ui.dart';
import '../../account/presentation/support_sheet.dart';
import '../../home/data/me_api.dart';
import '../data/orders_api.dart';

/// 验收款地址用的公钥。测试和预览可以换成自己的。
final fundKeysProvider =
    Provider<Map<String, String>>((ref) => fundAddressPubKeys);

/// 地址能不能给用户看。
enum AddressCheck {
  /// 正在验。
  checking,

  /// 签名对得上。
  signed,

  /// 没带签名，但这个安装包里有公钥：照常显示，提醒用户自己再核对一次。
  unsigned,

  /// 没带签名，这个安装包里也没有公钥。
  plain,

  /// 带了签名却对不上：一个字都不显示。
  bad,
}

/// USDT 付款。
///
/// - 带签名的地址必须验过才显示，对不上就不显示。
/// - 二维码里只有地址，数量要用户自己填，所以尾数用颜色标出来。
/// - 倒计时按服务器时间算；每 3 秒查一次订单，有结果就停。
class PayPage extends ConsumerStatefulWidget {
  const PayPage({super.key, required this.orderNo, this.initial});
  final String orderNo;

  /// 刚下单时服务端返回的订单，省一次加载。
  final Map<String, dynamic>? initial;

  @override
  ConsumerState<PayPage> createState() => _PayPageState();
}

class _PayPageState extends ConsumerState<PayPage> {
  OrderView? _order;
  String? _etag;
  var _check = AddressCheck.checking;
  var _polling = false, _cancelling = false, _failed = false;
  Timer? _poll;
  var _offset = Duration.zero;
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    final first = widget.initial;
    if (first != null) _apply(OrderView.fromJson(first));
    _refresh();
    _poll = Timer.periodic(const Duration(seconds: 3), (_) => _refresh());
    // 从钱包转完回来，马上查一次。
    _life = AppLifecycleListener(onResume: _refresh);
  }

  @override
  void dispose() {
    _poll?.cancel();
    _life.dispose();
    super.dispose();
  }

  Future<AddressCheck> _verify(OrderView o) async {
    final keys = ref.read(fundKeysProvider);
    final proof = o.addressProof, address = o.receiveAddress;
    if (proof != null) {
      if (address == null || o.network == null) return AddressCheck.bad;
      final ok = await proof.verify(
          network: o.network!, address: address, pubKeys: keys);
      return ok ? AddressCheck.signed : AddressCheck.bad;
    }
    if (address == null) return AddressCheck.bad;
    return keys.values.any((k) => k.isNotEmpty)
        ? AddressCheck.unsigned
        : AddressCheck.plain;
  }

  Future<void> _apply(OrderView o) async {
    _offset = o.serverTime.difference(DateTime.now().toUtc());
    final check = await _verify(o);
    if (!mounted) return;
    setState(() {
      _order = o;
      _check = check;
      _failed = false;
    });
    if (!o.isFinal) return;
    _poll?.cancel();
    if (o.status == 'COMPLETED') {
      ref.invalidate(meProvider);
      context.go(Routes.resultFor(o.orderNo), extra: o);
    }
  }

  Future<void> _refresh() async {
    // 上一次还没回来就跳过，网络慢的时候不堆积、不乱序。
    if (_polling || _order?.isFinal == true) return;
    _polling = true;
    try {
      final (o, tag) = await ref
          .read(ordersApiProvider)
          .poll(widget.orderNo, etag: _etag);
      _etag = tag;
      if (o != null && mounted) await _apply(o);
    } catch (_) {
      // 已经有订单时安静重试；一次都没拿到才说加载失败。
      if (mounted && _order == null) setState(() => _failed = true);
    } finally {
      _polling = false;
    }
  }

  Future<void> _cancel() async {
    if (_cancelling) return;
    setState(() => _cancelling = true);
    try {
      final yes = await confirmYh(context,
          title: '取消这个订单？',
          body: '如果已经转了账，就不要取消，到账后会自动开通。',
          confirm: '取消订单',
          cancel: '先不取消',
          danger: true);
      if (!yes || !mounted) return;
      await _apply(await ref.read(ordersApiProvider).cancel(widget.orderNo));
      if (!mounted) return;
      showToast(context, '订单取消了');
      YhHeader.leave(context);
    } catch (_) {
      if (mounted) {
        showToast(context, '没有取消成功，请再试一次', tone: ToastTone.bad);
      }
    } finally {
      if (mounted) setState(() => _cancelling = false);
    }
  }

  Future<void> _copy(String value, String done) async {
    await Clipboard.setData(ClipboardData(text: value));
    HapticFeedback.lightImpact();
    if (mounted) showToast(context, done, tone: ToastTone.good);
  }

  DateTime _now() => DateTime.now().toUtc().add(_offset);

  @override
  Widget build(BuildContext context) {
    final o = _order;
    if (o == null) {
      return YhPage(title: '付款', children: [
        if (_failed)
          YhLoadError(
              title: '订单没有加载出来',
              body: '检查一下网络。已经转的账不受影响，到账后会自动开通。',
              onRetry: () {
                setState(() => _failed = false);
                _refresh();
              })
        else
          const Padding(
              padding: EdgeInsets.only(top: 120),
              child: Center(child: YhSpinner(size: 28))),
      ]);
    }
    final review = o.statusHint == 'EXCEPTION_REVIEW';
    final open = o.status == 'PENDING' && !review;
    final late = open && !o.expiresAt.isAfter(_now());
    final ended = late || o.status == 'EXPIRED' || o.status == 'CANCELLED';
    return YhPage(
      title: '付款',
      footer: ended
          ? YhButton('重新选套餐', onTap: () => context.go(Routes.plans))
          : null,
      children: [
        if (ended)
          _Ended(cancelled: o.status == 'CANCELLED')
        else if (o.status == 'CONFIRMING' || o.status == 'PAID')
          _Arrived(paid: o.status == 'PAID', amount: o.payAmount)
        // 等人工核对、地址没通过核验时，数量和地址都收起来，免得又转一次。
        else if (review)
          const _Review()
        else if (_check == AddressCheck.bad)
          const _BadAddress()
        else ...[
          _amount(o),
          const SizedBox(height: YhSpace.gap),
          _address(o),
          const SizedBox(height: 18),
          const _Waiting(),
        ],
        const SizedBox(height: 14),
        Center(
          child: Text.rich(
            TextSpan(children: [
              const TextSpan(text: '订单号 '),
              TextSpan(
                  text: o.orderNo,
                  style: YhType.number(12.5,
                      weight: FontWeight.w500, color: context.skin.ink3)),
            ]),
            textAlign: TextAlign.center,
            style: YhType.note
                .copyWith(fontSize: 12.5, color: context.skin.ink3),
          ),
        ),
        if (open && !late)
          Center(
            child: YhLink(_cancelling ? '正在取消' : '取消订单',
                size: 14,
                color: context.skin.ink2,
                onTap: _cancelling ? null : _cancel),
          ),
      ],
    );
  }

  Widget _amount(OrderView o) {
    final skin = context.skin;
    final text = moneyText(o.payAmount);
    final dot = text.indexOf('.');
    return YhCard(
      raised: true,
      padding: const EdgeInsets.fromLTRB(20, 18, 16, 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
              child: Text('要转的数量，一分不能差',
                  style: YhType.body
                      .copyWith(fontSize: 14, color: skin.ink2))),
          _Countdown(
              until: o.expiresAt, now: _now, onDone: () => setState(() {})),
        ]),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Semantics(
                label: '$text USDT',
                excludeSemantics: true,
                child: Text.rich(TextSpan(children: [
                  TextSpan(text: text.substring(0, dot)),
                  // 尾数是用来认人的，单独标出来。
                  TextSpan(
                      text: text.substring(dot),
                      style: TextStyle(color: skin.coral)),
                  TextSpan(
                      text: '  USDT',
                      style: YhType.number(15, color: skin.ink2)),
                ], style: YhType.number(42,
                    weight: FontWeight.w700,
                    color: skin.ink,
                    spacing: -.025))),
              ),
            ),
          ),
          const SizedBox(width: 10),
          YhPill('复制',
              icon: YhIcons.copy,
              background: skin.card2,
              color: skin.ink,
              onTap: () => _copy(text, '数量复制好了')),
        ]),
        const SizedBox(height: 8),
        Text('尾数用来认出是你付的，不要凑整。从交易所提币时，手续费另外算，到账要正好是这个数。',
            style: YhType.note.copyWith(color: skin.ink2)),
      ]),
    );
  }

  Widget _address(OrderView o) {
    final skin = context.skin;
    if (_check == AddressCheck.checking) {
      return const YhCard(
          raised: true,
          child: SizedBox(
              height: 220, child: Center(child: YhSpinner(size: 26))));
    }
    final address = o.receiveAddress;
    if (address == null) return const _BadAddress();
    return YhCard(
      raised: true,
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
              child: Text('转到这个地址',
                  style: YhType.item.copyWith(color: skin.ink))),
          if (_check == AddressCheck.signed)
            const YhTag('地址已核验', icon: YhIcons.shieldCheck),
          if (o.network == 'MOCK')
            YhTag('测试网络', color: skin.amber, background: skin.amberSoft),
        ]),
        const SizedBox(height: 16),
        Center(
          child: Container(
            decoration: BoxDecoration(
                color: const Color(0xFFFFFFFF),
                borderRadius: BorderRadius.circular(14)),
            padding: const EdgeInsets.all(12),
            child: YhQr(address, size: 176, label: '收款地址二维码'),
          ),
        ),
        const SizedBox(height: 14),
        Pressable(
          onTap: () => _copy(address, '地址复制好了'),
          label: '复制收款地址',
          radius: 14,
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            decoration: BoxDecoration(
                color: skin.card2, borderRadius: BorderRadius.circular(14)),
            child: Row(children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(twoLineAddress(address),
                      style: YhType.number(14,
                          weight: FontWeight.w500,
                          color: skin.ink,
                          height: 1.5,
                          spacing: 0)),
                ),
              ),
              const SizedBox(width: 12),
              Icon(YhIcons.copy, size: 20, color: skin.ink),
            ]),
          ),
        ),
        const SizedBox(height: 14),
        _Notice(
            icon: YhIcons.warningFill,
            color: skin.coral,
            text: '只能走 TRON（TRC20）网络。转错网络，钱找不回来。'),
        if (_check == AddressCheck.unsigned) ...[
          const SizedBox(height: 10),
          _Notice(
              icon: YhIcons.shieldWarningFill,
              color: skin.amber,
              text: '这个地址没有附带签名。转账前，请到官网或找官方客服核对一遍，确认一样再转。'),
        ],
      ]),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.color, required this.text});
  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) =>
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: 19, color: color)),
        const SizedBox(width: 9),
        Expanded(
            child: Text(text,
                style: YhType.body.copyWith(fontSize: 14, color: color))),
      ]);
}

/// 只有这一小块每秒重画。
class _Countdown extends StatefulWidget {
  const _Countdown(
      {required this.until, required this.now, required this.onDone});
  final DateTime until;
  final DateTime Function() now;
  final VoidCallback onDone;

  @override
  State<_Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<_Countdown> {
  late final Timer _timer;
  var _done = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {});
      if (!_done && !widget.until.isAfter(widget.now())) {
        _done = true;
        widget.onDone();
      }
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final left = widget.until.difference(widget.now());
    final hurry = left < const Duration(minutes: 3);
    final text = countdownText(left);
    return Semantics(
      label: '还剩 ${left.inMinutes} 分钟',
      excludeSemantics: true,
      child: YhTag(text,
          icon: YhIcons.timer,
          numeric: true,
          color: hurry ? skin.coral : skin.amber,
          background: hurry ? skin.coralSoft : skin.amberSoft),
    );
  }
}

class _Waiting extends StatelessWidget {
  const _Waiting();

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Row(children: [
          const YhPulse(),
          const SizedBox(width: 14),
          Expanded(
            child: Text('正在等你转账，到账自动开通，可以先离开。',
                style: YhType.body.copyWith(
                    fontSize: 14, color: context.skin.ink2)),
          ),
        ]),
      );
}

/// 地址带了签名却对不上。
class _BadAddress extends StatelessWidget {
  const _BadAddress();

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return YhCard(
      color: skin.coralSoft,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(YhIcons.shieldWarningFill, size: 24, color: skin.coral),
          const SizedBox(width: 10),
          Expanded(
              child: Text('先不要转账',
                  style: YhType.title.copyWith(color: skin.ink))),
        ]),
        const SizedBox(height: 8),
        Text('收款地址没有通过核验，为了你的钱安全，这里不显示它。请不要向任何地址转账，更新 App 或联系客服。',
            style: YhType.body
                .copyWith(fontSize: 14, height: 1.6, color: skin.ink)),
        if (kSupportAvailable) ...[
          const SizedBox(height: 14),
          YhButton('联系客服',
              kind: YhButtonKind.danger,
              size: YhButtonSize.medium,
              onTap: () => showSupportSheet(context)),
        ],
      ]),
    );
  }
}

class _Review extends StatelessWidget {
  const _Review();

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Padding(
      padding: const EdgeInsets.only(bottom: YhSpace.gap),
      child: YhCard(
        color: skin.amberSoft,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('收到一笔数量对不上的转账',
              style: YhType.title.copyWith(color: skin.ink)),
          const SizedBox(height: 4),
          Text('已经转给人工处理，先不要再转。请留好交易哈希，联系客服。',
              style: YhType.body
                  .copyWith(fontSize: 14, color: skin.ink2)),
          if (kSupportAvailable)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: YhButton('联系客服',
                  expand: false,
                  kind: YhButtonKind.dark,
                  size: YhButtonSize.small,
                  onTap: () => showSupportSheet(context)),
            ),
        ]),
      ),
    );
  }
}

/// 链上已经看到转账，等确认、等开通。地址和数量都收起来，免得再转一次。
class _Arrived extends StatelessWidget {
  const _Arrived({required this.paid, required this.amount});
  final bool paid;
  final String amount;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    Widget step(String title, String note, {required bool done}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(
              width: 26,
              height: 26,
              child: Center(
                child: done
                    ? const Icon(YhIcons.checkCircleFill,
                        size: 26, color: YhSkin.good)
                    : const YhSpinner(size: 21),
              ),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: YhType.item.copyWith(color: skin.ink)),
                    Text(note, style: YhType.note.copyWith(color: skin.ink2)),
                  ]),
            ),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 14),
      YhHeadline(paid ? '付款确认了' : '看到你的转账了',
          note: '不用再转，也不用守在这里。好了会自动开通。'),
      YhCard(
        raised: true,
        child: Column(children: [
          step('收到 ${moneyText(amount)} USDT', '链上已经能查到', done: true),
          step(paid ? '区块确认好了' : '等区块确认', paid ? '数量对得上' : '一般一两分钟',
              done: paid),
          if (paid) step('正在开通套餐', '马上就好', done: false),
        ]),
      ),
    ]);
  }
}

class _Ended extends StatelessWidget {
  const _Ended({required this.cancelled});
  final bool cancelled;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 40),
        child: YhEmpty(
          icon: cancelled ? YhIcons.x : YhIcons.clockCountdown,
          title: cancelled ? '订单取消了' : '订单过期了，先别转',
          body: '要是已经转过账，不用担心，到账后还会自动处理。没转的话，重新下单就行。',
        ),
      );
}
