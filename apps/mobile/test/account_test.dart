import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuhai_vpn/core/network/api_client.dart';
import 'package:yuhai_vpn/core/storage/session_store.dart';
import 'package:yuhai_vpn/features/account/data/account_api.dart';
import 'package:yuhai_vpn/features/account/presentation/account_page.dart';
import 'package:yuhai_vpn/features/account/presentation/devices_page.dart';
import 'package:yuhai_vpn/features/connection/presentation/connection_controller.dart';
import 'package:yuhai_vpn/features/home/data/me_api.dart';
import 'package:yuhai_vpn/features/nodes/data/node_selection.dart';
import 'package:yuhai_vpn/features/nodes/data/nodes_api.dart';
import 'package:yuhai_vpn/features/onboarding/data/auth_api.dart';
import 'package:yuhai_vpn/features/onboarding/presentation/onboarding_controller.dart';
import 'package:yuhai_vpn/features/settings/data/device_removal_auth.dart';
import 'package:yuhai_vpn/platform/vpn/mock_vpn_engine.dart';
import 'package:yuhai_vpn/platform/vpn/vpn_engine.dart';
import 'package:yuhai_vpn/ui/ui.dart' show YhField;

import 'support/harness.dart';

class FakeAccount implements AccountApi {
  FakeAccount(this.events);
  final List<String> events;
  bool failDevices = false, failLogout = false, failRemove = false;
  var listCalls = 0;
  var removed = false;
  @override
  Ref get ref => throw UnimplementedError();
  @override
  Future<DeviceList> devices() async {
    listCalls++;
    if (failDevices) throw Exception('offline');
    AccountDevice device(String id, bool current) => AccountDevice.fromJson({
          'id': id,
          'display_name': current ? '我的手机' : '备用手机',
          'platform': 'ANDROID',
          'is_current': current,
          'created_at': '2026-09-12T00:00:00Z',
          'last_seen_at': '2026-09-12T02:00:00Z',
        });
    return DeviceList([device('1', true), if (!removed) device('2', false)], 3);
  }

  @override
  Future<void> removeDevice(String id) async {
    events.add('remove:$id');
    if (failRemove) throw Exception('offline');
    removed = true;
  }

  @override
  Future<void> logout() async {
    events.add('server-logout');
    if (failLogout) throw Exception('offline');
  }
}

class FakeSession extends SessionController {
  FakeSession(this.events);
  final List<String> events;
  @override
  Future<Session?> build() async => null;
  @override
  Future<void> signOut() async => events.add('local-signout');
}

class FakeEngine extends MockVpnEngine {
  FakeEngine(this.events);
  final List<String> events;
  @override
  Future<void> disconnect() async => events.add('disconnect');
}

/// 用户点了连接，系统的授权弹窗还没点；这时去退出账户。
class PendingEngine extends FakeEngine {
  PendingEngine(super.events);
  final permission = Completer<bool>(), stopped = Completer<void>();
  var prepares = 0, connects = 0;
  @override
  Future<bool> prepare() {
    prepares++;
    return permission.future;
  }

  @override
  Future<void> connect(ConnectProfile profile) async => connects++;
  @override
  Future<void> disconnect() async {
    events.add('disconnect');
    await stopped.future;
  }
}

class FakeUnlock extends DeviceRemovalAuthenticator {
  FakeUnlock({this.allowed = true, this.fail = false});
  final bool allowed, fail;
  @override
  Future<bool> confirmIdentity() async {
    if (fail) throw Exception('unavailable');
    return allowed;
  }
}

