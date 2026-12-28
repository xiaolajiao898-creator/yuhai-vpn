import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/log/client_log.dart';
import '../../../core/network/api_client.dart';
import '../../../ui/ui.dart';
import '../data/auth_api.dart';
import 'address_field.dart';
import 'auth_failure.dart';
import 'auth_frame.dart';
import 'credential_rules.dart';
import 'device_limit_sheet.dart';
import 'onboarding_controller.dart';

/// 登录：USDT 地址加密码。设备满了就选一台移除。
class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key, this.initialAddress});
  final String? initialAddress;
  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  late final _address =
      TextEditingController(text: widget.initialAddress ?? '');
  final _password = TextEditingController();
  final _passwordNode = FocusNode();
  var _busy = false;
  String? _addressError, _passwordError, _error;

  @override
  void dispose() {
    _address.dispose();
    _password.dispose();
    _passwordNode.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final a = addressProblem(_address.text);
    setState(() {
      _addressError = a;
      _passwordError = _password.text.isEmpty ? '请输入密码' : null;
      _error = null;
    });
    if (a != null || _password.text.isEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _busy = true);
    try {
      await ref
          .read(sessionProvider.notifier)
          .loginWithPassword(_address.text.trim(), _password.text);
      _done();
    } on DeviceLimitReached catch (e) {
      await _replace(e);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = switch (e.code) {
            40113 => '地址或密码不对。',
            42901 => '试的次数太多了，请过一会儿再来。',
            40305 => '这个账户停用了，请联系客服。',
            _ => e.message,
          });
    } catch (error, stack) {
      unawaited(ClientLog.exception('login', error, stack));
      if (mounted) setState(() => _error = authFailureCopy(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _done() {
    TextInput.finishAutofillContext();
    if (mounted) context.go(Routes.home);
  }

  Future<void> _replace(DeviceLimitReached e) async {
    if (!mounted) return;
    if (e.ticket.isEmpty || e.devices.isEmpty) {
      setState(() => _error = e.message);
      return;
    }
    final id = await pickDeviceToRemove(context, e.devices, limit: e.limit);
    if (!mounted) return;
    if (id == null || id.isEmpty) {
      setState(() => _error = e.message);
      return;
    }
    try {
      await ref.read(sessionProvider.notifier).replaceDevice(e.ticket, id);
      _done();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (error, stack) {
      unawaited(ClientLog.exception('login.replace', error, stack));
      if (mounted) setState(() => _error = authFailureCopy(error));
    }
  }

  @override
  Widget build(BuildContext context) => AuthFrame(
        footer: Column(mainAxisSize: MainAxisSize.min, children: [
          AuthError(_error),
          YhButton('登录', busy: _busy, onTap: _submit),
          AuthSwitch('还没有账户？', '去注册',
              onTap: _busy
                  ? null
                  : () => context.pushReplacement(Routes.register)),
        ]),
        children: [
          const YhHeadline('欢迎回来', note: '用注册时的 USDT 地址登录。'),
          AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AddressField(
                  controller: _address,
                  enabled: !_busy,
                  error: _addressError,
                  onChanged: () => setState(() => _addressError = null),
                  onSubmitted: _passwordNode.requestFocus,
                ),
                const SizedBox(height: 20),
                YhField(
                  label: '密码',
                  controller: _password,
                  focusNode: _passwordNode,
                  hint: '登录密码',
                  error: _passwordError,
                  enabled: !_busy,
                  password: true,
                  maxLength: 128,
                  action: TextInputAction.done,
                  autofill: const [AutofillHints.password],
                  onChanged: (_) => setState(() => _passwordError = null),
                  onSubmitted: (_) => _submit(),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            YhLink('用账户密钥恢复',
                size: 14,
                onTap: _busy ? null : () => context.push(Routes.restore)),
            YhLink('忘记密码',
                size: 14,
                onTap: _busy
                    ? null
                    : () => context.push(Routes.resetPassword,
                        extra: _address.text.trim())),
          ]),
        ],
      );
}
