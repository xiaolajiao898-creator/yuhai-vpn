import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:dio/dio.dart';

import '../core/network/api_client.dart';
import '../core/security/address_proof.dart';
import '../core/security/device_key.dart';
import '../core/storage/session_store.dart';
import '../features/settings/data/connection_preferences.dart';
import 'scenario.dart';

class PreviewPreferencesStorage implements ConnectionPreferencesStorage {
  PreviewPreferencesStorage([this._value = const ConnectionPreferences()]);
  ConnectionPreferences _value;
  @override
  Future<ConnectionPreferences> load() async => _value;
  @override
  Future<void> save(ConnectionPreferences preferences) async {
    _value = preferences;
  }
}

/// 只给演示入口用。没有真实账户，也不发任何请求。
class PreviewSessionStore extends SessionStore {
  PreviewSessionStore({bool signedIn = true})
      : _session = signedIn ? _demo : null;

  static const _demo = Session(
      accountNo: 'YH888876',
      deviceId: '1',
      accessToken: 'preview-only',
      refreshToken: 'preview-only',
      inviteCode: 'H7K2QM');
  Session? _session;
  String _uid = 'preview-device';
  @override
  Future<String?> deviceUid() async => _uid;
  @override
  Future<void> saveDeviceUid(String uid) async => _uid = uid;
  @override
  Future<Session?> session() async => _session;
  @override
  Future<void> saveSession(Session s) async => _session = s;
  @override
  Future<void> clearSession() async => _session = null;
}

class PreviewDeviceKey implements DeviceKey {
  @override
  Future<String> publicKeySpkiBase64() async => 'preview-only';
  @override
  Future<Uint8List> signDigest(Uint8List digest) async => Uint8List(64);
  @override
  Future<void> regenerate() async {}
}

/// 演示里签收款地址用的钥匙，每次打开现生成，和真的没有关系。
class DemoFundKey {
  DemoFundKey._(this._pair, this.publicKey);
  final SimpleKeyPair _pair;
  final String publicKey;
  static const id = 'demo';

  static Future<DemoFundKey> create() async {
    final pair = await Ed25519().newKeyPair();
    final pub = await pair.extractPublicKey();
    return DemoFundKey._(pair, base64Encode(pub.bytes));
  }

  Future<Map<String, dynamic>> proof(String network, String address,
      {bool broken = false}) async {
    final until =
        DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000 + 3600;
    final sig = await Ed25519().sign(
        utf8.encode(AddressProof.message(
            network, broken ? 'T${address.substring(1, 33)}x' : address, until)),
        keyPair: _pair);
    return {
      'key_id': id,
      'valid_until': until,
      'signature': base64Url.encode(sig.bytes).replaceAll('=', '')
    };
  }
}

class PreviewApi extends ApiClient {
  PreviewApi(PreviewSessionStore session, this.scenario, {this.fundKey})
      : super(
            // 演示不发请求。实测台要用它看手机自己有没有网，见 onlineProvider。
            baseUrl: scenario.lab?.server ?? 'https://preview.invalid',
            deviceKey: PreviewDeviceKey(),
            store: session,
            appVersion: '2.0.0+200',
            platform: 'WEB') {
    dio.interceptors.add(InterceptorsWrapper(
        onRequest: (options, handler) => handler.reject(DioException(
            requestOptions: options, error: '演示不发网络请求'))));
  }

  final DemoScenario scenario;
  final DemoFundKey? fundKey;
  final DateTime now = DateTime.now().toUtc();

  /// 波场链的示例地址，只在演示里出现。
  static const address = 'TKbBqAMUdGxNseYr92FYesZLiy9D9S5idf';

  final _removed = <String>{};
  String? _bound, _bindKey, _bindPayload;
  var _trialClaimed = false;
  late final _orderAt = DateTime.now().toUtc();
  var _amount = '50.030000', _plan = '年卡', _cancelled = false;

  String at(num days) =>
      now.add(Duration(minutes: (days * 1440).round())).toIso8601String();

