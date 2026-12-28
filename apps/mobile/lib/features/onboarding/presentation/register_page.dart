import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/log/client_log.dart';
import '../../../core/network/api_client.dart';
import '../../../ui/ui.dart';
import 'address_field.dart';
import 'auth_failure.dart';
import 'auth_frame.dart';
import 'credential_rules.dart';
import 'onboarding_controller.dart';

/// 注册：账号是自己钱包的 USDT（TRC20）地址，密码自己设。
class RegisterPage extends ConsumerStatefulWidget {
  const RegisterPage({super.key});
  @override
  ConsumerState<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends ConsumerState<RegisterPage> {
  final _address = TextEditingController();
  final _password = TextEditingController();
  final _again = TextEditingController();
  final _passwordNode = FocusNode(), _againNode = FocusNode();
  var _busy = false, _taken = false;
  String? _addressError, _passwordError, _againError, _error;

  @override
  void dispose() {
    _address.dispose();
    _password.dispose();
    _again.dispose();
    _passwordNode.dispose();
    _againNode.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final a = addressProblem(_address.text);
    final p = passwordRuleProblem(_password.text);
    final both = passwordProblem(_password.text, _again.text);
    setState(() {
      _addressError = a;
      _passwordError = p;
      _againError = p == null ? both : null;
      _error = null;
      _taken = false;
    });
    if (a != null || both != null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _busy = true);
    try {
      final invite = await ref.read(inviteHintProvider.future);
      await ref.read(sessionProvider.notifier).registerWithAddress(
          _address.text.trim(), _password.text,
          invite: invite);
      TextInput.finishAutofillContext();
      if (mounted) context.go(Routes.home);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _taken = e.code == 40909;
        _error = switch (e.code) {
          40909 => '这个地址已经注册过了，直接登录就行。',
          42901 => '试得太快了，请过一会儿再来。',
          _ => e.message,
        };
      });
    } catch (error, stack) {
      unawaited(ClientLog.exception('register', error, stack));
      if (mounted) setState(() => _error = authFailureCopy(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _login() => context.pushReplacement(Routes.login,
      extra: _taken ? _address.text.trim() : null);

  @override
  Widget build(BuildContext context) => AuthFrame(
        footer: Column(mainAxisSize: MainAxisSize.min, children: [
          AuthError(_error),
          YhButton(_taken ? '去登录' : '注册并登录',
              busy: _busy, onTap: _taken ? _login : _submit),
          AuthSwitch('已经有账户？', '去登录', onTap: _busy ? null : _login),
        ]),
        children: [
          const YhHeadline('创建账户', note: '你的 USDT 地址就是账号，注册时不用转账。'),
          AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AddressField(
                  controller: _address,
                  enabled: !_busy,
                  error: _addressError,
                  helper: '在 TronLink 或 imToken 里复制。不要填交易所的充值地址，忘记密码时要用它证明是你。',
                  onChanged: () => setState(() {
                    _addressError = null;
                    _taken = false;
                  }),
                  onSubmitted: _passwordNode.requestFocus,
                ),
                const SizedBox(height: 20),
                YhField(
                  label: '设置密码',
                  controller: _password,
                  focusNode: _passwordNode,
                  hint: '至少 8 位，包含字母和数字',
                  error: _passwordError,
                  enabled: !_busy,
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
                  enabled: !_busy,
                  password: true,
                  ok: _again.text.isNotEmpty &&
                      passwordProblem(_password.text, _again.text) == null,
                  maxLength: 128,
                  action: TextInputAction.done,
                  autofill: const [AutofillHints.newPassword],
                  onChanged: (_) => setState(() => _againError = null),
                  onSubmitted: (_) => _submit(),
                ),
              ],
            ),
          ),
        ],
      );
}
