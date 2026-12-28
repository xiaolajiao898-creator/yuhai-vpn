import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/network/api_client.dart';
import '../../../platform/vpn/egress_profile.dart';
import '../../home/data/me_api.dart';

class NodeItem {
  const NodeItem(
      {required this.id,
      required this.name,
      required this.countryCode,
      required this.city,
      required this.region,
      required this.available,
      this.lockedReason,
      this.load,
      required this.isRecommended,
      this.probeHost,
      this.probePort,
      required this.protocols,
      this.supportsUdp,
      this.onlineCount,
      this.capacityUsers,
      this.saturated});
  final String id, name, countryCode, city, region;
  final bool available, isRecommended;
  final String? lockedReason, probeHost;
  final int? load, probePort;
  final List<String> protocols;

  /// 仅出口有此信息：该出口是否支持 UDP（HTTP/HTTPS 代理恒为否）。WireGuard 节点为 null。
  final bool? supportsUdp;

  /// 节点心跳上报的在线数和容量。出口没有心跳。
  /// `capacity_users` 缺省是未知；只有明确的 0 才表示不设上限。
  final int? onlineCount;
  final int? capacityUsers;
  final bool? saturated;

  bool get isSaturated {
    if (saturated == true) return true;
    final cap = capacityUsers;
    final online = onlineCount;
    if (cap == null || online == null) return false;
    return cap > 0 && online >= cap;
  }

  /// 出口（Xray 内核）编号以 e 开头，与 WireGuard 节点的纯数字编号区分，客户端据此选择引擎。
  bool get isEgress => id.startsWith('e');

  String get unavailableLabel => switch (lockedReason) {
        'TIER' => '需要更高等级套餐',
        'MAINTENANCE' => '维护中',
        'OFFLINE' => '线路暂时离线',
        'NOT_READY' => '线路准备中',
        'PROTOCOL_UNSUPPORTED' => '当前版本不支持该线路协议',
        'PLATFORM' => '当前设备暂不支持该线路类型',
        'EXPIRED' => '套餐已到期，续费后可用',
        'NO_PLAN' => '开通套餐后可用',
        'PROVISIONING' => '正在开通，请稍候',
        'ACCOUNT' => '账户暂不可用',
        _ => '线路暂时用不了',
      };

  /// `GET /v1/egress` 的一条。出口不公开主机与端口，因此没有探测地址，也不参与自动选择。
  static NodeItem fromEgressJson(Map<String, dynamic> j,
      {required bool platformSupported}) {
    bool text(dynamic v, int limit, {bool allowEmpty = false}) =>
        v is String &&
        (allowEmpty || v.isNotEmpty) &&
        v.length <= limit &&
        !RegExp(r'[\x00-\x1f]').hasMatch(v);
    // 现网还没跑 00052，出口列表没有 capacity_users。缺字段或 null 按未知，
    // 不当成 0。0 仍然表示不设上限。多出来的字段继续整条拒绝。
    const requiredKeys = {
      'id',
      'name',
      'country_code',
      'city',
      'region',
      'protocol',
      'supports_udp',
      'available',
      'locked_reason'
    };
    const optionalKeys = {'capacity_users'};
    int? capacityUsers;
    var capacityOk = true;
    if (j.containsKey('capacity_users') && j['capacity_users'] != null) {
      final capacity = j['capacity_users'];
      if (capacity is int && capacity >= 0 && capacity <= 1000000) {
        capacityUsers = capacity;
      } else {
        capacityOk = false;
      }
    }
    final protocol = j['protocol'];
    if (!requiredKeys.every(j.containsKey) ||
        !j.keys.every((key) =>
            requiredKeys.contains(key) || optionalKeys.contains(key)) ||
        !capacityOk ||
        !validEgressId(j['id']) ||
        !text(j['name'], 64) ||
        j['country_code'] is! String ||
        !RegExp(r'^([A-Z]{2})?$').hasMatch(j['country_code']) ||
        !text(j['city'], 64, allowEmpty: true) ||
        !text(j['region'], 32, allowEmpty: true) ||
        protocol is! String ||
        protocol.length > 32 ||
        j['supports_udp'] is! bool ||
        j['available'] is! bool ||
        (j['locked_reason'] != null && !text(j['locked_reason'], 32)) ||
        (j['available'] == true && j['locked_reason'] != null) ||
        (j['available'] == false && j['locked_reason'] == null) ||
        (j['available'] == true && !egressProtocols.contains(protocol))) {
      throw const FormatException('线路资料无效');
    }
    final available = j['available'] == true && platformSupported;
    return NodeItem(
        id: j['id'],
        name: j['name'],
        countryCode: j['country_code'],
        city: j['city'],
        region: j['region'],
        available: available,
        lockedReason: available
            ? null
            : (j['available'] == true ? 'PLATFORM' : j['locked_reason']),
        isRecommended: false,
        protocols: available ? List<String>.unmodifiable([protocol]) : const [],
        supportsUdp: j['supports_udp'],
        capacityUsers: capacityUsers);
  }

