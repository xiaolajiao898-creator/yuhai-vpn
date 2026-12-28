import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuhai_vpn/app/routes.dart';
import 'package:yuhai_vpn/core/support_config.dart';
import 'package:yuhai_vpn/core/support_link.dart';
import 'package:yuhai_vpn/features/onboarding/presentation/auth_frame.dart';
import 'package:yuhai_vpn/ui/ui.dart';

import 'support/harness.dart';

const _channel = MethodChannel('yuhai/vpn');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final board = <String>[];

  setUp(() {
    board.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        board.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      ..setMockMethodCallHandler(SystemChannels.platform, null)
      ..setMockMethodCallHandler(_channel, null);
  });

  test('客服链接是我们自己的 Telegram，格式合法', () {
    expect(kSupportAvailable, isTrue);
    expect(kSupportUrl, 'https://t.me/$kSupportUser');
    expect(kSupportUser, isNotEmpty);
  });

  test('安卓上直接唤起 Telegram：只把用户名交给系统', () async {
    if (kIsWeb) return;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final calls = <MethodCall>[];
    var answer = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      return answer;
    });
    expect(await openSupport(), isTrue);
    expect(calls.single.method, 'openTelegram');
    expect(calls.single.arguments, {'user': kSupportUser});
    answer = false;
    expect(await openSupport(), isFalse);
  });

  testWidgets('「我的」里能找到客服，并写出账号', (tester) async {
    final c = await pumpApp(tester);
    await openPage(tester, c, Routes.me);
    await tester.scrollUntilVisible(find.text('联系客服'), 200,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('联系客服'));
    await settle(tester);
    expect(find.text(kSupportUrl), findsOneWidget);
    expect(find.textContaining('说一下你的账号'), findsOneWidget);
    expect(find.textContaining('不要把密码或账户密钥发给任何人'), findsOneWidget);
    await tester.tap(find.text('复制链接'));
    await settle(tester);
    expect(board, [kSupportUrl]);
    expect(find.text(kSupportUrl), findsNothing);
    await closeApp(tester);
  });

  testWidgets('没登录时只能找客服解决的错误，旁边直接有入口', (tester) async {
    setScreen(tester);
    await tester.pumpWidget(host(const Column(children: [
      AuthError('这个账户停用了，请联系客服。'),
    ])));
    await tester.pump();
    await tester.tap(find.text('联系客服'));
    await settle(tester);
    expect(find.text(kSupportUrl), findsOneWidget);
    // 没登录，不写账号。
    expect(find.textContaining('说一下你的账号'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));

    await tester.pumpWidget(host(const Column(children: [
      AuthError('地址或密码不对'),
    ])));
    await tester.pump();
    expect(find.text('联系客服'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });
}
