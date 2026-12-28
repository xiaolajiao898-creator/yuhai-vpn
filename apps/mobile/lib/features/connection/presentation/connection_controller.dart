import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/providers.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/reachable.dart';
import '../../../core/storage/session_store.dart';
import '../../../platform/vpn/egress_profile.dart';
import '../../../platform/vpn/native_vpn_engine.dart';
import '../../../platform/vpn/tunnel_diagnostic.dart';
import '../../../platform/vpn/tunnel_host_pins.dart';
import '../../../platform/vpn/unavailable_vpn_engine.dart';
import '../../../platform/vpn/vpn_engine.dart';
import '../../../platform/vpn/windows_wireguard_engine.dart';
import '../../../platform/vpn/windows_xray_engine.dart';
import '../../home/data/access_state.dart';
import '../../home/data/me_api.dart';
import '../../nodes/data/auto_select.dart';
import '../../nodes/data/countries.dart';
import '../../nodes/data/node_selection.dart';
import '../../nodes/data/node_shortcuts.dart';
import '../../nodes/data/nodes_api.dart';
import '../../nodes/data/node_probe.dart';
import '../../onboarding/presentation/onboarding_controller.dart';
import '../../settings/data/connection_preferences.dart';
import '../data/connection_api.dart';
import '../data/diagnostic_outbox.dart';
import '../data/session_guard.dart';

final vpnDemoModeProvider = Provider<bool>((_) => false);

/// 没有可用的 WireGuard 节点时，Windows 不调用 WireGuard 引擎。
bool windowsWireGuardSelectable(Iterable<NodeItem> nodes) => nodes.any((node) =>
    node.available && !node.isEgress && node.protocols.contains('WIREGUARD'));

final vpnEngineProvider = Provider<VpnEngine>((ref) {
  if (kIsWeb) return UnavailableVpnEngine();
  switch (defaultTargetPlatform) {
    case TargetPlatform.windows:
      // 出口走随包的 Xray。WireGuard 引擎留着，但列表里没有 WireGuard 节点时不会被调用。
      final wireGuard = WindowsWireGuardEngine();
      // tunnelHosts：断网保护拦着时系统查不了域名，用之前查到的服务器地址（见 tunnel_host_pins.dart）。
      final engine = WindowsXrayEngine(
          wireGuard: wireGuard,
          allowWireGuard: true,
          tunnelHosts: TunnelHostMemory());
      ref.onDispose(engine.dispose);
      return engine;
    case TargetPlatform.android:
    case TargetPlatform.iOS:
    case TargetPlatform.macOS:
      // macOS 与 iOS 共用同一套方法通道协议；原生隧道扩展未打包时会报「未启用 VPN 引擎」。
      final engine = NativeVpnEngine();
      ref.onDispose(engine.dispose);
      return engine;
    default:
      return UnavailableVpnEngine();
  }
});
final connectionFailureProvider = StateProvider<VpnFailure?>((_) => null);

/// 本次连接的如实提示（例如所选出口不支持 UDP，或「重连中 / 已切换线路 / 已保护」）。
final connectionNoticeProvider = StateProvider<String?>((_) => null);

/// 正在连或已经连上的那条线路。自动选择时，界面靠它说清楚连到了哪里；断开后清空。
final activeLineProvider = StateProvider<NodeItem?>((_) => null);

/// 本地网络是否真的被拦住。只有引擎回执成功才为 true，界面才能说「已保护」。
final trafficHeldProvider = StateProvider<bool>((_) => false);

/// 设备自己有没有网：不经隧道，直接连一下我们的服务器（只建立连接，什么都不发）。连不上的话，重连、
/// 换线路也一样要先问服务器，都是白忙。
///
/// null 是分不清：Windows 上隧道连着的时候，本程序的请求也进隧道。
final onlineProvider = Provider<Future<bool?> Function()>((ref) {
  final engine = ref.watch(vpnEngineProvider);
  if (engine is! NativeVpnEngine || !engine.canRecover) return () async => null;
  // 安卓的隧道把本应用排除在外，直接连就是走手机自己的网络。
  return () =>
      reachable(Uri.parse(ref.read(apiClientProvider).dio.options.baseUrl));
});

/// 重连也解决不了的失败：账户、套餐、权限、系统撤销。遇到就停止自动重连；
/// 断网保护开着时流量继续拦着，直到用户点「断开」。
const _fatalFailures = {
  'VPN_REVOKED',
  'NO_PLAN',
  // 套餐或试用到期：续费、兑换之前换线重连都没用。
  'EXPIRED',
  'AUTH_REQUIRED',
  'ACCOUNT_DISABLED',
  'PERMISSION_DENIED',
  'QUOTA_EXHAUSTED',
  // 设备数已满（自建线路的设备上限，或批发侧拒绝第 4 条 peer）：换线重试也不会好，
  // 继续重连只会反复打批发接口。
  'DEVICE_LIMIT',
};

/// 连续 3 条不同线路都握手超时，多半是当前网络拦了 UDP（WireGuard 走 UDP）。
const udpBlockedHint = '当前网络可能拦截了 UDP，请换网络或用手机热点';
const _udpHintAfterLines = 3;

class ConnectionController extends Notifier<VpnStatus> {
  var _generation = 0;
  var _disposed = false;
  var _acceptEngineEvents = false;

  /// 探测失败后的试连已经把配置交给引擎，但握手结果还没回来。界面销毁时也要拆隧道。
  var _connectInFlight = false;

  /// 本设备可能还占着的 WorldVPN peer（w 开头的线路编号）。用户断开、改连非批发线路、
  /// 自动重连放弃时释放。同一设备改连另一条批发线路时，服务端先删旧 peer 再建新的，
  /// 一台设备最多一条（数据库唯一索引），所以重连不会叠加占用 3 台的名额。
  String? _wholesaleLine;

  /// 界面重开时接手了原生侧仍在的隧道/黑洞，不知道是不是批发线路：断开时也释放一次。
  var _wholesaleUnknown = false;
  var _armed = false;
  var _userStop = false;
  var _suppressSelect = false;
  var _recovering = false;
  var _recoverQueued = false;
  var _badStreak = 0;

  /// 怪这条线路的次数，和一共试到第几次。没网、我们的服务器没回应，都不怪线路。
  var _failuresOnLine = 0;
  var _tries = 0;

  /// 最近这次连接有没有走到「让引擎去连」这一步。没走到（线路列表、连接资料没取到）就不怪线路。
  var _lineTried = false;

  /// 隧道还在，但设备自己没网，正在等网络回来。
  var _waiting = false;
  var _checking = false;

  /// 隧道到现在收发了多少字节。
  var _down = 0, _up = 0;

  /// 用户每次操作（连接、断开、改选线路）加一。自动重连只在它没变时才接着重试。
  var _userEpoch = 0;

  /// 眼下这次连接是用户点的（连接、换线），不是自动重连。
  var _byUser = false;

  /// 这一轮自动重连里已经换走过的线路：换线时先挑还没试过的，全试过才回头。
  final _triedLines = <String>{};

  /// 上次读到的线路列表。重连时取不到新列表（网络正坏着）也能在同一国家里换线。
  List<NodeItem> _lastLines = const [];

  /// 记下最新的线路列表。Windows 上顺带把各线路的探测地址交给引擎：断网保护拦着、
  /// 系统查不到域名时，重连换到以前没连过的线路也有地址可用（见 tunnel_host_pins.dart）。
  void _rememberLines(List<NodeItem> lines) {
    _lastLines = lines;
    final engine = ref.read(vpnEngineProvider);
    if (engine is WindowsXrayEngine) {
      engine.noteLineHosts({
        for (final n in lines)
          if (n.available && n.probeHost != null) n.id: n.probeHost!,
      });
    }
  }

  int? _epochSeen;
  Timer? _healthTimer;
  Timer? _recheckTimer;
  Timer? _networkTimer;

  /// 正在连的线路和开始时间：诊断里带线路、国家和耗时。每次尝试只报一次（失败或连上）。
  NodeItem? _attemptLine;
  DateTime? _attemptStart;

  /// 上次连上以来握手超时过的线路。凑满 3 条就改提示「当前网络可能拦截了 UDP」。
  final _handshakeTimeouts = <String>{};

  void _beginAttempt(NodeItem line) {
    _attemptLine = line;
    _attemptStart = DateTime.now();
    ref.read(activeLineProvider.notifier).state = line;
    final engine = ref.read(vpnEngineProvider);
    if (engine is NativeVpnEngine) {
      engine.describe(line.id, countryName(line.countryCode));
    }
  }

