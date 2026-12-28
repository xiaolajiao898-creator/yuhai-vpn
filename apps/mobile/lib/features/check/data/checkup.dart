import '../../home/data/account_view.dart';

/// 体检的四项。
enum CheckItem { net, server, lines, udp }

enum CheckState { waiting, running, ok, bad, skipped }

/// 一项的结果：状态、一句话、右边的毫秒数。
class CheckLine {
  const CheckLine(this.state, this.note, [this.ms]);
  final CheckState state;
  final String note;
  final int? ms;

  static const waiting = CheckLine(CheckState.waiting, '等一下');
  static const running = CheckLine(CheckState.running, '正在检查');
}

/// 找到的问题。只报最要紧的一个，用户一次只处理一件事。
enum CheckProblem {
  /// 上不了网。
  offline,

  /// 能上网，但查不到域名。
  dns,

  /// 连不上宇海服务器。
  server,

  /// 网络没问题，是账户不能用。
  account,

  /// 已经连上，但数据过不去。
  tunnel,

  /// 线路都没有响应。
  lines,

  /// UDP 被拦。
  udp,
}

/// 结论下面的按钮做什么。
enum CheckAction { connect, home, retry, plans, lines, tcp, support }

/// 几项测试的原始结果。
class CheckFacts {
  const CheckFacts({
    this.internet,
    this.dns = false,
    this.server,
    this.block,
    this.connected = false,
    this.tunnel,
    this.regions = 0,
    this.regionsUp = 0,
    this.canTestLines = true,
    this.udp,
    this.needsUdp = true,
    this.tcpLine,
  });
  final int? internet, server, tunnel, udp;
  final bool dns, connected, canTestLines;

  /// 能换过去的 TCP 线路编号；没有就是 null。
  final String? tcpLine;

  /// 现在的线路里有没有走 UDP 的（WireGuard）。没有的话 UDP 被拦也不影响。
  final bool needsUdp;
  final AccessBlock? block;
  final int regions, regionsUp;

  CheckProblem? get problem {
    if (connected) {
      // 已经连上时，其他几项都是从隧道里走的，先看隧道。
      if (tunnel == null) return CheckProblem.tunnel;
      return server == null ? CheckProblem.server : null;
    }
    // 服务器都连得上，说明网络和域名没问题，不用再看那几个公共地址。
    if (server == null) {
      if (internet == null) return CheckProblem.offline;
      if (!dns) return CheckProblem.dns;
      return CheckProblem.server;
    }
    if (block != null) return CheckProblem.account;
    if (canTestLines && regions > 0 && regionsUp == 0) {
      return CheckProblem.lines;
    }
    if (needsUdp && udp == null) return CheckProblem.udp;
    return null;
  }
}

class CheckVerdict {
  const CheckVerdict(this.title, this.body, this.action, this.button,
      {this.good = false});
  final String title, body, button;
  final CheckAction action;
  final bool good;
}

/// 一句结论，加一个能点的办法。
CheckVerdict verdictOf(CheckFacts f) => switch (f.problem) {
      null when f.connected => const CheckVerdict(
          '都没问题', '隧道是通的，网页和应用都在走加密线路。', CheckAction.home, '回首页',
          good: true),
      null => const CheckVerdict(
          '都没问题', '网络、服务器和线路都是好的，可以放心连。', CheckAction.connect, '现在就连',
          good: true),
      CheckProblem.offline => const CheckVerdict('现在上不了网',
          '先看看 Wi-Fi 或手机流量。酒店、机场的 Wi-Fi 要先在浏览器里登录。', CheckAction.retry, '再检查一遍'),
      CheckProblem.dns => const CheckVerdict('网络通，但查不到网址',
          '多半是路由器或 DNS 的问题。重启一下路由器，或者换成手机流量。', CheckAction.retry, '再检查一遍'),
      CheckProblem.server => const CheckVerdict('连不上宇海服务器',
          '你的网络是好的，可能是它挡住了我们。换个网络或手机流量再试。', CheckAction.retry, '再检查一遍'),
      CheckProblem.account => switch (f.block!) {
          AccessBlock.suspended => const CheckVerdict('账户停用了',
              '网络和线路都没问题，换线路解决不了。请联系客服。', CheckAction.support, '联系客服'),
          AccessBlock.quota => const CheckVerdict('流量用完了',
              '网络和线路都没问题，补充流量就能接着连。', CheckAction.plans, '看看套餐'),
          AccessBlock.noPlan => const CheckVerdict('账户还没开通',
              '网络和线路都没问题。先领 24 小时试用，或者选个套餐。', CheckAction.plans, '去开通'),
          AccessBlock.trialEnded => const CheckVerdict('试用已经结束',
              '网络和线路都没问题，选个套餐就能接着连。', CheckAction.plans, '看看套餐'),
          AccessBlock.expired => const CheckVerdict('套餐到期了',
              '网络和线路都没问题，续上就能接着连。', CheckAction.plans, '去续费'),
        },
      CheckProblem.tunnel => const CheckVerdict('连着，但数据过不去',
          '断开再连一次，或者换一条线路。', CheckAction.lines, '换条线路'),
      CheckProblem.lines => const CheckVerdict('线路都没有回应',
          '你的网络可能挡住了这些线路。换个网络或手机流量再试。', CheckAction.retry, '再检查一遍'),
      CheckProblem.udp when f.tcpLine != null => const CheckVerdict('问题在这个网络',
          '它不放行 WireGuard 用的 UDP。换一条走 TCP 的线路就能连，或者改用手机流量。', CheckAction.tcp, '换 TCP 线路再连'),
      CheckProblem.udp => const CheckVerdict('问题在这个网络',
          '它不放行 WireGuard 用的 UDP。换个 Wi-Fi，或者改用手机流量。', CheckAction.retry, '再检查一遍'),
    };
