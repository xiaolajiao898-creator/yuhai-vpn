import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../tokens.dart';

/// 所有能点的东西都包这一层：按下微缩、键盘可以选中和触发、读屏能念出来。
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.onTap,
    required this.child,
    this.label,
    this.hint,
    this.selected,
    this.link = false,
    this.radius = YhRadius.card,
    this.scale = .98,
    this.dimWhenDisabled = true,
    this.haptic = false,
    this.onLongPress,
  });

  final VoidCallback? onTap, onLongPress;
  final Widget child;

  /// 读屏念的话。不传就念里面的文字。
  final String? label;
  final String? hint;
  final bool? selected;
  final bool link;

  /// 键盘焦点框的圆角。
  final double radius;
  final double scale;
  final bool dimWhenDisabled;
  final bool haptic;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  var _down = false, _focus = false, _hover = false;

  void _set({bool? down, bool? focus, bool? hover}) {
    if (!mounted) return;
    setState(() {
      _down = down ?? _down;
      _focus = focus ?? _focus;
      _hover = hover ?? _hover;
    });
  }

  void _tap() {
    if (widget.haptic) HapticFeedback.lightImpact();
    widget.onTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    final on = widget.onTap != null;
    final still = context.stillMotion;
    return Semantics(
      container: true,
      button: !widget.link,
      link: widget.link,
      enabled: on,
      selected: widget.selected,
      label: widget.label,
      hint: widget.hint,
      onTap: on ? _tap : null,
      excludeSemantics: widget.label != null,
      child: FocusableActionDetector(
        enabled: on,
        mouseCursor: on ? SystemMouseCursors.click : MouseCursor.defer,
        onShowFocusHighlight: (v) => _set(focus: v),
        onShowHoverHighlight: (v) => _set(hover: v),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) {
            _tap();
            return null;
          }),
          ButtonActivateIntent:
              CallbackAction<ButtonActivateIntent>(onInvoke: (_) {
            _tap();
            return null;
          }),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTapDown: on ? (_) => _set(down: true) : null,
          onTapUp: on ? (_) => _set(down: false) : null,
          onTapCancel: on ? () => _set(down: false) : null,
          onTap: on ? _tap : null,
          onLongPress: widget.onLongPress,
          child: AnimatedScale(
            scale: _down && !still ? widget.scale : 1,
            duration: const Duration(milliseconds: 110),
            curve: Curves.easeOut,
            child: AnimatedOpacity(
              opacity: !on && widget.dimWhenDisabled
                  ? .45
                  : _hover && !_down
                      ? .9
                      : 1,
              duration: const Duration(milliseconds: 120),
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(widget.radius),
                  border: Border.all(
                      width: 2,
                      strokeAlign: BorderSide.strokeAlignOutside,
                      color: _focus
                          ? context.skin.sea
                          : const Color(0x00000000)),
                ),
                child: widget.child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
