import 'package:flutter_test/flutter_test.dart';
import 'package:yuhai_vpn/features/home/data/access_state.dart';
import 'package:yuhai_vpn/features/home/data/me_api.dart';
import 'package:yuhai_vpn/features/home/presentation/account_summary.dart';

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
    expect(
      accountSummaryLine({'blocked_reason': 'EXPIRED', 'plan_name': '免费试用'}),
      '试用已结束 · 去续费',
    );
    expect(
      accountSummaryLine({'blocked_reason': 'EXPIRED', 'plan_name': '月付'}),
      '套餐已到期 · 去续费',
    );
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
}
