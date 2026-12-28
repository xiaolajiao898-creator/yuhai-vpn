import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../icons.dart';
import '../material.dart';
import '../tokens.dart';
import 'button.dart';

const _wide = 720.0;

/// 从底部升起的面板；窗口宽的时候居中显示成对话框。
Future<T?> showYhSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool dismissible = true,
  bool rootNavigator = true,
}) =>
    Navigator.of(context, rootNavigator: rootNavigator).push(_SheetRoute<T>(
      builder: builder,
      dismissible: dismissible,
      label: '关闭',
      still: context.stillMotion,
    ));

class _SheetRoute<T> extends PopupRoute<T> {
  _SheetRoute(
      {required this.builder,
      required this.dismissible,
      required this.label,
      required this.still});
  final WidgetBuilder builder;
  final bool dismissible;
  final String label;
  final bool still;

  @override
  Color get barrierColor => const Color(0x73061520);
  @override
  bool get barrierDismissible => dismissible;
  @override
  String get barrierLabel => label;
  @override
  Duration get transitionDuration =>
      Duration(milliseconds: still ? 1 : 280);
  @override
  Duration get reverseTransitionDuration =>
      Duration(milliseconds: still ? 1 : 200);

  @override
  Widget buildPage(BuildContext context, Animation<double> animation,
          Animation<double> secondaryAnimation) =>
      _SheetBody(builder: builder, dismissible: dismissible);

  @override
  Widget buildTransitions(BuildContext context, Animation<double> animation,
      Animation<double> secondaryAnimation, Widget child) {
    final curve = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic);
    if (MediaQuery.sizeOf(context).width >= _wide) {
      return FadeTransition(
          opacity: curve,
          child: ScaleTransition(
              scale: Tween(begin: .96, end: 1.0).animate(curve),
              child: child));
    }
    return SlideTransition(
        position: Tween(begin: const Offset(0, 1), end: Offset.zero)
            .animate(curve),
        child: child);
  }
}

class _SheetBody extends StatefulWidget {
  const _SheetBody({required this.builder, required this.dismissible});
  final WidgetBuilder builder;
  final bool dismissible;

  @override
  State<_SheetBody> createState() => _SheetBodyState();
}

class _SheetBodyState extends State<_SheetBody> {
  var _drag = 0.0;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final media = MediaQuery.of(context);
    final wide = media.size.width >= _wide;
    final handle = !wide && widget.dismissible;
    // 读屏进入面板时念的是里面的标题（见 SheetTitle）。
    final panel = Semantics(
      scopesRoute: true,
      explicitChildNodes: true,
      child: Container(
        width: wide ? 440 : double.infinity,
        constraints: BoxConstraints(maxHeight: media.size.height * .88),
        decoration: BoxDecoration(
          color: skin.card,
          borderRadius: wide
              ? BorderRadius.circular(YhRadius.sheet)
              : const BorderRadius.vertical(
                  top: Radius.circular(YhRadius.sheet)),
          boxShadow: skin.shadow,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: DefaultTextStyle(
            style: YhType.body.copyWith(color: skin.ink),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (handle)
                ExcludeSemantics(
                  child: Container(
                    width: 38,
                    height: 4.5,
                    margin: const EdgeInsets.only(top: 10),
                    decoration: BoxDecoration(
                        color: skin.ink.withValues(alpha: .16),
                        borderRadius: BorderRadius.circular(3)),
                  ),
                ),
              Flexible(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(
                      22,
                      handle ? 18 : 26,
                      22,
                      22 +
                          (wide ? 0 : media.padding.bottom) +
                          (wide ? 0 : media.viewInsets.bottom)),
                  child: widget.builder(context),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
    if (wide) return Center(child: panel);
    return Align(
      alignment: Alignment.bottomCenter,
      child: GestureDetector(
        onVerticalDragUpdate: widget.dismissible
            ? (d) => setState(() => _drag = (_drag + d.delta.dy).clamp(0, 800))
            : null,
        onVerticalDragEnd: widget.dismissible
            ? (d) {
                if (_drag > 110 || (d.primaryVelocity ?? 0) > 700) {
                  Navigator.of(context).maybePop();
                } else {
                  setState(() => _drag = 0);
                }
              }
            : null,
        child:
            Transform.translate(offset: Offset(0, _drag), child: panel),
      ),
    );
  }
}

/// 面板里的标题和说明。
class SheetTitle extends StatelessWidget {
  const SheetTitle(this.title, {super.key, this.note});
  final String title;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Semantics(
            header: true,
            namesRoute: true,
            child: Text(title,
                style: YhType.h1.copyWith(fontSize: 25, color: skin.ink))),
        if (note != null) ...[
          const SizedBox(height: 7),
          Text(note!,
              style: YhType.body.copyWith(height: 1.6, color: skin.ink2)),
        ],
      ]),
    );
  }
}

