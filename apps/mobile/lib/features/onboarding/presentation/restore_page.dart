import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/log/client_log.dart';
import '../../../core/network/api_client.dart';
import '../../../ui/ui.dart';
import '../data/auth_api.dart';
import 'auth_failure.dart';
import 'auth_frame.dart';
import 'device_limit_sheet.dart';
import 'onboarding_controller.dart';

/// 老用户用账户密钥恢复账户。设备满了就选一台移除。
class RestorePage extends ConsumerStatefulWidget {
  const RestorePage({super.key});
  @override
  ConsumerState<RestorePage> createState() => _RestorePageState();
}

class _RestorePageState extends ConsumerState<RestorePage> {
  final _secret = TextEditingController();
  var _busy = false;
  String? _error;

  @override
  void dispose() {
    _secret.dispose();
    super.dispose();
  }

  void _fail(String text) {
    if (mounted) setState(() => _error = text);
  }

  Future<void> _submit() async {
    if (_busy || _secret.text.trim().isEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      try {
        await ref.read(sessionProvider.notifier).restore(_secret.text);
      } on DeviceLimitReached catch (e) {
        if (!mounted) return;
        if (e.ticket.isEmpty || e.devices.isEmpty) return _fail(e.message);
        final id =
            await pickDeviceToRemove(context, e.devices, limit: e.limit);
        if (!mounted) return;
        if (id == null || id.isEmpty) return _fail(e.message);
        await ref.read(sessionProvider.notifier).replaceDevice(e.ticket, id);
      }
      if (mounted) context.go(Routes.home);
    } on ApiException catch (e) {
      _fail(e.code == 42902 ? '试的次数太多了，请过一会儿再来' : e.message);
    } catch (error, stack) {
      unawaited(ClientLog.exception('restore', error, stack));
      _fail(authFailureCopy(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _paste() async {
    String? text;
    try {
      text = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim();
    } catch (_) {
      text = null;
    }
    if (!mounted) return;
    if (text == null || text.isEmpty) {
      showToast(context, '剪贴板里没有内容');
      return;
    }
    setState(() {
      _secret.text = text!.length > 80 ? text.substring(0, 80) : text;
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) => AuthFrame(
        footer: Column(mainAxisSize: MainAxisSize.min, children: [
          YhButton('恢复账户',
              busy: _busy,
              onTap: _secret.text.trim().isEmpty ? null : _submit),
          AuthSwitch('记得地址和密码？', '去登录',
              onTap:
                  _busy ? null : () => context.pushReplacement(Routes.login)),
        ]),
        children: [
          const YhHeadline('用账户密钥恢复',
              note: '以前注册时让你保存的那一串，YH 开头。大小写和横线都可以不管。'),
          YhField(
            label: '账户密钥',
            controller: _secret,
            hint: 'YH-XXXX-XXXX-XXXX-XXXX-XXXX',
            autofocus: hasKeyboard,
            error: _error,
            enabled: !_busy,
            mono: true,
            maxLength: 80,
            maxLines: 2,
            capital: TextCapitalization.characters,
            keyboardType: TextInputType.visiblePassword,
            action: TextInputAction.done,
            onChanged: (_) => setState(() => _error = null),
            onSubmitted: (_) => _submit(),
            trailing: _secret.text.isEmpty
                ? YhLink('粘贴', size: 14, onTap: _busy ? null : _paste)
                : null,
          ),
        ],
      );
}
