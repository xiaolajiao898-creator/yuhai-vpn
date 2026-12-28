import 'dart:convert';
import 'dart:io' show InternetAddress;

import 'tunnel_host_pins.dart' show wireGuardEndpointHost;

/// Windows 版 Xray TUN 入站要补的固定字段（Xray-core v26.9.9 `infra/conf/tun.go`）。
///
/// 这些值不含凭据：网关地址与安卓 VpnService 使用的前缀相同，DNS 取该 /30 里的
/// 另一个地址，使系统把 53 端口查询送进 TUN，再由服务端配置里的 dns-out 走 DoH。
/// v26.9.9 的 `mtu` 是单个 uint32，不能写成数组；这里只校验、不改写。
const windowsTunGateway = ['172.19.0.1/30', 'fdfe:dcba:9876::1/126'];
const windowsTunDns = ['172.19.0.2'];
const windowsTunRoutes = ['0.0.0.0/0', '::/0'];
const windowsTunOutboundInterface = 'auto';
const windowsTunName = 'xray0';

const _maxConfig = 256 * 1024;
const _topKeys = {
  'log',
  'dns',
  'inbounds',
  'outbounds',
  'routing',
  'stats',
  'policy',
};
const _outboundProtocols = {
  'socks',
  'http',
  'shadowsocks',
  'trojan',
  'vless',
  'vmess',
  'hysteria',
  'freedom',
  'blackhole',
  'dns',
};
final _safeInterfaceName = RegExp(r'^[A-Za-z][A-Za-z0-9_-]{0,31}$');

const _invalid = FormatException('出口连接资料无效');

/// 与安卓 `XrayPolicy.checkConfig` 同一套纵深校验，并要求 `mtu` 为单个正整数。
/// 形状不对就拒绝，绝不改完再拿去用。
void checkXrayServerConfig(String config) {
  if (config.length < 2 || config.length > _maxConfig) throw _invalid;
  if (config.toLowerCase().contains('allowinsecure')) throw _invalid;
  final decoded = _decodeObject(config);
  for (final key in decoded.keys) {
    if (!_topKeys.contains(key)) throw _invalid;
  }
  final log = decoded['log'];
  if (log != null) {
    if (log is! Map) throw _invalid;
    for (final key in log.keys) {
      if (key != 'loglevel') throw _invalid;
    }
  }
  final inbounds = decoded['inbounds'];
  if (inbounds is! List || inbounds.length != 1) throw _invalid;
  final tun = inbounds.single;
  if (tun is! Map || tun['protocol'] != 'tun' || tun.containsKey('listen')) {
    throw _invalid;
  }
  final settings = tun['settings'];
  if (settings != null && settings is! Map) throw _invalid;
  if (settings is Map && settings.containsKey('mtu')) {
    final mtu = settings['mtu'];
    // JSON 数字在 Dart 里要么是 int，要么是 double。数组或小数都不是 v26.9.9 的 uint32。
    if (mtu is! int || mtu <= 0 || mtu > 65535) throw _invalid;
  }
  final name = settings is Map ? settings['name'] : null;
  if (name != null && (name is! String || !_safeInterfaceName.hasMatch(name))) {
    throw _invalid;
  }
  final outbounds = decoded['outbounds'];
  if (outbounds is! List || outbounds.isEmpty || outbounds.length > 8) {
    throw _invalid;
  }
  var proxy = false;
  for (final outbound in outbounds) {
    if (outbound is! Map) throw _invalid;
    if (!_outboundProtocols.contains(outbound['protocol'])) throw _invalid;
    final stream = outbound['streamSettings'];
    if (stream is Map) {
      final sockopt = stream['sockopt'];
      if (sockopt is Map && sockopt.containsKey('dialerProxy')) throw _invalid;
    }
    if (outbound['tag'] == 'proxy') proxy = true;
  }
  if (!proxy) throw _invalid;
  _rejectKey(decoded, 'listen', 0);
}

/// 校验通过后，在内存里的副本上补 Windows TUN 字段。返回值只交给 xray 的标准输入。
String windowsRuntimeConfig(String serverConfig) {
  checkXrayServerConfig(serverConfig);
  final root = _decodeObject(serverConfig);
  final tun = (root['inbounds'] as List).single as Map;
  final settings = tun['settings'];
  final patched = settings is Map
      ? Map<String, Object?>.from(settings)
      : <String, Object?>{};
  patched.putIfAbsent('name', () => windowsTunName);
  patched['gateway'] = windowsTunGateway;
  patched['dns'] = windowsTunDns;
  patched['autoSystemRoutingTable'] = windowsTunRoutes;
  patched['autoOutboundsInterface'] = windowsTunOutboundInterface;
  tun['settings'] = patched;
  final encoded = jsonEncode(root);
  checkXrayServerConfig(encoded);
  return encoded;
}

