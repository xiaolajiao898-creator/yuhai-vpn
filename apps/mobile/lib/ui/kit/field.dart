import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../icons.dart';
import '../material.dart';
import '../tokens.dart';
import 'button.dart';

/// 这台机器多半接着键盘（电脑）。打开表单时只在电脑上把光标自动放进第一格；
/// 手机上这样做会马上弹出键盘，挡住半个屏幕。
bool get hasKeyboard =>
    !kIsWeb &&
    switch (defaultTargetPlatform) {
      TargetPlatform.windows ||
      TargetPlatform.macOS ||
      TargetPlatform.linux =>
        true,
      _ => false,
    };

/// 输入框：标题在上，说明或错误在下。
class YhField extends StatefulWidget {
  const YhField({
    super.key,
    required this.label,
    required this.controller,
    this.hint,
    this.helper,
    this.error,
    this.focusNode,
    this.keyboardType,
    this.action,
    this.autofill,
    this.formatters,
    this.onChanged,
    this.onSubmitted,
    this.password = false,
    this.enabled = true,
    this.ok = false,
    this.mono = false,
    this.maxLength,
    this.maxLines = 1,
    this.trailing,
    this.capital = TextCapitalization.none,
    this.autofocus = false,
    this.filled,
  });

  final String label;
  final TextEditingController controller;
  final String? hint, helper, error;
  final FocusNode? focusNode;
  final TextInputType? keyboardType;
  final TextInputAction? action;
  final Iterable<String>? autofill;
  final List<TextInputFormatter>? formatters;
  final ValueChanged<String>? onChanged, onSubmitted;

  /// 密码：默认遮住，右边有显示按钮。
  final bool password;
  final bool enabled;

  /// 内容没问题：右边打勾。
  final bool ok;

  /// 地址、邀请码等用数字字体。
  final bool mono;
  final int? maxLength;
  final int maxLines;
  final Widget? trailing;
  final TextCapitalization capital;
  final bool autofocus;

  /// 放在白色面板里时换一个底色，不然看不出框。
  final Color? filled;

  @override
  State<YhField> createState() => _YhFieldState();
}

class _YhFieldState extends State<YhField> {
  FocusNode? _own;
  FocusNode get _node => widget.focusNode ?? (_own ??= FocusNode());
  var _hide = true;

  @override
  void initState() {
    super.initState();
    _node.addListener(_changed);
  }

