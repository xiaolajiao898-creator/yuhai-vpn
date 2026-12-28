import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../platform/secure_window.dart';
import '../../../ui/ui.dart';
import 'auth_frame.dart';
import 'onboarding_controller.dart';

class BackupArgs {
  const BackupArgs({required this.accountNo, required this.accountSecret});
  final String accountNo;
  final String accountSecret;
}

/// 保存账户密钥。密钥只在这里出现一次，丢了找不回来，所以要勾选确认才放行。
class BackupPage extends ConsumerStatefulWidget {
  const BackupPage({super.key, required this.args});
  final BackupArgs args;

  @override
  ConsumerState<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends ConsumerState<BackupPage> {
  var _saved = false, _busy = false;

  @override
  void initState() {
    super.initState();
    // 这一页禁止截屏和录屏，最近任务里也不显示内容（安卓 FLAG_SECURE）。
    SecureWindow.acquire();
  }

  @override
  void dispose() {
    SecureWindow.release();
    super.dispose();
  }

  Future<void> _done() async {
    setState(() => _busy = true);
    try {
      await ref.read(authApiProvider).ackBackup();
    } catch (_) {
      // 没标记上也放行，服务端的状态不影响使用。
    }
    if (mounted) context.go(Routes.home);
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final secret = widget.args.accountSecret;
    final account = widget.args.accountNo.replaceAllMapped(
        RegExp(r'(\d{4})(?=\d)'), (m) => '${m[1]} ');
    return AuthFrame(
      back: false,
      footer: Column(mainAxisSize: MainAxisSize.min, children: [
        Semantics(
          checked: _saved,
          label: '我已经保存好了，知道丢了就找不回来',
          excludeSemantics: true,
          onTap: () => setState(() => _saved = !_saved),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _saved = !_saved),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 16),
              child: Row(children: [
                YhRadio(selected: _saved),
                const SizedBox(width: 12),
                Expanded(
                    child: Text('我已经保存好了，知道丢了就找不回来',
                        style: YhType.body.copyWith(color: skin.ink))),
              ]),
            ),
          ),
        ),
        YhButton('进入宇海VPN', busy: _busy, onTap: _saved ? _done : null),
      ]),
      children: [
        const YhHeadline('保存账户密钥',
            note: '换手机时要靠它找回账户。我们没有你的手机号和邮箱，丢了帮不了你。'),
        YhCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('账户号', style: YhType.note.copyWith(color: skin.ink2)),
              Text(account, style: YhType.number(19, color: skin.ink)),
              const SizedBox(height: 14),
              Text('账户密钥', style: YhType.note.copyWith(color: skin.ink2)),
              const SizedBox(height: 2),
              Text(secret,
                  style: YhType.number(19,
                      weight: FontWeight.w700,
                      color: skin.ink,
                      height: 1.4,
                      spacing: .04)),
              const SizedBox(height: 16),
              Center(
                child: Container(
                  decoration: BoxDecoration(
                      color: const Color(0xFFFFFFFF),
                      borderRadius: BorderRadius.circular(14)),
                  padding: const EdgeInsets.all(12),
                  child: YhQr('YHSECRET:$secret',
                      size: 148, label: '账户密钥二维码'),
                ),
              ),
              const SizedBox(height: 16),
              YhButton('复制密钥',
                  icon: YhIcons.copy,
                  kind: YhButtonKind.quiet,
                  size: YhButtonSize.medium, onTap: () async {
                await Clipboard.setData(ClipboardData(text: secret));
                HapticFeedback.lightImpact();
                if (context.mounted) {
                  showToast(context, '复制好了，请马上存到安全的地方',
                      tone: ToastTone.good);
                }
              }),
            ],
          ),
        ),
      ],
    );
  }
}
