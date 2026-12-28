import 'package:flutter_test/flutter_test.dart';
import 'package:yuhai_vpn/core/format.dart';
import 'package:yuhai_vpn/features/plans/data/plan_math.dart';
import 'package:yuhai_vpn/features/plans/data/plans_api.dart';

void main() {
  test('流量：三位有效数字，按 1024 换算', () {
    expect(bytesText(0), '0 B');
    expect(bytesText(-5), '0 B');
    expect(bytesText(999), '999 B');
    expect(bytesText(1000), '0.98 KB');
    expect(bytesText(1536), '1.50 KB');
    expect(bytesText(51754355917), '48.2 GB');
    expect(bytesText(214748364800), '200 GB');
    expect(splitRate(9646899), ('9.20', 'MB/s'));
  });

  test('时长和倒计时不出现负数', () {
    expect(clockText(const Duration(hours: 1, minutes: 24, seconds: 36)),
        '01:24:36');
    expect(clockText(const Duration(hours: 120)), '120:00:00');
    expect(clockText(const Duration(seconds: -3)), '00:00:00');
    expect(countdownText(const Duration(minutes: 14, seconds: 31)), '14:31');
    expect(countdownText(const Duration(hours: 1, minutes: 2, seconds: 3)),
        '1:02:03');
    expect(countdownText(const Duration(seconds: -1)), '00:00');
  });

  test('还剩多久：天、小时、分钟，快到了也不显示 0', () {
    final now = DateTime.utc(2026, 12, 23);
    (int, String) left(Duration d) => leftUntil(now.add(d), now: now);
    expect(left(const Duration(days: 88, hours: 14)), (89, '天'));
    expect(left(const Duration(hours: 48)), (2, '天'));
    expect(left(const Duration(hours: 47)), (47, '小时'));
    expect(left(const Duration(minutes: 91)), (2, '小时'));
    expect(left(const Duration(minutes: 20)), (20, '分钟'));
    expect(left(const Duration(seconds: 20)), (1, '分钟'));
    expect(left(const Duration(seconds: -1)), (0, '天'));
  });

  test('金额不丢尾数，不加千分位', () {
    expect(moneyText('50.030000'), '50.03');
    expect(moneyText('6'), '6.00');
    expect(moneyText('6.0'), '6.00');
    expect(moneyText('1200.500000'), '1200.50');
    expect(moneyText('1.000001'), '1.000001');
    expect(moneyText('-3.000000'), '-3.00');
    expect(priceText('50.000000'), '50');
    expect(priceText('9.900000'), '9.90');
  });

  test('日期按本地时区；今天、昨天、更早各有说法', () {
    DateTime plus8(DateTime utc) => utc.add(const Duration(hours: 8));
    expect(dateText(DateTime.utc(2027, 3, 21, 17), toLocal: plus8),
        '2027-03-22');
    expect(dateTimeText(DateTime.utc(2027, 3, 21, 17, 5), toLocal: plus8),
        '2027-03-22 01:05');
    final now = DateTime(2026, 12, 23, 9);
    expect(agoText(DateTime(2026, 12, 23, 8, 42), now: now), '今天 08:42');
    expect(agoText(DateTime(2026, 12, 22, 21, 10), now: now), '昨天 21:10');
    expect(agoText(DateTime(2026, 12, 3), now: now), '12 月 3 日');
    expect(agoText(DateTime(2025, 12, 3, 12), now: now), '2025-12-03');
    expect(parseTime('oops'), isNull);
    expect(parseTime(null), isNull);
  });

  test('地址分成一样长的两行，其他长度原样', () {
    const a = 'TKbBqAMUdGxNseYr92FYesZLiy9D9S5idf';
    expect(twoLineAddress(a).split('\n').map((s) => s.length), [17, 17]);
    expect(twoLineAddress(a).replaceAll('\n', ''), a);
    expect(twoLineAddress('YH888876'), 'YH888876');
  });

  group('套餐换算', () {
    PlanItem plan(String code, int? days, String price,
            {String type = 'TIME', int tier = 1, int? quota}) =>
        PlanItem(
            code: code,
            name: code,
            type: type,
            tier: tier,
            listPrice: price,
            quotaBytes: quota,
            durationDays: days);

    test('合每月多少、比按月买省多少，从长到短排', () {
      final offers = planOffers([
        plan('月卡', 30, '6.000000'),
        plan('年卡', 365, '50.000000'),
        plan('季卡', 90, '16.000000'),
        plan('流量包', null, '3', type: 'TRAFFIC'),
      ]);
      expect(offers.map((o) => o.plan.code), ['年卡', '季卡', '月卡']);
      expect(offers.map((o) => o.perMonth), ['4.17', '5.33', '6.00']);
      expect(offers.map((o) => o.saves), ['22', '2', null]);
    });

    test('没有月卡时不编「省多少」；周卡不算每月', () {
      final offers = planOffers([plan('季卡', 90, '16'), plan('周卡', 7, '2')]);
      expect(offers.map((o) => o.saves), [null, null]);
      expect(offers.last.perMonth, isNull);
    });

    test('有两种等级时，只和同一种的月卡比，不虚标', () {
      final offers = planOffers([
        plan('标准月', 30, '9.90'),
        plan('标准年', 365, '99'),
        plan('高级月', 30, '19.90', tier: 2),
        plan('高级年', 365, '179.90', tier: 2),
        plan('限量年', 365, '40', quota: 1 << 30),
      ]);
      expect({for (final o in offers) o.plan.code: o.saves}, {
        '标准年': '19.80',
        '高级年': '58.90',
        '限量年': null,
        '标准月': null,
        '高级月': null,
      });
    });
  });
}
