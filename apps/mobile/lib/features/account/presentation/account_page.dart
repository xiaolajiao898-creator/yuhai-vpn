import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format.dart';
import '../../../core/network/api_client.dart';
import '../../../ui/ui.dart';
import '../../connection/presentation/connection_controller.dart';
import '../../home/data/me_api.dart';
import '../../onboarding/presentation/credential_rules.dart';
import '../../onboarding/presentation/onboarding_controller.dart';
import '../data/account_api.dart';

/// 账户与安全：登录地址或账户号、密码或密钥、退出。
class AccountPage extends ConsumerStatefulWidget {
  const AccountPage({super.key});
  @override
  ConsumerState<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends ConsumerState<AccountPage> {
  var _leaving = false;
  String? _error;

  Future<void> _logout({required bool byAddress, required bool saved}) async {
    final yes = await confirmYh(context,
        title: '退出这个账户？',
        body: byAddress
            ? '会断开连接，这台设备也不再占名额。以后用你的地址和密码就能登录。'
            : saved
                ? '会断开连接，这台设备也不再占名额。以后要用你保存的账户密钥找回。'
                : '你还没有确认备份过账户密钥。退出之后只能靠密钥找回账户，请先确认已经保存好。',
        confirm: byAddress || saved ? '退出' : '密钥存好了，退出',
        cancel: '先不退',
        danger: true);
    if (!yes || !mounted) return;
    setState(() {
      _leaving = true;
      _error = null;
    });
    final engine = ref.read(vpnEngineProvider);
    final api = ref.read(accountApiProvider);
    final session = ref.read(sessionProvider.notifier);
    try {
      // 先取消还在等权限的连接请求，再等它断开；迟到的权限结果不能又连上。
      ref.invalidate(connectionControllerProvider);
      await engine.disconnect();
      // 服务器没答应时保留本机登录，让用户重试。
      await api.logout();
      await session.signOut();
      if (!mounted) return;
      ref.invalidate(meProvider);
      ref.invalidate(devicesProvider);
    } catch (_) {
      if (mounted) {
        setState(() => _error = '还没有退出成功，请检查网络再试。账户仍在这台设备上。');
      }
    } finally {
      if (mounted) setState(() => _leaving = false);
    }
  }

  Future<void> _copy(String text, String what) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) showToast(context, '$what复制好了', tone: ToastTone.good);
    } catch (_) {
      if (mounted) {
        showToast(context, '没有复制成功，请手动抄一下', tone: ToastTone.bad);
      }
    }
  }

  Future<void> _password() async {
    final done = await showYhSheet<bool>(context,
        builder: (_) => const _ChangePassword());
    if (done == true && mounted) {
      showToast(context, '密码改好了', tone: ToastTone.good);
    }
  }

  @override
  Widget build(BuildContext context) => YhPage(
        title: '账户与安全',
        children: [
          YhAsync<Map<String, dynamic>>(
            value: ref.watch(meProvider),
            onRetry: () => ref.invalidate(meProvider),
            loading: const YhListSkeleton(rows: 2, avatar: false),
            errorTitle: '账户没有加载出来',
            builder: _content,
          ),
        ],
      );

  Widget _content(Map<String, dynamic> me) {
    final skin = context.skin;
    final address = me['login_address'] as String? ?? '';
    final account = me['account_no'] as String? ?? '';
    final byAddress = address.isNotEmpty;
    final saved = me['backup_acknowledged'] == true;
    final shown = byAddress ? address : account;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        YhCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                  child: Text(byAddress ? '登录地址（TRC20）' : '账户号',
                      style: YhType.note.copyWith(color: skin.ink2))),
              YhTag(me['status'] == 'ACTIVE' ? '正常' : '已停用',
                  color: me['status'] == 'ACTIVE' ? null : skin.coral,
                  background:
                      me['status'] == 'ACTIVE' ? null : skin.coralSoft),
            ]),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(shown.isEmpty ? '—' : twoLineAddress(shown),
                      style: YhType.number(byAddress ? 15.5 : 25,
                          weight:
                              byAddress ? FontWeight.w500 : FontWeight.w700,
                          color: skin.ink,
                          height: 1.45,
                          spacing: 0)),
                ),
              ),
              YhIconButton(YhIcons.copy,
                  label: byAddress ? '复制地址' : '复制账户号',
                  size: 21,
                  onTap: shown.isEmpty
                      ? null
                      : () => _copy(shown, byAddress ? '地址' : '账户号')),
            ]),
            if (byAddress && account.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('账户号 $account',
                  style: YhType.number(13,
                      weight: FontWeight.w500, color: skin.ink2, spacing: 0)),
            ],
          ]),
        ),
        const SizedBox(height: YhSpace.gap),
        if (byAddress)
          YhList(children: [
            YhRow(
                icon: YhIcons.lockKey,
                title: '修改密码',
                subtitle: '忘了密码，可以从这个地址转一笔很小的 TRX 来重设',
                onTap: _password),
          ])
        else
          YhCard(
            color: saved ? skin.card : skin.amberSoft,
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(YhIcons.keyIcon,
                  size: 22, color: saved ? skin.sea : skin.amber),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(saved ? '账户密钥已经备份' : '请保存好账户密钥',
                          style: YhType.item.copyWith(color: skin.ink)),
                      const SizedBox(height: 3),
                      Text('密钥只在创建账户时显示过一次，换设备时靠它找回账户，这里不会再显示。',
                          style: YhType.body
                              .copyWith(fontSize: 14, color: skin.ink2)),
                    ]),
              ),
            ]),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 14, 4, 0),
          child: Text(
              byAddress ? '不要把密码告诉任何人，客服也不会问你要。' : '不要把密钥告诉任何人，客服也不会问你要。',
              style: YhType.note.copyWith(color: skin.ink3)),
        ),
        const SizedBox(height: 28),
        if (_error != null) ...[
          Text(_error!, style: YhType.body.copyWith(color: skin.coral)),
          const SizedBox(height: 12),
        ],
        YhButton(_leaving ? '正在退出' : '退出账户',
            kind: YhButtonKind.danger,
            size: YhButtonSize.medium,
            icon: YhIcons.signOut,
            busy: _leaving,
            onTap: () => _logout(byAddress: byAddress, saved: saved)),
      ],
    );
  }
}