  Map<String, dynamic> get _me {
    final (reason, plan, days) = switch (scenario.account) {
      DemoAccount.trial => (null, '免费试用', .81),
      DemoAccount.noPlan when _trialClaimed => (null, '免费试用', 1.0),
      DemoAccount.noPlan => ('NO_PLAN', null, null),
      DemoAccount.trialEnded => ('EXPIRED', '免费试用', -.2),
      DemoAccount.expired => ('EXPIRED', '季卡', -3.0),
      DemoAccount.quota => ('QUOTA_EXHAUSTED', '季卡', 12.0),
      DemoAccount.suspended => ('SUSPENDED', '季卡', 12.0),
      _ => (null, '季卡', 88.6),
    };
    final trial = plan == '免费试用';
    return {
      'account_no': 'YH888876',
      'login_address': scenario.legacy ? null : address,
      'status': reason == 'SUSPENDED' ? 'SUSPENDED' : 'ACTIVE',
      'backup_acknowledged': true,
      'balance': '0.000000',
      'pending_order': null,
      'security_notices': <dynamic>[],
      'announcements_unread': 0,
      'server_time': at(0),
      'entitlement': {
        'can_connect': reason == null,
        'blocked_reason': reason,
        'tier': plan == null ? 0 : 1,
        'plan_name': plan,
        'source': trial ? 'TRIAL' : 'PLAN',
        'is_trial': trial,
        'expire_at': days == null ? null : at(days),
        'device_count': plan == null ? 0 : 2 - _removed.length,
        'device_limit': plan == null ? 0 : 3,
        'period_quota_bytes':
            scenario.account == DemoAccount.quota ? 214748364800 : null,
        'period_used_bytes':
            scenario.account == DemoAccount.quota ? 214748364800 : 51754355917,
        'period_reset_at': days == null ? null : at(days),
        'traffic_packs': <dynamic>[]
      },
    };
  }

  static const _plans = [
    {
      'code': 'MONTH',
      'name': '月卡',
      'type': 'TIME',
      'tier': 1,
      'list_price': '6.000000',
      'duration_days': 30,
      'quota_bytes': null,
      'device_limit': 3,
      'badge': null
    },
    {
      'code': 'QUARTER',
      'name': '季卡',
      'type': 'TIME',
      'tier': 1,
      'list_price': '16.000000',
      'duration_days': 90,
      'quota_bytes': null,
      'device_limit': 3,
      'badge': null
    },
    {
      'code': 'YEAR',
      'name': '年卡',
      'type': 'TIME',
      'tier': 1,
      'list_price': '50.000000',
      'duration_days': 365,
      'quota_bytes': null,
      'device_limit': 3,
      'badge': '推荐'
    },
  ];

  /// 示例线路，只用来看界面，不代表真的开通了这些地方。
  static const _lines = [
    ('sg', 'SG', '新加坡', 'ASIA', 5),
    ('my', 'MY', '吉隆坡', 'ASIA', 2),
    ('hk', 'HK', '香港', 'ASIA', 4),
    ('tw', 'TW', '台北', 'ASIA', 2),
    ('th', 'TH', '曼谷', 'ASIA', 1),
    ('jp', 'JP', '东京', 'ASIA', 4),
    ('kr', 'KR', '首尔', 'ASIA', 2),
    ('au', 'AU', '悉尼', 'OCEANIA', 1),
    ('de', 'DE', '法兰克福', 'EUROPE', 3),
    ('gb', 'GB', '伦敦', 'EUROPE', 2),
    ('fr', 'FR', '巴黎', 'EUROPE', 1),
    ('us', 'US', '洛杉矶', 'AMERICAS', 6),
  ];

  Map<String, dynamic> _node(String id, String host, String name, String code,
          String city, String region,
          {bool up = true, int load = 30, bool best = false}) =>
      {
        'id': id,
        'name': name,
        'country_code': code,
        'city': city,
        'region': region,
        'available': up,
        'locked_reason': up ? null : 'MAINTENANCE',
        'load': up ? load : null,
        'is_recommended': best,
        'probe': up ? {'host': '$host.invalid', 'port': 443} : null,
        'protocols': up ? ['MOCK'] : <String>[]
      };

  Map<String, dynamic> _page(
      List<Map<String, dynamic>> items, Map<String, List<String>> query) {
    if (scenario.empty) items = const [];
    final start = int.tryParse(query['cursor']?.firstOrNull ?? '') ?? 0;
    final end = (start + 20).clamp(0, items.length);
    return {
      'items': items.sublist(start.clamp(0, items.length), end),
      'next_cursor': end < items.length ? '$end' : null
    };
  }