  void _noteHandshakeTimeout(Object error, String? lineId) {
    if (error is VpnFailure && error.code == 'HANDSHAKE_TIMEOUT') {
      _handshakeTimeouts.add(lineId ?? '?');
      _noteFailed(lineId);
    }
  }

  /// 最近没连上、或者用着用着没了回应的线路，和当时的时间。
  final _failedAt = <String, DateTime>{};

  void _noteFailed(String? lineId) {
    if (lineId != null) _failedAt[lineId] = DateTime.now();
  }

  /// 自动选择时先避开这些，过十分钟再一视同仁。
  Set<String> _lately() {
    final since = DateTime.now().subtract(const Duration(minutes: 10));
    return {
      for (final e in _failedAt.entries)
        if (e.value.isAfter(since)) e.key
    };
  }

  /// 自动选择、用户点了一次连接，已经替他换过几条。
  var _hops = 0;

  /// 自动选择挑中的这条没有回应：换一条接着连，不用用户再点。最多换两次。
  /// Windows 的引擎自己会等握手结果，换线在 [_commitConnect] 里。
  bool _hopOn(VpnFailure failure, VpnEngine engine) {
    if (failure.code != 'HANDSHAKE_TIMEOUT' ||
        !_byUser ||
        _userStop ||
        _armed ||
        _hops >= 2 ||
        ref.read(selectedNodeProvider) != null ||
        (_reporter(engine)?.reportsHandshake ?? false)) {
      return false;
    }
    _hops++;
    unawaited(_drive(userInitiated: true, switching: true));
    ref.read(connectionNoticeProvider.notifier).state = '刚才那条没有回应，正在换一条';
    return true;
  }

  /// 换成「可能拦了 UDP」的提示（同一个错误码，只换文字）。
  VpnFailure _withUdpHint(VpnFailure failure) =>
      failure.code == 'HANDSHAKE_TIMEOUT' &&
              _handshakeTimeouts.length >= _udpHintAfterLines
          ? const VpnFailure('HANDSHAKE_TIMEOUT', udpBlockedHint)
          : failure;

  @override
  VpnStatus build() {
    _disposed = false;
    _acceptEngineEvents = false;
    _connectInFlight = false;
    final engine = ref.watch(vpnEngineProvider);
    _generation++;
    var active = true;
    final sub = engine.status.listen((status) {
      if (!(active && !_disposed && _acceptEngineEvents)) return;
      state = status;
      if (status == VpnStatus.connected) _attemptConnected();
      if (status == VpnStatus.connected && engine.canRecover && !_userStop) {
        _settled(engine);
      }
    });
    final traffic = engine.stats.listen((s) {
      _down = s.downBytes;
      _up = s.upBytes;
    });
    final failures = engine.failures.listen((failure) {
      if (!active || _disposed) return;
      if (!_acceptEngineEvents) {
        // 拦着流量期间系统或别的 VPN 应用收走了 VPN：保护已经不在，如实改口，也不再重连。
        if (failure.code == 'VPN_REVOKED' && ref.read(trafficHeldProvider)) {
          _userStop = true;
          _disarm();
          ref.read(trafficHeldProvider.notifier).state = false;
          ref.read(connectionFailureProvider.notifier).state = failure;
          ref.read(connectionNoticeProvider.notifier).state =
              'VPN 已被系统或其他 VPN 应用接管，断网保护已失效';
          state = VpnStatus.error;
        }
        return;
      }
      _noteHandshakeTimeout(failure, _attemptLine?.id ?? ref.read(selectedNodeProvider));
      ref.read(connectionFailureProvider.notifier).state = _withUdpHint(failure);
      // 连接尝试还没报过结果（安卓首次握手失败）：报一条失败诊断。
      if (_attemptLine != null) unawaited(_attemptFailed(failure));
      // 这次连接到此为止。原生侧和 Dart 侧的握手超时可能各报一次，只处理第一次，
      // 免得同一次掉线触发两轮重连。下一次连接会重新打开事件。
      _acceptEngineEvents = false;
      if (_hopOn(failure, engine)) return;
      state = VpnStatus.error;
      if (_fatalFailures.contains(failure.code)) {
        if (failure.code == 'VPN_REVOKED') _userStop = true;
        _disarm();
        return;
      }
      if (_armed && !_userStop) {
        unawaited(_recover(networkChanged: false));
      } else if (!_userStop) {
        unawaited(_holdIfProtecting());
      }
    });
    ref.listen(selectedNodeProvider, (previous, next) {
      if (_suppressSelect) return;
      if (previous != next &&
          (state == VpnStatus.connecting || state == VpnStatus.reconnecting)) {
        _generation++;
        _userEpoch++;
        _acceptEngineEvents = false;
        _disarm();
        state = VpnStatus.error;
        ref.read(connectionFailureProvider.notifier).state =
            const VpnFailure('SELECTION_CHANGED', '线路选择已变化，请重新连接');
        if (_preferences().leakProtect && engine.canRecover) {
          // 改选线路不等于「断开」：断网保护开着时继续拦住，等用户点连接或「断开并恢复本地网络」。
          unawaited(_holdIfProtecting());
        } else {
          unawaited(_releaseWholesale());
          unawaited(engine.disconnect().catchError((Object _) {}));
        }
      }
    });
    final stopped = engine is NativeVpnEngine
        ? engine.stopped.listen((_) {
            if (active && state != VpnStatus.disconnected) {
              unawaited(_userRelease());
            }
          })
        : null;
    // SessionController explicitly invalidates this controller on logout/revoke.
    // Listening back to sessionProvider would create a Riverpod dependency cycle.
    ref.onDispose(() {
      final nativeStarted = _acceptEngineEvents || _connectInFlight;
      active = false;
      _disposed = true;
      _generation++;
      _userStop = true;
      _disarm();
      _acceptEngineEvents = false;
      sub.cancel();
      traffic.cancel();
      failures.cancel();
      stopped?.cancel();
      if (nativeStarted) {
        unawaited(_releaseWholesale());
        unawaited(engine.disconnect().catchError((Object _) {}));
      }
    });
    unawaited(_adoptNativeSession(engine));
    return VpnStatus.disconnected;
  }

  /// 安卓：从最近任务划掉界面不会断开 VPN（隧道由系统 VpnService 承载），断网保护的黑洞接口
  /// 也可能还在。新界面打开时接过来：连着哪条线路、连了多久、走了多少流量都接着显示，
  /// 不会显示「未连接」却拦着网络，也不会已连着却没法断开。
  ///
  /// Windows：上次没有正常断开时，WireGuard 隧道服务可能还留着，先收掉，界面上的「未连接」才是真的。
  Future<void> _adoptNativeSession(VpnEngine engine) async {
    if (engine is WindowsXrayEngine) {
      // 那条线路在服务端多半也还占着，下次断开时一并还掉。
      if (await engine.dropLeftover() && !_disposed && _wholesaleLine == null) {
        _wholesaleUnknown = true;
      }
      return;
    }
    if (engine is! NativeVpnEngine) return;
    final generation = _generation;
    final native = await engine.adopt();
    if (native == null ||
        _disposed ||
        generation != _generation ||
        state != VpnStatus.disconnected) {
      return;
    }
    if (native.tunnel || native.held) unawaited(_showLine(native.line));
    if (native.tunnel) {
      _wholesaleUnknown = true;
      _userStop = false;
      _acceptEngineEvents = true;
      state = native.connected ? VpnStatus.connected : VpnStatus.reconnecting;
      _arm(engine);
      checkNow();
    } else if (native.held) {
      _wholesaleUnknown = true;
      ref.read(trafficHeldProvider.notifier).state = true;
      ref.read(connectionNoticeProvider.notifier).state =
          '上次的连接已经断开，断网保护仍在拦住流量。点连接重新连上，或点「断开并恢复本地网络」。';
      state = VpnStatus.error;
    } else if (native.lost) {
      // 有的手机不让系统把 VPN 服务叫回来，用户一直不知道已经断了。说清楚，不自动连。
      ref.read(connectionFailureProvider.notifier).state =
          NativeVpnEngine.failureFor('VPN_LOST');
      state = VpnStatus.error;
    }
  }

  /// 接过来的隧道连的是这条线路，界面照着显示。
  Future<void> _showLine(String? id) async {
    if (id == null) return;
    final generation = _generation;
    try {
      final lines = await ref.read(nodesProvider.future);
      final line = lines.where((n) => n.id == id).firstOrNull;
      // 等的时候用户可能已经断开，或者换了线路。
      if (line == null || _disposed || generation != _generation) return;
      _rememberLines(lines);
      ref.read(activeLineProvider.notifier).state = line;
    } catch (_) {
      // 线路列表取不到：先不写名字，连接不受影响。
    }
  }

