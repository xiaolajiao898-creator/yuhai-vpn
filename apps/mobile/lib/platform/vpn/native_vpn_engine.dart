import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'egress_profile.dart';
import 'vpn_engine.dart';
import 'wireguard_profile.dart';

/// Method channel `yuhai/vpn`, event channel `yuhai/vpn/events`.
/// publicKey({identity}) -> base64 public key; prepare() -> bool;
/// connect(WireGuardProfile.nativeArguments(generation)) -> null;
/// disconnect({generation}) -> null, only after the tunnel is down;
/// probe({host, port, timeoutMs}) -> milliseconds or null.
/// describe({line, place}) -> null：接下来要连的线路，原生那边写进通知栏，也留给下次打开的界面认。
/// adopt({generation}) -> 还在跑的隧道接到这个界面上，见 [NativeVpnEngine.adopt]。
/// connectXray(EgressProfile.nativeArguments(generation)) -> null（出口线路）。
/// 两种线路在原生侧走同一个内核、同一个系统 VPN 接口，共用代次；「connected」都只在
/// 经线路的真实 HTTPS 请求成功后上报，handshakeAt 为该请求成功时间。见 docs/安卓客户端.md。
///
/// Every tunnel event includes identity and generation. Status events use
/// {type: 'status', status: 'connecting'|'connected'|'reconnecting'|
/// 'disconnecting'|'disconnected', handshakeConfirmed: true and handshakeAt:
/// UTC ISO8601 from a current-session handshake for connected}.
/// Stats events use {type: 'stats', upBytes, downBytes, upSpeed, downSpeed,
/// since: epochMilliseconds}. Error events use {type: 'error', code}.
/// {type: 'stopped'} 没有身份和代次：用户在通知栏上点了「断开」，原生那边已经断开。
/// Native code must serialize connection mutations, reject older generations,
/// isolate keys by identity, and never return/log its private key.
class NativeVpnEngine implements WireGuardVpnEngine {
  NativeVpnEngine({
    MethodChannel methodChannel = const MethodChannel('yuhai/vpn'),
    EventChannel eventChannel = const EventChannel('yuhai/vpn/events'),
    Stream<dynamic>? events,
    DateTime Function()? now,
    int Function()? nextGeneration,
    bool? onAndroid,
  })  : _methods = methodChannel,
        _android = onAndroid ?? (!kIsWeb && Platform.isAndroid),
        _now = now ?? DateTime.now,
        _nextGeneration = nextGeneration ?? _allocateGeneration {
    _events = (events ?? eventChannel.receiveBroadcastStream()).listen(
      _event,
      onError: (Object _) {
        if (!_disposed && _identity != null) {
          _failure('ENGINE_UNAVAILABLE');
        }
      },
    );
  }

  static int _sequence = 0;
  static int _allocateGeneration() => ++_sequence;
  final int Function() _nextGeneration;
  final MethodChannel _methods;
  final bool _android;
  final DateTime Function() _now;
  final _status = StreamController<VpnStatus>.broadcast();
  final _stats = StreamController<VpnStats>.broadcast();
  final _failures = StreamController<VpnFailure>.broadcast();
  final _stopped = StreamController<void>.broadcast();
  late final StreamSubscription<dynamic> _events;
  int _generation = 0;
  bool _disposed = false;
  String? _identity;
  DateTime? _startedAt;
  VpnStatus _current = VpnStatus.disconnected;
  Timer? _handshakeTimeout;

  /// 断网保护。由连接控制器在每次连接前通过 [applyPolicy] 设定，默认开启。
  bool _leakProtect = true;

  @override
  bool get canProbe => !_disposed;
  @override
  Stream<VpnStatus> get status => _status.stream;
  @override
  Stream<VpnStats> get stats => _stats.stream;
  @override
  Stream<VpnFailure> get failures => _failures.stream;

  /// 用户在通知栏上点了「断开」。原生那边已经断开了，界面和自动重连要跟着停下来。
  Stream<void> get stopped => _stopped.stream;

  void _set(VpnStatus status) {
    if (_disposed) return;
    _current = status;
    _status.add(status);
  }