  @override
  void didUpdateWidget(YhField old) {
    super.didUpdateWidget(old);
    if (widget.error != null && old.error == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reveal());
    }
  }

  /// 这一格出错了，但可能正好在窗口外面或被底下的按钮挡住：滚到看得见的地方。
  void _reveal() {
    final box = mounted ? context.findRenderObject() : null;
    if (box is! RenderBox || !box.hasSize) return;
    box.showOnScreen(
      rect: Rect.fromLTRB(0, -8, box.size.width, box.size.height + 26),
      duration: Duration(milliseconds: context.stillMotion ? 0 : 180),
      curve: Curves.easeOut,
    );
  }

  @override
  void dispose() {
    _node.removeListener(_changed);
    _own?.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final bad = widget.error != null;
    final edge = bad
        ? skin.coral
        : _node.hasFocus
            ? skin.sea
            : const Color(0x00000000);
    final style = widget.mono
        ? YhType.number(15.5,
            weight: FontWeight.w500, color: skin.ink, height: 1.4, spacing: 0)
        : YhType.body.copyWith(fontSize: 16, color: skin.ink);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 7),
          child: ExcludeSemantics(
            child: Text(widget.label,
                style: YhType.section
                    .copyWith(fontSize: 14, color: skin.ink)),
          ),
        ),
        AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          constraints: const BoxConstraints(minHeight: 58),
          decoration: BoxDecoration(
            color: widget.filled ?? skin.card,
            borderRadius: BorderRadius.circular(YhRadius.field),
            border: Border.all(color: edge, width: 1.6),
          ),
          padding: const EdgeInsets.only(left: 15, right: 7),
          child: Row(children: [
            Expanded(
              child: Material(
                type: MaterialType.transparency,
                child: Semantics(
                  label: widget.label,
                  textField: true,
                  child: TextField(
                    controller: widget.controller,
                    focusNode: _node,
                    enabled: widget.enabled,
                    autofocus: widget.autofocus,
                    keyboardType: widget.keyboardType,
                    textInputAction: widget.action,
                    textCapitalization: widget.capital,
                    autofillHints: widget.autofill,
                    inputFormatters: widget.formatters,
                    onChanged: widget.onChanged,
                    onSubmitted: widget.onSubmitted,
                    obscureText: widget.password && _hide,
                    autocorrect: false,
                    enableSuggestions: false,
                    maxLength: widget.maxLength,
                    maxLines: widget.maxLines,
                    minLines: 1,
                    style: style,
                    decoration: InputDecoration(
                      isCollapsed: true,
                      border: InputBorder.none,
                      counterText: '',
                      contentPadding: const EdgeInsets.symmetric(vertical: 16),
                      hintText: widget.hint,
                      hintStyle: YhType.body
                          .copyWith(fontSize: 15.5, color: skin.ink3),
                      hintMaxLines: 1,
                    ),
                  ),
                ),
              ),
            ),
            if (widget.trailing != null) widget.trailing!,
            if (widget.ok && !bad)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 9),
                child: Icon(YhIcons.checkCircleFill,
                    size: 21, color: YhSkin.good, semanticLabel: '格式正确'),
              ),
            if (widget.password)
              YhIconButton(_hide ? YhIcons.eye : YhIcons.eyeSlash,
                  label: _hide ? '显示密码' : '隐藏密码',
                  size: 21,
                  color: skin.ink3,
                  onTap: () => setState(() => _hide = !_hide)),
          ]),
        ),
        if (bad || widget.helper != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 7, 4, 0),
            child: Semantics(
              liveRegion: bad,
              child: Text(widget.error ?? widget.helper!,
                  style: YhType.note
                      .copyWith(color: bad ? skin.coral : skin.ink2)),
            ),
          ),
      ],
    );
  }
}

/// 搜索框：左边放大镜，有字时右边可以清空。
class YhSearchField extends StatefulWidget {
  const YhSearchField(
      {super.key,
      required this.controller,
      required this.onChanged,
      required this.hint,
      this.height = 50,
      this.color});
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final String hint;
  final double height;
  final Color? color;

  @override
  State<YhSearchField> createState() => _YhSearchFieldState();
}

class _YhSearchFieldState extends State<YhSearchField> {
  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Container(
      constraints: BoxConstraints(minHeight: widget.height),
      padding: const EdgeInsets.only(left: 15, right: 4),
      decoration: BoxDecoration(
          color: widget.color ?? skin.card,
          borderRadius: BorderRadius.circular(YhRadius.field)),
      child: Row(children: [
        Icon(YhIcons.magnifyingGlass, size: 19, color: skin.ink3),
        const SizedBox(width: 10),
        Expanded(
          child: Material(
            type: MaterialType.transparency,
            child: TextField(
              controller: widget.controller,
              textInputAction: TextInputAction.search,
              autocorrect: false,
              onChanged: (v) {
                widget.onChanged(v);
                setState(() {});
              },
              style: YhType.body.copyWith(color: skin.ink),
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
                hintText: widget.hint,
                hintStyle: YhType.body.copyWith(color: skin.ink3),
              ),
            ),
          ),
        ),
        if (widget.controller.text.isNotEmpty)
          YhIconButton(YhIcons.x, label: '清空', size: 16, box: 40,
              color: skin.ink3, onTap: () {
            widget.controller.clear();
            widget.onChanged('');
            setState(() {});
          }),
      ]),
    );
  }
}