class _ChangePassword extends ConsumerStatefulWidget {
  const _ChangePassword();
  @override
  ConsumerState<_ChangePassword> createState() => _ChangePasswordState();
}

class _ChangePasswordState extends ConsumerState<_ChangePassword> {
  final _old = TextEditingController();
  final _new = TextEditingController();
  final _again = TextEditingController();
  var _busy = false;
  String? _oldError, _error;

  @override
  void dispose() {
    _old.dispose();
    _new.dispose();
    _again.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final problem = passwordProblem(_new.text, _again.text);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _busy = true;
      _error = _oldError = null;
    });
    try {
      await ref.read(authApiProvider).changePassword(_old.text, _new.text);
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() =>
            e.code == 40113 ? _oldError = '原来的密码不对' : _error = e.message);
      }
    } catch (_) {
      if (mounted) setState(() => _error = '网络不通，请稍后再试');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SheetTitle('修改密码'),
        YhField(
            label: '原来的密码',
            controller: _old,
            password: true,
            filled: skin.card2,
            error: _oldError,
            autofill: const [AutofillHints.password],
            action: TextInputAction.next),
        const SizedBox(height: 16),
        YhField(
            label: '新密码',
            controller: _new,
            password: true,
            filled: skin.card2,
            hint: '至少 8 位，包含字母和数字',
            autofill: const [AutofillHints.newPassword],
            action: TextInputAction.next),
        const SizedBox(height: 16),
        YhField(
            label: '再输一次',
            controller: _again,
            password: true,
            filled: skin.card2,
            error: _error,
            autofill: const [AutofillHints.newPassword],
            action: TextInputAction.done,
            onSubmitted: (_) => _submit()),
        const SizedBox(height: 22),
        YhButton('保存', busy: _busy, onTap: _submit),
      ],
    );
  }
}
