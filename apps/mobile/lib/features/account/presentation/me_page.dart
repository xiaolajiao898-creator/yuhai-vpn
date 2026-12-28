import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/providers.dart';
import '../../../app/routes.dart';
import '../../../core/format.dart';
import '../../../core/reload.dart';
import '../../../core/support_config.dart';
import '../../../ui/ui.dart';
import '../../connection/presentation/connection_controller.dart';
import '../../home/data/account_view.dart';
import '../../home/data/me_api.dart';
import '../../settings/data/connection_preferences.dart';
import '../../update/update_flow.dart';
import 'support_sheet.dart';

/// 「我的」：套餐在最上面，常用的四件事在中间，其余排成一列。
class MePage extends ConsumerWidget {
  const MePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(accountViewProvider);
    final prefs = ref.watch(connectionPreferencesProvider).valueOrNull;
    final pad = MediaQuery.paddingOf(context);
    Future<void> refresh() async {
      if (await ref.reload(meProvider) || !context.mounted) return;
      showToast(context, '账户没有同步成功，请稍后再试', tone: ToastTone.bad);
    }

    final v = value.valueOrNull;
    return YhCanvas(
      child: YhRefresh(
        onRefresh: refresh,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
              20 + pad.left, pad.top + 14, 20 + pad.right, 28),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: YhSpace.readable),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (v == null && value.hasError)
                    YhCard(
                        child: YhLoadError(
                            title: '账户没有同步上', onRetry: refresh))
                  else
                    PlanCard(view: v),
                  const SizedBox(height: YhSpace.gap),
                  _Grid(view: v),
                  const SizedBox(height: YhSpace.gap),
                  YhList(children: [
                    YhRow(
                        icon: YhIcons.shieldCheck,
                        title: '连接设置',
                        strong: false,
                        minHeight: 56,
                        value: prefs == null
                            ? null
                            : prefs.leakProtect
                                ? '断网保护开着'
                                : '断网保护关着',
                        onTap: () => context.push(Routes.connection)),
                    YhRow(
                        icon: YhIcons.heartbeat,
                        title: '连接体检',
                        strong: false,
                        minHeight: 56,
                        onTap: () => context.push(Routes.check)),
                    YhRow(
                        icon: YhIcons.receipt,
                        title: '付款记录',
                        strong: false,
                        minHeight: 56,
                        onTap: () => context.push(Routes.orders)),
                    YhRow(
                        icon: YhIcons.ticket,
                        title: '兑换码',
                        strong: false,
                        minHeight: 56,
                        onTap: () => context.push(Routes.redeem)),
                    if (kSupportAvailable)
                      YhRow(
                          icon: YhIcons.chatCircleDots,
                          title: '联系客服',
                          strong: false,
                          minHeight: 56,
                          chevron: true,
                          onTap: () => showSupportSheet(context)),
                    YhRow(
                        icon: YhIcons.gearSix,
                        title: '账户与安全',
                        strong: false,
                        minHeight: 56,
                        onTap: () => context.push(Routes.account)),
                  ]),
                  const SizedBox(height: YhSpace.gap),
                  YhList(children: [
                    YhRow(
                        icon: YhIcons.downloadSimple,
                        title: '检查更新',
                        strong: false,
                        minHeight: 56,
                        value: ref.watch(appVersionProvider).split('+').first,
                        onTap: () => checkForUpdate(context,
                            engine: ref.read(vpnEngineProvider),
                            manual: true)),
                    YhRow(
                        icon: YhIcons.info,
                        title: '关于宇海VPN',
                        strong: false,
                        minHeight: 56,
                        onTap: () => context.push(Routes.about)),
                  ]),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 深海蓝的套餐卡：账号、到期日、剩余天数、续费。
class PlanCard extends StatelessWidget {
  const PlanCard({super.key, required this.view});
  final AccountView? view;

  static const _on = Color(0xFFEAF3F7), _soft = Color(0xFFA6BBC8);

