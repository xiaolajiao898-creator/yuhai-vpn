import 'dart:convert';

/// 实测台给的线路（ci/lab.py 放在启动参数里）。
///
/// 有它的时候，账户、套餐这些还是示例数据，但隧道引擎是正式的那一套，
/// 真的去连测试机上临时起的服务器。
class LabSetup {
  LabSetup._(this._lines);
  final List<Map<String, dynamic>> _lines;

  /// App 上报的连接诊断，测试脚本来取。
  final List<Map<String, dynamic>> diagnostics = [];

  static LabSetup? decode(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final data = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(raw)))) as Map;
    return LabSetup._([
      for (final l in data['lines'] as List) (l as Map).cast<String, dynamic>()
    ]);
  }

  /// 测试机上谁都能连的那个小网页，当作「我们的服务器」。
  String get server {
    final probe = _lines.firstWhere((l) => l['probe'] != null)['probe'] as List;
    return 'http://${probe[0]}:${probe[1]}';
  }

  Map<String, dynamic> _line(Object? id) =>
      _lines.firstWhere((l) => l['id'] == id);

  String _until(int minutes) =>
      DateTime.now().toUtc().add(Duration(minutes: minutes)).toIso8601String();

  /// 和线路、连接有关的接口。返回 null 的由示例数据回答。
  Map<String, dynamic>? answer(
      String method, String path, Map<String, dynamic>? json) {
    switch ((method, path)) {
      case ('GET', '/v1/nodes'):
        return {'nodes': <dynamic>[]};
      case ('GET', '/v1/egress'):
        return {
          'egress': [
            for (final l in _lines)
              if (l['config'] != null)
                {
                  'id': l['id'],
                  'name': l['name'],
                  'country_code': l['code'],
                  'city': l['city'],
                  'region': l['region'],
                  'protocol': l['protocol'],
                  'supports_udp': l['udp'],
                  'available': true,
                  'locked_reason': null
                }
          ]
        };
      case ('GET', '/v1/worldvpn/lines'):
        return {
          'lines': [
            for (final l in _lines)
              if (l['wg'] != null)
                {
                  'id': l['id'],
                  'name': l['name'],
                  'country_code': l['code'],
                  'region': l['region'],
                  'available': true,
                  'locked_reason': null,
                  'probe': {
                    'host': (l['probe'] as List)[0],
                    'port': (l['probe'] as List)[1]
                  }
                }
          ]
        };
      case ('POST', '/v1/connect/egress'):
        final l = _line(json?['egress_id']);
        return {
          'egress_id': l['id'],
          'protocol': l['protocol'],
          'supports_udp': l['udp'],
          'core': 'xray',
          'core_version': '26.9.9',
          'expires_at': _until(60),
          'config': l['config'],
          'notice': ''
        };
      case ('POST', '/v1/connect/worldvpn'):
        final l = _line(json?['line_id']);
        return {
          'line_id': l['id'],
          'server_id': '${l['id']}'.substring(1),
          'expires_at': _until(4),
          ...(l['wg'] as Map).cast<String, dynamic>()
        };
      case ('POST', '/v1/connect/worldvpn/release'):
        return {};
      case ('POST', '/v1/connect/diagnostics'):
        diagnostics.add({...?json});
        return {};
    }
    return null;
  }
}
