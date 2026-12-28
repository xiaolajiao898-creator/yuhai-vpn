import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../ui/ui.dart';
import '../data/connection_preferences.dart';

/// 连接设置：保护、方便、外观三组。每一项改完立刻保存在这台设备上。
class ConnectionSettingsPage extends ConsumerStatefulWidget {
  const ConnectionSettingsPage({super.key});

  @override
  ConsumerState<ConnectionSettingsPage> createState() =>
      _ConnectionSettingsPageState();
}

class _ConnectionSettingsPageState
    extends ConsumerState<ConnectionSettingsPage> {
  var _saving = false;

  /// 保存失败时开关会回到原来的样子，并说明没有存上。
  Future<void> _save(
      Future<void> Function(ConnectionPreferencesController c) change) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await change(ref.read(connectionPreferencesProvider.notifier));
    } catch (_) {
      if (mounted) {
        showToast(context, '没有保存成功，还是原来的设置，请重试',
            tone: ToastTone.bad);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _protocol(ProtocolPreference now) async {
    final picked = await showYhSheet<ProtocolPreference>(context,
        builder: (sheet) => _ProtocolSheet(now: now));
    if (picked == null || picked == now || !mounted) return;
    await _save((c) => c.setProtocol(picked));
  }

  @override
  Widget build(BuildContext context) => YhPage(
        title: '连接设置',
        children: [
          YhAsync<ConnectionPreferences>(
            value: ref.watch(connectionPreferencesProvider),
            onRetry: () => ref.invalidate(connectionPreferencesProvider),
            loading: const YhListSkeleton(rows: 4, avatar: false),
            errorTitle: '设置没有读出来',
            errorBody: (_) => '本机存储暂时出错，再试一次。',
            builder: _content,
          ),
        ],
      );

  Widget _content(ConnectionPreferences p) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const YhSection('保护', first: true),
          YhList(children: [
            YhSwitchRow(
                key: const ValueKey('leak-protect'),
                title: '断网保护',
                subtitle: '掉线重连时先断网，流量不会漏出去',
                value: p.leakProtect,
                onChanged: (v) => _save((c) => c.setLeakProtect(v))),
            YhSwitchRow(
                key: const ValueKey('auto-recover'),
                title: '自动重连',
                subtitle: '掉线自动重连，不行就换同地区线路',
                value: p.autoRecover,
                onChanged: (v) => _save((c) => c.setAutoRecover(v))),
            YhRow(
                key: const ValueKey('kill-switch-guidance'),
                icon: YhIcons.shieldStar,
                title: '想保护得更严',
                strong: false,
                onTap: () => showYhSheet<void>(context,
                    builder: (_) => const _StrictSheet())),
            if (defaultTargetPlatform == TargetPlatform.android)
              YhRow(
                  key: const ValueKey('keep-alive-guidance'),
                  icon: YhIcons.deviceMobile,
                  title: '锁屏后老是断开',
                  strong: false,
                  onTap: () => showYhSheet<void>(context,
                      builder: (_) => const _KeepAliveSheet())),
          ]),
          const YhSection('方便'),
          YhList(children: [
            YhSwitchRow(
                key: const ValueKey('automatic-connect'),
                title: '打开就连',
                subtitle: '打开 App 时自动连上次的线路',
                value: p.autoConnect,
                onChanged: (v) => _save((c) => c.setAutoConnect(v))),
            YhRow(
                key: const ValueKey('select-connection-protocol'),
                icon: YhIcons.pathLine,
                title: '协议',
                value: p.protocol == ProtocolPreference.auto
                    ? '自动'
                    : p.protocol.label,
                onTap: () => _protocol(p.protocol)),
          ]),
          const YhSection('外观'),
          YhSegment<AppearancePreference>(
            value: p.appearance,
            onChanged: (v) => _save((c) => c.setAppearance(v)),
            items: const [
              (AppearancePreference.system, '跟随系统', YhIcons.deviceMobile),
              (AppearancePreference.light, '浅色', YhIcons.sun),
              (AppearancePreference.dark, '深色', YhIcons.moon),
            ],
          ),
          const SizedBox(height: 11),
          YhList(children: [
            YhSwitchRow(
                key: const ValueKey('reduce-connection-motion'),
                title: '减少动画',
                subtitle: '艾丽和星球不动，更省电',
                value: p.reduceMotion,
                onChanged: (v) => _save((c) => c.setReduceMotion(v))),
          ]),
        ],
      );
}

class _ProtocolSheet extends StatelessWidget {
  const _ProtocolSheet({required this.now});
  final ProtocolPreference now;

