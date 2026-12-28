import 'package:go_router/go_router.dart';

import '../ui/ui.dart';
import 'routes.dart';

/// 电脑窗口够宽时用左侧导航；窄的时候和手机一样。
const double sideNavBreakpoint = 860;
const double sideNavWidth = sideRail;

class _Tab {
  const _Tab(this.text, this.path, this.icon, this.iconOn);
  final String text, path;
  final IconData icon, iconOn;
}

const _tabs = [
  _Tab('连接', Routes.home, YhIcons.shieldCheck, YhIcons.shieldCheckFill),
  _Tab('线路', Routes.lines, YhIcons.globeHemisphereEast,
      YhIcons.globeHemisphereEastFill),
  _Tab('我的', Routes.me, YhIcons.userCircle, YhIcons.userCircleFill),
];

const _side = [
  _Tab('连接', Routes.home, YhIcons.shieldCheck, YhIcons.shieldCheckFill),
  _Tab('线路', Routes.lines, YhIcons.globeHemisphereEast,
      YhIcons.globeHemisphereEastFill),
  _Tab('连接体检', Routes.check, YhIcons.heartbeat, YhIcons.heartbeat),
  _Tab('套餐', Routes.plans, YhIcons.crownSimple, YhIcons.crownSimpleFill),
  _Tab('我的', Routes.me, YhIcons.userCircle, YhIcons.userCircleFill),
];

/// 手机：内容在上，三个入口在下。三页切换时各自保留滚动位置和动画。
class PhoneShell extends StatelessWidget {
  const PhoneShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) => YhCanvas(
        child: Column(children: [
          Expanded(
            child: MediaQuery.removePadding(
                context: context, removeBottom: true, child: shell),
          ),
          YhTabBar(
            index: shell.currentIndex,
            onSelect: (i) => shell.goBranch(i,
                initialLocation: i == shell.currentIndex),
          ),
        ]),
      );
}

class YhTabBar extends StatelessWidget {
  const YhTabBar({super.key, required this.index, required this.onSelect});
  final int index;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final bottom = MediaQuery.paddingOf(context).bottom;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: skin.card,
        // 首页的面板和这一栏同色相连，不要线；其他页面用一条细线分开。
        border: Border(
            top: BorderSide(
                color: index == 0 ? skin.card : skin.line, width: 1)),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 4, 16, bottom + (bottom > 0 ? 0 : 6)),
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.3,
          child: Row(children: [
            for (var i = 0; i < _tabs.length; i++)
              Expanded(
                child: Pressable(
                  onTap: () => onSelect(i),
                  selected: i == index,
                  label: _tabs[i].text,
                  radius: 14,
                  scale: .94,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(i == index ? _tabs[i].iconOn : _tabs[i].icon,
                          size: 25,
                          color: i == index ? skin.ink : skin.ink3),
                      const SizedBox(height: 3),
                      Text(_tabs[i].text,
                          maxLines: 1,
                          style: YhType.section.copyWith(
                              fontSize: 11.5,
                              color: i == index ? skin.ink : skin.ink3)),
                    ]),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

/// 电脑：左侧导航常驻，页面在右边切换。窗口窄到放不下时换成底部入口。
class DesktopShell extends StatelessWidget {
  const DesktopShell(
      {super.key, required this.location, required this.child, this.footer});
  final String location;
  final Widget child;

  /// 导航底下的套餐卡片。
  final Widget? footer;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final media = MediaQuery.of(context);
        if (box.maxWidth < sideNavBreakpoint) {
          final i = _tabs.indexWhere((t) => t.path == location);
          return YhCanvas(
            child: Column(children: [
              Expanded(child: child),
              if (i >= 0)
                YhTabBar(
                    index: i,
                    onSelect: (n) => context.go(_tabs[n].path)),
            ]),
          );
        }
        // 页面铺满整个窗口，天空这类底图不会在导航旁边断开；导航浮在上面，
        // 页面自己按左边距把内容让开。
        return YhCanvas(
          child: Stack(children: [
            Positioned.fill(
              child: MediaQuery(
                data: media.copyWith(
                    padding: media.padding.copyWith(left: sideNavWidth)),
                child: child,
              ),
            ),
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: sideNavWidth,
              child: _SideNav(location: location, footer: footer),
            ),
          ]),
        );
      });
}

class _SideNav extends StatelessWidget {
  const _SideNav({required this.location, this.footer});
  final String location;
  final Widget? footer;

  bool _on(String path) =>
      location == path ||
      (path == Routes.me &&
          (location.startsWith('/me/') || location.startsWith(Routes.orders))) ||
      (path == Routes.plans && location == Routes.redeem);

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return FocusTraversalGroup(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 20, 14, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(8, 0, 8, 22),
              child: BrandLockup(size: 34, font: 19),
            ),
            for (final t in _side)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Pressable(
                  onTap: () => context.go(t.path),
                  selected: _on(t.path),
                  label: t.text,
                  radius: 14,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    height: 46,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: _on(t.path)
                          ? skin.card
                          : skin.card.withValues(alpha: 0),
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: _on(t.path) ? skin.shadow : null,
                    ),
                    child: Row(children: [
                      Icon(_on(t.path) ? t.iconOn : t.icon,
                          size: 21,
                          color: _on(t.path) ? skin.ink : skin.ink2),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(t.text,
                            maxLines: 1,
                            style: YhType.section.copyWith(
                                fontSize: 15,
                                color: _on(t.path) ? skin.ink : skin.ink2)),
                      ),
                    ]),
                  ),
                ),
              ),
            const Spacer(),
            if (footer != null) footer!,
          ],
        ),
      ),
    );
  }
}
