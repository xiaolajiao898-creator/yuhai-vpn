import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuhai_vpn/features/settings/data/connection_preferences.dart';

class MemoryPreferences implements ConnectionPreferencesStorage {
  ConnectionPreferences value = const ConnectionPreferences();
  bool failLoad = false, failSave = false;
  Future<void>? holdSave;
  final writes = <ConnectionPreferences>[];

  @override
  Future<ConnectionPreferences> load() async {
    if (failLoad) {
      throw StateError('storage unavailable');
    }
    return value;
  }

  @override
  Future<void> save(ConnectionPreferences preferences) async {
    writes.add(preferences);
    await holdSave;
    if (failSave) {
      throw StateError('storage unavailable');
    }
    value = preferences;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('损坏或未知版本的偏好回退默认，协议仅接受约定值', () {
    for (final raw in <String?>[
      null,
      '',
      '[true]',
      '{broken',
      '{"version":2,"protocol":"WIREGUARD","reduce_motion":true}',
      '{"version":1.0,"protocol":"WIREGUARD","reduce_motion":true}',
      '{"version":1,"protocol":"UNKNOWN","reduce_motion":true}',
      '{"version":1,"protocol":"TROJAN","reduce_motion":"yes"}',
      '{"version":1,"protocol":"TROJAN"}',
      'x' * 2049,
    ]) {
      expect(ConnectionPreferences.decode(raw), const ConnectionPreferences());
    }
    expect(ProtocolPreference.shadowsocks2022.wireValue, 'SS2022');
    final legacy = ConnectionPreferences.decode(
        '{"version":1,"protocol":"WIREGUARD","reduce_motion":false,"auto_connect":false}');
    expect(legacy.autoRecover, isTrue);
    expect(legacy.leakProtect, isTrue);
    final off = ConnectionPreferences.decode(
        '{"version":1,"protocol":"WIREGUARD","reduce_motion":false,"auto_connect":false,"auto_recover":false,"leak_protect":false}');
    expect(off.autoRecover, isFalse);
    expect(off.leakProtect, isFalse);
    for (final protocol in ProtocolPreference.values) {
      final preferences =
          ConnectionPreferences(protocol: protocol, reduceMotion: true);
      expect(ConnectionPreferences.decode(jsonEncode(preferences.toJson())),
          preferences);
    }
  });

  test('偏好持久化可重新读取，且不改动账户会话存储', () async {
    FlutterSecureStorage.setMockInitialValues(
        {'session': 'existing-session', 'device_uid': 'existing-device'});
    final storage = SecureConnectionPreferencesStorage();
    const preferences = ConnectionPreferences(
        protocol: ProtocolPreference.wireguard, reduceMotion: true);
    await storage.save(preferences);
    expect(await SecureConnectionPreferencesStorage().load(), preferences);
    final values = await const FlutterSecureStorage().readAll();
    expect(values['session'], 'existing-session');
    expect(values['device_uid'], 'existing-device');
    expect(values.keys.toSet(), {
      'session',
      'device_uid',
      SecureConnectionPreferencesStorage.storageKey
    });
  });

  test('保存失败保留旧状态，重试成功后才更新动画偏好', () async {
    final storage = MemoryPreferences()..failSave = true;
    final container = ProviderContainer(overrides: [
      connectionPreferencesStoreProvider.overrideWithValue(storage)
    ]);
    addTearDown(container.dispose);
    await container.read(connectionPreferencesProvider.future);
    final controller = container.read(connectionPreferencesProvider.notifier);
    await expectLater(controller.setReduceMotion(true), throwsStateError);
    expect(container.read(connectionPreferencesProvider).value,
        const ConnectionPreferences());
    expect(container.read(reduceConnectionMotionProvider), isFalse);
    storage.failSave = false;
    await controller.setReduceMotion(true);
    expect(container.read(reduceConnectionMotionProvider), isTrue);
    expect(storage.value.reduceMotion, isTrue);
  });

  test('并发修改串行合并，保存结束前不发布未落盘状态', () async {
    final release = Completer<void>();
    final storage = MemoryPreferences()..holdSave = release.future;
    final container = ProviderContainer(overrides: [
      connectionPreferencesStoreProvider.overrideWithValue(storage)
    ]);
    addTearDown(container.dispose);
    await container.read(connectionPreferencesProvider.future);
    final controller = container.read(connectionPreferencesProvider.notifier);
    final protocol = controller.setProtocol(ProtocolPreference.wireguard);
    final motion = controller.setReduceMotion(true);
    await Future<void>.delayed(Duration.zero);
    expect(container.read(connectionPreferencesProvider).value,
        const ConnectionPreferences());
    expect(storage.writes.length, 1);
    release.complete();
    await Future.wait([protocol, motion]);
    expect(
        storage.value,
        const ConnectionPreferences(
            protocol: ProtocolPreference.wireguard, reduceMotion: true));
    expect(storage.writes.length, 2);
  });

  test('旧版本存下来的偏好照样能读，没有的新选项用默认值', () {
    final old = ConnectionPreferences.decode(
        '{"version":1,"protocol":"TROJAN","reduce_motion":true,"auto_connect":true}');
    expect(old.protocol, ProtocolPreference.trojan);
    expect(old.reduceMotion, isTrue);
    expect(old.autoConnect, isTrue);
    expect(old.leakProtect, isTrue);
    expect(old.appearance, AppearancePreference.system);
  });

  test('外观存下来再读出来是同一个；不认识的值当作跟随系统', () {
    for (final a in AppearancePreference.values) {
      final raw = jsonEncode(
          const ConnectionPreferences().copyWith(appearance: a).toJson());
      expect(ConnectionPreferences.decode(raw).appearance, a);
    }
    final odd = jsonEncode(
        {...const ConnectionPreferences().toJson(), 'appearance': 'PINK'});
    expect(ConnectionPreferences.decode(odd).appearance,
        AppearancePreference.system);
  });
}