  /// `GET /v1/worldvpn/lines`。编号 `w` 开头，仍走 WireGuard，不走 Xray。
  static NodeItem fromWorldVPNJson(Map<String, dynamic> j,
      {required bool platformSupported}) {
    bool text(dynamic v, int limit) =>
        v is String &&
        v.isNotEmpty &&
        v.length <= limit &&
        !RegExp(r'[\x00-\x1f]').hasMatch(v);
    const keys = {
      'id',
      'name',
      'country_code',
      'region',
      'available',
      'locked_reason',
      'probe'
    };
    final id = j['id'];
    final number = id is String && id.startsWith('w')
        ? BigInt.tryParse(id.substring(1))
        : null;
    const regions = {'ASIA', 'EUROPE', 'AMERICAS', 'OCEANIA', 'OTHER'};
    if (j.length != keys.length ||
        !j.keys.every(keys.contains) ||
        number == null ||
        number <= BigInt.zero ||
        number > BigInt.parse('9223372036854775807') ||
        'w$number' != id ||
        !text(j['name'], 64) ||
        j['country_code'] is! String ||
        !RegExp(r'^[A-Z]{2}$').hasMatch(j['country_code']) ||
        !regions.contains(j['region']) ||
        j['available'] is! bool ||
        (j['locked_reason'] != null && !text(j['locked_reason'], 32))) {
      throw const FormatException('线路资料无效');
    }
    final serverAvailable = j['available'] == true;
    final probe = j['probe'];
    if (serverAvailable) {
      if (j['locked_reason'] != null ||
          probe is! Map ||
          !text(probe['host'], 255) ||
          !RegExp(r'^[A-Za-z0-9:._-]+$').hasMatch(probe['host']) ||
          probe['port'] is! int ||
          probe['port'] < 1 ||
          probe['port'] > 65535) {
        throw const FormatException('线路资料无效');
      }
    } else if (j['locked_reason'] == null || probe != null) {
      throw const FormatException('线路资料无效');
    }
    final available = serverAvailable && platformSupported;
    return NodeItem(
        id: id,
        name: j['name'],
        countryCode: j['country_code'],
        city: '',
        region: j['region'],
        available: available,
        lockedReason: available
            ? null
            : (serverAvailable ? 'PLATFORM' : j['locked_reason']),
        isRecommended: false,
        probeHost: available ? probe['host'] as String : null,
        probePort: available ? probe['port'] as int : null,
        protocols: available ? const ['WIREGUARD'] : const <String>[]);
  }

  static NodeItem fromJson(Map<String, dynamic> j, {bool allowMock = false}) {
    bool text(dynamic v, int limit) =>
        v is String &&
        v.isNotEmpty &&
        v.length <= limit &&
        !RegExp(r'[\x00-\x1f]').hasMatch(v);
    final id = j['id'];
    final number = id is String ? BigInt.tryParse(id) : null;
    if (!text(id, 64) ||
        (!allowMock &&
            (number == null ||
                number <= BigInt.zero ||
                number > BigInt.parse('9223372036854775807') ||
                number.toString() != id)) ||
        !text(j['name'], 64) ||
        j['country_code'] is! String ||
        !RegExp(r'^[A-Z]{2}$').hasMatch(j['country_code']) ||
        !text(j['region'], 32) ||
        j['available'] is! bool ||
        j['is_recommended'] is! bool ||
        j['protocols'] is! List ||
        (j['city'] != null &&
            (j['city'] is! String || (j['city'] as String).length > 64))) {
      throw const FormatException('线路资料无效');
    }
    final available = j['available'] as bool;
    final protocols = j['protocols'] as List;
    const real = {
      'VLESS_REALITY',
      'TROJAN',
      'SHADOWSOCKS_2022',
      'WIREGUARD',
      'HYSTERIA2'
    };
    if (protocols.length > 64 ||
        protocols.toSet().length != protocols.length ||
        protocols.any((p) =>
            p is! String ||
            (!real.contains(p) && !(allowMock && p == 'MOCK')))) {
      throw const FormatException('线路协议无效');
    }
    final reason = j['locked_reason'];
    final load = j['load'];
    final probe = j['probe'];
    int? count(dynamic value) {
      if (value == null) return null;
      if (value is! int || value < 0 || value > 1000000) {
        throw const FormatException('线路负载资料无效');
      }
      return value;
    }

    final online = count(j['online_count']);
    final capacity = count(j['capacity_users']);
    final saturatedFlag = j['saturated'];
    if (saturatedFlag != null && saturatedFlag is! bool) {
      throw const FormatException('线路负载资料无效');
    }
    if ((reason != null && !text(reason, 32)) ||
        (load != null && (load is! int || load < 0 || load > 100)) ||
        (available &&
            (reason != null ||
                load == null ||
                protocols.isEmpty ||
                probe is! Map ||
                !text(probe['host'], 255) ||
                !RegExp(r'^[A-Za-z0-9:._-]+$').hasMatch(probe['host']) ||
                probe['port'] is! int ||
                probe['port'] < 1 ||
                probe['port'] > 65535)) ||
        (!available &&
            (probe != null || load != null || protocols.isNotEmpty))) {
      throw const FormatException('线路可用状态不一致');
    }
    return NodeItem(
        id: id,
        name: j['name'],
        countryCode: j['country_code'],
        city: j['city'] ?? '',
        region: j['region'],
        available: available,
        lockedReason: reason,
        load: load,
        isRecommended: j['is_recommended'],
        probeHost: available ? probe['host'] : null,
        probePort: available ? probe['port'] : null,
        protocols: List<String>.unmodifiable(protocols),
        onlineCount: available ? online : null,
        capacityUsers: available ? capacity : null,
        saturated: available ? saturatedFlag as bool? : null);
  }
}

