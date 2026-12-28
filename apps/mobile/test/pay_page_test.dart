import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuhai_vpn/features/payment/data/orders_api.dart';
import 'package:yuhai_vpn/features/payment/presentation/pay_page.dart';
import 'package:yuhai_vpn/preview/preview_api.dart';
import 'package:yuhai_vpn/ui/kit/qr.dart';

import 'support/harness.dart';

const _address = PreviewApi.address;

class FakeOrders implements OrdersApi {
  FakeOrders(this.respond);
  Map<String, dynamic>? Function(int call) respond;
  final etags = <String?>[];
  final cancels = <String>[];
  Object? cancelError;
  Completer<void>? hold;

  @override
  Ref get ref => throw UnimplementedError();

  @override
  Future<(OrderView?, String?)> poll(String orderNo, {String? etag}) async {
    etags.add(etag);
    final n = etags.length;
    if (hold != null) await hold!.future;
    final j = respond(n);
    if (j == null) throw Exception('offline');
    return (j.isEmpty ? null : OrderView.fromJson(j), 'tag-$n');
  }

  @override
  Future<OrderView> cancel(String orderNo) async {
    cancels.add(orderNo);
    if (cancelError != null) throw cancelError!;
    return OrderView.fromJson(order(status: 'CANCELLED'));
  }

  @override
  Future<(List<OrderView>, String?)> list({String? cursor}) async =>
      (<OrderView>[], null);
}

Map<String, dynamic> order({
  String status = 'PENDING',
  String? hint,
  String amount = '50.030000',
  Object? proof,
  String? address = _address,
  Duration left = const Duration(minutes: 14, seconds: 30),
  Duration skew = Duration.zero,
}) {
  final server = DateTime.now().toUtc().add(skew);
  return {
    'order_no': 'YH-1',
    'order_type': 'PLAN',
    'status': status,
    'status_hint': hint,
    'pay_method': 'USDT_TRC20',
    'plan_name': '年卡',
    'base_amount': '50.000000',
    'pay_amount': amount,
    'network': 'TRON',
    'receive_address': address,
    'address_proof': proof,
    'expires_at': server.add(left).toIso8601String(),
    'created_at': server.toIso8601String(),
    'server_time': server.toIso8601String(),
  };
}

