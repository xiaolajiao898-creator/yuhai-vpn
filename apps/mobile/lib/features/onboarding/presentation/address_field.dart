import 'package:flutter/services.dart';

import '../../../ui/ui.dart';
import 'credential_rules.dart';

/// 填 USDT（TRC20）地址。填对了自动打勾，空着时右边是「粘贴」。
class AddressField extends StatefulWidget {
  const AddressField({
    super.key,
    required this.controller,
    this.error,
    this.helper,
    this.enabled = true,
    this.action = TextInputAction.next,
    this.onChanged,
    this.onSubmitted,
    this.autofocus = false,
  });
  final TextEditingController controller;
  final String? error, helper;
  final bool enabled, autofocus;
  final TextInputAction action;
  final VoidCallback? onChanged, onSubmitted;

  @override
  State<AddressField> createState() => _AddressFieldState();
}

class _AddressFieldState extends State<AddressField> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  /// 用户点了「粘贴」才读剪贴板。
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
    widget.controller.text = text.length > 64 ? text.substring(0, 64) : text;
    widget.onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    final text = widget.controller.text.trim();
    return YhField(
      label: 'USDT 地址（TRC20）',
      controller: widget.controller,
      hint: 'T 开头，共 34 位',
      helper: widget.helper,
      error: widget.error,
      enabled: widget.enabled,
      autofocus: widget.autofocus || hasKeyboard,
      ok: addressProblem(text) == null,
      mono: true,
      maxLength: 64,
      maxLines: 2,
      keyboardType: TextInputType.visiblePassword,
      action: widget.action,
      autofill: const [AutofillHints.username],
      onChanged: (_) => widget.onChanged?.call(),
      onSubmitted: (_) => widget.onSubmitted?.call(),
      trailing: text.isEmpty
          ? YhLink('粘贴', size: 14, onTap: widget.enabled ? _paste : null)
          : null,
    );
  }
}
