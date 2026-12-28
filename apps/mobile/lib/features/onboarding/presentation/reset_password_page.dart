import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/format.dart';
import '../../../core/network/api_client.dart';
import '../../../ui/ui.dart';
import '../data/auth_api.dart';
import 'address_field.dart';
import 'auth_frame.dart';
import 'credential_rules.dart';
import 'onboarding_controller.dart';

/// 忘记密码：从注册地址转一笔数量特定的 TRX，链上查到之后设新密码。
/// 数量每次不一样，别人就算同时拿你的地址找回，也认领不了你的转账。
class ResetPasswordPage extends ConsumerStatefulWidget {
  const ResetPasswordPage({super.key, this.initialAddress});
  final String? initialAddress;
  @override
  ConsumerState<ResetPasswordPage> createState() => _ResetPasswordPageState();
}

class _ResetPasswordPageState extends ConsumerState<ResetPasswordPage> {
  static const _pollEvery = Duration(seconds: 6);
  static const _giveUpAfter = Duration(minutes: 10);

  late final _address =
      TextEditingController(text: widget.initialAddress ?? '');
  final _password = TextEditingController(), _again = TextEditingController();
  final _againNode = FocusNode();
  ResetChallenge? _challenge;
  var _busy = false, _waiting = false;
  String? _addressError, _passwordError, _againError, _error, _status;
  Timer? _poll;
  DateTime? _since;

  @override
  void dispose() {
    _poll?.cancel();
    _address.dispose();
    _password.dispose();
    _again.dispose();
    _againNode.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    if (_busy) return;
    final a = addressProblem(_address.text);
    setState(() {
      _addressError = a;
      _error = null;
    });
    if (a != null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _busy = true);
    try {
      final c = await ref
          .read(authApiProvider)
          .startPasswordReset(_address.text.trim());
      if (mounted) setState(() => _challenge = c);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = switch (e.code) {
            40401 => '这个地址还没有注册过。',
            42901 => '找回的次数太多了，请过一会儿再来。',
            50303 => '找回密码暂时没有开放，请联系客服。',
            _ => e.message,
          });
    } catch (_) {
      if (mounted) setState(() => _error = '网络不通，请稍后再试。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _begin() {
    final p = passwordRuleProblem(_password.text);
    final both = passwordProblem(_password.text, _again.text);
    setState(() {
      _passwordError = p;
      _againError = p == null ? both : null;
      _error = null;
    });
    if (both != null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _waiting = true;
      _status = '正在链上查你的转账';
      _since = DateTime.now();
    });
    unawaited(_complete());
  }

  void _stop([String? message]) {
    _poll?.cancel();
    _poll = null;
    if (!mounted) return;
    setState(() {
      _waiting = false;
      _status = null;
      _error = message;
    });
  }

  Future<void> _complete() async {
    final c = _challenge;
    if (c == null || !_waiting) return;
    try {
      await ref
          .read(sessionProvider.notifier)
          .completePasswordReset(c.id, _password.text);
      _poll?.cancel();
      if (!mounted) return;
      showToast(context, '密码改好了，已经登录', tone: ToastTone.good);
      context.go(Routes.home);
    } on ApiException catch (e) {
      if (e.code == 40910) {
        final waited = DateTime.now().difference(_since ?? DateTime.now());
        if (waited > _giveUpAfter) {
          return _stop('等了很久还没查到。请看看是不是从注册地址转出的、数量是不是完全一样，再点一次。');
        }
        // 用户可能已经点了「先不等了」。
        if (!mounted || !_waiting) return;
        setState(() => _status = '还没查到，一般要 1 分钟左右，会自动再查');
        _poll = Timer(_pollEvery, () => unawaited(_complete()));
        return;
      }
      _stop(switch (e.code) {
        40401 => '这次找回已经过期，请重新发起。',
        50303 => '链上查询暂时用不了，请过一会儿再点一次。',
        _ => e.message,
      });
    } catch (_) {
      _stop('网络不通，请过一会儿再点一次。');
    }
  }