  /// 没有线路，和没有套餐、套餐（试用）到期，是不同的事。后两者引导去续费或兑换。
  /// 首页缓存的账户信息可能还是到期前的，这里先重新取一次（取不到就用缓存）。
  Future<VpnFailure> _noLineOrPlan() async {
    Map<String, dynamic>? me = ref.read(meProvider).valueOrNull;
    if (!ref.read(vpnDemoModeProvider)) {
      try {
        me = await ref.refresh(meProvider.future).timeout(const Duration(seconds: 3));
      } catch (_) {}
      if (_disposed) return const VpnFailure('NO_LINE', '暂时没有可用线路，请稍后刷新再试');
    }
    final entitlement = me?['entitlement'];
    final reason = entitlement is Map ? entitlement['blocked_reason'] : null;
    final access = accessFailureFor(
        reason is String ? reason : null,
        trial: entitlement is Map && isTrialEntitlement(entitlement));
    if (access != null) return access;
    // 账户信息没说被拦，但批发线路全锁在「到期 / 未开通」：按线路上的原因提示。
    final locks = _lastLines
        .where((n) => !n.available && n.lockedReason != null)
        .map((n) => n.lockedReason!)
        .toSet();
    if (_lastLines.isNotEmpty &&
        _lastLines.every((n) => !n.available) &&
        locks.length == 1) {
      final byLine = accessFailureFor(locks.single, trial: false);
      if (byLine != null) return byLine;
    }
    return const VpnFailure('NO_LINE', '暂时没有可用线路，请稍后刷新再试');
  }

  /// 延迟全部测失败时，换下一条仍可能连上：账户、套餐、权限这类错误换线没有用。
  bool _keepTryingLines(Object error) {
    if (error is Error) return false;
    if (error is VpnFailure) {
      return !_fatalFailures.contains(error.code) &&
          error.code != 'ENGINE_UNAVAILABLE' &&
          error.code != 'PERMISSION_DENIED';
    }
    if (error is ApiException) {
      return switch (error.code) {
        40101 ||
        40103 ||
        40107 ||
        40108 ||
        40301 ||
        40303 ||
        40305 ||
        40902 =>
          false,
        _ => true,
      };
    }
    if (error is FormatException) {
      return error.message != '连接选择或账户已变化' &&
          error.message != 'VPN 身份无效' &&
          error.message != 'VPN 设备公钥无效';
    }
    if (error is DioException) return isConnectTimeout(error);
    return true;
  }

  /// 探测端口全部连不上时，按服务端返回的顺序直接试连，失败再试下一条，最多 3 条。
  /// 不再弹出「没有测到可用线路」。能报告握手结果的引擎会等到连上或失败再换下一条。
  Future<void> _connectProbeFallback(
    List<NodeItem> ordered, {
    required VpnEngine engine,
    required Session? session,
    required String protocol,
    required bool demo,
    required bool userInitiated,
    required bool Function() current,
    required bool Function() validAttempt,
  }) async {
    final lines = ordered.take(3).toList();
    if (lines.isEmpty) throw await _noLineOrPlan();
    if (!await engine.prepare()) {
      if (current()) _notAllowed(userInitiated);
      return;
    }
    if (!current()) return;
    if (!validAttempt()) throw const FormatException('连接选择或账户已变化');
    final fresh = await ref.refresh(nodesProvider.future);
    if (!current()) return;
    _rememberLines(fresh);
    Object? lastError;
    for (var i = 0; i < lines.length; i++) {
      try {
        await _openFallbackLine(
          fresh: fresh,
          chosen: lines[i],
          engine: engine,
          session: session,
          protocol: protocol,
          demo: demo,
          current: current,
          validAttempt: validAttempt,
        );
        return;
      } on _AttemptAborted {
        return;
      } catch (error) {
        if (!current()) return;
        _acceptEngineEvents = false;
        _noteHandshakeTimeout(error, lines[i].id);
        await _dropLine(engine);
        if (!current()) return;
        if (userInitiated || !_armed) await _releaseWholesale();
        if (!current()) return;
        lastError = error;
        if (i == lines.length - 1 || !_keepTryingLines(error)) break;
        // 换下一条之前报这一条的失败。隧道已经拆了，请求走本地网络。最后一条由外层报。
        unawaited(_attemptFailed(error));
        state = VpnStatus.connecting;
        ref.read(connectionFailureProvider.notifier).state = null;
        ref.read(connectionNoticeProvider.notifier).state = null;
      }
    }
    throw lastError ?? const VpnFailure('CONNECT_FAILED', '连接失败，请重试');
  }

  Future<void> _openFallbackLine({
    required List<NodeItem> fresh,
    required NodeItem chosen,
    required VpnEngine engine,
    required Session? session,
    required String protocol,
    required bool demo,
    required bool Function() current,
    required bool Function() validAttempt,
  }) async {
    if (!validAttempt()) throw const FormatException('连接选择或账户已变化');
    final confirmed = fresh
        .where((n) =>
            n.id == chosen.id && n.available && n.protocols.contains(protocol))
        .firstOrNull;
    if (confirmed == null || confirmed.probeHost == null) {
      throw const FormatException('线路状态已变化');
    }
    _beginAttempt(confirmed);
    if (!demo && confirmed.id.startsWith('w')) {
      if (!worldvpnPlatformSupported) {
        throw const VpnFailure('ENGINE_UNAVAILABLE', '当前设备暂不支持该线路类型');
      }
      final profile = await ref
          .read(connectionApiProvider)
          .worldvpnProfile(session!, confirmed.id);
      if (!current()) throw const _AttemptAborted();
      if (!validAttempt()) throw const FormatException('连接选择或账户已变化');
      _wholesaleLine = confirmed.id;
      _wholesaleUnknown = false;
      await _finishFallbackConnect(engine, profile, current);
      _remember(confirmed.id);
      return;
    }
    final ConnectProfile profile;
    if (demo) {
      profile = ConnectProfile(
          nodeId: confirmed.id, protocol: 'MOCK', server: confirmed.probeHost!);
    } else {
      await _leaveWholesale();
      if (!current()) throw const _AttemptAborted();
      if (engine is! WireGuardVpnEngine) {
        throw const VpnFailure('ENGINE_UNAVAILABLE', '当前平台暂不支持 VPN 连接');
      }
      final key = await engine.publicKey(vpnIdentity(session!));
      if (!current()) throw const _AttemptAborted();
      if (!validAttempt()) throw const FormatException('连接选择或账户已变化');
      final api = ref.read(connectionApiProvider);
      await api.uploadPublicKey(session, key);
      if (!current()) throw const _AttemptAborted();
      if (!validAttempt()) throw const FormatException('连接选择或账户已变化');
      profile = await api.profile(session, confirmed.id, key);
      if (!current()) throw const _AttemptAborted();
      if (!validAttempt()) throw const FormatException('连接选择或账户已变化');
    }
    await _finishFallbackConnect(engine, profile, current);
    _remember(confirmed.id);
  }

  /// 配置被引擎收下之后，还要等握手。30 秒内没连上就交给外层换下一条。
  Future<void> _finishFallbackConnect(
      VpnEngine engine, ConnectProfile profile, bool Function() current) async {
    final watch = _HandshakeWatch(engine);
    _connectInFlight = true;
    try {
      if (!engine.canRecover) _acceptEngineEvents = true;
      _lineTried = true;
      await engine.connect(profile);
      if (!current()) throw const _AttemptAborted();
      if (_waitsForHandshake(engine)) {
        final failure = await watch.untilSettled(
          timeout: const Duration(seconds: 32),
          isCurrent: current,
        );
        if (failure != null) throw failure;
        _acceptEngineEvents = true;
        state = VpnStatus.connected;
        _attemptConnected();
        _settled(engine);
        return;
      }
      await Future<void>.delayed(Duration.zero);
      if (!current()) throw const _AttemptAborted();
      final failure = watch.failure;
      if (failure != null) throw failure;
    } finally {
      _connectInFlight = false;
      await watch.close();
    }
  }

  bool _sameSession(Session expected) {
    final actual = ref.read(sessionProvider).valueOrNull;
    return actual?.accountNo == expected.accountNo &&
        actual?.deviceId == expected.deviceId;
  }

