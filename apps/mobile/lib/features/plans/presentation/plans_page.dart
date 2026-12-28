import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/format.dart';
import '../../../core/reload.dart';
import '../../../core/support_config.dart';
import '../../../ui/ui.dart';
import '../../account/data/trial_api.dart';
import '../../account/presentation/support_sheet.dart';
import '../../home/data/account_view.dart';
import '../../home/presentation/access_sheet.dart';
import '../data/plan_math.dart';
import '../data/plans_api.dart';
import 'checkout_sheet.dart';

/// 选套餐：先选时长，底部一个按钮去付款。价格全部来自后台。
class PlansPage extends ConsumerStatefulWidget {
  const PlansPage({super.key});
  @override
  ConsumerState<PlansPage> createState() => _PlansPageState();
}

class _PlansPageState extends ConsumerState<PlansPage> {
  String? _picked;

  /// 默认选推荐的；没有推荐就选最长的。
  PlanItem? _current(List<PlanItem> list, List<PlanOffer> offers) =>
      list.where((p) => p.code == _picked).firstOrNull ??
      offers.map((o) => o.plan).where((p) => p.badge == '推荐').firstOrNull ??
      offers.firstOrNull?.plan ??
      list.firstOrNull;

  @override
  Widget build(BuildContext context) {
    final plans = ref.watch(plansProvider);
    final list = plans.valueOrNull ?? const <PlanItem>[];
    final offers = planOffers(list);
    final current = _current(list, offers);
    return YhPage(
      title: '',
      onRefresh: () => ref.reload(plansProvider),
      footer: current == null
          ? null
          : Column(mainAxisSize: MainAxisSize.min, children: [
              YhButton('付款 ${priceText(current.listPrice)} USDT',
                  onTap: () => showCheckout(context, current)),
              const SizedBox(height: 2),
              YhLink('我有兑换码', onTap: () => context.push(Routes.redeem)),
            ]),
      children: [
        YhHeadline(
            offers.map((o) => o.plan.tier).toSet().length > 1 ? '选个套餐' : '选个时长',
            // 只有一种等级时才能说「功能一样」。
            note: offers.map((o) => o.plan.tier).toSet().length > 1
                ? '到期就停，不自动扣款。'
                : '功能一样，久一点更划算。到期就停，不自动扣款。',
            gap: 18),
        const _TrialOffer(),
        YhAsync<List<PlanItem>>(
          value: plans,
          onRetry: () => ref.invalidate(plansProvider),
          loading: const _PlanSkeleton(),
          errorTitle: '套餐没有加载出来',
          builder: (list) => list.isEmpty
              ? YhEmpty(
                  icon: YhIcons.package,
                  title: '现在没有套餐在卖',
                  body: '上架之后会显示在这里。手上有兑换码的话，也能直接开通。',
                  action: '用兑换码',
                  onAction: () => context.push(Routes.redeem))
              : _list(list, offers, current),
        ),
        if (kSupportAvailable)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Center(
                child: YhLink('有问题，问客服',
                    size: 14, onTap: () => showSupportSheet(context))),
          ),
      ],
    );
  }

  Widget _list(
      List<PlanItem> list, List<PlanOffer> offers, PlanItem? current) {
    final skin = context.skin;
    final extra = list.where((p) => p.type != 'TIME').toList();
    final topTier = list.fold(0, (t, p) => p.type == 'TIME' && p.tier > t ? p.tier : t);
    void pick(PlanItem p) => setState(() => _picked = p.code);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final o in offers)
          _PlanTile(
              offer: o,
              selected: o.plan.code == current?.code,
              onTap: () => pick(o.plan)),
        if (extra.isNotEmpty) ...[
          const YhSection('加一点'),
          for (final p in extra)
            _PlanTile(
                offer: PlanOffer(p),
                selected: p.code == current?.code,
                onTap: () => pick(p)),
        ],
        if (current != null) ...[
          const SizedBox(height: 9),
          YhCard(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(children: [
              for (final (icon, text) in _perks(current, topTier))
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                  child: Row(children: [
                    Icon(icon, size: 21, color: skin.limeText),
                    const SizedBox(width: 13),
                    Expanded(
                        child: Text(text,
                            style: YhType.body.copyWith(color: skin.ink))),
                  ]),
                ),
            ]),
          ),
        ],
      ],
    );
  }

  static List<(IconData, String)> _perks(PlanItem p, int topTier) {
    final quota = p.quotaBytes;
    if (p.type == 'TRAFFIC') {
      return [
        (
          YhIcons.arrowsClockwise,
          quota == null ? '补充流量' : '补充 ${bytesText(quota)} 流量'
        ),
        (YhIcons.clock, '单独计算，先用完套餐里的'),
      ];
    }
    if (p.type == 'DEVICE_ADDON') {
      return [
        (YhIcons.devices, '多加 ${p.deviceLimit ?? 1} 台设备'),
        (YhIcons.clock, '跟着现在的套餐一起到期'),
      ];
    }
    return [
      (
        YhIcons.arrowsClockwise,
        quota == null || quota <= 0 ? '流量不限量' : '每期 ${bytesText(quota)} 流量'
      ),
      if ((p.deviceLimit ?? 0) > 0)
        (YhIcons.devices, '${p.deviceLimit} 台设备一起用'),
      (
        YhIcons.globeHemisphereEast,
        p.tier >= topTier ? '全部线路都能连' : '标准线路都能连，不含更高等级的'
      ),
    ];
  }
}