class FakeAuth implements AuthApi {
  final changes = <String>[];
  Object? error;
  @override
  Future<void> changePassword(String oldPassword, String newPassword) async {
    changes.add('$oldPassword>$newPassword');
    if (error != null) throw error!;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late FakeAuth auth;

  Future<ProviderContainer> open(WidgetTester tester, FakeAccount api,
      Widget page,
      {FakeUnlock? unlock,
      FakeEngine? engine,
      Map<String, dynamic> me = const {}}) async {
    setScreen(tester);
    auth = FakeAuth();
    late ProviderContainer container;
    await tester.pumpWidget(host(
        Builder(builder: (context) {
          container = ProviderScope.containerOf(context);
          return page;
        }),
        overrides: [
          accountApiProvider.overrideWithValue(api),
          authApiProvider.overrideWithValue(auth),
          deviceRemovalAuthProvider.overrideWithValue(unlock ?? FakeUnlock()),
          meProvider.overrideWith((_) async => {
                'account_no': '8302571644',
                'status': 'ACTIVE',
                'backup_acknowledged': false,
                'entitlement': {'device_count': 2, 'device_limit': 3},
                ...me,
              }),
          sessionProvider.overrideWith(() => FakeSession(api.events)),
          vpnEngineProvider
              .overrideWithValue(engine ?? FakeEngine(api.events)),
          if (engine != null) vpnDemoModeProvider.overrideWithValue(true),
          if (engine != null)
            nodesProvider.overrideWith((_) async => const [
                  NodeItem(
                    id: '1',
                    name: '测试线路',
                    countryCode: 'HK',
                    city: '香港',
                    region: 'ASIA',
                    available: true,
                    load: 10,
                    isRecommended: false,
                    probeHost: 'test.invalid',
                    probePort: 443,
                    protocols: ['MOCK'],
                  )
                ]),
        ]));
    await settle(tester, 300);
    return container;
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).last);
    await settle(tester, 500);
  }

  group('退出账户', () {
    testWidgets('先断开，再告诉服务器，最后清本机；没备份密钥的要多提醒', (tester) async {
      final api = FakeAccount([]);
      await open(tester, api, const AccountPage());
      await tap(tester, '退出账户');
      expect(find.textContaining('你还没有确认备份过账户密钥'), findsOneWidget);
      await tap(tester, '先不退');
      expect(api.events, isEmpty);
      await tap(tester, '退出账户');
      await tap(tester, '密钥存好了，退出');
      expect(api.events, ['disconnect', 'server-logout', 'local-signout']);
      await closeApp(tester);
    });

    testWidgets('服务器没答应：本机登录保留，能重试', (tester) async {
      final api = FakeAccount([])..failLogout = true;
      await open(tester, api, const AccountPage());
      await tap(tester, '退出账户');
      await tap(tester, '密钥存好了，退出');
      expect(api.events, ['disconnect', 'server-logout']);
      expect(find.textContaining('还没有退出成功'), findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('还在等系统授权时退出：迟到的授权不会又连上', (tester) async {
      final api = FakeAccount([]);
      final engine = PendingEngine(api.events);
      addTearDown(engine.dispose);
      final c =
          await open(tester, api, const AccountPage(), engine: engine);
      c.read(selectedNodeProvider.notifier).state = '1';
      final connecting = c.read(connectionControllerProvider.notifier).toggle();
      await settle(tester, 300);
      expect(engine.prepares, 1);
      await tap(tester, '退出账户');
      await tap(tester, '密钥存好了，退出');
      expect(api.events, ['disconnect']);
      engine.permission.complete(true);
      await tester.pump();
      await connecting;
      expect(engine.connects, 0);
      engine.stopped.complete();
      await settle(tester, 300);
      expect(api.events, ['disconnect', 'server-logout', 'local-signout']);
      await closeApp(tester);
    });
  });

  group('修改密码', () {
    const me = {'login_address': 'TKbBqAMUdGxNseYr92FYesZLiy9D9S5idf'};
    Finder field(String label) => find.descendant(
        of: find.byWidgetPredicate((w) => w is YhField && w.label == label),
        matching: find.byType(EditableText));

    testWidgets('只有地址登录的账户才有这一项', (tester) async {
      await open(tester, FakeAccount([]), const AccountPage());
      expect(find.text('修改密码'), findsNothing);
      await closeApp(tester);
      await open(tester, FakeAccount([]), const AccountPage(), me: me);
      expect(find.text('修改密码'), findsOneWidget);
      expect(find.text('登录地址（TRC20）'), findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('新密码不合格不提交；旧密码不对单独提示；成功后关掉', (tester) async {
      await open(tester, FakeAccount([]), const AccountPage(), me: me);
      await tap(tester, '修改密码');
      await tester.enterText(field('原来的密码'), 'old12345');
      await tester.enterText(field('新密码'), 'short1');
      await tester.enterText(field('再输一次'), 'short1');
      await tap(tester, '保存');
      expect(find.text('密码至少 8 位'), findsOneWidget);
      expect(auth.changes, isEmpty);
      await tester.enterText(field('新密码'), 'new12345');
      await tester.enterText(field('再输一次'), 'new12345');
      auth.error = ApiException(40113, '');
      await tap(tester, '保存');
      expect(find.text('原来的密码不对'), findsOneWidget);
      auth.error = null;
      await tap(tester, '保存');
      expect(auth.changes.last, 'old12345>new12345');
      expect(find.text('密码改好了'), findsOneWidget);
      expect(find.text('保存'), findsNothing);
      await closeApp(tester);
    });
  });

  group('设备', () {
    testWidgets('加载失败能重试；本机没有移除按钮', (tester) async {
      final api = FakeAccount([])..failDevices = true;
      await open(tester, api, const DevicesPage());
      api.failDevices = false;
      await tap(tester, '重试');
      expect(api.listCalls, 2);
      expect(find.text('本机'), findsOneWidget);
      expect(find.text('移除'), findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('移除要确认，成功后名额跟着变', (tester) async {
      final api = FakeAccount([]);
      await open(tester, api, const DevicesPage());
      expect(find.text('在用 2 台，还能再加 1 台'), findsOneWidget);
      await tap(tester, '移除');
      expect(api.events, isEmpty);
      await tap(tester, '取消');
      expect(api.events, isEmpty);
      await tap(tester, '移除');
      await tap(tester, '移除');
      expect(api.events, ['remove:2']);
      expect(find.text('备用手机'), findsNothing);
      expect(find.text('在用 1 台，还能再加 2 台'), findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('移除成功但列表没刷新出来：不会说成移除失败', (tester) async {
      final api = FakeAccount([]);
      await open(tester, api, const DevicesPage());
      await tester.tap(find.text('移除'));
      await settle(tester, 500);
      api.failDevices = true;
      await tap(tester, '移除');
      expect(api.events, ['remove:2']);
      expect(find.textContaining('没有移除成功'), findsNothing);
      await closeApp(tester);
    });

    for (final fail in [false, true]) {
      testWidgets(fail ? '系统验证用不了：不移除' : '取消了系统验证：不移除', (tester) async {
        final api = FakeAccount([]);
        await open(tester, api, const DevicesPage(),
            unlock: FakeUnlock(allowed: false, fail: fail));
        await tap(tester, '移除');
        await tap(tester, '移除');
        expect(api.events, isEmpty);
        expect(find.text('备用手机'), findsOneWidget);
        await closeApp(tester);
      });
    }
  });
}