  static VpnFailure failureFor(String? code) => switch (code) {
        'PERMISSION_DENIED' =>
          const VpnFailure('PERMISSION_DENIED', '未获得 VPN 连接权限'),
        'HANDSHAKE_TIMEOUT' =>
          const VpnFailure('HANDSHAKE_TIMEOUT', '线路握手超时，请重试或更换线路'),
        'PROFILE_INVALID' =>
          const VpnFailure('PROFILE_INVALID', '线路连接资料无效，请换一条线路或联系客服'),
        'PROFILE_EXPIRED' =>
          const VpnFailure('PROFILE_EXPIRED', '连接资料已过期，请重新连接'),
        'NETWORK_UNAVAILABLE' =>
          const VpnFailure('NETWORK_UNAVAILABLE', '网络暂不可用，请检查网络后重试'),
        'DISCONNECT_FAILED' =>
          const VpnFailure('DISCONNECT_FAILED', '断开未获确认，请重试'),
        'ENGINE_UNAVAILABLE' =>
          const VpnFailure('ENGINE_UNAVAILABLE', '当前安装包未启用 VPN 引擎'),
        'ENGINE_NATIVE' => const VpnFailure('ENGINE_NATIVE',
            '当前设备无法加载 VPN 内核。电脑模拟器请安装带 x86_64 的测试包后再连接'),
        'VPN_REVOKED' =>
          const VpnFailure('VPN_REVOKED', 'VPN 已被系统或其他 VPN 应用接管，请重新连接'),
        'VPN_LOST' => const VpnFailure(
            'VPN_LOST', '手机把 App 清掉过，VPN 也停了，再点一次就连上。老是这样，看连接设置里的「锁屏后老是断开」'),
        _ => const VpnFailure('CONNECT_FAILED', 'VPN 连接失败，请重试'),
      };

  void _failure(String? code) {
    if (_disposed) return;
    _handshakeTimeout?.cancel();
    _failures.add(failureFor(code));
    _set(VpnStatus.error);
  }

  Future<T?> _invoke<T>(String method, [Map<String, Object>? arguments]) async {
    if (_disposed) throw failureFor('ENGINE_UNAVAILABLE');
    try {
      return await _methods.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      throw failureFor('ENGINE_UNAVAILABLE');
    } on PlatformException catch (e) {
      throw failureFor(e.code);
    }
  }

  @override
  Future<String> publicKey(String identity) async {
    if (!validVpnIdentity(identity)) throw const FormatException('VPN 身份无效');
    final result = await _invoke<String>('publicKey', {'identity': identity});
    if (!validWireGuardPublicKey(result)) {
      throw const FormatException('VPN 设备公钥无效');
    }
    return result!;
  }

  @override
  Future<bool> prepare() async => await _invoke<bool>('prepare') == true;

  @override
  Future<void> connect(ConnectProfile profile) async {
    final String method, identity;
    final DateTime expiresAt;
    final Map<String, Object> Function(int) arguments;
    if (profile is WireGuardProfile && profile.protocol == 'WIREGUARD') {
      method = 'connect';
      identity = profile.identity;
      expiresAt = profile.expiresAt;
      arguments = profile.nativeArguments;
    } else if (profile is EgressProfile) {
      method = 'connectXray';
      identity = profile.identity;
      expiresAt = profile.expiresAt;
      arguments = profile.nativeArguments;
    } else {
      throw const FormatException('原生引擎只接受已验证的连接配置');
    }
    if (!expiresAt.isAfter(_now())) throw failureFor('PROFILE_EXPIRED');
    final generation = _generation = _nextGeneration();
    _identity = identity;
    _startedAt = _now();
    _set(VpnStatus.connecting);
    _armHandshakeTimeout(generation);
    try {
      await _invoke<void>(method, arguments(generation));
      // Accepted configuration is not proof of a successful handshake.
    } catch (_) {
      if (!_disposed && generation == _generation) {
        _handshakeTimeout?.cancel();
        _set(VpnStatus.error);
      }
      rethrow;
    }
  }