  /// 出口连接：确认所选出口仍可用 → 系统授权 → 再次确认 → 现取连接材料 → 交给原生引擎。
  /// 每一步之后都核对「代次未变、选择未变、账户未变」，任何变化都放弃这次尝试。
  Future<void> _connectEgress(
      WireGuardVpnEngine engine, String id, Session session,
      {required bool userInitiated,
      required bool Function() current,
      required bool Function() validAttempt}) async {
    bool usable(List<NodeItem> list) =>
        list.any((n) => n.id == id && n.isEgress && n.available);
    final nodes = await ref.refresh(nodesProvider.future);
    if (!current()) return;
    if (!validAttempt() || !usable(nodes)) {
      throw await _noLineOrPlan();
    }
    if (!await engine.prepare()) {
      if (current()) _notAllowed(userInitiated);
      return;
    }
    if (!current()) return;
    final fresh = await ref.refresh(nodesProvider.future);
    if (!current()) return;
    if (!validAttempt() || !usable(fresh)) {
      throw const FormatException('线路状态已变化');
    }
    _rememberLines(fresh);
    final egressLine = fresh.where((n) => n.id == id).firstOrNull;
    if (egressLine != null) _beginAttempt(egressLine);
    await _leaveWholesale();
    if (!current()) return;
    final EgressProfile profile =
        await ref.read(connectionApiProvider).egressProfile(session, id);
    if (!current()) return;
    if (!validAttempt()) throw const FormatException('连接选择或账户已变化');
    final notice = ref.read(connectionNoticeProvider.notifier);
    if (userInitiated) {
      notice.state = profile.notice.isEmpty ? null : profile.notice;
    } else if (profile.notice.isNotEmpty) {
      // 重连时保留「已切换线路 / 已保护」，出口自己的提示接在后面。
      final previous = notice.state;
      notice.state = previous == null || previous.isEmpty
          ? profile.notice
          : '$previous · ${profile.notice}';
    }
    _acceptEngineEvents = true;
    _lineTried = true;
    await engine.connect(profile);
    _remember(id);
  }

  /// 没拿到系统的 VPN 授权。流量还拦着的时候（自动重连、换线）不能显示成「未连接」，
  /// 否则界面上没有恢复网络的按钮。
  void _notAllowed(bool userInitiated) {
    const failure = VpnFailure('PERMISSION_DENIED', '未获得连接权限');
    state = userInitiated && !ref.read(trafficHeldProvider)
        ? VpnStatus.disconnected
        : VpnStatus.error;
    ref.read(connectionFailureProvider.notifier).state = failure;
    unawaited(_attemptFailed(failure));
  }

  /// 这条没连上，换下一条之前先把它收掉。本来就拦着流量的（自动重连、换线）接着拦；
  /// 用户头一次点连接，之前没有保护过什么，照旧放回本地网络。
  Future<void> _dropLine(VpnEngine engine) async {
    if (ref.read(trafficHeldProvider) && await engine.holdTraffic()) return;
    try {
      await engine.disconnect();
    } catch (_) {}
  }

  /// 释放本设备的 WorldVPN peer。尽力而为：失败时下次连批发线路时服务端会先删旧的，
  /// 或由 worker 在吊销设备时补删。先清标记，避免同一条被释放两次。
  Future<void> _releaseWholesale() async {
    final line = _wholesaleLine;
    final unknown = _wholesaleUnknown;
    _wholesaleLine = null;
    _wholesaleUnknown = false;
    if (line == null && !unknown) return;
    if (!worldvpnPlatformSupported) return;
    final session = ref.read(sessionProvider).valueOrNull;
    if (session == null) return;
    final api = ref.read(connectionApiProvider);
    try {
      await api.releaseWorldVPN(session).timeout(const Duration(seconds: 15));
    } catch (_) {}
  }

  /// 改连非批发线路（出口、自建节点）之前，先把还占着的批发 peer 还掉，不占 3 台的名额。
  Future<void> _leaveWholesale() async {
    if (_wholesaleLine == null && !_wholesaleUnknown) return;
    await _releaseWholesale();
  }

  /// 记入「最近使用」：只记本机、只记编号；保存失败不影响连接。
  void _remember(String id) {
    unawaited(ref
        .read(nodeShortcutsProvider.notifier)
        .recordRecent(id)
        .catchError((Object _) {}));
  }

  void _clean() {
    _badStreak = 0;
    _failuresOnLine = 0;
    _tries = 0;
    _waiting = false;
    _triedLines.clear();
    // 连上之后重新取网络基线：拆旧隧道、建新隧道本身会让系统网络回调动一下。
    _epochSeen = null;
    _recheckTimer?.cancel();
  }

  /// 连上了：以前的失败一笔勾销，开始看着它。
  void _settled(VpnEngine engine) {
    _clean();
    _arm(engine);
    final said = _passing;
    _passing = null;
    final notice = ref.read(connectionNoticeProvider);
    if (said == null || notice == null || !notice.startsWith(said)) return;
    // 后面可能还接着线路自己的提示（例如不支持 UDP），那个要留下。
    final rest = notice.substring(said.length).replaceFirst(' · ', '');
    ref.read(connectionNoticeProvider.notifier).state =
        rest.isEmpty ? null : rest;
  }

  /// 重连途中写在界面上的话（「重连中 · 已保护」）。连上就拿掉，不然已经连着了还写着重连中。
  /// 「已切换线路」不是这一种，连上以后留着。
  String? _passing;
  void _sayPassing(String text) {
    _passing = text;
    ref.read(connectionNoticeProvider.notifier).state = text;
  }

  void _disarm() {
    _armed = false;
    _clean();
    _healthTimer?.cancel();
    _networkTimer?.cancel();
    _healthTimer = null;
    _networkTimer = null;
  }

