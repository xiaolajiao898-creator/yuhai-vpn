import 'package:flutter_test/flutter_test.dart';
import 'package:yuhai_vpn/features/home/data/access_state.dart';
import 'package:yuhai_vpn/features/home/data/account_view.dart';
import 'package:yuhai_vpn/features/home/data/me_api.dart';

void main() {
  test('试用到期说「试用已结束」，套餐到期说「套餐已到期」，都给续费入口', () {
    final trial = accessFailureFor('EXPIRED', trial: true)!;
    expect(trial.code, 'EXPIRED');
    expect(trial.message, '试用已结束，请续费或使用兑换码');
    expect(
      accessFailureFor('EXPIRED', trial: false)!.message,
      '套餐已到期，请续费或使用兑换码',
    );
    expect(accessFailureFor('NO_PLAN', trial: false)!.code, 'NO_PLAN');
    expect(accessFailureFor(null, trial: true), isNull);
    expect(accessFailureFor('OFFLINE', trial: false), isNull);
  });

  test('服务端把最近一笔试用的套餐名写成「免费试用」', () {
    expect(isTrialEntitlement({'plan_name': '免费试用'}), isTrue);
    expect(isTrialEntitlement({'plan_name': '月付'}), isFalse);
    AccountView view(Map<String, dynamic> ent) =>
        AccountView({'entitlement': ent});
    expect(
        view({'blocked_reason': 'EXPIRED', 'plan_name': '免费试用'}).chip(),
        '试用已结束');
    expect(view({'blocked_reason': 'EXPIRED', 'plan_name': '月付'}).chip(),
        '套餐已到期');
  });

  test('到期那一刻重取账户信息', () {
    final now = DateTime.utc(2026, 11, 21, 3);
    Map<String, dynamic> me(String? expire, {bool can = true}) => {
      'entitlement': {'can_connect': can, 'expire_at': expire},
    };
    expect(
      refreshDelayForExpiry(me('2026-11-21T04:00:00Z'), now),
      const Duration(hours: 1, seconds: 2),
    );
    expect(refreshDelayForExpiry(me('2026-11-21T02:00:00Z'), now), isNull);
    expect(
      refreshDelayForExpiry(me('2026-11-21T04:00:00Z', can: false), now),
      isNull,
    );
    expect(refreshDelayForExpiry(me(null), now), isNull);
    expect(refreshDelayForExpiry(me('2027-01-21T04:00:00Z'), now), isNull);
  });

  test('首页右上角：还剩几天、几小时，套餐没名字时按等级说', () {
    final now = DateTime.utc(2026, 12, 23, 8);
    String chip(Map<String, dynamic> ent) =>
        AccountView({'entitlement': ent}).chip(now: now);
    expect(chip({'plan_name': '季卡', 'expire_at': '2027-03-22T08:00:00Z'}),
        '季卡 · 还有 89 天');
    expect(chip({'plan_name': '免费试用', 'expire_at': '2026-12-24T03:30:00Z'}),
        '试用 · 还有 20 小时');
    expect(
        chip({'plan_name': '', 'tier': 1, 'expire_at': '2026-12-30T08:00:00Z'}),
        'L1 套餐 · 还有 7 天');
    expect(chip({'plan_name': '月卡'}), '月卡');
    expect(chip({'blocked_reason': 'NO_PLAN'}), '还没开通');
    expect(chip({'blocked_reason': 'SUSPENDED'}), '账户已停用');
  });

  test('服务端字段缺了或类型不对时，当作没有，不崩溃也不猜', () {
    final v = AccountView(const {'entitlement': 'oops', 'balance': 3});
    expect(v.block, isNull);
    expect(v.balance, '0');
    expect(v.expireAt, isNull);
    expect(v.quotaBytes, isNull);
    expect(v.deviceCount, 0);
    expect(v.chip(), '');
  });
}