  void _armHandshakeTimeout(int generation) {
    _handshakeTimeout?.cancel();
    _handshakeTimeout = Timer(const Duration(seconds: 30), () {
      if (_disposed ||
          generation != _generation ||
          (_current != VpnStatus.connecting &&
              _current != VpnStatus.reconnecting)) {
        return;
      }
      if (canRecover && _leakProtect) {
        // 断网保护开着：超时不等于用户断开，不能整条拆掉（那会把流量放回本地网络）。
        // 让黑洞接口接管，再报超时，由连接控制器决定重连还是继续拦着。
        unawaited(holdTraffic().whenComplete(() {
          if (!_disposed && generation == _generation) {
            _failure('HANDSHAKE_TIMEOUT');
          }
        }));
        return;
      }
      // Invalidate late native handshakes before requesting teardown.
      final stopped = disconnect();
      final stoppingGeneration = _generation;
      unawaited(stopped.then((_) {
        if (!_disposed && stoppingGeneration == _generation) {
          _failure('HANDSHAKE_TIMEOUT');
        }
      }).catchError((Object _) {
        if (!_disposed && stoppingGeneration == _generation) {
          _failure('DISCONNECT_FAILED');
        }
      }));
    });
  }

  @override
  Future<void> disconnect() async {
    final generation = _generation = _nextGeneration();
    _handshakeTimeout?.cancel();
    _set(VpnStatus.disconnecting);
    try {
      await _invoke<void>('disconnect', {'generation': generation});
    } catch (_) {
      if (!_disposed && generation == _generation) {
        _failure('DISCONNECT_FAILED');
      }
      rethrow;
    }
    if (!_disposed && generation == _generation) {
      _identity = null;
      _set(VpnStatus.disconnected);
    }
  }

  @override
  Future<int?> probe(String host, int port,
      {Duration timeout = const Duration(seconds: 2)}) async {
    if (_disposed ||
        !validVpnHost(host) ||
        port < 1 ||
        port > 65535 ||
        timeout.inMilliseconds < 1 ||
        timeout.inSeconds > 10) {
      return null;
    }
    try {
      final result = await _invoke<int>('probe', {
        'host': host,
        'port': port,
        'timeoutMs': timeout.inMilliseconds,
      }).timeout(timeout + const Duration(milliseconds: 250));
      return result != null && result >= 0 && result <= timeout.inMilliseconds
          ? result
          : null;
    } catch (_) {
      return null;
    }
  }

  @override
  bool get canRecover => _android;

  /// 内核连服务器的连接没有绑在哪个网络上，系统现在用哪个就走哪个：WireGuard 的下一个包就从新网络出去，
  /// 服务器自己认得；别的协议，新开的连接走新网络。
  @override
  bool get roams => _android;

  @override
  Future<void> applyPolicy({required bool leakProtect}) async {
    _leakProtect = leakProtect;
    if (!canRecover) return;
    try {
      await _invoke<void>('setLeakProtect', {'enabled': leakProtect});
    } catch (_) {}
  }