/// 局域网和保留网段不进隧道，和服务端下发的出口配置同一份（server/internal/egress/xray.go）。
const _privateNetworks = [
  '10.0.0.0/8', '172.16.0.0/12', '192.168.0.0/16', '127.0.0.0/8', //
  '169.254.0.0/16', '100.64.0.0/10', '224.0.0.0/4', '255.255.255.255/32',
  '::1/128', 'fc00::/7', 'fe80::/10', 'ff00::/8',
];

/// WireGuard 线路（批发和自建）用随包的 xray.exe 连时的完整配置。
///
/// 和出口线路同一张 TUN、同一套探测和断网保护，电脑上不用另外装 WireGuard。
/// 钥匙只经标准输入交给 xray.exe，不写磁盘，也不留开机自启的隧道服务。
/// [endpoint] 必须已经是 `IP:端口`：隧道起来之前，xray 自己查不了服务器的域名。
String wireGuardRuntimeConfig({
  required String privateKey,
  required String serverPublicKey,
  required String address,
  required String endpoint,
}) {
  final host = wireGuardEndpointHost(endpoint);
  if (host == null || InternetAddress.tryParse(host) == null) throw _invalid;
  return jsonEncode({
    'log': {'loglevel': 'warning'},
    'dns': {
      'servers': ['https://1.1.1.1/dns-query', 'https://8.8.8.8/dns-query'],
      'queryStrategy': 'UseIPv4'
    },
    'inbounds': [
      {
        'tag': 'tun-in',
        'port': 0,
        'protocol': 'tun',
        'settings': {
          'name': windowsTunName,
          // 和隧道里一样大，应用发的大 UDP 包（QUIC）不用再拆开。
          'mtu': _wireGuardMtu,
          'gateway': windowsTunGateway,
          'dns': windowsTunDns,
          'autoSystemRoutingTable': windowsTunRoutes,
          'autoOutboundsInterface': windowsTunOutboundInterface,
        }
      }
    ],
    'outbounds': [
      {
        'tag': 'proxy',
        'protocol': 'wireguard',
        'settings': {
          'secretKey': privateKey,
          'address': [address],
          'mtu': _wireGuardMtu,
          'noKernelTun': true,
          'peers': [
            {
              'publicKey': serverPublicKey,
              'endpoint': endpoint,
              'allowedIPs': ['0.0.0.0/0'],
              'keepAlive': 25
            }
          ]
        }
      },
      {'tag': 'direct', 'protocol': 'freedom'},
      {'tag': 'block', 'protocol': 'blackhole'},
      {'tag': 'dns-out', 'protocol': 'dns'},
    ],
    'routing': {
      'domainStrategy': 'AsIs',
      'rules': [
        {
          'type': 'field',
          'inboundTag': ['tun-in'],
          'network': 'udp',
          'port': '53',
          'outboundTag': 'dns-out'
        },
        {'type': 'field', 'ip': _privateNetworks, 'outboundTag': 'direct'},
        // 这类线路只有 IPv4 地址。IPv6 直接回绝，应用马上改用 IPv4，也不会从旁边漏出去。
        {
          'type': 'field',
          'ip': ['::/0'],
          'outboundTag': 'block'
        },
        {'type': 'field', 'network': 'tcp,udp', 'outboundTag': 'proxy'},
      ]
    },
    'stats': <String, Object>{},
    'policy': {
      'system': {'statsOutboundUplink': true, 'statsOutboundDownlink': true}
    },
  });
}

/// 1280 能过 PPPoE 和手机热点，和原来用官方组件时一样。
const _wireGuardMtu = 1280;

/// 补丁之后的网卡名，供读取 Wintun 计数。调用前必须已经通过 [windowsRuntimeConfig]。
String windowsRuntimeInterfaceName(String runtimeConfig) {
  final root = _decodeObject(runtimeConfig);
  final tun = (root['inbounds'] as List).single as Map;
  final settings = tun['settings'] as Map;
  final name = settings['name'];
  if (name is! String || !_safeInterfaceName.hasMatch(name)) throw _invalid;
  return name;
}

Map<String, dynamic> _decodeObject(String config) {
  try {
    final decoded = jsonDecode(config);
    if (decoded is Map<String, dynamic>) return decoded;
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
  } on FormatException {
    throw _invalid;
  }
  throw _invalid;
}

void _rejectKey(Object? value, String key, int depth) {
  if (depth >= 16) throw _invalid;
  if (value is Map) {
    for (final entry in value.entries) {
      if (entry.key == key) throw _invalid;
      _rejectKey(entry.value, key, depth + 1);
    }
  } else if (value is List) {
    for (final item in value) {
      _rejectKey(item, key, depth + 1);
    }
  }
}
