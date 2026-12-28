import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:yuhai_vpn/core/network/api_client.dart';
import 'package:yuhai_vpn/core/storage/session_store.dart';
import 'package:yuhai_vpn/features/onboarding/data/auth_api.dart';
import 'package:yuhai_vpn/features/onboarding/presentation/backup_page.dart';
import 'package:yuhai_vpn/features/onboarding/presentation/login_page.dart';
import 'package:yuhai_vpn/features/onboarding/presentation/onboarding_controller.dart';
import 'package:yuhai_vpn/features/onboarding/presentation/register_page.dart';
import 'package:yuhai_vpn/features/onboarding/presentation/reset_password_page.dart';
import 'package:yuhai_vpn/features/onboarding/presentation/restore_page.dart';
import 'package:yuhai_vpn/features/onboarding/presentation/welcome_page.dart';
import 'package:yuhai_vpn/preview/preview_api.dart';
import 'package:yuhai_vpn/ui/ui.dart';

import 'support/harness.dart';

const _address = PreviewApi.address;

class FakeSession extends SessionController {
  final log = <String>[];
  Object? Function(String action, int call)? fail;
  var _n = 0;
  Completer<void>? hold;

  @override
  Future<Session?> build() async => null;

  Future<void> _do(String action) async {
    log.add(action);
    if (hold != null) await hold!.future;
    final e = fail?.call(action.split(' ').first, ++_n);
    if (e != null) throw e;
  }

  @override
  Future<void> registerWithAddress(String address, String password,
          {InviteHint? invite}) =>
      _do('register $address $password');
  @override
  Future<void> loginWithPassword(String address, String password) =>
      _do('login $address $password');
  @override
  Future<void> restore(String secret) => _do('restore $secret');
  @override
  Future<void> replaceDevice(String ticket, String removeId) =>
      _do('replace $ticket $removeId');
  @override
  Future<void> completePasswordReset(String challengeId, String newPassword) =>
      _do('reset $challengeId $newPassword');
}

class FakeAuth implements AuthApi {
  Object? startError;
  final started = <String>[];
  var acks = 0;

  @override
  Future<ResetChallenge> startPasswordReset(String address) async {
    started.add(address);
    if (startError != null) throw startError!;
    return ResetChallenge(
        id: 'c1',
        payTo: _address,
        amount: '1.048213',
        expiresAt: DateTime(2026, 12, 23, 14, 5));
  }

