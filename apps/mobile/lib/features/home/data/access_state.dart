import '../../../platform/vpn/vpn_engine.dart';

/// 首页「免费试用」开通的套餐。服务端在最近一笔是试用时把 plan_name 写成「免费试用」
/// （见 server/internal/account/repo.go 的 entitlement 查询）。
bool isTrialEntitlement(Map<dynamic, dynamic> entitlement) =>
    entitlement['plan_name'] == '免费试用';

/// 账户被拦的原因换成连接失败。首页据此弹出续费 / 兑换码入口；不是这几种返回 null。
/// 试用到期单独说「试用已结束」，不再让人以为是没选线路。
VpnFailure? accessFailureFor(String? reason, {required bool trial}) =>
    switch (reason) {
      'NO_PLAN' => const VpnFailure('NO_PLAN', '没有可用套餐，请先购买或兑换套餐'),
      'EXPIRED' =>
        trial
            ? const VpnFailure('EXPIRED', '试用已结束，请续费或使用兑换码')
            : const VpnFailure('EXPIRED', '套餐已到期，请续费或使用兑换码'),
      'QUOTA_EXHAUSTED' => const VpnFailure(
        'QUOTA_EXHAUSTED',
        '流量已用完，请补充流量后重试',
      ),
      _ => null,
    };