  @override
  Widget build(BuildContext context) {
    final v = view;
    final block = v?.block;
    final end = v?.expireAt;
    final (n, unit) = end == null ? (0, '') : leftUntil(end);
    final big = switch (block) {
      AccessBlock.noPlan => '还没开通',
      AccessBlock.trialEnded => '试用已结束',
      AccessBlock.expired => '套餐已到期',
      AccessBlock.quota => '流量用完了',
      AccessBlock.suspended => '账户已停用',
      null => null,
    };
    final note = v == null
        ? ''
        : block == AccessBlock.noPlan
            ? '先免费用 24 小时'
            : end == null
                ? v.planName
                : '${v.planName.isEmpty ? '套餐' : v.planName}，用到 ${v.trial ? dateTimeText(end) : dateText(end)}';
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(YhRadius.card),
        gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            stops: [0, .62],
            colors: [Color(0xFF0F3A58), Color(0xFF0B2233)]),
        boxShadow: context.skin.shadow,
      ),
      child: CustomPaint(
        painter: const _ContourPainter(),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const BrandMark(size: 42),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (v == null)
                      const _Ghost(width: 120)
                    else
                      Text(v.accountNo,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: YhType.number(18, color: _on, height: 1.3)),
                    const SizedBox(height: 2),
                    Text(note,
                        maxLines: 2,
                        style: YhType.note.copyWith(color: _soft)),
                  ],
                ),
              ),
            ]),
            const SizedBox(height: 18),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(
                child: v == null
                    ? const _Ghost(width: 90, height: 34)
                    : big != null
                        ? Text(big,
                            style: YhType.h1
                                .copyWith(fontSize: 25, color: _on))
                        : end == null
                            ? Text(v.planName,
                                style: YhType.h1
                                    .copyWith(fontSize: 25, color: _on))
                            : FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text.rich(TextSpan(children: [
                                  TextSpan(
                                      text: '$n',
                                      style: YhType.number(40,
                                          weight: FontWeight.w700,
                                          color: _on,
                                          height: 1.05,
                                          spacing: -.03)),
                                  TextSpan(
                                      text: '  $unit后到期',
                                      style: YhType.body.copyWith(
                                          fontSize: 14, color: _soft)),
                                ])),
                              ),
              ),
              const SizedBox(width: 12),
              if (v != null && block != AccessBlock.suspended)
                Pressable(
                  onTap: () => context.push(Routes.plans),
                  radius: 14,
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 44),
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                        color: YhSkin.lime,
                        borderRadius: BorderRadius.circular(14)),
                    child: Text(
                        block == AccessBlock.noPlan || v.trial
                            ? '看套餐'
                            : '续费',
                        style: YhType.section.copyWith(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: YhSkin.onLime)),
                  ),
                ),
            ]),
          ]),
        ),
      ),
    );
  }
}

class _Ghost extends StatelessWidget {
  const _Ghost({required this.width, this.height = 20});
  final double width, height;
  @override
  Widget build(BuildContext context) => Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
          color: const Color(0x22EAF3F7),
          borderRadius: BorderRadius.circular(8)));
}

/// 卡片上的等深线，呼应品牌的三道波浪。
class _ContourPainter extends CustomPainter {
  const _ContourPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(size.width - 350, 0);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1;
    void line(double a, Path path) =>
        canvas.drawPath(path, p..color = Color.fromRGBO(92, 185, 226, a));
    line(
        .42,
        Path()
          ..moveTo(196, -8)
          ..relativeCubicTo(40, 26, 12, 62, 44, 84)
          ..relativeCubicTo(32, 22, 62, -6, 90, 22)
          ..relativeCubicTo(28, 28, 22, 48, 60, 62));
    line(
        .28,
        Path()
          ..moveTo(226, -8)
          ..relativeCubicTo(34, 22, 10, 50, 36, 68)
          ..relativeCubicTo(26, 18, 56, -10, 82, 16)
          ..relativeCubicTo(26, 26, 18, 34, 44, 44));
    line(
        .18,
        Path()
          ..moveTo(258, -8)
          ..relativeCubicTo(24, 16, 8, 36, 28, 50)
          ..relativeCubicTo(20, 14, 46, -10, 72, 12));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ContourPainter old) => false;
}

class _Grid extends StatelessWidget {
  const _Grid({required this.view});
  final AccountView? view;

  @override
  Widget build(BuildContext context) {
    final v = view;
    final quota = v?.quotaBytes;
    final cells = [
      (
        YhIcons.devices,
        '设备',
        v == null
            ? ''
            : v.deviceLimit == 0
                ? '看看在用哪些'
                : '${v.deviceCount} / ${v.deviceLimit} 台',
        Routes.devices
      ),
      (
        YhIcons.chartBar,
        '用量',
        v == null
            ? ''
            : quota == null
                ? (v.usedBytes == 0
                    ? '每天用了多少'
                    : '本期 ${bytesText(v.usedBytes)}')
                : '${bytesText(v.usedBytes)} / ${bytesText(quota)}',
        Routes.usage
      ),
      (YhIcons.gift, '邀请好友', '邀请码和绑定', Routes.invite),
      (
        YhIcons.wallet,
        '余额',
        v == null ? '' : '${moneyText(v.balance)} USDT',
        Routes.ledger
      ),
    ];
    Widget cell(int i) {
      final skin = context.skin;
      final (icon, title, note, path) = cells[i];
      return Expanded(
        child: YhCard(
          onTap: () => context.push(path),
          padding: const EdgeInsets.fromLTRB(16, 15, 12, 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: 23, color: skin.sea),
            const SizedBox(height: 9),
            Text(title,
                style: YhType.item.copyWith(height: 1.3, color: skin.ink)),
            Text(note.isEmpty ? ' ' : note,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: YhType.note.copyWith(color: skin.ink2)),
          ]),
        ),
      );
    }

    const gap = SizedBox(width: 11, height: 11);
    return Column(children: [
      IntrinsicHeight(
          child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [cell(0), gap, cell(1)])),
      gap,
      IntrinsicHeight(
          child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [cell(2), gap, cell(3)])),
    ]);
  }
}
