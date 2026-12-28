import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/connection/presentation/connection_controller.dart';
import '../features/home/data/account_view.dart';
import '../features/nodes/data/countries.dart';
import '../features/onboarding/presentation/onboarding_controller.dart';
import '../platform/vpn/vpn_engine.dart';
import 'router.dart';

/// 右下角图标上写什么、菜单里能做什么。
@immutable
class TrayState {
  const TrayState(this.status, this.action,
      {this.on = false, this.keep = false});

  /// 鼠标停在图标上看到的状态。
  final String status;

  /// 菜单里的动作；空的就不显示。
  final String action;

  /// 图标亮着（已连接）还是灰的。
  final bool on;

  /// 关窗口时只收起来，不退出：退出隧道就断了，用户还以为自己受保护。
  final bool keep;

  factory TrayState.of(VpnStatus status,
      {String? place, bool held = false, bool signedIn = true}) {
    final to = place == null ? '' : ' $place';
    return switch (status) {
      VpnStatus.connected => TrayState('已连接$to', '断开', on: true, keep: true),
      VpnStatus.connecting =>
        TrayState('正在连接$to', held ? '断开并恢复网络' : '取消', keep: true),
      VpnStatus.reconnecting =>
        TrayState('正在重连$to', held ? '断开并恢复网络' : '取消', keep: true),
      VpnStatus.disconnecting => const TrayState('正在断开', '', keep: true),
      VpnStatus.error when held =>
        const TrayState('没连上，网络先拦住了', '断开并恢复网络', keep: true),
      VpnStatus.error => TrayState('没连上', signedIn ? '再试一次' : ''),
      VpnStatus.disconnected => TrayState('未连接', signedIn ? '连接' : ''),
    };
  }

  Map<String, Object> toMap() =>
      {'status': status, 'action': action, 'on': on, 'keep': keep};

  @override
  bool operator ==(Object other) =>
      other is TrayState &&
      other.status == status &&
      other.action == action &&
      other.on == on &&
      other.keep == keep;
  @override
  int get hashCode => Object.hash(status, action, on, keep);
}

/// Windows 右下角的图标。连着的时候点窗口的关闭，只是收到这里，隧道不断；
/// 从菜单退出时先断开、放开网络，再关程序。画图标和菜单的是 windows/runner。
class AppTray extends ConsumerStatefulWidget {
  const AppTray({super.key, required this.child});
  final Widget child;

  static const channel = MethodChannel('yuhai/window');

  /// 有原生窗口的 Windows 才有右下角的图标。
  static bool get supported =>
      debugSupported ??
      (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows);
  @visibleForTesting
  static bool? debugSupported;

  /// 关掉程序，右下角的图标一起拿掉（直接结束进程会留下一个空图标）。
  static Future<void> quit() => channel.invokeMethod<void>('quit');

  @override
  ConsumerState<AppTray> createState() => _AppTrayState();
}

class _AppTrayState extends ConsumerState<AppTray> {
  TrayState? _sent;
  var _leaving = false;

  @override
  void initState() {
    super.initState();
    if (AppTray.supported) AppTray.channel.setMethodCallHandler(_onCall);
  }

  @override
  void dispose() {
    if (AppTray.supported) AppTray.channel.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> _onCall(MethodCall call) async {
    switch (call.method) {
      case 'trayAction':
        await _act();
      case 'trayQuit':
        await _leave();
    }
  }

  Future<void> _act() async {
    final controller = ref.read(connectionControllerProvider.notifier);
    if (ref.read(trafficHeldProvider)) return controller.release();
    final status = ref.read(connectionControllerProvider);
    final idle = status == VpnStatus.disconnected || status == VpnStatus.error;
    if (idle && ref.read(accountViewProvider).valueOrNull?.block != null) {
      // 套餐到期、还没开通：打开窗口，首页上写着怎么办。
      ref.read(routerProvider).go(Routes.home);
      await AppTray.channel.invokeMethod<void>('show');
      return;
    }
    await controller.toggle();
  }

  Future<void> _leave() async {
    if (_leaving) return;
    _leaving = true;
    try {
      final status = ref.read(connectionControllerProvider);
      if (status != VpnStatus.disconnected || ref.read(trafficHeldProvider)) {
        await ref
            .read(connectionControllerProvider.notifier)
            .release()
            .timeout(const Duration(seconds: 6));
      }
    } catch (_) {
      // 断开没有得到确认也要能退出：进程结束时隧道和拦截规则会一起消失；
      // WireGuard 官方组件的隧道服务例外，下次打开 App 时会先收掉。
    }
    await AppTray.quit();
  }

  void _send(TrayState next) {
    if (next == _sent) return;
    _sent = next;
    AppTray.channel
        .invokeMethod<void>('setTray', next.toMap())
        .catchError((Object _) {
      // 测试环境没有原生窗口。
    });
  }

  @override
  Widget build(BuildContext context) {
    if (AppTray.supported) {
      final line = ref.watch(activeLineProvider);
      final next = TrayState.of(
        ref.watch(connectionControllerProvider),
        place: line == null ? null : countryName(line.countryCode),
        held: ref.watch(trafficHeldProvider),
        signedIn: ref.watch(sessionProvider).valueOrNull != null,
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _send(next);
      });
    }
    return widget.child;
  }
}
