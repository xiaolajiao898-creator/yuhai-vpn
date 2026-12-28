import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuhai_vpn/app/routes.dart';
import 'package:yuhai_vpn/core/network/api_client.dart';
import 'package:yuhai_vpn/features/invite/data/invite_api.dart';
import 'package:yuhai_vpn/features/invite/presentation/invite_clipboard.dart';
import 'package:yuhai_vpn/features/invite/presentation/invite_page.dart';
import 'package:yuhai_vpn/features/invite/presentation/reward_format.dart';
import 'package:yuhai_vpn/features/invite/presentation/rewards_page.dart';
import 'package:yuhai_vpn/ui/ui.dart' show YhButton;

import 'support/harness.dart';

class BindCall {
  const BindCall(this.code, this.method, this.key);
  final String code, method, key;
}

class BindingApi implements InviteApi {
  String status = 'AVAILABLE';
  String? url;
  bool rewardsEnabled = false, failSummary = false;
  int summaries = 0;
  final calls = <BindCall>[];
  Future<InviteBindResult> Function(BindCall)? respond;
  Future<(List<InviteReward>, String?)> Function(String?)? rewardResponse;

  @override
  Ref get ref => throw UnimplementedError();

  @override
  Future<InviteInfo> info() async {
    summaries++;
    if (failSummary) throw Exception('offline');
    return InviteInfo.fromJson({
      'invite_code': 'ABCD23',
      'invite_url': url,
      'rules': '以实际发放记录为准',
      'binding_enabled': true,
      'rewards_enabled': rewardsEnabled,
      'can_bind': status == 'AVAILABLE',
      'bind_status': status,
      'bind_deadline': '2028-09-12T00:00:00Z',
      'stats': {
        'invited': 4,
        'paid': 2,
        'rewards_pending': 3,
        'rewards_released': 1
      },
    });
  }

  @override
  Future<InviteBindResult> bind(
      {required String code,
      required String method,
      required String idempotencyKey}) async {
    final call = BindCall(code, method, idempotencyKey);
    calls.add(call);
    if (respond != null) return respond!(call);
    status = 'BOUND';
    return InviteBindResult.fromJson(
        {'bound': true, 'reward_description': '已绑定，等待满足活动规则。'});
  }

  @override
  Future<(List<InviteReward>, String?)> rewards({String? cursor}) async =>
      rewardResponse == null
          ? (<InviteReward>[], null)
          : rewardResponse!(cursor);
}

class FakeClipboard extends InviteClipboard {
  int reads = 0;
  final copied = <String>[];
  Future<String?> Function()? read;
  @override
  Future<String?> readText() async {
    reads++;
    return read == null ? '宇海邀请码 BCD234' : read!();
  }

  @override
  Future<void> writeText(String value) async => copied.add(value);
}

InviteReward reward(String id, String kind, String status,
        {int? days, int? bytes, String? amount}) =>
    InviteReward.fromJson({
      'id': id,
      'kind': kind,
      'status': status,
      'days': days,
      'bytes': bytes,
      'amount': amount,
      'created_at': '2026-09-12T00:00:00Z',
      'release_at': '2026-09-15T00:00:00Z',
    });

