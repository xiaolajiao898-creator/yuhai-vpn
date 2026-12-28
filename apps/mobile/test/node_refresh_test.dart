import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuhai_vpn/features/nodes/data/nodes_api.dart';
import 'package:yuhai_vpn/features/nodes/data/node_probe.dart';

Map<String, dynamic> row(
        {String id = '9007199254740993', bool available = true}) =>
    {
      'id': id,
      'name': '香港 · 测试',
      'country_code': 'HK',
      'city': '香港',
      'region': 'ASIA',
      'available': available,
      'locked_reason': available ? null : 'OFFLINE',
      'load': available ? 20 : null,
      'is_recommended': false,
      'probe': available ? {'host': 'node.invalid', 'port': 443} : null,
      'protocols': available ? ['WIREGUARD'] : <String>[],
    };

void main() {
  test('批发线路用 w 编号，不改现有节点解析', () {
    final lines = parseWorldVPN({
      'lines': [
        {
          'id': 'w43',
          'name': 'Australia S1',
          'country_code': 'AU',
          'region': 'OCEANIA',
          'available': true,
          'locked_reason': null,
          'probe': {'host': '203.0.113.10', 'port': 51820},
        }
      ]
    }, platformSupported: true);
    expect(lines.single.id, 'w43');
    expect(lines.single.protocols, ['WIREGUARD']);
    expect(lines.single.isEgress, isFalse);
    expect(
        () => parseWorldVPN({
          'lines': [
            {
              'id': '43',
              'name': 'Australia S1',
              'country_code': 'AU',
              'region': 'OCEANIA',
              'available': true,
              'locked_reason': null,
              'probe': {'host': '203.0.113.10', 'port': 51820},
            }
          ]
        }, platformSupported: true),
        throwsFormatException);
  });

  test('信号按探测耗时分档，不表示带宽', () {
    expect(signalLabel(80), '信号好');
    expect(signalLabel(150), '信号中');
    expect(signalLabel(300), '信号弱');
    expect(signalLabel(900), '信号差');
    expect(signalLabel(null), isEmpty);
  });

  test('节点不完整、重复、假协议和混合可用状态拒绝；空列表保留', () {
    expect(parseNodes({'nodes': <dynamic>[]}), isEmpty);
    expect(() => parseNodes({}), throwsFormatException);
    final n = parseNodes({
      'nodes': [row()]
    }).single;
    expect(n.id, '9007199254740993');
    expect(() => n.protocols.add('MOCK'), throwsUnsupportedError);
    expect(
        () => parseNodes({
              'nodes': [row(), row()]
            }),
        throwsFormatException);
    expect(
        () => parseNodes(
            {'nodes': List.generate(1001, (i) => row(id: '${i + 1}'))}),
        throwsFormatException);
    for (final change in <Map<String, dynamic>>[
      {'id': 9007199254740993},
      {'id': '01'},
      {'id': '9223372036854775808'},
      {'load': 101},
      {'available': 'true'},
      {'probe': null},
      {
        'protocols': ['MOCK']
      },
      {'protocols': []},
      {
        'probe': {'host': 'node.invalid/path', 'port': 443}
      },
      {
        'probe': {'host': 'node.invalid', 'port': 0}
      },
      {'locked_reason': 'OFFLINE'},
      {'is_recommended': null},
    ]) {
      expect(
          () => parseNodes({
                'nodes': [
                  {...row(), ...change}
                ]
              }),
          throwsFormatException);
    }
    expect(
        () => parseNodes({
              'nodes': [
                {...row(available: false), 'load': 0}
              ]
            }),
        throwsFormatException);
    expect(
        parseNodes({
          'nodes': [
            {
              ...row(id: 'demo'),
              'protocols': ['MOCK']
            }
          ]
        }, allowMock: true)
            .single
            .id,
        'demo');
  });
  test('测速按国家抽样、并发4条，只测可用线路', () async {
    final nodes = [
      NodeItem.fromJson(row(available: false)),
      ...List.generate(25, (i) => NodeItem.fromJson(row(id: '${i + 1}')))
    ];
    var active = 0, peak = 0, calls = 0;
    final results = await probeNodes(nodes, (host, port) async {
      expect(host, 'node.invalid');
      expect(port, 443);
      calls++;
      active++;
      if (active > peak) peak = active;
      await Future<void>.delayed(Duration.zero);
      active--;
      return 25;
    }, isCurrent: () => true);
    expect(calls, 3);
    expect(results.length, 3);
    expect(peak, 3);
    expect(active, 0);
  });
  test('取消不再调度剩余线路，超时和负延迟不能显示成功', () async {
    final nodes =
        List.generate(10, (i) => NodeItem.fromJson(row(id: '${i + 1}')));
    var current = true;
    var calls = 0;
    final pending = <Completer<int?>>[];
    final operation = probeNodes(nodes, (_, __) {
      calls++;
      final c = Completer<int?>();
      pending.add(c);
      return c.future;
    }, isCurrent: () => current);
    await Future<void>.delayed(Duration.zero);
    current = false;
    for (final c in pending) {
      c.complete(12);
    }
    expect(await operation, isEmpty);
    expect(calls, 3);
    final never = Completer<int?>();
    final timeout = await probeNodes([nodes.first], (_, __) => never.future,
        isCurrent: () => true, timeout: const Duration(milliseconds: 10));
    expect(timeout, {'1': null});
    never.complete(1);
    expect(
        await probeNodes([nodes.first], (_, __) async => -1,
            isCurrent: () => true),
        {'1': null});
  });
  test('按国家分散抽样，附近国家排在前面', () {
    NodeItem line(String id, String country) => NodeItem(
          id: id,
          name: id,
          countryCode: country,
          city: '',
          region: 'ASIA',
          available: true,
          isRecommended: false,
          probeHost: 'node.invalid',
          probePort: 443,
          protocols: const ['WIREGUARD'],
        );
    final nodes = [
      for (var i = 0; i < 20; i++) line('de$i', 'DE'),
      line('sg1', 'SG'),
      line('jp1', 'JP'),
      line('hk1', 'HK'),
      line('sg2', 'SG'),
    ];
    final picked = selectProbeTargets(nodes,
        preferCountries: const ['SG', 'HK', 'JP', 'MY']);
    expect(picked.first.countryCode, 'SG');
    expect(picked.map((n) => n.countryCode).toSet(), containsAll(['SG', 'JP', 'HK', 'DE']));
    expect(picked.where((n) => n.countryCode == 'DE').length, 3);
    expect(picked.where((n) => n.countryCode == 'SG').length, 2);
    expect(nearbyCountryCodes(const Duration(hours: 8)).take(3),
        ['SG', 'HK', 'JP']);
  });
}
