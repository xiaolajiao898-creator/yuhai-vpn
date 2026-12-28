import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuhai_vpn/features/account/data/account_api.dart';
import 'package:yuhai_vpn/features/account/data/ledger_api.dart';
import 'package:yuhai_vpn/features/account/presentation/ledger_page.dart';
import 'package:yuhai_vpn/features/home/data/me_api.dart';
import 'package:yuhai_vpn/features/payment/data/orders_api.dart';
import 'package:yuhai_vpn/features/payment/presentation/orders_page.dart';
import 'package:yuhai_vpn/features/traffic/data/traffic_api.dart';
import 'package:yuhai_vpn/features/traffic/presentation/usage_page.dart';

import 'support/harness.dart';

class FakeLedger implements LedgerApi {
  FakeLedger(this.fetch);
  final Future<LedgerBatch> Function(bool plan, String? cursor) fetch;
  @override
  Ref get ref => throw UnimplementedError();
  @override
  Future<LedgerBatch> list(bool entitlements, {String? cursor}) =>
      fetch(entitlements, cursor);
}

LedgerEntry entry(String id, String amount) => LedgerEntry(
    id: id,
    kind: 'DEPOSIT',
    createdAt: DateTime.utc(2026, 9, 12),
    amount: amount);

class FakeTraffic implements TrafficApi {
  FakeTraffic(this.handle);
  final Future<List<TrafficDay>> Function(int) handle;
  final requests = <int>[];
  @override
  Ref get ref => throw UnimplementedError();
  @override
  Future<List<TrafficDay>> daily(int days) {
    requests.add(days);
    return handle(days);
  }
}

TrafficDay day(String date, int up, int down,
        {List<DeviceTraffic> devices = const []}) =>
    TrafficDay(date: date, upBytes: up, downBytes: down, devices: devices);

const _gb = 1024 * 1024 * 1024, _mb = 1024 * 1024;

