import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../tokens.dart';
import 'pressable.dart';

class YhSwitch extends StatefulWidget {
  const YhSwitch({super.key, required this.value, required this.onChanged});
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  State<YhSwitch> createState() => _YhSwitchState();
}

class _YhSwitchState extends State<YhSwitch> {
  var _focus = false;

  void _flip() {
    HapticFeedback.selectionClick();
    widget.onChanged?.call(!widget.value);
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final on = widget.value;
    const time = Duration(milliseconds: 190);
    return FocusableActionDetector(
      enabled: widget.onChanged != null,
      mouseCursor: widget.onChanged != null
          ? SystemMouseCursors.click
          : MouseCursor.defer,
      onShowFocusHighlight: (v) => setState(() => _focus = v),
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) {
          _flip();
          return null;
        }),
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: widget.onChanged == null ? null : _flip,
        child: AnimatedContainer(
          duration: time,
          width: 50,
          height: 30,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color:
                on ? YhSkin.limeEdge : skin.ink.withValues(alpha: .18),
            borderRadius: BorderRadius.circular(15),
            border: _focus
                ? Border.all(
                    color: skin.sea,
                    width: 2,
                    strokeAlign: BorderSide.strokeAlignOutside)
                : null,
          ),
          child: AnimatedAlign(
            duration: time,
            curve: Curves.easeOutBack,
            alignment: on ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              width: 24,
              height: 24,
              decoration: const BoxDecoration(
                color: Color(0xFFFFFFFF),
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                      color: Color(0x40000000),
                      blurRadius: 3,
                      offset: Offset(0, 1))
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 几选一，横着排。
class YhSegment<T> extends StatelessWidget {
  const YhSegment(
      {super.key,
      required this.value,
      required this.items,
      required this.onChanged});
  final T value;
  final List<(T, String, IconData?)> items;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
          color: skin.card,
          borderRadius: BorderRadius.circular(YhRadius.card)),
      child: Row(children: [
        for (final (v, text, icon) in items)
          Expanded(
            child: Pressable(
              onTap: () => onChanged(v),
              selected: v == value,
              radius: 15,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                constraints: const BoxConstraints(minHeight: 46),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                decoration: BoxDecoration(
                    color: v == value
                        ? skin.ink
                        : skin.ink.withValues(alpha: 0),
                    borderRadius: BorderRadius.circular(15)),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (icon != null) ...[
                      Icon(icon,
                          size: 18,
                          color: v == value ? skin.card : skin.ink2),
                      const SizedBox(width: 6),
                    ],
                    // 字很大的时候缩一点放进去，不折成两行。
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(text,
                            style: YhType.section.copyWith(
                                fontSize: 14,
                                color: v == value ? skin.card : skin.ink2)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ]),
    );
  }
}