  void _arm(VpnEngine engine) {
    if (_armed || _disposed || !engine.canRecover || _userStop) return;
    _armed = true;
    _healthTimer = Timer.periodic(tunnelProbeInterval, (_) {
      unawaited(_checkTunnel());
    });
    _networkTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      unawaited(_checkNetwork());
    });
  }

  ConnectionPreferences _preferences() =>
      ref.read(connectionPreferencesProvider).valueOrNull ??
      const ConnectionPreferences();

  Future<void> _holdIfProtecting() async {
    final engine = ref.read(vpnEngineProvider);
    if (!engine.canRecover || _userStop || _disposed) return;
    if (!_preferences().leakProtect) return;
    final held = await engine.holdTraffic();
    if (_disposed || _userStop) {
      if (held) await engine.releaseTraffic();
      return;
    }
    ref.read(trafficHeldProvider.notifier).state = held;
    ref.read(connectionNoticeProvider.notifier).state =
        held ? '已保护。流量已拦住，点「断开」才会恢复本地网络。' : '断网保护没有打开';
  }

  /// 断线自检：平时 20 秒经隧道探一次。有一次没通，过几秒马上再探；连着两次没通就重连。
  /// 引擎自己报「重连中」（例如 WireGuard 三分钟没有新握手）时也接着探测，一直不通就由这里接手。
  ///
  /// 没通的时候先看设备自己有没有网。没有的话（电梯、车库、地铁里）隧道留着不动，几秒探一次：网络一回来
  /// 多半马上就通，正在下的东西、正在打的电话也接得上。这时候去拆了重连，反而要等更久。
  Future<void> _checkTunnel() async {
    bool watching() =>
        _armed &&
        !_disposed &&
        !_userStop &&
        !_recovering &&
        (state == VpnStatus.connected || state == VpnStatus.reconnecting);
    if (_checking || !watching()) return;
    _checking = true;
    _recheckTimer?.cancel();
    final bool? online;
    try {
      final down = _down, up = _up;
      final latency = await ref.read(vpnEngineProvider).probeTunnel();
      if (!watching()) return;
      if (!tunnelSampleBad(latency, down: _down - down, up: _up - up)) {
        _badStreak = 0;
        if (_waiting) {
          _waiting = false;
          state = VpnStatus.connected;
          ref.read(connectionNoticeProvider.notifier).state = null;
        }
        return;
      }
      _badStreak++;
      online = await ref.read(onlineProvider)();
      if (!watching()) return;
      if (online == false) {
        _badStreak = 0;
        _waiting = true;
        state = VpnStatus.reconnecting;
        ref.read(connectionNoticeProvider.notifier).state = offlineNotice;
        _checkAgain();
        return;
      }
      if (_waiting) {
        // 刚有网。上一次探的时候可能还没有，再探一次才算数。
        _waiting = false;
        _badStreak = tunnelBadStreak - 1;
        _checkAgain(const Duration(seconds: 1));
        return;
      }
      if (_badStreak < tunnelBadStreak) {
        _checkAgain();
        return;
      }
    } finally {
      _checking = false;
    }
    _badStreak = 0;
    _noteFailed(ref.read(activeLineProvider)?.id);
    await _recover(networkChanged: false, online: online);
  }

  void _checkAgain([Duration wait = tunnelRecheck]) {
    _recheckTimer?.cancel();
    _recheckTimer = Timer(wait, () => unawaited(_checkTunnel()));
  }

  /// 马上探一次，不等下一个 20 秒。重新打开 App、回到前台时用：多半是网页打不开了才来看的。
  void checkNow() => unawaited(_checkTunnel());

  Future<void> _checkNetwork() async {
    if (!_armed || _disposed || _userStop || _recovering) return;
    if (state != VpnStatus.connected && state != VpnStatus.reconnecting) return;
    final moved = await _networkMoved();
    if (!moved || !_armed || _disposed || _userStop || _recovering) return;
    _failedAt.clear(); // 换了网络，原来连不上的可能就连得上了
    if (ref.read(vpnEngineProvider).roams) {
      // 隧道多半自己就接上了，用户都感觉不到。马上探一次，真的接不上再重连。
      checkNow();
    } else {
      await _recover(networkChanged: true);
    }
  }

  /// 上次问过以后，系统的网络变过没有。
  Future<bool> _networkMoved() async {
    final epoch = await ref.read(vpnEngineProvider).networkEpoch();
    final seen = _epochSeen;
    _epochSeen = epoch;
    return seen != null && epoch != seen;
  }

  /// 重连之前等 [wait]。设备自己没网的时候连也白连，等到有网再说；一有网马上连，不用等满。
  ///
  /// 返回 true：等的时候网络换过，或者断过又回来了，之前没连上不怪这条线路。
  Future<bool> _waitToRetry(Duration wait, bool Function() current) async {
    const step = Duration(seconds: 2);
    final online = ref.read(onlineProvider);
    var offline = false;
    for (var waited = step;; waited += step) {
      await Future<void>.delayed(step);
      if (!current()) return false;
      final moved = await _networkMoved();
      final last = waited >= wait;
      if (moved || offline || last || waited == step) {
        final ok = await online();
        if (!current()) return false;
        if (ok == false) {
          offline = true;
          _sayPassing(ref.read(trafficHeldProvider)
              ? '$offlineNotice · 已保护'
              : offlineNotice);
          // 也可能只是我们的服务器连不上：隔一分钟还是试一次。
          if (last && waited >= const Duration(minutes: 1)) return false;
          continue;
        }
        if (moved || offline) return true;
      }
      if (last) return false;
    }
  }

  /// 掉线后自动重连。顺序：先拦住流量（断网保护开着时）→ 读线路 → 决定重试当前线路还是
  /// 换同一国家/地区的另一条 → 退避等待 → 重新取连接材料并连接。没连上就按退避继续重试，
  /// 直到连上、遇到重连也解决不了的失败、或用户自己操作。
  ///
  /// [online] 是刚刚查过的「设备自己有没有网」，没查过就在这里查。
  Future<void> _recover({required bool networkChanged, bool? online}) async {
    if (_disposed || _userStop || !_armed) return;
    if (_recovering) {
      _recoverQueued = true;
      return;
    }
    final engine = ref.read(vpnEngineProvider);
    if (!engine.canRecover) return;
    _recovering = true;
    _waiting = false;
    _recheckTimer?.cancel();
    // 旧隧道接下来的事件（拆接口、黑洞接管）都不算数，等新的连接把它重新打开。
    _acceptEngineEvents = false;
    final generation = _generation;
    final userEpoch = _userEpoch;
    var retry = false;
    try {
      final prefs = _preferences();
      // 先拦住再做别的：隧道死掉时，本应用发往服务端的请求也可能卡在里面。黑洞接口（安卓）/
      // 防火墙规则（Windows）接管之后，其他程序的流量被拦住，本应用才能直连服务端取新的连接材料。
      var held = false;
      if (prefs.leakProtect) {
        held = await engine.holdTraffic();
      } else {
        // 断网保护关着：先拆掉死掉的隧道，否则本应用去服务端取新连接材料的请求也会卡在里面
        // （安卓 WireGuard 隧道包含本应用；Windows 的 WireGuard 服务自带防火墙）。
        // 这段时间流量走本地网络，这是用户关掉断网保护时选择的行为。
        try {
          await engine.disconnect();
        } catch (_) {}
      }
      if (_disposed || _userStop || generation != _generation) {
        if (held && _userStop) await engine.releaseTraffic();
        return;
      }
      ref.read(trafficHeldProvider.notifier).state = held;
      // 每次连接都会刷新一次线路列表并记在 _lastLines，这里直接用；还没有时才去读。
      // （批发线路列表每次都要问 WorldVPN，服务端按设备每分钟限 20 次，重连时不要多读。）
      var lines = _lastLines;
      if (lines.isEmpty) {
        try {
          lines = await ref
              .read(nodesProvider.future)
              .timeout(const Duration(seconds: 20));
          _rememberLines(lines);
        } catch (_) {}
      }
      bool ours() => !_disposed && !_userStop && generation == _generation;
      if (!ours()) return;
      if (!networkChanged) online ??= await ref.read(onlineProvider)();
      if (!ours()) return;
      final currentId = ref.read(selectedNodeProvider);
      final current = lines.where((node) => node.id == currentId).firstOrNull;
      if (networkChanged) {
        _tries = _failuresOnLine = 1;
      } else {
        _tries++;
        if (_failuresOnLine == 0 || (_lineTried && online != false)) {
          _failuresOnLine++;
        }
      }
      RecoveryDecision decide(bool changed) {
        final d = decideRecovery(
          leakProtect: prefs.leakProtect,
          autoRecover: prefs.autoRecover,
          networkChanged: changed,
          failuresOnLine: _failuresOnLine,
          tries: _tries,
          // 确定设备有网，重连一次还是不通，就是线路的事，不用再试第二次。
          patience: online == true ? 2 : 3,
          current: current,
          lines: lines,
          avoid: _triedLines,
        );
        _sayPassing(
            protectionNotice(d.notice, wanted: d.protected, held: held));
        if (d.action != RecoveryAction.retrySame) _passing = null;
        return d;
      }

      var decision = decide(networkChanged);
      if (decision.action == RecoveryAction.release) {
        _disarm();
        ref.read(trafficHeldProvider.notifier).state = false;
        try {
          await engine.releaseTraffic();
          await engine.disconnect();
        } catch (_) {}
        unawaited(_releaseWholesale());
        if (!_disposed && generation == _generation) {
          state = VpnStatus.disconnected;
        }
        return;
      }
      state = VpnStatus.reconnecting;
      if (decision.action == RecoveryAction.hold) {
        // 没开自动重连：拦着就好，不再探测、不再重连，等用户点「断开」或重新连接。
        _disarm();
        return;
      }
      if (await _waitToRetry(decision.delay, ours)) {
        _tries = _failuresOnLine = 1;
        decision = decide(false);
      }
      if (!ours()) return;
      if (decision.action == RecoveryAction.switchLine &&
          decision.lineId != null &&
          decision.lineId != currentId) {
        if (currentId != null) _triedLines.add(currentId);
        _suppressSelect = true;
        ref.read(selectedNodeProvider.notifier).state = decision.lineId;
        _suppressSelect = false;
        _failuresOnLine = 0;
      }
      await _drive(userInitiated: false);
      // 取连接材料、授权等环节失败时引擎不会再发事件；没有这一步，自动重连会停在「连接失败」。
      retry = state == VpnStatus.error;
    } finally {
      _recovering = false;
      final code = _disposed ? null : ref.read(connectionFailureProvider)?.code;
      if (_fatalFailures.contains(code)) {
        _disarm();
        retry = false;
        unawaited(_releaseWholesale());
      }
      final again = (_recoverQueued || retry) &&
          _armed &&
          !_userStop &&
          !_disposed &&
          userEpoch == _userEpoch;
      _recoverQueued = false;
      if (again) unawaited(_recover(networkChanged: false));
    }
  }

  /// 换到另一条线路并连上，[id] 为 null 是自动选择。
  ///
  /// 正连着、断网保护也开着：先拦住流量再换，从头到尾不放开本地网络；没换成就继续拦着，
  /// 界面上有「断开并恢复网络」。保护关着，或者这台设备拦不住：先断开再连，中间走本地网络。
  Future<void> switchTo(String? id) async {
    if (state == VpnStatus.disconnecting) return;
    final engine = ref.read(vpnEngineProvider);
    final live = state != VpnStatus.disconnected &&
        (state != VpnStatus.error || ref.read(trafficHeldProvider));
    final generation = ++_generation;
    _userEpoch++;
    _userStop = false;
    _hops = 0;
    _disarm();
    _acceptEngineEvents = false;
    _suppressSelect = true;
    ref.read(selectedNodeProvider.notifier).state = id;
    _suppressSelect = false;
    if (live) {
      state = VpnStatus.connecting;
      ref.read(activeLineProvider.notifier).state = null;
      ref.read(connectionFailureProvider.notifier).state = null;
      ref.read(connectionNoticeProvider.notifier).state = null;
      final held = engine.canRecover &&
          _preferences().leakProtect &&
          await engine.holdTraffic();
      if (_disposed || generation != _generation) {
        // 拦住的这一会儿用户点了断开：不能让这次的拦截留在后面。
        if (held && _userStop) await engine.releaseTraffic();
        return;
      }
      ref.read(trafficHeldProvider.notifier).state = held;
      if (!held) {
        try {
          await engine.releaseTraffic();
          await engine.disconnect();
        } catch (_) {
          // 新线路会把旧的顶掉，这里没断干净也接着连。
        }
        if (_disposed || generation != _generation) return;
      }
    }
    await _drive(userInitiated: true, switching: live);
  }

  /// 用户点「断开」：放开本地网络。重连不会走这里。
  Future<void> release() => _userRelease();

  Future<void> _userRelease() async {
    final engine = ref.read(vpnEngineProvider);
    if (state == VpnStatus.disconnecting) return;
    final generation = ++_generation;
    _userEpoch++;
    bool current() => !_disposed && generation == _generation;
    _userStop = true;
    _disarm();
    _acceptEngineEvents = false;
    state = VpnStatus.disconnecting;
    ref.read(trafficHeldProvider.notifier).state = false;
    try {
      await engine.releaseTraffic();
      await engine.disconnect();
    } catch (_) {
      unawaited(_releaseWholesale());
      if (current()) {
        state = VpnStatus.error;
        ref.read(connectionFailureProvider.notifier).state =
            const VpnFailure('DISCONNECT_FAILED', '断开未获确认，请重试');
      }
      return;
    }
    // 隧道拆掉之后再还批发 peer：这时请求走本地网络，不会卡在已经死掉的隧道里。
    unawaited(_releaseWholesale());
    _attemptLine = null;
    _attemptStart = null;
    if (current()) {
      state = VpnStatus.disconnected;
      ref.read(activeLineProvider.notifier).state = null;
      ref.read(connectionNoticeProvider.notifier).state = null;
      // 本地网络恢复了：把之前没发出去的诊断补发掉。
      unawaited(_flushDiagnostics());
    }
  }

  HandshakeReporter? _reporter(VpnEngine engine) =>
      engine is HandshakeReporter ? engine as HandshakeReporter : null;

  bool _waitsForHandshake(VpnEngine engine) =>
      engine.canRecover || (_reporter(engine)?.reportsHandshake ?? false);

  Future<ConnectProfile> _reopenLine({
    required VpnEngine engine,
    required Session? session,
    required NodeItem line,
    required String protocol,
    required bool demo,
    required bool Function() current,
    required bool Function() validAttempt,
  }) async {
    if (!current()) throw const _AttemptAborted();
    if (!validAttempt()) throw const FormatException('连接选择或账户已变化');
    final confirmed = _lastLines
        .where((n) =>
            n.id == line.id && n.available && n.protocols.contains(protocol))
        .firstOrNull;
    if (confirmed == null || confirmed.probeHost == null) {
      throw const FormatException('线路状态已变化');
    }
    _beginAttempt(confirmed);
    if (!demo && confirmed.id.startsWith('w')) {
      final profile = await ref
          .read(connectionApiProvider)
          .worldvpnProfile(session!, confirmed.id);
      if (!current()) throw const _AttemptAborted();
      if (!validAttempt()) throw const FormatException('连接选择或账户已变化');
      _wholesaleLine = confirmed.id;
      _wholesaleUnknown = false;
      return profile;
    }
    if (demo) {
      return ConnectProfile(
          nodeId: confirmed.id, protocol: 'MOCK', server: confirmed.probeHost!);
    }
    await _leaveWholesale();
    if (!current()) throw const _AttemptAborted();
    final native = engine as WireGuardVpnEngine;
    final key = await native.publicKey(vpnIdentity(session!));
    if (!current()) throw const _AttemptAborted();
    if (!validAttempt()) throw const FormatException('连接选择或账户已变化');
    final api = ref.read(connectionApiProvider);
    await api.uploadPublicKey(session, key);
    if (!current()) throw const _AttemptAborted();
    if (!validAttempt()) throw const FormatException('连接选择或账户已变化');
    final profile = await api.profile(session, confirmed.id, key);
    if (!current()) throw const _AttemptAborted();
    if (!validAttempt()) throw const FormatException('连接选择或账户已变化');
    return profile;
  }

  /// 配置收下之后还要等握手。超时就换同一地区的下一条，最多再试两条。
  Future<void> _commitConnect({
    required VpnEngine engine,
    required ConnectProfile profile,
    required NodeItem line,
    required bool Function() current,
    required bool Function() validAttempt,
    required Future<ConnectProfile> Function(NodeItem next) reopen,
  }) async {
    var currentProfile = profile;
    var currentLine = line;
    for (var hop = 0; hop < 3; hop++) {
      // 只有明确会上报握手结果的引擎才在这里等。安卓的自动重连仍走原来的状态流，
      // 避免第一次失败时少拦住流量。
      final reporter = _reporter(engine);
      if (reporter == null || !reporter.reportsHandshake) {
        _acceptEngineEvents = true;
        _lineTried = true;
        await engine.connect(currentProfile);
        _remember(currentLine.id);
        return;
      }
      final watch = _HandshakeWatch(engine);
      _connectInFlight = true;
      try {
        _acceptEngineEvents = false;
        _lineTried = true;
        await engine.connect(currentProfile);
        if (!current()) throw const _AttemptAborted();
        final failure = await watch.untilSettled(
          timeout: const Duration(seconds: 32),
          isCurrent: current,
        );
        if (!current()) throw const _AttemptAborted();
        if (failure != null) throw failure;
        _acceptEngineEvents = true;
        state = VpnStatus.connected;
        _attemptConnected();
        _settled(engine);
        _remember(currentLine.id);
        if (ref.read(selectedNodeProvider) != currentLine.id) {
          _suppressSelect = true;
          ref.read(selectedNodeProvider.notifier).state = currentLine.id;
          _suppressSelect = false;
        }
        ref.read(connectionFailureProvider.notifier).state = null;
        ref.read(connectionNoticeProvider.notifier).state =
            hop == 0 ? null : '已改连 ${currentLine.name}';
        return;
      } on _AttemptAborted {
        rethrow;
      } catch (error) {
        if (!current() || error is _AttemptAborted) rethrow;
        final diagnostic = reporter.tunnelDiagnostic;
        _noteHandshakeTimeout(error, currentLine.id);
        final next = error is VpnFailure &&
                error.code == 'HANDSHAKE_TIMEOUT' &&
                hop < 2
            ? nextLineInArea(currentLine, _lastLines, {..._triedLines, currentLine.id})
            : null;
        if (next == null) rethrow;
        _triedLines.add(currentLine.id);
        await _dropLine(engine);
        // 隧道拆完再报：坏隧道还在时，诊断请求自己也会卡在里面。
        unawaited(_attemptFailed(error, diagnostic: diagnostic));
        if (!current()) throw const _AttemptAborted();
        await _releaseWholesale();
        if (!current()) throw const _AttemptAborted();
        state = VpnStatus.connecting;
        ref.read(connectionFailureProvider.notifier).state = null;
        ref.read(connectionNoticeProvider.notifier).state =
            '这条线路握手超时，正在换同一地区的${next.name}';
        currentProfile = await reopen(next);
        currentLine = next;
      } finally {
        _connectInFlight = false;
        await watch.close();
      }
    }
  }

  String _stageFor(VpnFailure failure) {
    return switch (failure.code) {
      'HANDSHAKE_TIMEOUT' => 'handshake',
      'TUNNEL_SERVICE_STOPPED' => 'service',
      'PERMISSION_DENIED' || 'XRAY_MISSING' || 'WIREGUARD_MISSING' => 'prepare',
      'CONNECT_FAILED' => 'install',
      _ => 'connect',
    };
  }

  /// 这次尝试失败：带上线路、国家、耗时报一条诊断。发不出去就进发件箱，之后补发。
  /// 报完清掉这次尝试，同一次尝试不会再报第二次。
  Future<void> _attemptFailed(Object error, {TunnelDiagnostic? diagnostic}) async {
    if (error is _AttemptAborted) return;
    final line = _attemptLine;
    final started = _attemptStart;
    _attemptLine = null;
    _attemptStart = null;
    final session = ref.read(sessionProvider).valueOrNull;
    if (session == null || ref.read(vpnDemoModeProvider)) return;
    final engine = ref.read(vpnEngineProvider);
    final fromEngine = diagnostic ?? _reporter(engine)?.tunnelDiagnostic;
    String stage = 'connect';
    String code = '';
    String text = '';
    if (error is VpnFailure) {
      stage = fromEngine?.stage.isNotEmpty == true ? fromEngine!.stage : _stageFor(error);
      code = fromEngine != null && fromEngine.errorCode.isNotEmpty
          ? fromEngine.errorCode
          : error.code;
      text = fromEngine != null && fromEngine.errorText.isNotEmpty
          ? fromEngine.errorText
          : error.message;
    } else if (error is ApiException) {
      code = 'HTTP_${error.code}';
      text = error.message;
    } else if (error is FormatException) {
      code = 'NODE_UNAVAILABLE';
      text = error.message;
    } else if (error is DioException && isConnectTimeout(error)) {
      code = 'CONNECT_TIMEOUT';
      text = '请求超时';
    } else {
      return;
    }
    await _sendDiagnostic(session, DiagnosticReport(
      accountNo: session.accountNo,
      deviceId: session.deviceId,
      stage: stage,
      errorCode: code,
      errorText: redactTunnelText(text),
      serviceState: redactTunnelText(fromEngine?.serviceState ?? ''),
      logSummary: redactTunnelText(fromEngine?.logSummary ?? ''),
      lineId: line?.id ?? '',
      countryCode: line?.countryCode ?? '',
      elapsedMs: started == null ? 0 : DateTime.now().difference(started).inMilliseconds,
      at: DateTime.now(),
    ));
  }

  /// 这次尝试连上了：清掉握手超时计数，报一条 stage=connected，再把之前没发出去的补发。
  void _attemptConnected() {
    _handshakeTimeouts.clear();
    // 自己掉线又接回来的，留着「流量没有漏出去」那句；用户自己连的、换的，连上就不用再说了。
    if (_byUser) ref.read(trafficHeldProvider.notifier).state = false;
    final line = _attemptLine;
    final started = _attemptStart;
    _attemptLine = null;
    _attemptStart = null;
    if (line == null || started == null || ref.read(vpnDemoModeProvider)) return;
    final session = ref.read(sessionProvider).valueOrNull;
    if (session == null) return;
    unawaited(() async {
      await _sendDiagnostic(session, DiagnosticReport(
        accountNo: session.accountNo,
        deviceId: session.deviceId,
        stage: 'connected',
        lineId: line.id,
        countryCode: line.countryCode,
        elapsedMs: DateTime.now().difference(started).inMilliseconds,
        at: DateTime.now(),
      ));
      await _flushDiagnostics();
    }());
  }

  Future<void> _sendDiagnostic(Session session, DiagnosticReport report) async {
    try {
      final api = ref.read(connectionApiProvider);
      await ref.read(diagnosticOutboxProvider).send(report, session, api.sendDiagnostic);
    } catch (_) {}
  }

  /// 补发存着的诊断。没登录、演示模式不发；失败留到下次。
  Future<void> _flushDiagnostics() async {
    if (_disposed || ref.read(vpnDemoModeProvider)) return;
    try {
      final session = ref.read(sessionProvider).valueOrNull;
      if (session == null) return;
      final api = ref.read(connectionApiProvider);
      await ref.read(diagnosticOutboxProvider).flush(session, api.sendDiagnostic);
    } catch (_) {}
  }

  Future<void> toggle() {
    _hops = 0;
    return _drive(userInitiated: true);
  }

  Future<void> _drive(
      {required bool userInitiated, bool switching = false}) async {
    final engine = ref.read(vpnEngineProvider);
    if (state == VpnStatus.disconnecting) return;
    if (userInitiated &&
        !switching &&
        (state == VpnStatus.connected ||
            state == VpnStatus.connecting ||
            state == VpnStatus.reconnecting)) {
      await _userRelease();
      return;
    }
    final generation = ++_generation;
    bool current() => !_disposed && generation == _generation;
    _userStop = false;
    _byUser = userInitiated;
    _lineTried = false;
    if (userInitiated) {
      // trafficHeldProvider 不在这里清：流量还拦着的话，连上或断开之前都得一直告诉用户。
      _userEpoch++;
      ref.read(connectionFailureProvider.notifier).state = null;
      ref.read(connectionNoticeProvider.notifier).state = null;
    }
    final demo = ref.read(vpnDemoModeProvider);
    if (!demo && engine is! WireGuardVpnEngine) {
      state = VpnStatus.error;
      ref.read(connectionFailureProvider.notifier).state =
          const VpnFailure('ENGINE_UNAVAILABLE', '当前平台暂不支持 VPN 连接');
      return;
    }
    final selected = ref.read(selectedNodeProvider);
    // 出口（e 开头）走 Xray 内核，安卓与 Windows 可用。用户点选时直接连；
    // 自动选择只在没有可探测的 WireGuard 节点时才回落到出口。
    final egress = !demo && selected != null && selected.startsWith('e');
    if (egress && !egressPlatformSupported) {
      state = VpnStatus.error;
      ref.read(connectionFailureProvider.notifier).state =
          const VpnFailure('ENGINE_UNAVAILABLE', '当前设备暂不支持该线路类型');
      return;
    }
    state = VpnStatus.connecting;
    final protect = _preferences().leakProtect;
    await engine.applyPolicy(leakProtect: protect);
    if (!current()) return;
    if (!protect && ref.read(trafficHeldProvider)) {
      // 拦着的时候用户把断网保护关了：照新的设置来，先放开。
      await engine.releaseTraffic();
      if (!current()) return;
      ref.read(trafficHeldProvider.notifier).state = false;
    }
    Session? session;
    bool validAttempt() =>
        current() &&
        ref.read(selectedNodeProvider) == selected &&
        (demo || (session != null && _sameSession(session)));
    try {
      if (!demo) {
        session = await ref.read(sessionProvider.future);
        if (!current()) return;
        if (session == null) throw const VpnFailure('AUTH_REQUIRED', '请先登录账户');
        final preferences =
            await ref.read(connectionPreferencesProvider.future);
        if (!current()) return;
        if (!egress &&
            preferences.protocol != ProtocolPreference.auto &&
            preferences.protocol != ProtocolPreference.wireguard) {
          throw const VpnFailure('PROTOCOL_UNSUPPORTED',
              '当前版本支持 WireGuard，请在连接设置中选择自动或 WireGuard');
        }
        if (!egress && defaultTargetPlatform == TargetPlatform.windows) {
          final listed = await ref.refresh(nodesProvider.future);
          if (!current()) return;
          if (!windowsWireGuardSelectable(listed)) {
            _rememberLines(listed);
            // 有可用出口时才是「没选出口」；批发线路全被锁（试用或套餐到期）要说清楚原因。
            if (listed.any((n) => n.isEgress && n.available)) {
              throw const VpnFailure('ENGINE_UNAVAILABLE', '请先选择一条出口线路');
            }
            throw await _noLineOrPlan();
          }
        }
      }
      if (egress) {
        await _connectEgress(engine as WireGuardVpnEngine, selected, session!,
            userInitiated: userInitiated,
            current: current,
            validAttempt: validAttempt);
        return;
      }
      final protocol = demo ? 'MOCK' : 'WIREGUARD';
      final nodes = await ref.refresh(nodesProvider.future);
      if (!current()) return;
      if (!validAttempt()) throw const FormatException('连接选择或账户已变化');
      _rememberLines(nodes);
      final supported = nodes
          .where((n) => n.available && n.protocols.contains(protocol))
          .toList();
      NodeItem? node;
      if (selected != null) {
        node = supported.where((n) => n.id == selected).firstOrNull;
        if (node == null || node.probeHost == null || !validAttempt()) {
          throw await _noLineOrPlan();
        }
      } else {
        final probeable = supported
            .where((n) => n.probeHost != null && n.probePort != null)
            .toList();
        if (probeable.isNotEmpty) {
          final latencies = await probeNodes(
              probeable, (host, port) => engine.probe(host, port),
              isCurrent: validAttempt);
          if (!current()) return;
          // 顺手记下测到的延迟，首页和线路页都能显示。
          ref
              .read(latencyProvider.notifier)
              .update((known) => {...known, ...latencies});
          node = fastestProbed(probeable, latencies, last: _lately());
          if (!validAttempt()) {
            throw const FormatException('连接选择或账户已变化');
          }
          if (node == null) {
            // WireGuard 走 UDP。探测端口全部拒绝时，仍按服务端顺序试连，最多 3 条。
            await _connectProbeFallback(
              probeable,
              engine: engine,
              session: demo ? null : session,
              protocol: protocol,
              demo: demo,
              userInitiated: userInitiated,
              current: current,
              validAttempt: validAttempt,
            );
            return;
          }
        } else if (!demo &&
            egressPlatformSupported &&
            engine is WireGuardVpnEngine) {
          final egressNode = preferredEgress(nodes);
          if (egressNode == null || !validAttempt()) {
            throw await _noLineOrPlan();
          }
          await _connectEgress(engine, egressNode.id, session!,
              userInitiated: userInitiated,
              current: current,
              validAttempt: validAttempt);
          return;
        } else {
          throw await _noLineOrPlan();
        }
      }
      if (!await engine.prepare()) {
        if (current()) _notAllowed(userInitiated);
        return;
      }
      if (!current()) return;
      if (!validAttempt()) throw const FormatException('连接选择或账户已变化');
      final fresh = await ref.refresh(nodesProvider.future);
      if (!current()) return;
      _rememberLines(fresh);
      final confirmed = fresh
          .where((n) =>
              n.id == node!.id && n.available && n.protocols.contains(protocol))
          .firstOrNull;
      if (confirmed == null || confirmed.probeHost == null || !validAttempt()) {
        throw const FormatException('线路状态已变化');
      }
      _beginAttempt(confirmed);
      if (!demo && confirmed.id.startsWith('w')) {
        if (!worldvpnPlatformSupported) {
          throw const VpnFailure('ENGINE_UNAVAILABLE', '当前设备暂不支持该线路类型');
        }
        // 服务端为这台设备先删旧 peer、再建新 peer：重连或换另一条批发线路都不会叠加。
        final profile = await ref
            .read(connectionApiProvider)
            .worldvpnProfile(session!, confirmed.id);
        if (!current()) return;
        if (!validAttempt()) throw const FormatException('连接选择或账户已变化');
        _wholesaleLine = confirmed.id;
        _wholesaleUnknown = false;
        await _commitConnect(
          engine: engine,
          profile: profile,
          line: confirmed,
          current: current,
          validAttempt: validAttempt,
          reopen: (next) => _reopenLine(
            engine: engine,
            session: session,
            line: next,
            protocol: protocol,
            demo: demo,
            current: current,
            validAttempt: validAttempt,
          ),
        );
        return;
      }
      ConnectProfile profile;
      if (demo) {
        profile = ConnectProfile(
            nodeId: confirmed.id,
            protocol: 'MOCK',
            server: confirmed.probeHost!);
      } else {
        await _leaveWholesale();
        if (!current()) return;
        final native = engine as WireGuardVpnEngine;
        final key = await native.publicKey(vpnIdentity(session!));
        if (!current()) return;
        if (!validAttempt()) throw const FormatException('连接选择或账户已变化');
        final api = ref.read(connectionApiProvider);
        await api.uploadPublicKey(session, key);
        if (!current()) return;
        if (!validAttempt()) throw const FormatException('连接选择或账户已变化');
        profile = await api.profile(session, confirmed.id, key);
        if (!current()) return;
        if (!validAttempt()) throw const FormatException('连接选择或账户已变化');
      }
      await _commitConnect(
        engine: engine,
        profile: profile,
        line: confirmed,
        current: current,
        validAttempt: validAttempt,
        reopen: (next) => _reopenLine(
          engine: engine,
          session: session,
          line: next,
          protocol: protocol,
          demo: demo,
          current: current,
          validAttempt: validAttempt,
        ),
      );
    } catch (error) {
      if (!current() || error is _AttemptAborted) return;
      _noteHandshakeTimeout(error, _attemptLine?.id);
      unawaited(_attemptFailed(error));
      _acceptEngineEvents = false;
      // 用户这次连接没成：还掉刚建的批发 peer。自动重连途中不还——下一次重连时服务端会替
      // 这台设备先删旧 peer；在这里异步释放反而可能和下一次连接撞上，删掉刚建好的那条。
      // 重连彻底放弃时（致命失败）由 _recover 统一释放。
      if (userInitiated || !_armed) unawaited(_releaseWholesale());
      // 没有套餐：问一下账户，到期（含试用结束）和没开通给不同的提示和入口。
      VpnFailure? access;
      if (error is ApiException && error.code == 40301) {
        try {
          access = await _noLineOrPlan();
        } catch (_) {}
      }
      if (!current()) return;
      // 引擎可能已经替用户拦住了流量（保护开着时握手超时就是这样），照实说。
      final held = engine.canRecover && await engine.holding();
      if (!current()) return;
      ref.read(trafficHeldProvider.notifier).state = held;
      state = VpnStatus.error;
      ref.read(connectionFailureProvider.notifier).state =
          access != null && access.code != 'NO_LINE'
              ? access
              : switch (error) {
                VpnFailure failure => _withUdpHint(failure),
                ApiException e => switch (e.code) {
                    40101 ||
                    40103 ||
                    40107 ||
                    40108 =>
                      const VpnFailure('AUTH_REQUIRED', '登录或设备状态已变化，请重新登录'),
                    40301 => const VpnFailure('NO_PLAN', '没有可用套餐，请先购买或兑换套餐'),
                    40302 => const VpnFailure('TIER', '当前套餐等级不能使用该线路'),
                    40303 => const VpnFailure('QUOTA_EXHAUSTED', '流量已用完，请补充流量后重试'),
                    40305 => const VpnFailure('ACCOUNT_DISABLED', '账户暂不可用，请联系客服'),
                    40902 => VpnFailure('DEVICE_LIMIT',
                        e.message.isEmpty ? '同时在线的设备已达上限，请先在其他设备断开后再试' : e.message),
                    50302 => const VpnFailure(
                        'NODE_UNAVAILABLE', '这条线路暂时用不了，换一条试试'),
                    50304 =>
                      const VpnFailure('ADDRESS_POOL_EXHAUSTED', '线路资源暂时不足，请稍后重试'),
                    _ => VpnFailure(
                        'REQUEST_FAILED', e.message.isEmpty ? '连接失败，请重试' : e.message),
                  },
                FormatException e => VpnFailure('NODE_UNAVAILABLE',
                    e.message.isEmpty ? '线路暂不可用，请刷新后重新选择' : e.message),
                DioException e when isConnectTimeout(e) =>
                  const VpnFailure('CONNECT_TIMEOUT', '连接超时，请重试'),
                _ => const VpnFailure('CONNECT_FAILED', '连接失败，请重试'),
              };
    }
  }
}

