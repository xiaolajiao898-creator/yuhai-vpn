import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../icons.dart';
import '../material.dart';
import '../tokens.dart';
import 'button.dart';

/// 电脑版左侧导航的宽度。页面从左边距里看出自己是不是在电脑版外壳里。
const double sideRail = 212;

/// 状态栏文字颜色跟着主题走。
SystemUiOverlayStyle overlayFor(YhSkin skin) =>
    (skin.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
        .copyWith(
      statusBarColor: const Color(0x00000000),
      systemNavigationBarColor: const Color(0x00000000),
      systemNavigationBarDividerColor: const Color(0x00000000),
      systemNavigationBarContrastEnforced: false,
      systemNavigationBarIconBrightness:
          skin.dark ? Brightness.light : Brightness.dark,
    );

/// 页面最外层：底色、默认文字样式、状态栏。
class YhCanvas extends StatelessWidget {
  const YhCanvas({super.key, required this.child, this.color});
  final Widget child;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayFor(skin),
      child: Material(
        color: color ?? skin.bg,
        child: DefaultTextStyle(
            style: YhType.body.copyWith(color: skin.ink), child: child),
      ),
    );
  }
}

/// 二级页面：左上返回、中间标题、内容滚动、底部可以放一个主按钮。
class YhPage extends StatelessWidget {
  const YhPage({
    super.key,
    this.title = '',
    required this.children,
    this.footer,
    this.action,
    this.backdrop,
    this.onRefresh,
    this.controller,
    this.back = true,
    this.padding = const EdgeInsets.fromLTRB(
        YhSpace.page, 10, YhSpace.page, 28),
  });

  final String title;
  final List<Widget> children;

  /// 固定在底部的按钮区。
  final Widget? footer;
  final Widget? action;

  /// 铺在最底下的画面（例如体检页的艾丽）。
  final Widget? backdrop;
  final Future<void> Function()? onRefresh;
  final ScrollController? controller;
  final bool back;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final keyboard = media.viewInsets.bottom;
    // 横屏、小屏幕弹出键盘时，按钮跟在内容后面一起滚，不占住剩下的一点地方。
    final low = media.size.height - keyboard < 460;
    final pinned = footer != null && !low;
    Widget body = CustomScrollView(
      controller: controller,
      physics: const AlwaysScrollableScrollPhysics(),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverPadding(
          padding: padding.copyWith(
              bottom: padding.bottom + (pinned ? 0 : media.padding.bottom)),
          sliver: SliverToBoxAdapter(
            child: Center(
              child: ConstrainedBox(
                constraints:
                    const BoxConstraints(maxWidth: YhSpace.readable),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ...children,
                      if (footer != null && low) ...[
                        const SizedBox(height: 22),
                        footer!,
                      ],
                    ]),
              ),
            ),
          ),
        ),
      ],
    );
    if (onRefresh != null) body = YhRefresh(onRefresh: onRefresh!, child: body);
    // 内容和底部按钮各算一组：按 Tab 先走完内容，再到按钮，不会中途跳过去。
    body = FocusTraversalGroup(child: body);
    return YhCanvas(
      child: Stack(children: [
        if (backdrop != null) Positioned.fill(child: backdrop!),
        Positioned.fill(
          child: Padding(
            padding: EdgeInsets.only(
                bottom: keyboard,
                left: media.padding.left,
                right: media.padding.right),
            child: Column(children: [
              YhHeader(title: title, back: back, action: action),
              Expanded(
                child: pinned
                    ? Stack(children: [
                        Positioned.fill(child: body),
                        const Positioned(
                            left: 0, right: 0, bottom: 0, child: YhFade()),
                      ])
                    : body,
              ),
              if (pinned)
                SafeArea(
                  top: false,
                  left: false,
                  right: false,
                  minimum: const EdgeInsets.only(bottom: 14),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                        YhSpace.page, 8, YhSpace.page, 0),
                    child: Center(
                      heightFactor: 1,
                      child: ConstrainedBox(
                          constraints: const BoxConstraints(
                              maxWidth: YhSpace.readable),
                          child: FocusTraversalGroup(child: footer!)),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// 滚动内容到底部按钮上方时淡出，不是一刀切断。
class YhFade extends StatelessWidget {
  const YhFade({super.key});

  @override
  Widget build(BuildContext context) {
    final bg = context.skin.bg;
    return IgnorePointer(
      child: Container(
        height: 22,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [bg.withValues(alpha: 0), bg],
          ),
        ),
      ),
    );
  }
}

class YhHeader extends StatelessWidget {
  const YhHeader(
      {super.key, required this.title, this.back = true, this.action});
  final String title;
  final bool back;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    // 电脑版从左侧导航直接进来的页面，没有上一页可退，就不放返回。
    final shown =
        back && (Navigator.of(context).canPop() || pad.left < sideRail);
    return Padding(
      padding: EdgeInsets.fromLTRB(12, pad.top, 12, 0),
      child: SizedBox(
        height: 52,
        child: Row(children: [
          SizedBox(
            width: 44,
            child: shown
                ? YhIconButton(YhIcons.caretLeft,
                    label: '返回', onTap: () => leave(context))
                : null,
          ),
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: YhType.title.copyWith(color: context.skin.ink)),
            ),
          ),
          ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 44),
              child: action ?? const SizedBox.shrink()),
        ]),
      ),
    );
  }

  /// 能退就退；从外面直接打开这一页时回首页。
  static void leave(BuildContext context) {
    final router = GoRouter.maybeOf(context);
    if (router != null && !Navigator.of(context).canPop()) {
      router.go('/home');
    } else {
      Navigator.of(context).maybePop();
    }
  }
}

