import 'package:flutter/widgets.dart';

import '../tokens.dart';

/// 一段内容出现或收起：高度慢慢展开，前后的东西跟着平滑移动，按钮不会跳。
/// 收起的过程里保留最后的内容，免得数字先变空再消失。
class YhReveal extends StatefulWidget {
  const YhReveal({super.key, required this.show, required this.child});
  final bool show;
  final Widget child;

  @override
  State<YhReveal> createState() => _YhRevealState();
}

class _YhRevealState extends State<YhReveal>
    with SingleTickerProviderStateMixin {
  late final _open = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
      reverseDuration: const Duration(milliseconds: 240),
      value: widget.show ? 1 : 0);
  late final _height =
      CurvedAnimation(parent: _open, curve: Curves.easeInOutCubic);
  late final _fade = CurvedAnimation(
      parent: _open, curve: const Interval(.35, 1, curve: Curves.easeOut));
  late Widget _last = widget.child;

  @override
  void didUpdateWidget(YhReveal old) {
    super.didUpdateWidget(old);
    if (widget.show) _last = widget.child;
    if (widget.show == old.show) return;
    if (context.stillMotion) {
      _open.value = widget.show ? 1 : 0;
    } else {
      widget.show ? _open.forward() : _open.reverse();
    }
  }

  @override
  void dispose() {
    _height.dispose();
    _fade.dispose();
    _open.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _open,
        builder: (context, _) => _open.isDismissed
            ? const SizedBox.shrink()
            : ExcludeSemantics(
                excluding: !widget.show,
                child: IgnorePointer(
                  ignoring: !widget.show,
                  child: ClipRect(
                    child: Align(
                      alignment: Alignment.topCenter,
                      heightFactor: _height.value,
                      child: FadeTransition(opacity: _fade, child: _last),
                    ),
                  ),
                ),
              ),
      );
}