  Future<Map<String, dynamic>> _order(String no) async {
    final status = _cancelled
        ? 'CANCELLED'
        : switch (scenario.pay) {
            DemoPay.confirming => 'CONFIRMING',
            DemoPay.paid => 'PAID',
            DemoPay.completed || DemoPay.credited => 'COMPLETED',
            DemoPay.expired => 'EXPIRED',
            DemoPay.cancelled => 'CANCELLED',
            _ => 'PENDING',
          };
    return {
      'order_no': no,
      'order_type': 'PLAN',
      'status': status,
      'status_hint':
          scenario.pay == DemoPay.review ? 'EXCEPTION_REVIEW' : null,
      'pay_method': 'USDT_TRC20',
      'plan_name': _plan,
      'base_amount': _amount,
      'pay_amount': _amount,
      'network': 'TRON',
      'receive_address': address,
      'address_proof': scenario.pay == DemoPay.unsigned || fundKey == null
          ? null
          : await fundKey!.proof('TRON', address,
              broken: scenario.pay == DemoPay.bad),
      'fulfillment_result': scenario.pay == DemoPay.credited
          ? 'CREDITED_TO_BALANCE'
          : 'PLAN_GRANTED',
      'expires_at':
          _orderAt.add(const Duration(minutes: 14, seconds: 31)).toIso8601String(),
      'completed_at': null,
      'created_at': _orderAt.toIso8601String(),
      'server_time': DateTime.now().toUtc().toIso8601String()
    };
  }

