import 'package:flutter_test/flutter_test.dart';
import 'package:yuhai_vpn/features/nodes/data/countries.dart';
import 'package:yuhai_vpn/features/nodes/data/node_shortcuts.dart';

Map<String, dynamic> line(String id, String cc, String city,
        {bool available = true}) =>
    {
      'id': id,
      'name': '$city · $id',
      'country_code': cc,
      'city': city,
      'region': 'ASIA',
      'available': available,
      'locked_reason': available ? null : 'OFFLINE',
      'load': available ? 20 : null,
      'is_recommended': false,
      'probe': available ? {'host': 'node$id.invalid', 'port': 443} : null,
      'protocols': available ? ['WIREGUARD'] : <String>[],
    };

void main() {
  group('收藏与最近使用', () {
    test('收藏可切换、最近使用去重且最多5条', () {
      var s = const NodeShortcuts();
      s = s.toggleFavorite('1').toggleFavorite('e2');
      expect(s.favorites, ['1', 'e2']);
      s = s.toggleFavorite('1');
      expect(s.favorites, ['e2']);
      for (final id in ['1', '2', '3', '4', '5', '6', '3']) {
        s = s.recordRecent(id);
      }
      expect(s.recents, ['3', '6', '5', '4', '2']);
      expect(s.toggleFavorite('bad id\n'), s);
    });
    test('损坏或越界的记录回到空状态', () {
      final ok = const NodeShortcuts().toggleFavorite('7').recordRecent('8');
      expect(NodeShortcuts.decode(
          '{"version":1,"favorites":["7"],"recents":["8"]}'), ok);
      for (final raw in [
        null,
        'not json',
        '[]',
        '{"version":2,"favorites":[],"recents":[]}',
        '{"version":1,"favorites":["7","7"],"recents":[]}',
        '{"version":1,"favorites":[7],"recents":[]}',
        '{"version":1,"favorites":[],"recents":["1","2","3","4","5","6"]}',
        '{"version":1,"favorites":["a b"],"recents":[]}',
      ]) {
        expect(NodeShortcuts.decode(raw), const NodeShortcuts(), reason: raw);
      }
    });
  });

  group('国家与搜索', () {
    test('中文、英文、代码、城市均可搜', () {
      bool m(String q) =>
          matchesQuery(query: q, countryCode: 'JP', city: '大阪', name: '大阪 · 01');
      expect(m('日本'), isTrue);
      expect(m('japan'), isTrue);
      expect(m('JP'), isTrue);
      expect(m('大阪'), isTrue);
      expect(m('日本 大阪'), isTrue);
      expect(m('美国'), isFalse);
      expect(m('  '), isTrue);
      expect(countryFlag('SG'), '🇸🇬');
      expect(countryFlag('sg'), '');
      expect(countryName(''), '未标注地区');
    });
  });
}