/// 要用户确认的事。返回 true 才继续。
Future<bool> confirmYh(
  BuildContext context, {
  required String title,
  required String body,
  required String confirm,
  String cancel = '取消',
  bool danger = false,
}) async {
  final ok = await showYhSheet<bool>(
    context,
    builder: (sheet) => _EnterKey(
      // 删除、退出这类事不能让人顺手一个回车就做了。
      onEnter: danger ? null : () => Navigator.of(sheet).pop(true),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetTitle(title, note: body),
          YhButton(confirm,
              kind: danger ? YhButtonKind.danger : YhButtonKind.primary,
              onTap: () => Navigator.of(sheet).pop(true)),
          const SizedBox(height: 10),
          YhButton(cancel,
              kind: YhButtonKind.quiet,
              size: YhButtonSize.medium,
              onTap: () => Navigator.of(sheet).pop(false)),
        ],
      ),
    ),
  );
  return ok ?? false;
}

/// 电脑上按回车等于点主按钮。用 Tab 选中了别的按钮时，回车归那个按钮。
class _EnterKey extends StatelessWidget {
  const _EnterKey({required this.onEnter, required this.child});
  final VoidCallback? onEnter;
  final Widget child;

  @override
  Widget build(BuildContext context) => Focus(
        autofocus: true,
        includeSemantics: false,
        skipTraversal: true,
        onKeyEvent: (node, event) {
          final enter = event.logicalKey == LogicalKeyboardKey.enter ||
              event.logicalKey == LogicalKeyboardKey.numpadEnter;
          if (onEnter == null ||
              !enter ||
              event is! KeyDownEvent ||
              !node.hasPrimaryFocus) {
            return KeyEventResult.ignored;
          }
          onEnter!();
          return KeyEventResult.handled;
        },
        child: child,
      );
}

enum ToastTone { info, good, bad }

/// 顶部弹一条，2.6 秒后自己收起。同一时间只有一条。
void showToast(BuildContext context, String text,
    {ToastTone tone = ToastTone.info}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  _Toast.current?.remove();
  late final OverlayEntry entry;
  entry = OverlayEntry(
      builder: (_) => _Toast(
          text: text,
          tone: tone,
          onGone: () {
            if (_Toast.current == entry) {
              entry.remove();
              _Toast.current = null;
            }
          }));
  _Toast.current = entry;
  overlay.insert(entry);
}

class _Toast extends StatefulWidget {
  const _Toast({required this.text, required this.tone, required this.onGone});
  final String text;
  final ToastTone tone;
  final VoidCallback onGone;
  static OverlayEntry? current;

  @override
  State<_Toast> createState() => _ToastState();
}

class _ToastState extends State<_Toast> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
      reverseDuration: const Duration(milliseconds: 180));
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _c.forward();
    final ms = 2600 + (widget.text.length > 16 ? 1200 : 0);
    _timer = Timer(Duration(milliseconds: ms), _leave);
  }

  Future<void> _leave() async {
    _timer?.cancel();
    if (!mounted) return;
    await _c.reverse();
    if (mounted) widget.onGone();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final curve = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);
    final (icon, color) = switch (widget.tone) {
      ToastTone.good => (YhIcons.checkCircleFill, YhSkin.lime),
      ToastTone.bad => (YhIcons.warningCircleFill, const Color(0xFFFF9A7D)),
      ToastTone.info => (YhIcons.infoFill, const Color(0xFF8FD3F2)),
    };
    return Positioned(
      top: MediaQuery.paddingOf(context).top + 10,
      left: 16,
      right: 16,
      child: SafeArea(
        top: false,
        bottom: false,
        child: Center(
          child: FadeTransition(
            opacity: curve,
            child: SlideTransition(
              position: Tween(
                      begin: Offset(0, context.stillMotion ? 0 : -.5),
                      end: Offset.zero)
                  .animate(curve),
              child: Semantics(
                liveRegion: true,
                container: true,
                child: GestureDetector(
                  onTap: _leave,
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 440),
                    padding: const EdgeInsets.fromLTRB(14, 12, 18, 12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0F2A3C),
                      borderRadius: BorderRadius.circular(17),
                      border: Border.all(
                          color: skin.dark
                              ? const Color(0x26EAF3F7)
                              : const Color(0x00000000)),
                      boxShadow: skin.shadow,
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(icon, size: 21, color: color),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(widget.text,
                            style: YhType.body.copyWith(
                                fontSize: 14.5,
                                decoration: TextDecoration.none,
                                color: const Color(0xFFF2F7F9))),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