  @override
  Future<Map<String, dynamic>> call(String method, String path,
      {Map<String, dynamic>? json,
      Map<String, List<String>> query = const {},
      bool sign = false,
      String? idempotencyKey,
      bool retrying = false,
      Session? expectedSession,
      Duration? timeout}) async {
    await Future<void>.delayed(const Duration(milliseconds: 60));
    if (await store.session() == null) {
      throw ApiException(40101, '请先登录');
    }
    final fromLab = scenario.lab?.answer(method, path, json);
    if (fromLab != null) return fromLab;
    if (scenario.broken ||
        const {DemoNet.offline, DemoNet.server, DemoNet.dns}
            .contains(scenario.net)) {
      throw DioException(
          requestOptions: RequestOptions(path: path), error: '演示断网');
    }
    switch ((method, path)) {
      case ('GET', '/v1/me'):
        return _me;
      case ('GET', '/v1/traffic/daily'):
        final count = int.tryParse(query['days']?.firstOrNull ?? '') ?? 30;
        return {
          'days': [for (var i = 0; i < count; i++) _day(count - 1 - i)]
        };
      case ('GET', '/v1/devices'):
        return {
          'device_limit': 3,
          'devices': [
            {
              'id': '1',
              'display_name': '小米 15 Pro',
              'platform': 'ANDROID',
              'model': '小米 15 Pro',
              'is_current': true,
              'last_seen_at': at(0),
              'created_at': at(-30)
            },
            if (!_removed.contains('2') && !scenario.empty)
              {
                'id': '2',
                'display_name': 'DESKTOP-7K2Q',
                'platform': 'WINDOWS',
                'model': 'Windows 11',
                'is_current': false,
                'last_seen_at': at(-.2),
                'created_at': at(-12)
              },
          ]
        };
      case ('DELETE', '/v1/devices/2'):
        _removed.add('2');
        return {};
      case ('POST', '/v1/auth/logout'):
      case ('POST', '/v1/account/password'):
      case ('POST', '/v1/account/backup-ack'):
        return {};
      case ('GET', '/v1/trial'):
        final fresh =
            scenario.account == DemoAccount.noPlan && !_trialClaimed;
        return {
          'enabled': true,
          'eligible': fresh,
          'status': fresh ? 'available' : 'used',
          'reason': fresh ? null : 'USED',
          'tier': 1,
          'device_limit': 3,
          'unlimited_traffic': true,
          'duration_hours': 24
        };
      case ('POST', '/v1/trial'):
        _trialClaimed = true;
        return {
          'status': 'granted',
          'expire_at': at(1),
          'tier': 1,
          'device_limit': 3,
          'unlimited_traffic': true,
          'duration_hours': 24,
          'active': true
        };
      case ('GET', '/v1/nodes'):
        return {
          'nodes': [
            for (final (id, code, city, region, n) in _lines)
              for (var i = 1; i <= n; i++)
                _node('$id$i', '$id$i', '$city ${i.toString().padLeft(2, '0')}',
                    code, city, region,
                    up: !(id == 'de' && i == 3) && id != 'gb',
                    load: 18 + (i * 23 + code.codeUnitAt(0)) % 60,
                    best: id == 'sg' && i == 1),
            _node('e1', 'sg4', '新加坡 TCP', 'SG', '新加坡', 'ASIA', load: 21),
          ]
        };
      case ('GET', '/v1/plans'):
        return {'plans': scenario.empty ? <dynamic>[] : _plans};
      case ('POST', '/v1/plans/quote'):
        final p = _plans.firstWhere((p) => p['code'] == json?['plan_code']);
        _plan = p['name']! as String;
        final renew = scenario.account == DemoAccount.active;
        return {
          'quote_id': 'demo-${p['code']}',
          'plan': {'name': p['name']},
          'change_type': renew ? 'RENEW' : 'NEW',
          'base_amount': p['list_price'],
          'lines': [
            {'label': p['name'], 'amount': p['list_price']}
          ],
          'balance_available': '0.000000',
          'new_expire_at':
              at((renew ? 88.6 : 0) + (p['duration_days']! as int)),
          'expires_at': now.add(const Duration(minutes: 15)).toIso8601String()
        };
      case ('POST', '/v1/orders'):
        final code = '${json?['quote_id']}'.replaceFirst('demo-', '');
        final p = _plans.firstWhere((p) => p['code'] == code);
        _amount = '${(p['list_price']! as String).split('.').first}.030000';
        return _order('YH20261223-4821');
      case ('GET', '/v1/orders'):
        final open = await _order('YH20261223-4821');
        return _page([
          open,
          for (final (i, days, name, amount, status, method) in const [
            (1, 92, '季卡', '16.020000', 'COMPLETED', 'USDT_TRC20'),
            (2, 123, '月卡', '6.010000', 'COMPLETED', 'USDT_TRC20'),
            (3, 124, '月卡', '6.040000', 'EXPIRED', 'USDT_TRC20'),
          ])
            {
              'order_no': 'YH2026-$i',
              'order_type': 'PLAN',
              'status': status,
              'pay_method': method,
              'plan_name': name,
              'base_amount': amount,
              'pay_amount': amount,
              'fulfillment_result': 'PLAN_GRANTED',
              'chain': status == 'COMPLETED'
                  ? {'tx_hash': 'a91f' * 16}
                  : null,
              'expires_at': at(-days),
              'completed_at': at(-days),
              'created_at': at(-days),
              'server_time': at(0)
            },
        ], query);
      case ('POST', '/v1/redeem-codes'):
        if ('${json?['code']}'.length < 8) {
          throw ApiException(40401, '兑换码不对，请核对后再试');
        }
        return {
          'card_name': '月卡',
          'duration_days': 30,
          'tier': 1,
          'device_limit': 3,
          'unlimited_traffic': true,
          'expire_at': at(118.6),
          'extended': true
        };
      case ('GET', '/v1/invite'):
        return {
          'invite_code': 'H7K2QM',
          'invite_url': 'https://yhvpn.io/?invite=H7K2QM',
          'binding_enabled': true,
          'rewards_enabled': true,
          'can_bind': _bound == null,
          'bind_status': _bound == null ? 'AVAILABLE' : 'BOUND',
          'bind_deadline': at(2),
          'stats': {
            'invited': scenario.empty ? 0 : 4,
            'paid': scenario.empty ? 0 : 2,
            'rewards_pending': scenario.empty ? 0 : 1,
            'rewards_released': scenario.empty ? 0 : 1
          },
          'rules': '朋友用你的邀请码注册，第一次付款之后，你们各得 7 天。奖励要过 3 天冻结期再发放。（示例规则）'
        };
      case ('POST', '/v1/invite/bind'):
        final code = '${json?['code']}';
        final payload = '$code:${json?['method']}';
        if (_bindKey == idempotencyKey) {
          if (_bindPayload != payload) throw ApiException(40901, '内容变了');
        } else {
          if (_bound != null) throw ApiException(40903, '已经绑过');
          if (code == '222222') throw ApiException(40402, '没有这个码');
          _bound = code;
          _bindKey = idempotencyKey;
          _bindPayload = payload;
        }
        return {'bound': true, 'reward_description': '邀请关系记下了。第一次付款之后，你们各得 7 天。'};
      case ('GET', '/v1/invite/rewards'):
        return _page([
          for (final (i, kind, status, days) in const [
            (1, 'DAYS', 'PENDING', 1),
            (2, 'DAYS', 'RELEASED', 21),
            (3, 'BALANCE', 'RELEASED', 40),
            (4, 'DAYS', 'REJECTED', 66),
          ])
            {
              'id': '$i',
              'role': 'INVITER',
              'is_example': true,
              'kind': kind,
              'days': kind == 'DAYS' ? 7 : null,
              'amount': kind == 'BALANCE' ? '3.000000' : null,
              'status': status,
              'created_at': at(-days),
              'release_at': status == 'PENDING' ? at(2) : at(-days + 3)
            },
        ], query);
      case ('GET', '/v1/balance/ledger'):
        return _page([
          for (var i = 0; i < 23; i++)
            {
              'id': '${100 - i}',
              'kind': i.isEven ? 'INVITE_REWARD' : 'PURCHASE',
              'amount': i.isEven ? '3.000000' : '-3.000000',
              'note': '示例',
              'created_at': at(-i * 9)
            },
        ], query);
      case ('GET', '/v1/entitlements/ledger'):
        return _page([
          {
            'id': '2',
            'kind': 'RENEW',
            'seconds_delta': 7776000,
            'note': '季卡',
            'created_at': at(-1.4)
          },
          {
            'id': '1',
            'kind': 'TRIAL',
            'seconds_delta': 86400,
            'note': '免费试用',
            'created_at': at(-3)
          },
        ], query);
    }
    if (method == 'POST' && path.endsWith('/cancel')) {
      _cancelled = true;
      return _order(path.split('/')[3]);
    }
    if (method == 'GET' && path.startsWith('/v1/orders/')) {
      return _order(path.split('/').last);
    }
    throw ApiException(40001, '演示里没有这一步');
  }