class _PlanTile extends StatelessWidget {
  const _PlanTile(
      {required this.offer, required this.selected, required this.onTap});
  final PlanOffer offer;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final p = offer.plan;
    final tag = offer.saves != null ? '省 ${offer.saves}' : p.badge;
    final days = p.durationDays;
    return Padding(
      padding: const EdgeInsets.only(bottom: 11),
      child: Pressable(
        onTap: onTap,
        selected: selected,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.fromLTRB(16, 15, 18, 15),
          decoration: BoxDecoration(
            color: selected ? skin.limeSoft : skin.card,
            borderRadius: BorderRadius.circular(YhRadius.card),
            border: Border.all(
                width: 2,
                color: selected
                    ? YhSkin.limeEdge
                    : skin.card.withValues(alpha: 0)),
          ),
          child: Row(children: [
            YhRadio(selected: selected),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 3,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(p.name,
                          style: YhType.title
                              .copyWith(fontSize: 18, color: skin.ink)),
                      if (tag != null && tag.isNotEmpty)
                        YhTag(tag,
                            color: selected ? YhSkin.onLime : null,
                            background: selected ? YhSkin.lime : null),
                    ],
                  ),
                  if (days != null)
                    Text.rich(TextSpan(
                      style: YhType.note.copyWith(color: skin.ink2),
                      children: [
                        TextSpan(text: '$days 天'),
                        if (offer.perMonth != null) ...[
                          const TextSpan(text: '，合每月 '),
                          TextSpan(
                              text: offer.perMonth,
                              style: YhType.number(13, color: skin.ink2)),
                        ],
                      ],
                    )),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(priceText(p.listPrice),
                  style: YhType.number(27,
                      weight: FontWeight.w700, color: skin.ink, height: 1.05)),
              const SizedBox(height: 3),
              Text('USDT',
                  style: YhType.number(11.5, color: skin.ink2, height: 1)),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// 还没开通、又有资格时，在最上面放免费试用。
class _TrialOffer extends ConsumerStatefulWidget {
  const _TrialOffer();
  @override
  ConsumerState<_TrialOffer> createState() => _TrialOfferState();
}

class _TrialOfferState extends ConsumerState<_TrialOffer> {
  var _busy = false;

  @override
  Widget build(BuildContext context) {
    final view = ref.watch(accountViewProvider).valueOrNull;
    if (view?.block != AccessBlock.noPlan) return const SizedBox.shrink();
    final trial = ref.watch(trialStatusProvider).valueOrNull;
    if (trial != null && !trial.eligible) return const SizedBox.shrink();
    final ink = YhSkin.onLime;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Container(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
        decoration: BoxDecoration(
            color: YhSkin.lime,
            borderRadius: BorderRadius.circular(YhRadius.card)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('先免费用 ${trial?.durationHours ?? 24} 小时',
                style: YhType.h1.copyWith(fontSize: 22, color: ink)),
            const SizedBox(height: 3),
            Text('流量不限，最多 ${trial?.deviceLimit ?? 3} 台设备。每个账户、每台设备只能领一次。',
                style: YhType.body.copyWith(
                    fontSize: 14, color: ink.withValues(alpha: .84))),
            const SizedBox(height: 14),
            Pressable(
              onTap: _busy
                  ? null
                  : () async {
                      setState(() => _busy = true);
                      final ok = await claimTrial(context, ref);
                      ref.invalidate(trialStatusProvider);
                      if (!context.mounted) return;
                      setState(() => _busy = false);
                      if (ok) context.go(Routes.home);
                    },
              dimWhenDisabled: false,
              radius: 16,
              child: Container(
                constraints: const BoxConstraints(minHeight: 50),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                    color: ink, borderRadius: BorderRadius.circular(16)),
                child: _busy
                    ? const YhSpinner(size: 20, color: YhSkin.lime)
                    : Text('免费试用',
                        style: YhType.title.copyWith(
                            fontSize: 16, color: YhSkin.lime)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlanSkeleton extends StatelessWidget {
  const _PlanSkeleton();
  @override
  Widget build(BuildContext context) => Semantics(
        label: '正在加载',
        child: Column(children: [
          for (var i = 0; i < 3; i++)
            const Padding(
              padding: EdgeInsets.only(bottom: 11),
              child: YhCard(
                padding: EdgeInsets.all(20),
                child: Row(children: [
                  Skeleton(width: 24, height: 24, radius: 12),
                  SizedBox(width: 14),
                  Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Skeleton(width: 70, height: 17),
                          SizedBox(height: 8),
                          Skeleton(width: 120, height: 11),
                        ]),
                  ),
                  Skeleton(width: 44, height: 26),
                ]),
              ),
            ),
        ]),
      );
}