/// 页面大标题和一句说明。
class YhHeadline extends StatelessWidget {
  const YhHeadline(this.title,
      {super.key, this.note, this.gap = 22, this.size = 32});
  final String title;
  final String? note;
  final double gap, size;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Padding(
      padding: EdgeInsets.only(bottom: gap),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Semantics(
            header: true,
            child: Text(title,
                style: YhType.h1.copyWith(fontSize: size, color: skin.ink))),
        if (note != null) ...[
          const SizedBox(height: 8),
          Text(note!,
              style: YhType.body.copyWith(
                  fontSize: 14, height: 1.55, color: skin.ink2)),
        ],
      ]),
    );
  }
}

/// 下拉刷新：拉到位出现转圈。
class YhRefresh extends StatefulWidget {
  const YhRefresh({super.key, required this.onRefresh, required this.child});
  final Future<void> Function() onRefresh;
  final Widget child;

  @override
  State<YhRefresh> createState() => _YhRefreshState();
}

class _YhRefreshState extends State<YhRefresh> {
  static const _trigger = 78.0;
  var _pull = 0.0;
  var _busy = false;

  Future<void> _run() async {
    setState(() => _busy = true);
    try {
      await widget.onRefresh();
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _pull = 0;
        });
      }
    }
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0 || _busy) return false;
    if (n is OverscrollNotification && n.overscroll < 0 && n.dragDetails != null) {
      setState(() => _pull = (_pull - n.overscroll * .5).clamp(0, 110));
    } else if (n is ScrollUpdateNotification && n.metrics.pixels < 0) {
      setState(() => _pull = (-n.metrics.pixels).clamp(0, 110));
    } else if (n is ScrollEndNotification ||
        (n is ScrollUpdateNotification && n.dragDetails == null && _pull > 0)) {
      if (_pull >= _trigger) {
        _run();
      } else if (_pull != 0) {
        setState(() => _pull = 0);
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final show = _busy ? 1.0 : (_pull / _trigger).clamp(0.0, 1.0);
    return NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: Stack(children: [
        AnimatedPadding(
          duration: const Duration(milliseconds: 180),
          padding: EdgeInsets.only(top: _busy ? 46 : _pull * .35),
          child: widget.child,
        ),
        Positioned(
          top: 8,
          left: 0,
          right: 0,
          child: IgnorePointer(
            child: Opacity(
              opacity: show,
              child: Center(
                child: Transform.rotate(
                  angle: _busy ? 0 : show * 3,
                  child: _busy
                      ? const _Spin()
                      : Icon(YhIcons.arrowsClockwise,
                          size: 22, color: context.skin.sea),
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

class _Spin extends StatefulWidget {
  const _Spin();
  @override
  State<_Spin> createState() => _SpinState();
}

class _SpinState extends State<_Spin> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 900))
    ..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RotationTransition(
      turns: _c,
      child:
          Icon(YhIcons.arrowsClockwise, size: 22, color: context.skin.sea));
}