  Future<Map<String, dynamic>> _login() async => {
        'account_no': 'YH888876',
        'device_id': '1',
        'invite_code': 'H7K2QM',
        'tokens': {
          'access_token': 'preview-only',
          'refresh_token': 'preview-only'
        }
      };

  @override
  Future<Map<String, dynamic>> selfSigned(String path, Map<String, dynamic> json,
      {String? idempotencyKey}) async {
    await Future<void>.delayed(const Duration(milliseconds: 700));
    if (json['password'] == 'full1234') {
      throw ApiException(40902, '设备已满', details: {
        'device_limit': 3,
        'restore_ticket': 'demo',
        'devices': [
          {'id': '7', 'display_name': '小米 15 Pro', 'platform': 'ANDROID', 'last_seen_at': at(-.1)},
          {'id': '8', 'display_name': 'DESKTOP-7K2Q', 'platform': 'WINDOWS', 'last_seen_at': at(-2)},
          {'id': '9', 'display_name': '', 'platform': 'ANDROID', 'last_seen_at': null},
        ]
      });
    }
    if (json['password'] == 'wrong123') throw ApiException(40113, '');
    if (path.endsWith('/complete')) throw ApiException(40910, '还没到账');
    return _login();
  }

  @override
  Future<Map<String, dynamic>> postPublic(
      String path, Map<String, dynamic> json) async {
    await Future<void>.delayed(const Duration(milliseconds: 400));
    return {
      'challenge_id': 'demo',
      'pay_to': address,
      'amount': '1.048213',
      'expires_at':
          DateTime.now().add(const Duration(minutes: 30)).toIso8601String()
    };
  }

  @override
  Future<void> refresh() async {}

  @override
  Future<Map<String, dynamic>> getPublic(String path,
          {Map<String, List<String>> query = const {}}) async =>
      throw ApiException(40401, '还没有发布新版本');

  Map<String, dynamic> _day(int age) {
    const wave = [8.4, 11.6, 6.1, 7.9, 2.2, 5.4, 3.1, 9.2, 4.4, 6.8];
    final total = scenario.empty
        ? 0
        : (wave[age % wave.length] * (1 - (age ~/ 10) * .18) * 1073741824)
            .round();
    final first = total * 7 ~/ 10;
    return {
      'date': at(-age).substring(0, 10),
      'up_bytes': total ~/ 9,
      'down_bytes': total - total ~/ 9,
      'by_device': [
        {'device_id': '1', 'bytes': first},
        {'device_id': age > 18 ? '3' : '2', 'bytes': total - first}
      ]
    };
  }

  @override
  Future<(Map<String, dynamic>?, String?)> getIfChanged(String path,
          {String? etag}) async =>
      (await call('GET', path), null);
}
