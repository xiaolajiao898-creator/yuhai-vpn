import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuhai_vpn/app/routes.dart';
import 'package:yuhai_vpn/core/network/api_client.dart';
import 'package:yuhai_vpn/core/support_config.dart';
import 'package:yuhai_vpn/features/account/data/trial_api.dart';
import 'package:yuhai_vpn/features/home/data/me_api.dart';
import 'package:yuhai_vpn/features/plans/data/plans_api.dart';
import 'package:yuhai_vpn/features/plans/presentation/plans_page.dart';

import 'support/harness.dart';

const _plans = [
  PlanItem(code: 'M', name: '月卡', type: 'TIME', tier: 1, listPrice: '6.000000', durationDays: 30, deviceLimit: 3),
  PlanItem(code: 'Q', name: '季卡', type: 'TIME', tier: 1, listPrice: '16.000000', durationDays: 90, deviceLimit: 3),
  PlanItem(code: 'Y', name: '年卡', type: 'TIME', tier: 1, listPrice: '50.000000', durationDays: 365, deviceLimit: 3),
];

class FakePlans implements PlansApi {
  final quotes = <String>[];
  final orders = <(String, String)>[];
  String balance = '0.000000';
  String changeType = 'NEW';
  Object? quoteError;
  Object? Function(int call)? orderError;
  String orderStatus = 'PENDING';
  Completer<void>? hold;

  @override
  Ref get ref => throw UnimplementedError();

  @override
  Future<QuoteResult> quote(String planCode) async {
    quotes.add(planCode);
    if (quoteError != null) throw quoteError!;
    final p = _plans.firstWhere((p) => p.code == planCode);
    return QuoteResult(
        quoteId: 'q${quotes.length}',
        planName: p.name,
        changeType: changeType,
        baseAmount: p.listPrice,
        lines: [QuoteLine(p.name, p.listPrice)],
        newExpireAt: DateTime.utc(2027, 3, 22),
        balanceAvailable: balance,
        expiresAt: DateTime.now().toUtc().add(const Duration(minutes: 5)));
  }

