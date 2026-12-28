import '../../../platform/vpn/vpn_engine.dart';
import 'account_view.dart';

/// 首页最上面的两行字：现在是什么状态、接下来会怎样。只根据真实状态写，不编。
class HomeText {
  const HomeText(this.title, [this.note]);
  final String title;
  final String? note;
}

/// 连接失败里属于「账户不能用」的几种，和套餐入口放在一起处理。
AccessBlock? blockOfFailure(VpnFailure? failure, {required bool trial}) =>
    AccessBlock.of(failure?.code, trial: trial);

HomeText homeText({
  required VpnStatus status,
  VpnFailure? failure,
  String? notice,
  AccessBlock? block,
  String? place,
  bool held = false,
}) {
  if (block != null &&
      (status == VpnStatus.disconnected || status == VpnStatus.error)) {
    return switch (block) {
      AccessBlock.noPlan => const HomeText('还没开通', '先免费用 24 小时，满意再买'),
      AccessBlock.trialEnded => const HomeText('试用用完了', '选个套餐，马上能接着连'),
      AccessBlock.expired => const HomeText('套餐到期了', '续上就能接着连'),
      AccessBlock.quota => const HomeText('流量用完了', '补充之后就能接着连'),
      AccessBlock.suspended => const HomeText('账户停用了', '请联系客服，换线路解决不了'),
    };
  }
  switch (status) {
    case VpnStatus.disconnected:
      return const HomeText('未连接', '网络没有加密，点连接就开始保护');
    case VpnStatus.connecting:
      return HomeText(
          '正在连接',
          notice ??
              (place == null ? '正在挑最快的线路' : '正在和$place建立加密隧道'));
    case VpnStatus.reconnecting:
      return HomeText('正在重连', notice ?? '线路断了，正在接回来');
    case VpnStatus.connected:
      return HomeText('已连接', notice);
    case VpnStatus.disconnecting:
      return const HomeText('正在断开');
    case VpnStatus.error:
      if (held) {
        return HomeText('网络先拦住了', notice ?? failure?.message);
      }
      return switch (failure?.code) {
        'DEVICE_LIMIT' => HomeText('设备满了', failure!.message),
        'PERMISSION_DENIED' =>
          const HomeText('需要你允许', '系统会弹出 VPN 授权，点「允许」才能连接'),
        'VPN_REVOKED' => HomeText('被系统断开了', failure!.message),
        'VPN_LOST' => HomeText('连接断开了', failure!.message),
        'AUTH_REQUIRED' => HomeText('需要重新登录', failure!.message),
        _ => HomeText('没连上', failure?.message ?? '再试一次，或者换一条线路'),
      };
  }
}