  static String _note(ProtocolPreference p) => switch (p) {
        ProtocolPreference.auto => '按线路选合适的，一般不用改',
        ProtocolPreference.wireguard => '速度快、省电，走 UDP',
        ProtocolPreference.vlessReality => '看起来像在访问普通网站，适合管得严的网络',
        ProtocolPreference.trojan => '看起来像普通网页访问',
        ProtocolPreference.shadowsocks2022 => '轻量，兼容性好',
      };

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SheetTitle('用哪种协议', note: '只影响这台设备。线路支持哪种，就在里面按你的偏好选。'),
        for (final p in ProtocolPreference.values)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Pressable(
              key: ValueKey('protocol-${p.wireValue}'),
              onTap: () => Navigator.of(context).pop(p),
              selected: p == now,
              radius: YhRadius.field,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                    color: p == now ? skin.limeSoft : skin.card2,
                    borderRadius: BorderRadius.circular(YhRadius.field)),
                child: Row(children: [
                  Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(p.label,
                              style: YhType.item.copyWith(color: skin.ink)),
                          Text(_note(p),
                              style: YhType.note.copyWith(color: skin.ink2)),
                        ]),
                  ),
                  if (p == now)
                    Icon(YhIcons.checkCircleFill,
                        size: 22, color: skin.limeText),
                ]),
              ),
            ),
          ),
      ],
    );
  }
}

/// 应用不会替用户改系统设置，这里只说清楚系统自己的开关在哪里、和断网保护差在哪里。
class _StrictSheet extends StatelessWidget {
  const _StrictSheet();

  @override
  Widget build(BuildContext context) {
    final android = defaultTargetPlatform == TargetPlatform.android;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SheetTitle('想保护得更严'),
        const _Tip('断网保护管什么', '掉线、重连的时候拦住本地网络，直到新线路接上，或者你点「断开」。'),
        _Tip(
            '它管不到什么',
            android
                ? 'App 被系统清掉以后，要过几秒才自己连回来，这几秒拦不住。手机刚开机、还没打开 App 时也拦不住。'
                : 'App 被系统结束、或电脑刚开机还没打开 App 时，它不在运行，拦不住。'),
        if (android) ...[
          const _Tip('打开系统的锁',
              '在系统的 VPN 设置里点宇海VPN 右边的齿轮，打开「始终开启的 VPN」和「屏蔽未使用 VPN 的所有连接」。'),
          const SizedBox(height: 4),
          YhButton('去系统设置',
              onTap: () => _openSystem(
                  context, 'openVpnSettings', '没能打开，请到系统设置里找 VPN')),
        ] else
          const _Tip('电脑上怎么拦', '重连期间用系统防火墙拦住其他程序的全部网络连接；宇海VPN 退出后规则自动消失，不会把网络锁死。'),
      ],
    );
  }
}

/// 安卓手机为了省电会关后台程序，国产系统尤其凶。应用自己改不了，只能教用户去哪里改。
class _KeepAliveSheet extends StatelessWidget {
  const _KeepAliveSheet();

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetTitle('锁屏后老是断开'),
          const _Tip('多半是手机在省电', '手机会把后台的程序关掉，VPN 也跟着断。下面几处改一次就行，各家手机的叫法不太一样。'),
          const _Tip('省电策略', '在应用设置里找「省电」或「电池」，改成「无限制」或「允许后台活动」。'),
          const _Tip('自启动', '小米、OPPO、vivo、华为的应用设置里还有「自启动」，把它打开。'),
          const _Tip('最近任务', '长按宇海VPN，点一下小锁，一键清理的时候就不会关掉它。'),
          const SizedBox(height: 4),
          YhButton('去应用设置',
              onTap: () => _openSystem(
                  context, 'openAppSettings', '没能打开，请到系统设置里找宇海VPN')),
        ],
      );
}

class _Tip extends StatelessWidget {
  const _Tip(this.title, this.body);
  final String title, body;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: YhType.item.copyWith(color: context.skin.ink)),
          const SizedBox(height: 2),
          Text(body,
              style: YhType.body.copyWith(
                  fontSize: 14, height: 1.6, color: context.skin.ink2)),
        ]),
      );
}

/// 打开系统的设置页；打不开就告诉用户自己去哪里找。
Future<void> _openSystem(
    BuildContext context, String page, String failed) async {
  var ok = false;
  try {
    ok = await const MethodChannel('yuhai/vpn').invokeMethod<bool>(page) ??
        false;
  } catch (_) {}
  if (!ok && context.mounted) showToast(context, failed);
}
