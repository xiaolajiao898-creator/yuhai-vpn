import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format.dart';
import '../../../core/reload.dart';
import '../../../ui/ui.dart';
import '../../home/data/me_api.dart';
import '../../settings/data/device_removal_auth.dart';
import '../data/account_api.dart';

class DevicesPage extends ConsumerStatefulWidget {
  const DevicesPage({super.key});
  @override
  ConsumerState<DevicesPage> createState() => _DevicesPageState();
}

class _DevicesPageState extends ConsumerState<DevicesPage> {
  String? _removing, _error;

  Future<void> _refresh() async {
    if (_removing != null) return;
    await ref.reload(devicesProvider);
  }

  /// 移除别的设备前，先用系统锁屏或指纹确认是本人。取消和不支持都不放行。
  Future<void> _remove(AccountDevice device) async {
    if (device.isCurrent || _removing != null) return;
    final yes = await confirmYh(context,
        title: '移除「${device.displayName}」？',
        body: '它会退出你的账户。以后要用，得在那台设备上重新登录。',
        confirm: '移除',
        danger: true);
    if (!yes || !mounted) return;
    setState(() {
      _removing = device.id;
      _error = null;
    });
    var verified = false;
    try {
      verified = await ref.read(deviceRemovalAuthProvider).confirmIdentity();
      if (!mounted) return;
      if (!verified) {
        setState(() => _error = '没有确认是你本人，设备没有移除。');
        return;
      }
      await ref.read(accountApiProvider).removeDevice(device.id);
      if (!mounted) return;
      ref.invalidate(meProvider);
      await ref.reload(devicesProvider);
      if (mounted) {
        showToast(context, '已经移除，名额空出来了', tone: ToastTone.good);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = verified
            ? '暂时没有完成。请下拉刷新，看看它还在不在，再决定要不要重试。'
            : '没法确认身份。请先给这台设备设好锁屏密码，再来移除。');
      }
    } finally {
      if (mounted) setState(() => _removing = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return YhPage(
      title: '设备',
      onRefresh: _refresh,
      children: [
        YhAsync<DeviceList>(
          value: ref.watch(devicesProvider),
          onRetry: () => ref.invalidate(devicesProvider),
          loading: const YhListSkeleton(rows: 3),
          errorTitle: '设备列表没有加载出来',
          builder: (list) {
            final used = list.devices.length;
            final left = list.limit - used;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                YhHeadline(
                    left > 0
                        ? '在用 $used 台，还能再加 $left 台'
                        : '$used 台都用上了',
                    note: left > 0
                        ? '在新设备上登录同一个账户就行。'
                        : '换新设备前，先移除一台旧的，名额就空出来了。',
                    size: 26,
                    gap: 18),
                if (_error != null) ...[
                  YhCard(
                      color: skin.coralSoft,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 13),
                      child: Text(_error!,
                          style: YhType.body.copyWith(
                              fontSize: 14, color: skin.coral))),
                  const SizedBox(height: 12),
                ],
                if (list.devices.isEmpty)
                  const YhEmpty(icon: YhIcons.devices, title: '还没有登录的设备')
                else
                  YhList(children: [
                    for (final d in list.devices)
                      _DeviceRow(
                          device: d,
                          busy: _removing == d.id,
                          onRemove: _removing == null
                              ? () => _remove(d)
                              : null),
                  ]),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 14, 4, 0),
                  child: Text('要退出这台设备，请到「账户与安全」。',
                      style: YhType.note.copyWith(color: skin.ink3)),
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _DeviceRow extends StatelessWidget {
  const _DeviceRow(
      {required this.device, required this.busy, required this.onRemove});
  final AccountDevice device;
  final bool busy;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final d = device;
    final desk = d.platform == 'WINDOWS' || d.platform == 'MACOS';
    final kind = switch (d.platform) {
      'WINDOWS' => 'Windows 电脑',
      'MACOS' => 'Mac',
      'IOS' => 'iPhone / iPad',
      'ANDROID' => '安卓',
      _ => '',
    };
    final seen = d.lastSeen;
    return YhRow(
      minHeight: 78,
      leading: RoundIcon(desk ? YhIcons.desktop : YhIcons.deviceMobile,
          size: 44,
          square: true,
          color: skin.sea,
          background: skin.seaSoft),
      title: d.displayName,
      subtitle: d.isCurrent
          ? '就是这台'
          : [
              if (kind.isNotEmpty) kind,
              seen == null ? '暂无使用记录' : '${agoText(seen)} 用过',
            ].join('，'),
      trailing: d.isCurrent
          ? const YhTag('本机')
          : busy
              ? const Padding(
                  padding: EdgeInsets.all(12), child: YhSpinner(size: 20))
              : YhLink('移除',
                  key: ValueKey('remove-device-${d.id}'),
                  size: 14,
                  color: skin.coral,
                  onTap: onRemove),
    );
  }
}