  @override
  Future<int?> probeTunnel() async {
    if (!canRecover) return null;
    try {
      final result = await _invoke<int>('probeTunnel', {})
          .timeout(const Duration(seconds: 8));
      if (result == null || result < 0 || result > 15000) return null;
      return result;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> holdTraffic() async {
    if (!canRecover) return false;
    try {
      return await _invoke<bool>('holdTraffic', {}) == true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> holding() async {
    if (!canRecover) return false;
    try {
      final raw = await _invoke<Map<Object?, Object?>>('activeState', {})
          .timeout(const Duration(seconds: 5));
      return raw?['held'] == true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> releaseTraffic() async {
    if (!canRecover) return;
    try {
      await _invoke<void>('releaseTraffic', {});
    } catch (_) {}
  }

  /// 接下来要连的是哪条线路，[connect] 之前调。原生那边把地名写在通知栏上，编号留给 [adopt]。
  void describe(String line, String place) {
    if (!canRecover) return;
    unawaited(_invoke<void>('describe', {'line': line, 'place': place})
        .catchError((Object _) {}));
  }

  /// 界面刚打开时调一次。从最近任务划掉 App 不会断开 VPN，隧道或断网保护的黑洞接口可能还在：
  /// 在的话接到这个界面上，时长、流量、掉线这些事件接着收得到。
  /// tunnel：内核在跑；held：只剩没人读的接口拦着流量；lost：连着的时候整个 App 被清掉，VPN 没能自己回来；
  /// line：连的是哪条线路。拿不到时返回 null。
  Future<({bool tunnel, bool connected, bool held, bool lost, String? line})?>
      adopt() async {
    if (!canRecover) return null;
    final generation = _generation = _nextGeneration();
    try {
      final raw = await _invoke<Map<Object?, Object?>>(
              'adopt', {'generation': generation})
          // 原生那边可能正在自己连回去，要等它把内核开起来。
          .timeout(const Duration(seconds: 12));
      if (_disposed || generation != _generation) return null; // 用户已经点了连接
      final tunnel = raw?['tunnel'];
      final connected = raw?['connected'];
      final held = raw?['held'];
      final identity = raw?['identity'];
      final line = raw?['line'];
      final since = raw?['since'];
      if (tunnel is! bool || connected is! bool || held is! bool) return null;
      if (tunnel && identity is String) {
        _identity = identity;
        _startedAt = since is int && since > 0
            ? DateTime.fromMillisecondsSinceEpoch(since, isUtc: true)
            : _now();
        _current = connected ? VpnStatus.connected : VpnStatus.connecting;
      } else {
        _identity = null;
      }
      return (
        tunnel: tunnel,
        connected: connected,
        held: held,
        lost: raw?['lost'] == true,
        line: line is String ? line : null
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<int> networkEpoch() async {
    if (!canRecover) return 0;
    try {
      return await _invoke<int>('networkEpoch', {}) ?? 0;
    } catch (_) {
      return 0;
    }
  }

  void _event(dynamic value) {
    if (!_disposed && value is Map && value['type'] == 'stopped') {
      _stopped.add(null);
      return;
    }
    if (_disposed ||
        value is! Map ||
        _identity == null ||
        value['identity'] != _identity ||
        value['generation'] != _generation) {
      return;
    }
    switch (value['type'] ?? (value.containsKey('status') ? 'status' : null)) {
      case 'status':
        if (value['status'] == 'error') {
          _failure(value['code'] is String ? value['code'] : null);
          return;
        }
        final status = switch (value['status']) {
          'connecting' => VpnStatus.connecting,
          'connected' when _confirmedHandshake(value) => VpnStatus.connected,
          'reconnecting' => VpnStatus.reconnecting,
          'disconnecting' => VpnStatus.disconnecting,
          'disconnected' => VpnStatus.disconnected,
          _ => null,
        };
        if (status == null || _current == VpnStatus.error) return;
        if (status == VpnStatus.connected || status == VpnStatus.disconnected) {
          _handshakeTimeout?.cancel();
        }
        if (status == VpnStatus.disconnected) _identity = null;
        if (status == VpnStatus.reconnecting &&
            _current != VpnStatus.reconnecting) {
          _startedAt = _now();
          _armHandshakeTimeout(_generation);
        }
        _set(status);
      case 'error':
        _failure(value['code'] is String ? value['code'] : null);
      case 'stats':
        if (_current != VpnStatus.connected) return;
        const fields = ['upBytes', 'downBytes', 'upSpeed', 'downSpeed'];
        if (fields.any((key) => value[key] is! int || value[key] < 0)) return;
        final rawSince = value['since'];
        final since =
            rawSince is int && rawSince > 0 && rawSince < 8640000000000000
                ? DateTime.fromMillisecondsSinceEpoch(rawSince, isUtc: true)
                : null;
        if (since == null ||
            since.isAfter(_now().add(const Duration(seconds: 5)))) {
          return;
        }
        _stats.add(VpnStats(
            upBytes: value['upBytes'],
            downBytes: value['downBytes'],
            upSpeed: value['upSpeed'],
            downSpeed: value['downSpeed'],
            since: since));
    }
  }

  bool _confirmedHandshake(Map value) {
    final raw = value['handshakeAt'];
    final handshake = raw is String ? DateTime.tryParse(raw) : null;
    return value['handshakeConfirmed'] == true &&
        handshake != null &&
        _startedAt != null &&
        !handshake.isBefore(_startedAt!.subtract(const Duration(seconds: 1))) &&
        !handshake.isAfter(_now().add(const Duration(seconds: 5)));
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _generation = _nextGeneration();
    _handshakeTimeout?.cancel();
    unawaited(_events.cancel());
    unawaited(_methods.invokeMethod<void>(
        'disconnect', {'generation': _generation}).catchError((Object _) {}));
    unawaited(_status.close());
    unawaited(_stats.close());
    unawaited(_failures.close());
    unawaited(_stopped.close());
  }
}