final connectionControllerProvider =
    NotifierProvider<ConnectionController, VpnStatus>(ConnectionController.new);

/// 用户在这次尝试结束前改了主意（断开、换线、退出）。调用方应安静停下，不再换下一条。
class _AttemptAborted implements Exception {
  const _AttemptAborted();
}

/// 记下连接过程中引擎报出的失败或「已连接」，供探测失败后的换线使用。
class _HandshakeWatch {
  _HandshakeWatch(VpnEngine engine) {
    _statusSub = engine.status.listen((status) {
      if (status == VpnStatus.connected) _connected = true;
    });
    _failSub = engine.failures.listen((failure) {
      _failure ??= failure;
    });
  }

  StreamSubscription<VpnStatus>? _statusSub;
  StreamSubscription<VpnFailure>? _failSub;
  VpnFailure? _failure;
  var _connected = false;

  VpnFailure? get failure => _failure;

  Future<VpnFailure?> untilSettled({
    required Duration timeout,
    required bool Function() isCurrent,
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (true) {
      if (!isCurrent()) throw const _AttemptAborted();
      if (_failure != null) return _failure;
      if (_connected) return null;
      if (!DateTime.now().isBefore(deadline)) {
        return const VpnFailure('HANDSHAKE_TIMEOUT', '线路握手超时，请重试或更换线路');
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  Future<void> close() async {
    await _statusSub?.cancel();
    await _failSub?.cancel();
    _statusSub = null;
    _failSub = null;
  }
}