  @override
  Future<Map<String, dynamic>> createOrder(
      {required String quoteId, required String payMethod}) async {
    orders.add((quoteId, payMethod));
    if (hold != null) await hold!.future;
    final e = orderError?.call(orders.length);
    if (e != null) throw e;
    final now = DateTime.now().toUtc().toIso8601String();
    return {
      'order_no': 'N1',
      'order_type': 'PLAN',
      'status': orderStatus,
      'pay_method': payMethod,
      'base_amount': '50',
      'pay_amount': '50.030000',
      'expires_at': now,
      'server_time': now,
    };
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  Future<FakePlans> open(WidgetTester tester,
      {List<PlanItem> plans = _plans,
      Map<String, dynamic> me = const {
        'entitlement': {'plan_name': '季卡'}
      },
      List<Override> more = const [],
      void Function(FakePlans)? setup}) async {
    setScreen(tester);
    final api = FakePlans();
    setup?.call(api);
    await tester.pumpWidget(host(const PlansPage(), overrides: [
      plansProvider.overrideWith((_) async => plans),
      plansApiProvider.overrideWithValue(api),
      meProvider.overrideWith((_) async => me),
      ...more,
    ]));
    await settle(tester, 300);
    return api;
  }

  Future<void> pay(WidgetTester tester) async {
    await tester.tap(find.textContaining('付款 '));
    await settle(tester, 500);
  }

  testWidgets('价格都来自接口；默认选最长的，换一个价格跟着变', (tester) async {
    await open(tester);
    expect(find.text('付款 50 USDT'), findsOneWidget);
    expect(find.text('省 22'), findsOneWidget);
    expect(find.text('流量不限量'), findsOneWidget);
    await tester.tap(find.text('月卡'));
    await settle(tester, 300);
    expect(find.text('付款 6 USDT'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('后台标了推荐的，默认选它', (tester) async {
    await open(tester, plans: [
      _plans[0],
      const PlanItem(
          code: 'Q',
          name: '季卡',
          type: 'TIME',
          tier: 1,
          listPrice: '16',
          durationDays: 90,
          badge: '推荐'),
      _plans[2],
    ]);
    expect(find.text('付款 16 USDT'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('没有套餐在卖：不编价格，给兑换码入口；客服入口只在配置了时出现', (tester) async {
    await open(tester, plans: const []);
    expect(find.text('现在没有套餐在卖'), findsOneWidget);
    expect(find.textContaining('USDT'), findsNothing);
    expect(find.text('有问题，问客服'), kSupportAvailable ? findsOneWidget : findsNothing);
    await tester.tap(find.text('用兑换码'));
    await settle(tester, 400);
    expect(find.text('到了 ${Routes.redeem}'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('加载失败可以重试', (tester) async {
    setScreen(tester);
    var fail = true;
    await tester.pumpWidget(host(const PlansPage(), overrides: [
      plansProvider.overrideWith(
          (_) async => fail ? throw Exception('offline') : _plans),
      meProvider.overrideWith((_) async => const {}),
    ]));
    await settle(tester, 300);
    expect(find.text('套餐没有加载出来'), findsOneWidget);
    fail = false;
    await tester.tap(find.text('重试'));
    await settle(tester, 300);
    expect(find.text('付款 50 USDT'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('先要报价再下单：写清用到哪天、付多少，然后去付款页', (tester) async {
    final api = await open(tester);
    await pay(tester);
    expect(api.quotes, ['Y']);
    expect(api.orders, isEmpty);
    expect(find.text('付款到账那一刻开始算'), findsOneWidget);
    expect(find.text('50 USDT'), findsOneWidget);
    await tester.tap(find.text('去付款'));
    await settle(tester, 600);
    expect(api.orders, [('q1', 'USDT_TRC20')]);
    expect(find.text('到了 /orders/N1/pay'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('余额不够时不能选余额；够的时候马上开通，去结果页', (tester) async {
    final api = await open(tester);
    await pay(tester);
    expect(find.textContaining('不够'), findsOneWidget);
    await tester.tap(find.text('余额'));
    await settle(tester, 200);
    expect(find.text('去付款'), findsOneWidget);
    await closeApp(tester);

    final rich = await open(tester, setup: (a) {
      a.balance = '80.000000';
      a.orderStatus = 'COMPLETED';
    });
    await pay(tester);
    await tester.tap(find.text('余额'));
    await settle(tester, 200);
    await tester.tap(find.text('用余额开通'));
    await settle(tester, 600);
    expect(rich.orders, [('q1', 'BALANCE')]);
    expect(find.text('到了 /orders/N1/result'), findsOneWidget);
    expect(api.orders, isEmpty);
    await closeApp(tester);
  });

  testWidgets('价格刚更新：自动重新报价，提醒看一眼，不会按旧价下单', (tester) async {
    final api = await open(tester,
        setup: (a) => a.orderError =
            (n) => n == 1 ? ApiException(41001, '报价过期') : null);
    await pay(tester);
    await tester.tap(find.text('去付款'));
    await settle(tester, 500);
    expect(find.text('价格刚更新过，请看一眼再付款'), findsOneWidget);
    expect(api.quotes, ['Y', 'Y']);
    await tester.tap(find.text('去付款'));
    await settle(tester, 600);
    expect(api.orders, [('q1', 'USDT_TRC20'), ('q2', 'USDT_TRC20')]);
    await closeApp(tester);
  });

  testWidgets('网络断了：留在原地能重试，用的还是同一份报价', (tester) async {
    final api = await open(tester,
        setup: (a) =>
            a.orderError = (n) => n == 1 ? Exception('offline') : null);
    await pay(tester);
    await tester.tap(find.text('去付款'));
    await settle(tester, 500);
    expect(find.text('网络不通，请稍后再试'), findsOneWidget);
    await tester.tap(find.text('去付款'));
    await settle(tester, 600);
    expect(api.orders.map((o) => o.$1), ['q1', 'q1']);
    await closeApp(tester);
  });

  testWidgets('下单中连点只下一单', (tester) async {
    final hold = Completer<void>();
    final api = await open(tester, setup: (a) => a.hold = hold);
    await pay(tester);
    await tester.tap(find.text('去付款'));
    await settle(tester, 200);
    await tester.tap(find.text('去付款'), warnIfMissed: false);
    await settle(tester, 200);
    expect(api.orders, hasLength(1));
    hold.complete();
    await settle(tester, 500);
    await closeApp(tester);
  });

  testWidgets('订单太多、余额突然不够，都说清楚怎么办', (tester) async {
    await open(tester,
        setup: (a) => a.orderError = (_) => ApiException(40906, ''));
    await pay(tester);
    await tester.tap(find.text('去付款'));
    await settle(tester, 500);
    expect(find.textContaining('没付完的订单太多了'), findsOneWidget);
    await closeApp(tester);

    await open(tester, setup: (a) {
      a.balance = '80';
      a.orderError = (_) => ApiException(40201, '');
    });
    await pay(tester);
    await tester.tap(find.text('余额'));
    await settle(tester, 200);
    await tester.tap(find.text('用余额开通'));
    await settle(tester, 500);
    expect(find.text('余额不够，改用 USDT 付款吧'), findsOneWidget);
    expect(find.text('去付款'), findsOneWidget);
    await closeApp(tester);
  });

  group('试用', () {
    const eligible = TrialStatus(
        enabled: true,
        eligible: true,
        status: 'available',
        tier: 1,
        deviceLimit: 3,
        unlimited: true,
        durationHours: 24);

    testWidgets('还没开通又有资格：最上面是免费试用；价格照样看得到', (tester) async {
      await open(tester, me: const {
        'entitlement': {'blocked_reason': 'NO_PLAN'}
      }, more: [
        trialStatusProvider.overrideWith((_) async => eligible),
        trialApiProvider.overrideWith(_FixedTrial.new),
      ]);
      expect(find.text('先免费用 24 小时'), findsOneWidget);
      expect(find.text('付款 50 USDT'), findsOneWidget);
      await tester.tap(find.text('免费试用'));
      await settle(tester, 400);
      expect(find.text('到了 ${Routes.home}'), findsOneWidget);
      expect(find.textContaining('试用开通了，用到'), findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('用过的、已经有套餐的，不再显示试用', (tester) async {
      await open(tester);
      expect(find.text('免费试用'), findsNothing);
      await closeApp(tester);
      await open(tester, me: const {
        'entitlement': {'blocked_reason': 'EXPIRED', 'plan_name': '免费试用'}
      });
      expect(find.text('免费试用'), findsNothing);
      await closeApp(tester);
    });
  });
}

class _FixedTrial extends TrialApi {
  _FixedTrial(super.ref);

  @override
  Future<TrialGrant> claim() async => TrialGrant(
        status: 'granted',
        expireAt: DateTime.utc(2026, 12, 24, 2, 30),
        tier: 1,
        deviceLimit: 3,
        unlimited: true,
        durationHours: 24,
        active: true,
      );
}