void main() {
  Future<void> open(WidgetTester tester, BindingApi api,
      {Widget page = const InvitePage(), FakeClipboard? clipboard}) async {
    setScreen(tester, size: const Size(390, 1100));
    await tester.pumpWidget(host(page, overrides: [
      inviteApiProvider.overrideWithValue(api),
      inviteClipboardProvider.overrideWithValue(clipboard ?? FakeClipboard()),
      inviteNowProvider.overrideWithValue(() => DateTime.utc(2026, 9, 12)),
    ]));
    await settle(tester, 300);
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).last);
    await settle(tester, 500);
  }

  Future<void> openSheet(WidgetTester tester) => tap(tester, '填好友的邀请码');

  Finder input() => find.descendant(
      of: find.byKey(const ValueKey('invite-bind-code')),
      matching: find.byType(EditableText));

  String typed(WidgetTester tester) =>
      tester.widget<EditableText>(input()).controller.text;

  Future<void> submit(WidgetTester tester, String code) async {
    await tester.enterText(input(), code);
    await settle(tester, 100);
    await tap(tester, '下一步');
  }

  testWidgets('有链接就发链接，没有就发邀请码；数字照服务端给的写', (tester) async {
    final board = FakeClipboard();
    await open(tester, BindingApi()..url = 'https://example.com/i',
        clipboard: board);
    expect(find.text('ABCD23'), findsOneWidget);
    await tap(tester, '复制邀请链接');
    await tap(tester, '复制');
    expect(board.copied, ['https://example.com/i', 'ABCD23']);
    expect(find.text('3 笔处理中'), findsOneWidget);
    await closeApp(tester);

    await open(tester, BindingApi(), clipboard: board);
    expect(find.text('复制邀请链接'), findsNothing);
    await tap(tester, '复制邀请信息');
    expect(board.copied.last, '宇海VPN邀请码 ABCD23');
    await closeApp(tester);
  });

  testWidgets('奖励没开放：照样能绑，但说清楚现在不发奖励', (tester) async {
    final api = BindingApi();
    await open(tester, api);
    expect(find.text('奖励还没开放，现在只记下邀请关系'), findsOneWidget);
    await openSheet(tester);
    await submit(tester, 'ABC234');
    expect(find.textContaining('奖励还没开放，现在只记下邀请关系。'), findsOneWidget);
    expect(api.calls, isEmpty);
    await tap(tester, '确定绑定');
    expect(api.calls.single.code, 'ABC234');
    expect(find.text('绑好了'), findsOneWidget);
    await closeApp(tester);
  });

  for (final (status, title) in const [
    ('DISABLED', '还没开放'),
    ('EXPIRED', '过了期限'),
    ('BOUND', '已经绑定过了'),
    ('PAID', '不能补填了'),
    ('BLOCKED', '暂时不能填'),
  ]) {
    testWidgets('$status：不给输入框，说明为什么', (tester) async {
      final api = BindingApi()..status = status;
      await open(tester, api);
      await openSheet(tester);
      expect(find.text(title), findsWidgets);
      expect(input(), findsNothing);
      expect(api.calls, isEmpty);
      await closeApp(tester);
    });
  }

  testWidgets('点了「粘贴」才读剪贴板；绑定前必须再确认一次', (tester) async {
    final api = BindingApi();
    final board = FakeClipboard();
    await open(tester, api, clipboard: board);
    await openSheet(tester);
    expect(board.reads, 0);
    await tap(tester, '粘贴');
    expect(board.reads, 1);
    expect(typed(tester), 'BCD234');
    await tap(tester, '下一步');
    await tap(tester, '再检查一下');
    expect(api.calls, isEmpty);
    await tap(tester, '下一步');
    await tap(tester, '确定绑定');
    expect(api.calls.single.method, 'CLIPBOARD');
    expect(api.calls.single.code, 'BCD234');
    expect(api.summaries, 2);
    await closeApp(tester);
  });

  testWidgets('剪贴板慢了，不会盖掉手动输入的内容', (tester) async {
    final api = BindingApi();
    final board = FakeClipboard();
    final late = Completer<String?>();
    board.read = () => late.future;
    await open(tester, api, clipboard: board);
    await openSheet(tester);
    await tester.tap(find.text('粘贴'));
    await tester.pump();
    await tester.enterText(input(), 'CDE234');
    late.complete('YHINVITE:BCD234');
    await settle(tester, 300);
    expect(typed(tester), 'CDE234');
    await tap(tester, '下一步');
    await tap(tester, '确定绑定');
    expect(api.calls.single.method, 'MANUAL');
    await closeApp(tester);
  });

  testWidgets('没确认绑上时重试用同一个编号，换了码才换编号', (tester) async {
    final api = BindingApi();
    api.respond = (_) async {
      if (api.calls.length <= 2) throw Exception('uncertain');
      api.status = 'BOUND';
      return InviteBindResult.fromJson({'bound': true});
    };
    await open(tester, api);
    await openSheet(tester);
    await submit(tester, 'BCD234');
    await tap(tester, '确定绑定');
    expect(find.text('还没有确认绑上，请检查网络再试'), findsOneWidget);
    await tap(tester, '下一步');
    await tap(tester, '确定绑定');
    await submit(tester, 'CDE234');
    await tap(tester, '确定绑定');
    expect(api.calls.map((c) => c.code), ['BCD234', 'BCD234', 'CDE234']);
    expect(api.calls[0].key, api.calls[1].key);
    expect(api.calls[0].key, isNot(api.calls[2].key));
    await closeApp(tester);
  });

  for (final (code, text) in const [
    (40402, '没有这个邀请码，请核对后再填'),
    (40903, '这个账户已经填过邀请码了'),
    (40904, '过了期限，或者已经付过款，不能再填'),
    (42201, '不能填自己的邀请码'),
    (40304, '现在不能填，请稍后再看'),
    (42901, '试得太快了，请过一会儿再来'),
  ]) {
    testWidgets('$code：$text', (tester) async {
      final api = BindingApi()
        ..respond = (_) => Future.error(ApiException(code, '原始提示'));
      await open(tester, api);
      await openSheet(tester);
      await submit(tester, 'BCD234');
      await tap(tester, '确定绑定');
      expect(find.text(text), findsOneWidget);
      await closeApp(tester);
    });
  }

  testWidgets('提交中不能连点；绑好之后刷新失败，仍然说绑好了', (tester) async {
    final api = BindingApi();
    final hold = Completer<InviteBindResult>();
    api.respond = (_) => hold.future;
    await open(tester, api);
    await openSheet(tester);
    await submit(tester, 'BCD234');
    await tap(tester, '确定绑定');
    await tester.tap(find.widgetWithText(YhButton, '确定绑定'),
        warnIfMissed: false);
    await settle(tester, 100);
    expect(api.calls, hasLength(1));
    api.failSummary = true;
    hold.complete(InviteBindResult.fromJson({'bound': true}));
    await settle(tester, 400);
    expect(find.text('绑好了'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('格式不对、填自己的码，都到不了确认那一步', (tester) async {
    final api = BindingApi();
    await open(tester, api);
    await openSheet(tester);
    await submit(tester, 'A0CD23');
    expect(find.text('邀请码是 6 位，不含 0、1、I、L、O'), findsOneWidget);
    await submit(tester, 'ABCD23');
    expect(find.text('不能填自己的邀请码'), findsOneWidget);
    expect(find.text('确定绑定'), findsNothing);
    expect(api.calls, isEmpty);
    await closeApp(tester);
  });

  group('奖励记录', () {
    testWidgets('没有就说没有，不写 0 USDT', (tester) async {
      await open(tester, BindingApi(), page: const RewardsPage());
      expect(find.text('还没有奖励'), findsOneWidget);
      expect(find.textContaining('USDT'), findsNothing);
      await closeApp(tester);
    });

    testWidgets('活动信息读不到，也能看以前的奖励', (tester) async {
      final api = BindingApi()
        ..failSummary = true
        ..rewardResponse =
            (_) async => ([reward('h', 'DAYS', 'RELEASED', days: 7)], null);
      await open(tester, api, page: const RewardsPage());
      expect(find.text('7 天'), findsOneWidget);
      expect(find.text('已发放'), findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('下一页去重；审核中的不写成已发放', (tester) async {
      final cursors = <String?>[];
      final api = BindingApi()
        ..rewardResponse = (c) async {
          cursors.add(c);
          return c == null
              ? ([reward('2', 'DAYS', 'REVIEW', days: 7)], 'p2')
              : (
                  [
                    reward('2', 'DAYS', 'REVIEW', days: 7),
                    reward('1', 'DAYS', 'RELEASED', days: 3)
                  ],
                  null
                );
        };
      await open(tester, api, page: const RewardsPage());
      expect(find.text('已发放'), findsNothing);
      await tap(tester, '加载更多');
      expect(find.text('审核中'), findsOneWidget);
      expect(find.text('已发放'), findsOneWidget);
      expect(cursors, [null, 'p2']);
      await closeApp(tester);
    });

    test('状态和数值：冻结中的不冒充到账', () {
      final pending = reward('1', 'DAYS', 'PENDING', days: 7);
      expect(inviteRewardStatus(pending, DateTime.utc(2026, 9, 12)), '冻结中');
      expect(inviteRewardStatus(pending, DateTime.utc(2026, 9, 16)), '待发放');
      expect(inviteRewardValue(pending), '7 天');
      expect(
          inviteRewardValue(
              reward('2', 'TRAFFIC', 'RELEASED', bytes: 5368709120)),
          '5 GB');
      expect(
          inviteRewardValue(
              reward('3', 'BALANCE', 'RELEASED', amount: '1200.500000')),
          '1200.5 USDT');
    });
  });

  test('邀请码只认 6 位指定字符和固定的分享写法', () {
    expect(parseInviteCode(' abcd23 '), 'ABCD23');
    expect(parseInviteCode('宇海邀请码 BCD234'), 'BCD234');
    expect(parseInviteCode('宇海VPN邀请码 BCD234'), 'BCD234');
    expect(parseInviteCode('YHINVITE:BCD234'), 'BCD234');
    for (final bad in [
      'A0CD23',
      'A1CD23',
      'AICD23',
      'ALCD23',
      'AOCD23',
      'hello BCD234',
      'BCD234abc',
      '123456'
    ]) {
      expect(parseInviteCode(bad), isNull, reason: bad);
    }
  });

  test('奖励开关默认关，不影响能不能绑', () {
    final info = InviteInfo.fromJson({
      'invite_code': 'ABCD23',
      'invite_url': null,
      'rules': '',
      'stats': <String, int>{},
      'binding_enabled': true,
      'can_bind': true,
      'bind_status': 'AVAILABLE',
    });
    expect(info.rewardsEnabled, isFalse);
    expect(info.acceptsBinding, isTrue);
  });

  testWidgets('奖励记录的入口', (tester) async {
    await open(tester, BindingApi());
    await tap(tester, '奖励记录');
    expect(find.text('到了 ${Routes.rewards}'), findsOneWidget);
    await closeApp(tester);
  });
}