/// Only the isolated preview entry overrides this; real API never accepts MOCK.
final nodeDemoModeProvider = Provider<bool>((_) => false);

List<NodeItem> parseNodes(Map<String, dynamic> data, {bool allowMock = false}) {
  final raw = data['nodes'];
  if (raw is! List || raw.length > 1000) throw const FormatException('线路列表不完整');
  final ids = <String>{};
  final result = <NodeItem>[];
  for (final value in raw) {
    if (value is! Map<String, dynamic>) throw const FormatException('线路资料无效');
    final node = NodeItem.fromJson(value, allowMock: allowMock);
    if (!ids.add(node.id)) throw const FormatException('线路编号重复');
    result.add(node);
  }
  return List<NodeItem>.unmodifiable(result);
}

List<NodeItem> parseEgress(Map<String, dynamic> data,
    {required bool platformSupported}) {
  final raw = data['egress'];
  if (raw is! List || raw.length > 1000) throw const FormatException('线路列表不完整');
  final ids = <String>{};
  final result = <NodeItem>[];
  for (final value in raw) {
    if (value is! Map<String, dynamic>) throw const FormatException('线路资料无效');
    final item =
        NodeItem.fromEgressJson(value, platformSupported: platformSupported);
    if (!ids.add(item.id)) throw const FormatException('线路编号重复');
    result.add(item);
  }
  return result;
}

List<NodeItem> parseWorldVPN(Map<String, dynamic> data,
    {required bool platformSupported}) {
  final raw = data['lines'];
  if (raw is! List || raw.length > 1000) {
    throw const FormatException('线路列表不完整');
  }
  final ids = <String>{};
  final result = <NodeItem>[];
  for (final value in raw) {
    if (value is! Map<String, dynamic>) {
      throw const FormatException('线路资料无效');
    }
    final item =
        NodeItem.fromWorldVPNJson(value, platformSupported: platformSupported);
    if (!ids.add(item.id)) throw const FormatException('线路编号重复');
    result.add(item);
  }
  return result;
}

/// 出口可由安卓与 Windows 的 Xray 内核连接；其他平台照样列出但标明不支持，不静默隐藏。
bool get egressPlatformSupported =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.windows);

/// 批发 WireGuard 走现有引擎：安卓原生隧道和 Windows 的 WireGuard 隧道。
bool get worldvpnPlatformSupported =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.windows);

/// 能不能连、套餐是几级。线路开不开放由它决定。
final _accessProvider = Provider.autoDispose<(bool, int)?>((ref) {
  final ent = ref.watch(meProvider).valueOrNull?['entitlement'];
  if (ent is! Map) return null;
  final tier = ent['tier'];
  return (ent['can_connect'] == true, tier is int ? tier : 0);
});

/// Each refresh reads a complete server snapshot; failures never become empty success.
/// 出口列表是后加的接口：只有「服务端尚未提供该接口」（40401）时视为没有出口，
/// 其余错误照常抛出，不把失败伪装成空列表。
final nodesProvider = FutureProvider.autoDispose<List<NodeItem>>((ref) async {
  final api = ref.watch(apiClientProvider);
  final demo = ref.watch(nodeDemoModeProvider);
  // 领了试用、付了款、兑了码，或者套餐到期：线路马上重新取，不等下一次定时刷新。
  ref.listen(_accessProvider, (old, now) {
    if (old != null && now != null && old != now) ref.invalidateSelf();
  });
  final d = await api.call('GET', '/v1/nodes');
  final nodes = parseNodes(d, allowMock: demo);
  if (demo) return nodes;
  List<NodeItem> egress;
  try {
    egress = parseEgress(await api.call('GET', '/v1/egress'),
        platformSupported: egressPlatformSupported);
  } on ApiException catch (e) {
    if (e.code != 40401) rethrow;
    egress = const [];
  }
  List<NodeItem> wholesale;
  try {
    wholesale = parseWorldVPN(await api.call('GET', '/v1/worldvpn/lines'),
        platformSupported: worldvpnPlatformSupported);
  } on ApiException catch (e) {
    // 50303：没配批发账号。40401：旧服务还没有这条路由。
    if (e.code != 40401 && e.code != 50303) rethrow;
    wholesale = const [];
  }
  return List<NodeItem>.unmodifiable([...nodes, ...egress, ...wholesale]);
});
