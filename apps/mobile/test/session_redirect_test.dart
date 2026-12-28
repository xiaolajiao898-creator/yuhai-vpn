import 'package:flutter_test/flutter_test.dart';
import 'package:yuhai_vpn/app/routes.dart';

void main() {
  test('读取会话失败时停在重试页，而不是欢迎页', () {
    expect(
      sessionRedirect(
        loading: false,
        hasError: true,
        loggedIn: false,
        location: Routes.lines,
      ),
      Routes.sessionUnavailable,
    );
    expect(
      sessionRedirect(
        loading: false,
        hasError: true,
        loggedIn: false,
        location: Routes.sessionUnavailable,
      ),
      isNull,
    );
  });

  test('登录之后不停在欢迎页；备份密钥那一页除外', () {
    String? go(String at, {bool loggedIn = true}) => sessionRedirect(
        loading: false, hasError: false, loggedIn: loggedIn, location: at);
    expect(go(Routes.login), Routes.home);
    expect(go(Routes.splash), Routes.home);
    expect(go(Routes.sessionUnavailable), Routes.home);
    expect(go(Routes.backup), isNull);
    expect(go(Routes.plans), isNull);
    expect(go(Routes.register, loggedIn: false), isNull);
    expect(go(Routes.pay, loggedIn: false), Routes.welcome);
  });

  test('订单号放进地址里会转义，不会跳到别的页面', () {
    expect(Routes.payFor('A-1'), '/orders/A-1/pay');
    expect(Routes.payFor('../me'), '/orders/..%2Fme/pay');
    expect(Routes.resultFor('A 1'), '/orders/A%201/result');
  });

  test('确实没有登录时才去欢迎页', () {
    expect(
      sessionRedirect(
        loading: false,
        hasError: false,
        loggedIn: false,
        location: Routes.home,
      ),
      Routes.welcome,
    );
    expect(
      sessionRedirect(
        loading: true,
        hasError: false,
        loggedIn: false,
        location: Routes.home,
      ),
      Routes.splash,
    );
  });
}
