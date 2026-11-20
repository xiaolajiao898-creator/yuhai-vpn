import 'package:flutter_test/flutter_test.dart';
import 'package:yuhai_vpn/core/storage/session_store.dart';
import 'package:yuhai_vpn/features/connection/data/diagnostic_outbox.dart';

class _MemoryStorage implements OutboxStorage {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String? v) async => value = v;
}

Session _session(String account, String device) => Session(
  accountNo: account,
  deviceId: device,
  accessToken: 'access',
  refreshToken: 'refresh',
  inviteCode: 'INVITE',
);

DiagnosticReport _report(
  String stage, {
  String account = '8302571644',
  String device = '7',
  DateTime? at,
}) => DiagnosticReport(
  accountNo: account,
  deviceId: device,
  stage: stage,
  errorCode: stage == 'connected' ? '' : 'HANDSHAKE_TIMEOUT',
  lineId: 'w12',
  countryCode: 'JP',
  elapsedMs: 1500,
  at: at ?? DateTime.utc(2026, 11, 21, 3),
);

void main() {
  final now = DateTime.utc(2026, 11, 21, 4);

  test('发得出去就不进发件箱，请求体带线路、国家和耗时', () async {
    final storage = _MemoryStorage();
    final outbox = DiagnosticOutbox(storage, now: () => now);
    final sent = <Map<String, dynamic>>[];
    final ok = await outbox.send(
      _report('handshake'),
      _session('8302571644', '7'),
      (_, body) async => sent.add(body),
    );
    expect(ok, isTrue);
    expect(storage.value, isNull);
    expect(sent.single['line_id'], 'w12');
    expect(sent.single['country_code'], 'JP');
    expect(sent.single['elapsed_ms'], 1500);
    expect(sent.single['log_summary'], '');
  });

  test('发不出去先存着，之后按先后补发并注明原发生时间', () async {
    final storage = _MemoryStorage();
    final outbox = DiagnosticOutbox(storage, now: () => now);
    final session = _session('8302571644', '7');
    Future<void> down(Session _, Map<String, dynamic> __) async =>
        throw StateError('隧道坏着');
    expect(await outbox.send(_report('handshake'), session, down), isFalse);
    expect(await outbox.send(_report('service'), session, down), isFalse);
    expect(await outbox.pending(), 2);

    final sent = <Map<String, dynamic>>[];
    expect(await outbox.flush(session, (_, body) async => sent.add(body)), 2);
    expect(sent.map((b) => b['stage']), ['handshake', 'service']);
    expect(
      sent.first['log_summary'],
      contains('[补发] 原发生时间 2026-11-21T03:00:00'),
    );
    expect(await outbox.pending(), 0);
    expect(storage.value, isNull);
  });

  test('补发遇到失败就停，剩下的留到下次；别的账户的直接丢', () async {
    final storage = _MemoryStorage();
    final outbox = DiagnosticOutbox(storage, now: () => now);
    final mine = _session('8302571644', '7');
    Future<void> down(Session _, Map<String, dynamic> __) async =>
        throw StateError('down');
    await outbox.send(_report('prepare', account: '9999999999'), mine, down);
    await outbox.send(_report('handshake'), mine, down);
    await outbox.send(_report('service'), mine, down);
    var calls = 0;
    final sent = await outbox.flush(mine, (_, body) async {
      calls++;
      if (calls == 2) throw StateError('限流');
    });
    expect(sent, 1);
    expect(await outbox.pending(), 1);
    final rest = <String>[];
    await outbox.flush(
      mine,
      (_, body) async => rest.add(body['stage'] as String),
    );
    expect(rest, ['service']);
  });

  test('「连上了」的上报发不出去就算了，不占发件箱', () async {
    final storage = _MemoryStorage();
    final outbox = DiagnosticOutbox(storage, now: () => now);
    final ok = await outbox.send(
      _report('connected'),
      _session('8302571644', '7'),
      (_, __) async => throw StateError('down'),
    );
    expect(ok, isFalse);
    expect(await outbox.pending(), 0);
  });

  test('最多存 20 条、只留 3 天，坏数据当空', () async {
    final storage = _MemoryStorage();
    final outbox = DiagnosticOutbox(storage, capacity: 3, now: () => now);
    final session = _session('8302571644', '7');
    Future<void> down(Session _, Map<String, dynamic> __) async =>
        throw StateError('down');
    for (final stage in ['prepare', 'install', 'service', 'handshake']) {
      await outbox.send(_report(stage), session, down);
    }
    expect(await outbox.pending(), 3);
    await outbox.send(
      _report('connect', at: now.subtract(const Duration(days: 4))),
      session,
      down,
    );
    final stages = <String>[];
    await outbox.flush(
      session,
      (_, body) async => stages.add(body['stage'] as String),
    );
    expect(stages, ['service', 'handshake']);

    storage.value = 'not json';
    expect(await outbox.pending(), 0);
  });
}