  Future<void> _copy(String value, String done) async {
    try {
      await Clipboard.setData(ClipboardData(text: value));
      if (mounted) showToast(context, done, tone: ToastTone.good);
    } catch (_) {
      if (mounted) {
        showToast(context, '没有复制成功，请手动抄一下', tone: ToastTone.bad);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _challenge;
    return c == null ? _step1(context) : _step2(context, c);
  }

  Widget _step1(BuildContext context) => AuthFrame(
        footer: Column(mainAxisSize: MainAxisSize.min, children: [
          AuthError(_error),
          YhButton('下一步', busy: _busy, onTap: _start),
        ]),
        children: [
          const YhHeadline('找回密码',
              note: '我们没有你的手机号和邮箱，所以用转账来证明是你：从注册地址转一笔很小的 TRX。'),
          AddressField(
            controller: _address,
            enabled: !_busy,
            error: _addressError,
            helper: '填注册时用的那个地址。',
            action: TextInputAction.done,
            onChanged: () => setState(() => _addressError = null),
            onSubmitted: _start,
          ),
        ],
      );

  Widget _step2(BuildContext context, ResetChallenge c) {
    final skin = context.skin;
    String two(int n) => n.toString().padLeft(2, '0');
    final end = '${two(c.expiresAt.hour)}:${two(c.expiresAt.minute)}';
    Widget copyRow(String label, String value, String done,
            {bool big = false}) =>
        Pressable(
          onTap: () => _copy(value, done),
          label: '$label $value，点一下复制',
          radius: YhRadius.card,
          scale: 1,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 16, 14),
            child: Row(children: [
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label,
                          style: YhType.note.copyWith(color: skin.ink2)),
                      const SizedBox(height: 2),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(big ? value : twoLineAddress(value),
                            style: YhType.number(big ? 28 : 14,
                                weight:
                                    big ? FontWeight.w700 : FontWeight.w500,
                                color: skin.ink,
                                height: big ? 1.2 : 1.5,
                                spacing: big ? -.01 : 0)),
                      ),
                    ]),
              ),
              const SizedBox(width: 12),
              Icon(YhIcons.copy, size: 20, color: skin.ink),
            ]),
          ),
        );
    return AuthFrame(
      footer: Column(mainAxisSize: MainAxisSize.min, children: [
        if (_status != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Row(children: [
              const YhSpinner(size: 19),
              const SizedBox(width: 11),
              Expanded(
                child: Semantics(
                    liveRegion: true,
                    child: Text(_status!,
                        style: YhType.body
                            .copyWith(fontSize: 14, color: skin.ink))),
              ),
            ]),
          ),
        AuthError(_error),
        if (_waiting)
          YhButton('先不等了', kind: YhButtonKind.quiet, onTap: _stop)
        else
          YhButton('转好了，换新密码', onTap: _begin),
        const SizedBox(height: 4),
        YhLink('重新发起',
            onTap: _waiting
                ? null
                : () => setState(() {
                      _challenge = null;
                      _error = null;
                    })),
      ]),
      children: [
        YhHeadline('转一笔 TRX',
            note: '用注册地址所在的钱包转，$end 之前有效。数量要完全一样，多一位少一位都查不到。', gap: 18),
        YhList(children: [
          copyRow('要转的数量（TRX）', c.amount, '数量复制好了', big: true),
          copyRow('转到这个地址', c.payTo, '地址复制好了'),
        ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 20),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(YhIcons.warningFill, size: 18, color: skin.amber),
            const SizedBox(width: 8),
            Expanded(
                child: Text('只转 TRX，不要转 USDT。',
                    style: YhType.body
                        .copyWith(fontSize: 14, color: skin.amber))),
          ]),
        ),
        YhField(
          label: '新密码',
          controller: _password,
          hint: '至少 8 位，包含字母和数字',
          error: _passwordError,
          enabled: !_waiting,
          password: true,
          ok: passwordRuleProblem(_password.text) == null,
          maxLength: 128,
          action: TextInputAction.next,
          autofill: const [AutofillHints.newPassword],
          onChanged: (_) => setState(() => _passwordError = null),
          onSubmitted: (_) => _againNode.requestFocus(),
        ),
        const SizedBox(height: 20),
        YhField(
          label: '再输一次',
          controller: _again,
          focusNode: _againNode,
          hint: '和上面一样',
          error: _againError,
          enabled: !_waiting,
          password: true,
          ok: _again.text.isNotEmpty &&
              passwordProblem(_password.text, _again.text) == null,
          maxLength: 128,
          action: TextInputAction.done,
          autofill: const [AutofillHints.newPassword],
          onChanged: (_) => setState(() => _againError = null),
          onSubmitted: (_) => _begin(),
        ),
      ],
    );
  }
}
