import 'lab.dart';

/// 演示要看哪种情况。网页地址里带参数就能切，例如 `?account=trialEnded&theme=dark`。
/// 只有演示入口会用到，正式包里没有。
enum DemoAccount {
  active,
  trial,
  noPlan,
  trialEnded,
  expired,
  quota,
  suspended,
  signedOut
}

enum DemoEngine { ok, fail, slow, held, stuck }

enum DemoNet { good, udp, offline, dns, server, lines }

enum DemoPay {
  signed,
  unsigned,
  bad,
  review,
  confirming,
  paid,
  completed,
  credited,
  expired,
  cancelled
}

class DemoScenario {
  const DemoScenario({
    this.account = DemoAccount.active,
    this.engine = DemoEngine.ok,
    this.net = DemoNet.good,
    this.pay = DemoPay.signed,
    this.desktop,
    this.theme,
    this.empty = false,
    this.broken = false,
    this.legacy = false,
    this.top = 0,
    this.bottom = 0,
    this.control = 0,
    this.lab,
  });

  factory DemoScenario.fromQuery(Map<String, String> q) {
    T pick<T extends Enum>(List<T> all, String key, T fallback) =>
        all.where((v) => v.name == q[key]).firstOrNull ?? fallback;
    return DemoScenario(
      account: pick(DemoAccount.values, 'account', DemoAccount.active),
      engine: pick(DemoEngine.values, 'engine', DemoEngine.ok),
      net: pick(DemoNet.values, 'net', DemoNet.good),
      pay: pick(DemoPay.values, 'pay', DemoPay.signed),
      desktop: q['os'] == null ? null : q['os'] == 'windows',
      theme: q['theme'],
      empty: q['empty'] == '1',
      broken: q['broken'] == '1',
      legacy: q['legacy'] == '1',
      top: double.tryParse(q['top'] ?? '') ?? 0,
      bottom: double.tryParse(q['bottom'] ?? '') ?? 0,
      control: int.tryParse(q['control'] ?? '') ?? 0,
      lab: LabSetup.decode(q['lab']),
    );
  }

  final DemoAccount account;
  final DemoEngine engine;
  final DemoNet net;
  final DemoPay pay;

  /// 强制用电脑版或手机版界面；为空时按窗口宽窄。
  final bool? desktop;
  final String? theme;

  /// 没有任何记录的新账户。
  final bool empty;

  /// 所有接口都失败。
  final bool broken;

  /// 用账户密钥的老账户，没有登录地址。
  final bool legacy;

  /// 状态栏和底部手势条的高度。
  final double top, bottom;

  /// 自动测试用的本机端口，0 是不开。
  final int control;

  /// 有它就用正式的隧道引擎去连实测台，见 lab.dart。
  final LabSetup? lab;
}
