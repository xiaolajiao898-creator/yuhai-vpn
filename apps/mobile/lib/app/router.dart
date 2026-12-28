import 'package:flutter/foundation.dart' show ChangeNotifier, kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/platform/platform_name.dart';
import '../features/account/presentation/account_page.dart';
import '../features/account/presentation/devices_page.dart';
import '../features/account/presentation/ledger_page.dart';
import '../features/account/presentation/me_page.dart';
import '../features/account/presentation/redeem_page.dart';
import '../features/check/presentation/check_page.dart';
import '../features/home/presentation/home_page.dart';
import '../features/home/presentation/side_plan.dart';
import '../features/invite/presentation/invite_page.dart';
import '../features/invite/presentation/rewards_page.dart';
import '../features/nodes/presentation/lines_page.dart';
import '../features/onboarding/presentation/backup_page.dart';
import '../features/onboarding/presentation/login_page.dart';
import '../features/onboarding/presentation/onboarding_controller.dart';
import '../features/onboarding/presentation/register_page.dart';
import '../features/onboarding/presentation/reset_password_page.dart';
import '../features/onboarding/presentation/restore_page.dart';
import '../features/onboarding/presentation/welcome_page.dart';
import '../features/payment/data/orders_api.dart';
import '../features/payment/presentation/orders_page.dart';
import '../features/payment/presentation/pay_page.dart';
import '../features/payment/presentation/pay_result_page.dart';
import '../features/plans/presentation/plans_page.dart';
import '../features/settings/presentation/about_page.dart';
import '../features/settings/presentation/connection_settings_page.dart';
import '../features/traffic/presentation/usage_page.dart';
import '../ui/ui.dart';
import 'routes.dart';
import 'shell.dart';
import 'start_pages.dart';

export 'routes.dart';

/// 用电脑版界面还是手机版。预览和测试可以换。
final desktopUiProvider = Provider<bool>((_) => !kIsWeb && isDesktop);

/// 最外层的导航器。更新提示这类不属于某一页的弹窗挂在它上面。
final rootNavigatorKeyProvider = Provider<GlobalKey<NavigatorState>>(
    (_) => GlobalKey<NavigatorState>(debugLabel: 'root'));

typedef _Build = Widget Function(GoRouterState state);

String? _text(GoRouterState s) => s.extra is String ? s.extra! as String : null;

/// 没登录时的页面。
final _outside = <String, _Build>{
  Routes.splash: (_) => const SplashPage(),
  Routes.sessionUnavailable: (_) => const SessionUnavailablePage(),
  Routes.welcome: (_) => const WelcomePage(),
  Routes.register: (_) => const RegisterPage(),
  Routes.login: (s) => LoginPage(initialAddress: _text(s)),
  Routes.resetPassword: (s) => ResetPasswordPage(initialAddress: _text(s)),
  Routes.restore: (_) => const RestorePage(),
  Routes.backup: (s) => s.extra is BackupArgs
      ? BackupPage(args: s.extra! as BackupArgs)
      : const SplashPage(),
};

/// 三个主入口。
final _tabs = <String, _Build>{
  Routes.home: (_) => const HomePage(),
  Routes.lines: (_) => const LinesPage(),
  Routes.me: (_) => const MePage(),
};

/// 登录后的二级页面。
final _inside = <String, _Build>{
  Routes.check: (_) => const CheckPage(),
  Routes.plans: (_) => const PlansPage(),
  Routes.redeem: (_) => const RedeemPage(),
  Routes.orders: (_) => const OrdersPage(),
  Routes.pay: (s) => PayPage(
      key: ValueKey(s.pathParameters['orderNo']),
      orderNo: s.pathParameters['orderNo']!,
      initial: s.extra is Map<String, dynamic>
          ? s.extra! as Map<String, dynamic>
          : null),
  Routes.payResult: (s) => PayResultPage(
      orderNo: s.pathParameters['orderNo']!,
      order: s.extra is OrderView ? s.extra! as OrderView : null),
  Routes.devices: (_) => const DevicesPage(),
  Routes.usage: (_) => const UsagePage(),
  Routes.ledger: (_) => const LedgerPage(),
  Routes.invite: (_) => const InvitePage(),
  Routes.rewards: (_) => const RewardsPage(),
  Routes.connection: (_) => const ConnectionSettingsPage(),
  Routes.account: (_) => const AccountPage(),
  Routes.about: (_) => const AboutPage(),
};

/// 手机：三个入口各自保留状态，二级页面盖在上面。
List<RouteBase> _phoneRoutes() => [
      StatefulShellRoute.indexedStack(
        builder: (_, __, shell) => PhoneShell(shell: shell),
        branches: [
          for (final e in _tabs.entries)
            StatefulShellBranch(routes: [
              GoRoute(path: e.key, builder: (_, s) => e.value(s)),
            ]),
        ],
      ),
      for (final e in _inside.entries)
        GoRoute(path: e.key, builder: (_, s) => e.value(s)),
    ];

/// 电脑：左侧导航一直在，右边换页面，淡入淡出。
List<RouteBase> _desktopRoutes() => [
      ShellRoute(
        builder: (_, state, child) => DesktopShell(
            location: state.uri.path,
            footer: const SidePlanCard(),
            child: child),
        routes: [
          for (final e in {..._tabs, ..._inside}.entries)
            GoRoute(path: e.key, pageBuilder: (_, s) => _fade(s, e.value(s))),
        ],
      ),
    ];

Page<void> _fade(GoRouterState state, Widget child) => CustomTransitionPage(
      key: state.pageKey,
      transitionDuration: const Duration(milliseconds: 160),
      reverseTransitionDuration: const Duration(milliseconds: 120),
      transitionsBuilder: (_, animation, __, child) => FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
          child: child),
      child: child,
    );

final routerProvider = Provider<GoRouter>((ref) {
  final changed = _SessionChanges(ref);
  ref.onDispose(changed.dispose);
  final desktop = ref.watch(desktopUiProvider);
  final router = GoRouter(
    navigatorKey: ref.watch(rootNavigatorKeyProvider),
    initialLocation: Routes.splash,
    // 登录、退出、会话失效时重新决定去哪一页。
    refreshListenable: changed,
    redirect: (_, state) {
      final session = ref.read(sessionProvider);
      return sessionRedirect(
        loading: session.isLoading,
        hasError: session.hasError,
        loggedIn: session.valueOrNull != null,
        location: state.matchedLocation,
      );
    },
    routes: [
      for (final e in _outside.entries)
        desktop
            ? GoRoute(path: e.key, pageBuilder: (_, s) => _fade(s, e.value(s)))
            : GoRoute(path: e.key, builder: (_, s) => e.value(s)),
      ...desktop ? _desktopRoutes() : _phoneRoutes(),
    ],
    errorBuilder: (context, _) => YhPage(children: [
      YhEmpty(
          title: '没有这个页面',
          body: '可能是链接过期了。',
          action: '回首页',
          onAction: () => context.go(Routes.home)),
    ]),
  );
  ref.onDispose(router.dispose);
  return router;
});

class _SessionChanges extends ChangeNotifier {
  _SessionChanges(Ref ref) {
    ref.listen(sessionProvider, (_, __) => notifyListeners());
  }
}