void main() {
  group('余额和账单', () {
    Future<void> open(WidgetTester tester, FakeLedger api) async {
      setScreen(tester);
      await tester.pumpWidget(host(const LedgerPage(), overrides: [
        ledgerApiProvider.overrideWithValue(api),
        meProvider.overrideWith((_) async => const {'balance': '3.500000'}),
      ]));
      await settle(tester, 300);
    }

    testWidgets('往下翻不丢旧账单，小数一位不少，不加千分位', (tester) async {
      final calls = <String?>[];
      await open(tester, FakeLedger((_, cursor) async {
        calls.add(cursor);
        return cursor == null
            ? LedgerBatch([entry('2', '1200.000000')], 'next')
            : LedgerBatch([entry('1', '1.000001')], null);
      }));
      expect(find.textContaining('1200.00 USDT'), findsOneWidget);
      await tester.tap(find.text('加载更多'));
      await settle(tester, 300);
      expect(find.textContaining('1200.00 USDT'), findsOneWidget);
      expect(find.textContaining('1.000001 USDT'), findsOneWidget);
      expect(calls, [null, 'next']);
      expect(find.text('就这些了'), findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('换了栏目，旧栏目迟到的结果不会混进来', (tester) async {
      final old = Completer<LedgerBatch>();
      await open(
          tester,
          FakeLedger((plan, _) =>
              plan ? Future.value(const LedgerBatch([], null)) : old.future));
      await tester.tap(find.text('套餐变动'));
      await settle(tester, 300);
      old.complete(LedgerBatch([entry('1', '999.000000')], null));
      await settle(tester, 300);
      expect(find.text('还没有记录'), findsOneWidget);
      expect(find.textContaining('999'), findsNothing);
      await closeApp(tester);
    });

    testWidgets('失败后可以重试', (tester) async {
      var n = 0;
      await open(tester, FakeLedger((_, __) async {
        if (++n == 1) throw StateError('offline');
        return const LedgerBatch([], null);
      }));
      await tester.tap(find.text('重试'));
      await settle(tester, 300);
      expect(find.text('还没有记录'), findsOneWidget);
      expect(n, 2);
      await closeApp(tester);
    });
  });

  group('付款记录', () {
    OrderView view(String no, String status, {String? hash, String? hint}) =>
        OrderView(
            orderNo: no,
            orderType: 'PLAN',
            status: status,
            statusHint: hint,
            payMethod: 'USDT_TRC20',
            planName: '年卡',
            baseAmount: '50',
            payAmount: '50.030000',
            txHash: hash,
            expiresAt: DateTime.utc(2026),
            createdAt: DateTime.utc(2026),
            serverTime: DateTime.utc(2026));

    testWidgets('没付完的能点进去；付过的不能再进付款页，但能复制哈希', (tester) async {
      setScreen(tester);
      await tester.pumpWidget(host(const OrdersPage(), overrides: [
        ordersApiProvider.overrideWithValue(_Orders([
          view('A', 'PENDING'),
          view('B', 'COMPLETED', hash: 'ab12'),
          view('C', 'EXPIRED'),
        ])),
      ]));
      await settle(tester, 300);
      expect(find.text('等付款'), findsOneWidget);
      expect(find.text('已开通'), findsOneWidget);
      expect(find.text('已过期'), findsOneWidget);
      expect(find.text('复制交易哈希'), findsOneWidget);
      await tester.tap(find.text('已过期'));
      await settle(tester, 300);
      expect(find.textContaining('到了'), findsNothing);
      await tester.tap(find.text('等付款'));
      await settle(tester, 400);
      expect(find.text('到了 /orders/A/pay'), findsOneWidget);
      await closeApp(tester);
    });
  });

  group('用量', () {
    Future<FakeTraffic> open(
        WidgetTester tester, Future<List<TrafficDay>> Function(int) handle,
        {Size size = const Size(390, 900)}) async {
      setScreen(tester, size: size);
      final api = FakeTraffic(handle);
      await tester.pumpWidget(host(const UsagePage(), overrides: [
        trafficApiProvider.overrideWithValue(api),
        devicesProvider.overrideWith((_) async => DeviceList([
              AccountDevice.fromJson(const {
                'id': '1',
                'display_name': '我的手机',
                'platform': 'ANDROID',
                'is_current': true
              }),
            ], 3)),
      ]));
      await settle(tester, 300);
      return api;
    }

    Finder total(String n, String unit) => find.byWidgetPredicate(
        (w) => w is RichText && w.text.toPlainText() == '$n $unit');

    testWidgets('换成 30 天之后，7 天迟到的结果和错误都不影响', (tester) async {
      final first = Completer<List<TrafficDay>>();
      final api = await open(
          tester,
          (days) => days == 7
              ? first.future
              : Future.value([day('2026-09-12', 1024 * 1000, 3072 * 1000)]));
      await tester.tap(find.text('30 天'));
      await settle(tester, 300);
      expect(find.text('30 天一共'), findsOneWidget);
      expect(total('3.91', 'MB'), findsOneWidget);
      first.completeError(Exception('old'));
      await settle(tester, 300);
      expect(total('3.91', 'MB'), findsOneWidget);
      expect(api.requests, [7, 30]);
      await closeApp(tester);
    });

    testWidgets('柱子上的数用同一个单位；点一天看那天，再点一次回到合计', (tester) async {
      await open(
          tester,
          (_) async => [
                day('2026-09-11', 200 * _mb, 600 * _mb, devices: const [
                  DeviceTraffic(deviceId: '1', bytes: 300 * _mb),
                  DeviceTraffic(deviceId: '99', bytes: 500 * _mb),
                ]),
                day('2026-09-12', 0, 2 * _gb, devices: const [
                  DeviceTraffic(deviceId: '1', bytes: 2 * _gb)
                ]),
              ],
          size: const Size(360, 900));
      // 800 MB 在「GB」这把尺子上是 0.8，不会写成 800 让人以为比 2 大。
      expect(find.text('0.8'), findsOneWidget);
      expect(find.text('2 GB'), findsOneWidget);
      expect(find.text('已移除的设备'), findsOneWidget);
      await tester.tap(find.text('0.8'));
      await settle(tester, 400);
      expect(find.text('9 月 11 日'), findsOneWidget);
      expect(total('800', 'MB'), findsWidgets);
      expect(find.text('这一天按设备看'), findsOneWidget);
      await tester.tap(find.text('0.8'));
      await settle(tester, 400);
      expect(find.text('7 天一共'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await closeApp(tester);
    });

    for (final zero in [false, true]) {
      testWidgets(zero ? '全是 0 的记录：说没有用过' : '没有记录：说没有用过', (tester) async {
        await open(tester, (_) async => zero ? [day('2026-09-12', 0, 0)] : []);
        expect(find.text('这段时间没有用过'), findsOneWidget);
        expect(find.text('按设备看'), findsNothing);
        await closeApp(tester);
      });
    }

    testWidgets('失败可以重试，用的还是当前选的天数', (tester) async {
      var fail = true;
      final api = await open(tester, (_) async {
        if (fail) throw Exception('offline');
        return [day('2026-09-12', 100, 200)];
      });
      expect(find.text('用量没有加载出来'), findsOneWidget);
      fail = false;
      await tester.tap(find.text('重试'));
      await settle(tester, 300);
      expect(total('300', 'B'), findsWidgets);
      expect(api.requests, [7, 7]);
      await closeApp(tester);
    });

    test('同一台设备跨天合并，移除的设备也留着；格式不对就拒绝', () {
      final usage = aggregateDeviceTraffic([
        day('2026-09-11', 0, 0,
            devices: const [DeviceTraffic(deviceId: '9', bytes: 100)]),
        day('2026-09-12', 0, 0,
            devices: const [DeviceTraffic(deviceId: '9', bytes: 200)]),
      ]);
      expect(usage.single.bytes, 300);
      for (final bad in [
        {'date': '2026-02-31', 'up_bytes': 0, 'down_bytes': 0},
        {'date': '2026-09-12', 'up_bytes': -1, 'down_bytes': 0},
      ]) {
        expect(() => TrafficDay.fromJson(bad), throwsFormatException);
      }
    });
  });
}

class _Orders implements OrdersApi {
  _Orders(this.items);
  final List<OrderView> items;
  @override
  Future<(List<OrderView>, String?)> list({String? cursor}) async =>
      (items, null);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
