import 'dart:math' as math;

import '../../../app/shell.dart' show sideNavBreakpoint;
import '../../../core/support_config.dart';
import '../../../ui/stage/stage.dart';
import '../../../ui/ui.dart';
import '../../account/presentation/support_sheet.dart';

/// 登录、注册这几页的外框。
/// 手机上是普通页面；电脑窗口够宽时，左边是艾丽，右边是装表单的卡片。
/// [footer] 固定在底部，表单比窗口高时按钮也一直看得见。
class AuthFrame extends StatelessWidget {
  const AuthFrame({
    super.key,
    required this.children,
    this.footer,
    this.back = true,
    this.title = '',
  });
  final List<Widget> children;
  final Widget? footer;
  final bool back;
  final String title;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        if (box.maxWidth < sideNavBreakpoint) {
          return YhPage(
              title: title, back: back, footer: footer, children: children);
        }
        return _Wide(
            size: box.biggest,
            title: title,
            back: back,
            footer: footer,
            children: children);
      });
}

class _Wide extends StatelessWidget {
  const _Wide(
      {required this.size,
      required this.title,
      required this.back,
      required this.footer,
      required this.children});
  final Size size;
  final String title;
  final bool back;
  final Widget? footer;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final card = math.min(460.0, size.width * .46);
    final centre = (size.width - card - 28) / 2;
    return YhCanvas(
      child: Stack(children: [
        Positioned.fill(
            child: DecoratedBox(
                decoration: BoxDecoration(gradient: skin.sky))),
        Positioned.fill(
          child: PlanetStage(
            mode: StageMode.off,
            label: '艾丽站在星球上',
            layout: (s) {
              final person = (s.height * .5).clamp(140.0, 400.0);
              final foot = Offset(centre, s.height * .78);
              return StageLayout(
                  cx: centre,
                  limb: foot.dy - person * .118,
                  radius: math.max(900.0, s.width * .9),
                  foot: foot,
                  person: person);
            },
          ),
        ),
        const Positioned(left: 28, top: 24, child: BrandLockup(size: 34)),
        Positioned(
          right: 28,
          top: 24,
          bottom: 24,
          width: card,
          child: Center(
            child: Container(
              decoration: BoxDecoration(
                  color: skin.bg,
                  borderRadius: BorderRadius.circular(YhRadius.sheet),
                  boxShadow: skin.shadow),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(YhRadius.sheet),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  if (back || title.isNotEmpty)
                    MediaQuery.removePadding(
                        context: context,
                        removeTop: true,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: YhHeader(title: title, back: back),
                        ))
                  else
                    const SizedBox(height: 26),
                  Flexible(
                    child: Stack(children: [
                      FocusTraversalGroup(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(28, 6, 28, 18),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: children),
                        ),
                      ),
                      const Positioned(
                          left: 0, right: 0, bottom: 0, child: YhFade()),
                    ]),
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                        28, footer == null ? 0 : 8, 28, 20),
                    child: FocusTraversalGroup(
                        child: footer ?? const SizedBox.shrink()),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

/// 按钮上方的错误提示。
class AuthError extends StatelessWidget {
  const AuthError(this.text, {super.key});
  final String? text;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    if (text == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        liveRegion: true,
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(YhIcons.warningCircleFill,
                  size: 19, color: skin.coral)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(text!,
                      style: YhType.body
                          .copyWith(fontSize: 14, color: skin.coral)),
                  // 只能找客服解决的，直接给入口：这时候还没登录，进不了「我的」。
                  if (kSupportAvailable && text!.contains('客服'))
                    YhLink('联系客服',
                        size: 14,
                        dense: true,
                        onTap: () => showSupportSheet(context)),
                ]),
          ),
        ]),
      ),
    );
  }
}

/// 「已经有账户？去登录」这种一行提示加链接。
class AuthSwitch extends StatelessWidget {
  const AuthSwitch(this.text, this.link, {super.key, required this.onTap});
  final String text, link;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(text,
                style: YhType.body.copyWith(color: context.skin.ink2)),
            YhLink(link, onTap: onTap),
          ],
        ),
      );
}