void main() {
  late DemoFundKey key;
  setUpAll(() async => key = await DemoFundKey.create());

  Future<FakeOrders> open(
    WidgetTester tester,
    Map<String, dynamic>? Function(int) respond, {
    Map<String, String>? keys,
    Map<String, dynamic>? initial,
  }) async {
    setScreen(tester, size: const Size(390, 1100));
    final api = FakeOrders(respond);
    await tester.pumpWidget(host(
      PayPage(orderNo: 'YH-1', initial: initial),
      overrides: [
        ordersApiProvider.overrideWithValue(api),
        fundKeysProvider.overrideWithValue(
            keys ?? {DemoFundKey.id: key.publicKey, 'old': ''}),
      ],
    ));
    // 验签是真的异步计算，分好几步，每一步都要让真实时间走一走。
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    return api;
  }

  Future<Map<String, dynamic>> proof(WidgetTester tester,
          {bool broken = false}) async =>
      (await tester
          .runAsync(() => key.proof('TRON', _address, broken: broken)))!;

  Finder address() => find.textContaining(_address.substring(0, 17));

  testWidgets('地址签名对得上：显示地址、二维码和「已核验」，二维码里只有地址',
      (tester) async {
    final p = await proof(tester);
    await open(tester, (_) => order(proof: p));
    expect(find.text('地址已核验'), findsOneWidget);
    expect(address(), findsOneWidget);
    final qr = tester.widget<YhQr>(find.byType(YhQr));
    expect(qr.data, _address);
    expect(find.textContaining('只能走 TRON（TRC20）网络'), findsOneWidget);
    expect(find.textContaining('没有附带签名'), findsNothing);
    await closeApp(tester);
  });

  testWidgets('签名对不上：地址、二维码、数量一个都不显示，也不说在等转账', (tester) async {
    final p = await proof(tester, broken: true);
    await open(tester, (_) => order(proof: p));
    expect(find.text('先不要转账'), findsOneWidget);
    expect(address(), findsNothing);
    expect(find.byType(YhQr), findsNothing);
    expect(find.textContaining('正在等你转账'), findsNothing);
    expect(find.text('复制'), findsNothing);
    await closeApp(tester);
  });

  testWidgets('签名用的钥匙不认识：同样不显示地址', (tester) async {
    final p = await proof(tester);
    await open(tester, (_) => order(proof: p), keys: {'other': key.publicKey});
    expect(find.text('先不要转账'), findsOneWidget);
    expect(address(), findsNothing);
    await closeApp(tester);
  });

  testWidgets('没带签名：照常显示，但提醒去官方渠道核对', (tester) async {
    await open(tester, (_) => order());
    expect(address(), findsOneWidget);
    expect(find.text('地址已核验'), findsNothing);
    expect(find.textContaining('这个地址没有附带签名'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('没带签名、包里也没有公钥：不乱提醒', (tester) async {
    await open(tester, (_) => order(), keys: {'a': ''});
    expect(address(), findsOneWidget);
    expect(find.textContaining('没有附带签名'), findsNothing);
    await closeApp(tester);
  });

  testWidgets('服务端没给地址：不显示空白，直接说先别转', (tester) async {
    await open(tester, (_) => order(address: null));
    expect(find.text('先不要转账'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('数量显示全部小数，复制的也是同一个数', (tester) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    await open(tester, (_) => order(amount: '16.012000'));
    expect(
        find.byWidgetPredicate((w) =>
            w is RichText && w.text.toPlainText().startsWith('16.012')),
        findsOneWidget);
    await tester.tap(find.text('复制'));
    await settle(tester, 200);
    await tester.tap(address());
    await settle(tester, 200);
    expect(copied, ['16.012', _address]);
    await closeApp(tester);
  });

  testWidgets('到时间了服务端还没改状态：也马上收起地址', (tester) async {
    await open(tester, (_) => order(left: const Duration(seconds: 2)));
    expect(address(), findsOneWidget);
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 2100)));
    await tester.pump(const Duration(seconds: 1));
    await settle(tester, 200);
    expect(address(), findsNothing);
    expect(find.text('订单过期了，先别转'), findsOneWidget);
    expect(find.text('重新选套餐'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('倒计时按服务器时间算，手机时间不准也没关系', (tester) async {
    await open(
        tester,
        (_) => order(
            left: const Duration(minutes: 9, seconds: 50),
            skew: const Duration(hours: 5)));
    expect(find.textContaining(RegExp(r'^09:4\d$')), findsOneWidget);
    await closeApp(tester);
  });

  for (final (status, hint, title) in const [
    ('CONFIRMING', null, '看到你的转账了'),
    ('PAID', null, '付款确认了'),
    ('EXPIRED', null, '订单过期了，先别转'),
    ('CANCELLED', null, '订单取消了'),
    ('PENDING', 'EXCEPTION_REVIEW', '收到一笔数量对不上的转账'),
  ]) {
    testWidgets('$status ${hint ?? ''}：不再显示地址，也不能取消', (tester) async {
      await open(tester, (_) => order(status: status, hint: hint));
      expect(find.text(title), findsOneWidget);
      expect(address(), findsNothing);
      expect(find.byType(YhQr), findsNothing);
      expect(find.text('取消订单'), findsNothing);
      await closeApp(tester);
    });
  }

  testWidgets('每 3 秒查一次，带上次的标记；上一次没回来就不再发', (tester) async {
    final api = await open(tester, (n) => n == 1 ? order() : {});
    final before = api.etags.length;
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(api.etags.length, before + 1);
    expect(api.etags.last, 'tag-$before');
    api.hold = Completer<void>();
    await tester.pump(const Duration(seconds: 3));
    final stuck = api.etags.length;
    await tester.pump(const Duration(seconds: 12));
    expect(api.etags.length, stuck);
    api.hold!.complete();
    api.hold = null;
    await closeApp(tester);
  });

  testWidgets('有了结果就停止查询', (tester) async {
    final api = await open(tester, (_) => order(status: 'EXPIRED'));
    final n = api.etags.length;
    await tester.pump(const Duration(seconds: 30));
    expect(api.etags.length, n);
    await closeApp(tester);
  });

  testWidgets('第一次就加载失败：给重试；已经有订单时断网不打扰', (tester) async {
    final api = await open(tester, (n) => null);
    expect(find.text('订单没有加载出来'), findsOneWidget);
    api.respond = (_) => order();
    await tester.tap(find.text('重试'));
    await settle(tester, 300);
    expect(address(), findsOneWidget);
    api.respond = (_) => null;
    await tester.pump(const Duration(seconds: 3));
    await settle(tester, 200);
    expect(address(), findsOneWidget);
    expect(find.text('订单没有加载出来'), findsNothing);
    await closeApp(tester);
  });

  testWidgets('开通之后去结果页', (tester) async {
    await open(tester, (n) => order(status: n == 1 ? 'PENDING' : 'COMPLETED'));
    await tester.pump(const Duration(seconds: 3));
    await settle(tester, 300);
    expect(find.text('到了 /orders/YH-1/result'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('取消要先确认；说清楚转过账就别取消', (tester) async {
    final api = await open(tester, (_) => order());
    await tester.tap(find.text('取消订单'));
    await settle(tester, 400);
    expect(find.textContaining('如果已经转了账，就不要取消'), findsOneWidget);
    await tester.tap(find.text('先不取消'));
    await settle(tester, 400);
    expect(api.cancels, isEmpty);
    await tester.tap(find.text('取消订单'));
    await settle(tester, 400);
    await tester.tap(find.text('取消订单').last);
    await settle(tester, 400);
    expect(api.cancels, ['YH-1']);
    await closeApp(tester);
  });

  testWidgets('取消失败：留在原地，地址还在', (tester) async {
    final api = await open(tester, (_) => order());
    api.cancelError = Exception('offline');
    await tester.tap(find.text('取消订单'));
    await settle(tester, 400);
    await tester.tap(find.text('取消订单').last);
    await settle(tester, 400);
    expect(find.text('没有取消成功，请再试一次'), findsOneWidget);
    expect(address(), findsOneWidget);
    await closeApp(tester);
  });
}
