import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuhai_vpn/features/nodes/data/nodes_api.dart';
import 'package:yuhai_vpn/platform/vpn/egress_profile.dart';
import 'package:yuhai_vpn/platform/vpn/wireguard_profile.dart';
import 'package:yuhai_vpn/preview/lab.dart';
import 'package:yuhai_vpn/preview/scenario.dart';

/// 实测台给的线路要过得了正式的校验，不然自动测试一开始就连不上。
void main() {
  final key = base64Encode(List.filled(32, 7));
  final other = base64Encode(List.filled(32, 9));
  final raw = base64Url
      .encode(utf8.encode(jsonEncode({
        'lines': [
          {
            'id': 'e1',
            'name': '实测 SHADOWSOCKS',
            'code': 'SG',
            'city': '新加坡',
            'region': 'ASIA',
            'protocol': 'SHADOWSOCKS',
            'udp': true,
            'config': {
              'inbounds': [
                {'tag': 'tun-in', 'port': 0, 'protocol': 'tun'}
              ],
              'outbounds': [
                {'tag': 'proxy', 'protocol': 'shadowsocks'}
              ]
            }
          },
          {
            'id': 'w3',
            'name': '实测 WireGuard',
            'code': 'JP',
            'region': 'ASIA',
            'probe': ['10.0.2.2', 24081],
            'wg': {
              'endpoint': '10.0.2.2:24003',
              'server_public_key': key,
              'address': '10.66.0.2/32',
              'dns': ['1.1.1.1'],
              'mtu': 1280,
              'interface_private_key': other
            }
          },
        ]
      })))
      .replaceAll('=', '');

  test('没有实测台参数时还是示例数据', () {
    final s = DemoScenario.fromQuery(const {'account': 'trial'});
    expect(s.lab, isNull);
    expect(s.control, 0);
  });

  test('线路和连接材料能过正式的校验', () {
    final lab = DemoScenario.fromQuery({'lab': raw, 'control': '24555'}).lab!;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final egress = parseEgress(lab.answer('GET', '/v1/egress', null)!,
        platformSupported: true);
    expect(egress.single.available, isTrue);
    final wholesale = parseWorldVPN(
        lab.answer('GET', '/v1/worldvpn/lines', null)!,
        platformSupported: true);
    expect(wholesale.single.probePort, 24081);

    final now = DateTime.now().toUtc();
    final profile = EgressProfile.parseResponse(
        lab.answer('POST', '/v1/connect/egress', {'egress_id': 'e1'})!,
        egressId: 'e1',
        identity: 'YH888876:1',
        now: now);
    expect(profile.supportsUdp, isTrue);
    final wg = WireGuardProfile.parseIssued(
        lab.answer('POST', '/v1/connect/worldvpn', {'line_id': 'w3'})!,
        lineId: 'w3',
        identity: 'YH888876:1',
        now: now);
    expect(wg.endpoint, '10.0.2.2:24003');
  });

  test('诊断记下来给测试脚本看，别的接口不管', () {
    final lab = LabSetup.decode(raw)!;
    expect(lab.answer('POST', '/v1/connect/diagnostics', {'stage': 'x'}), {});
    expect(lab.diagnostics.single['stage'], 'x');
    expect(lab.answer('GET', '/v1/me', null), isNull);
  });
}