  @override
  Future<void> ackBackup() async => acks++;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

DeviceLimitReached full({bool usable = true}) => DeviceLimitReached(
        ticket: usable ? 't1' : '',
        limit: 3,
        devices: [
          {'id': 7, 'display_name': '小米 15 Pro', 'platform': 'ANDROID', 'last_seen_at': '2026-01-02T00:00:00Z'},
          {'id': 8, 'display_name': 'WINDOWS', 'platform': 'WINDOWS'},
        ]);

void main() {
  late FakeSession session;
  late FakeAuth auth;

  Future<void> open(WidgetTester tester, Widget page,
      {Object? Function(String, int)? fail, Size size = const Size(390, 844)}) async {
    setScreen(tester, size: size);
    session = FakeSession()..fail = fail;
    auth = FakeAuth();
    await tester.pumpWidget(host(page, overrides: [
      sessionProvider.overrideWith(() => session),
      authApiProvider.overrideWithValue(auth),
      inviteHintProvider.overrideWith((_) async => null),
    ]));
    await settle(tester, 300);
  }

  Finder field(String label) => find.descendant(
      of: find.byWidgetPredicate((w) => w is YhField && w.label == label),
      matching: find.byType(EditableText));
  const wallet = 'USDT 地址（TRC20）';

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).last);
    await settle(tester, 500);
  }

  testWidgets('欢迎页：主口号、试用说明和三个入口', (tester) async {
    await open(tester, const WelcomePage());
    expect(find.textContaining('为宇海社区而生的VPN'), findsOneWidget);
    expect(find.textContaining('您的安全宇海守护'), findsOneWidget);
    await tap(tester, '注册，先免费试用');
    expect(find.text('到了 /welcome/register'), findsOneWidget);
    await closeApp(tester);
  });

  group('注册', () {
    testWidgets('填错时说清哪里错，不发请求', (tester) async {
      await open(tester, const RegisterPage());
      await tap(tester, '注册并登录');
      expect(find.text('请填写你的 USDT（TRC20）地址'), findsOneWidget);
      expect(find.text('密码至少 8 位'), findsOneWidget);
      await tester.enterText(field(wallet), '0x1234567890');
      await tester.enterText(field('设置密码'), 'abcdefgh');
      await tap(tester, '注册并登录');
      expect(find.textContaining('以太坊格式'), findsOneWidget);
      expect(find.text('密码需要同时包含字母和数字'), findsOneWidget);
      await tester.enterText(field(wallet), _address);
      await tester.enterText(field('设置密码'), 'abcd1234');
      await tester.enterText(field('再输一次'), 'abcd1235');
      await tap(tester, '注册并登录');
      expect(find.text('两次输入的密码不一样'), findsOneWidget);
      expect(session.log, isEmpty);
      await closeApp(tester);
    });

    testWidgets('成功后去首页；处理中连点只提交一次', (tester) async {
      await open(tester, const RegisterPage());
      session.hold = Completer<void>();
      await tester.enterText(field(wallet), ' $_address ');
      await tester.enterText(field('设置密码'), 'abcd1234');
      await tester.enterText(field('再输一次'), 'abcd1234');
      await tap(tester, '注册并登录');
      await tester.tap(find.text('注册并登录'), warnIfMissed: false);
      await settle(tester, 200);
      expect(session.log, ['register $_address abcd1234']);
      session.hold!.complete();
      await settle(tester, 500);
      expect(find.text('到了 /home'), findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('地址注册过：按钮变成去登录，地址带过去', (tester) async {
      await open(tester, const RegisterPage(),
          fail: (_, __) => ApiException(40909, ''));
      await tester.enterText(field(wallet), _address);
      await tester.enterText(field('设置密码'), 'abcd1234');
      await tester.enterText(field('再输一次'), 'abcd1234');
      await tap(tester, '注册并登录');
      expect(find.text('这个地址已经注册过了，直接登录就行。'), findsOneWidget);
      await tester.tap(find.widgetWithText(YhButton, '去登录'));
      await settle(tester, 500);
      expect(find.text('到了 /welcome/login'), findsOneWidget);
      await closeApp(tester);
    });
  });

  group('登录', () {
    Future<void> login(WidgetTester tester) async {
      await tester.enterText(field(wallet), _address);
      await tester.enterText(field('密码'), 'abcd1234');
      await tap(tester, '登录');
    }

    for (final (code, text) in const [
      (40113, '地址或密码不对。'),
      (42901, '试的次数太多了，请过一会儿再来。'),
      (40305, '这个账户停用了，请联系客服。'),
    ]) {
      testWidgets('$code：$text', (tester) async {
        await open(tester, const LoginPage(),
            fail: (_, __) => ApiException(code, '原始提示'));
        await login(tester);
        expect(find.text(text), findsOneWidget);
        await closeApp(tester);
      });
    }

    testWidgets('断网时说网络的事，不说密码错', (tester) async {
      await open(tester, const LoginPage(),
          fail: (_, __) => TimeoutException('x'));
      await login(tester);
      expect(find.text('网络不可用，请稍后再试'), findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('设备满了：选一台移除就能登录；关掉表示这次不登录', (tester) async {
      await open(tester, const LoginPage(),
          fail: (a, _) => a == 'login' ? full() : null);
      await login(tester);
      expect(find.text('3 台设备都用满了'), findsOneWidget);
      expect(find.text('Windows 电脑'), findsOneWidget);
      expect(find.text('还没有用过'), findsOneWidget);
      await tap(tester, '先不登录');
      expect(find.textContaining('设备数量已达上限'), findsOneWidget);
      expect(session.log, hasLength(1));
      await tap(tester, '登录');
      await tap(tester, '小米 15 Pro');
      expect(session.log.last, 'replace t1 7');
      expect(find.text('到了 /home'), findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('设备满了但服务端没给列表：只说明，不弹空面板', (tester) async {
      await open(tester, const LoginPage(),
          fail: (_, __) => full(usable: false));
      await login(tester);
      expect(find.textContaining('设备数量已达上限'), findsOneWidget);
      expect(find.text('先不登录'), findsNothing);
      await closeApp(tester);
    });

    testWidgets('从注册页带来的地址已经填好，并打了勾', (tester) async {
      await open(tester, const LoginPage(initialAddress: _address));
      expect(find.text(_address), findsOneWidget);
      expect(find.byIcon(YhIcons.checkCircleFill), findsOneWidget);
      await closeApp(tester);
    });
  });

  group('用密钥恢复', () {
    testWidgets('空着不能点；成功去首页', (tester) async {
      await open(tester, const RestorePage());
      await tap(tester, '恢复账户');
      expect(session.log, isEmpty);
      await tester.enterText(field('账户密钥'), 'YH-AAAA');
      await settle(tester, 100);
      await tap(tester, '恢复账户');
      expect(session.log, ['restore YH-AAAA']);
      expect(find.text('到了 /home'), findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('设备满了同样可以选一台移除', (tester) async {
      await open(tester, const RestorePage(),
          fail: (a, _) => a == 'restore' ? full() : null);
      await tester.enterText(field('账户密钥'), 'YH-AAAA');
      await settle(tester, 100);
      await tap(tester, '恢复账户');
      await tap(tester, 'Windows 电脑');
      expect(session.log.last, 'replace t1 8');
      await closeApp(tester);
    });

    testWidgets('试太多次有说明', (tester) async {
      await open(tester, const RestorePage(),
          fail: (_, __) => ApiException(42902, ''));
      await tester.enterText(field('账户密钥'), 'YH-AAAA');
      await settle(tester, 100);
      await tap(tester, '恢复账户');
      expect(find.text('试的次数太多了，请过一会儿再来'), findsOneWidget);
      await closeApp(tester);
    });
  });

  group('找回密码', () {
    Future<void> toTransfer(WidgetTester tester) async {
      await tap(tester, '下一步');
      expect(find.text('1.048213'), findsOneWidget);
    }

    testWidgets('转账说明完整：数量、地址、期限、只转 TRX', (tester) async {
      await open(tester, const ResetPasswordPage(initialAddress: _address));
      await toTransfer(tester);
      expect(auth.started, [_address]);
      expect(find.textContaining('14:05 之前有效'), findsOneWidget);
      expect(find.text('只转 TRX，不要转 USDT。'), findsOneWidget);
      expect(find.textContaining(_address.substring(0, 17)), findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('还没查到就每 6 秒自动再查；查到了直接登录', (tester) async {
      await open(tester, const ResetPasswordPage(initialAddress: _address),
          fail: (_, n) => n < 3 ? ApiException(40910, '') : null);
      await toTransfer(tester);
      await tester.enterText(field('新密码'), 'abcd1234');
      await tester.enterText(field('再输一次'), 'abcd1234');
      await tap(tester, '转好了，换新密码');
      expect(find.textContaining('还没查到，一般要 1 分钟左右'), findsOneWidget);
      expect(session.log, hasLength(1));
      await tester.pump(const Duration(seconds: 6));
      await settle(tester, 100);
      expect(session.log, hasLength(2));
      await tester.pump(const Duration(seconds: 6));
      await settle(tester, 500);
      expect(session.log, hasLength(3));
      expect(find.text('到了 /home'), findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('点「先不等了」之后不再查', (tester) async {
      await open(tester, const ResetPasswordPage(initialAddress: _address),
          fail: (_, __) => ApiException(40910, ''));
      await toTransfer(tester);
      await tester.enterText(field('新密码'), 'abcd1234');
      await tester.enterText(field('再输一次'), 'abcd1234');
      await tap(tester, '转好了，换新密码');
      await tap(tester, '先不等了');
      final n = session.log.length;
      await tester.pump(const Duration(seconds: 30));
      expect(session.log, hasLength(n));
      expect(find.text('转好了，换新密码'), findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('等的过程中离开这一页，不再查也不报错', (tester) async {
      await open(tester, const ResetPasswordPage(initialAddress: _address),
          fail: (_, __) => ApiException(40910, ''));
      await toTransfer(tester);
      await tester.enterText(field('新密码'), 'abcd1234');
      await tester.enterText(field('再输一次'), 'abcd1234');
      await tap(tester, '转好了，换新密码');
      await closeApp(tester);
      final n = session.log.length;
      await tester.pump(const Duration(seconds: 30));
      expect(session.log, hasLength(n));
    });

    testWidgets('地址没注册、没开放、次数太多都有说明', (tester) async {
      for (final (code, text) in const [
        (40401, '这个地址还没有注册过。'),
        (42901, '找回的次数太多了，请过一会儿再来。'),
        (50303, '找回密码暂时没有开放，请联系客服。'),
      ]) {
        await open(tester, const ResetPasswordPage(initialAddress: _address));
        auth.startError = ApiException(code, '');
        await tap(tester, '下一步');
        expect(find.text(text), findsOneWidget);
        await closeApp(tester);
      }
    });
  });

  testWidgets('保存密钥：没勾选不能走，勾了才放行', (tester) async {
    await open(
        tester,
        const BackupPage(
            args: BackupArgs(accountNo: '8302571644', accountSecret: 'YH-TEST')),
        size: const Size(390, 1000));
    expect(find.text('8302 5716 44'), findsOneWidget);
    expect(find.text('YH-TEST'), findsOneWidget);
    await tap(tester, '进入宇海VPN');
    expect(auth.acks, 0);
    await tap(tester, '我已经保存好了，知道丢了就找不回来');
    await tap(tester, '进入宇海VPN');
    expect(auth.acks, 1);
    expect(find.text('到了 /home'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('小屏幕弹出键盘时，主按钮跟着内容滚，输入框不被挡住', (tester) async {
    await open(tester, const LoginPage(), size: const Size(320, 568));
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    addTearDown(tester.view.resetViewInsets);
    await settle(tester, 300);
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.widgetWithText(YhButton, '登录'));
    await settle(tester, 200);
    expect(
        tester.getRect(find.widgetWithText(YhButton, '登录')).bottom,
        lessThanOrEqualTo(568 - 260));
    await closeApp(tester);
  });
}
