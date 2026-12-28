/// 所有页面的地址。
abstract final class Routes {
  static const splash = '/';
  static const sessionUnavailable = '/session-unavailable';

  // 没登录
  static const welcome = '/welcome';
  static const register = '/welcome/register';
  static const login = '/welcome/login';
  static const resetPassword = '/welcome/reset';
  static const restore = '/welcome/restore';

  /// 注册后备份账户密钥，这时已经登录。
  static const backup = '/welcome/backup';

  // 底部三个入口
  static const home = '/home';
  static const lines = '/lines';
  static const me = '/me';

  static const check = '/check';
  static const plans = '/plans';
  static const orders = '/orders';
  static const pay = '/orders/:orderNo/pay';
  static const payResult = '/orders/:orderNo/result';
  static const redeem = '/redeem';
  static const devices = '/me/devices';
  static const usage = '/me/usage';
  static const ledger = '/me/ledger';
  static const invite = '/me/invite';
  static const rewards = '/me/invite/rewards';
  static const connection = '/me/connection';
  static const account = '/me/account';
  static const about = '/me/about';
  static const help = '/me/help';

  static String payFor(String orderNo) =>
      pay.replaceFirst(':orderNo', Uri.encodeComponent(orderNo));
  static String resultFor(String orderNo) =>
      payResult.replaceFirst(':orderNo', Uri.encodeComponent(orderNo));
}

/// 按本机读到的会话决定去哪一页。
/// 读取出错不等于退出登录：欢迎页会给这台设备新建身份，所以先停在说明页让用户重试。
String? sessionRedirect({
  required bool loading,
  required bool hasError,
  required bool loggedIn,
  required String location,
}) {
  if (loading) return location == Routes.splash ? null : Routes.splash;
  if (hasError) {
    return location == Routes.sessionUnavailable
        ? null
        : Routes.sessionUnavailable;
  }
  final outside = location.startsWith(Routes.welcome);
  if (location == Routes.splash || location == Routes.sessionUnavailable) {
    return loggedIn ? Routes.home : Routes.welcome;
  }
  if (!loggedIn && !outside) return Routes.welcome;
  if (loggedIn && outside && location != Routes.backup) return Routes.home;
  return null;
}
