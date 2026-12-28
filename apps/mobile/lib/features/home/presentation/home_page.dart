import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../app/shell.dart';
import '../../../core/format.dart';
import '../../../platform/vpn/vpn_engine.dart';
import '../../../ui/stage/stage.dart';
import '../../../ui/ui.dart';
import '../../connection/presentation/connection_controller.dart';
import '../../nodes/data/countries.dart';
import '../../nodes/data/node_selection.dart';
import '../../nodes/data/nodes_api.dart';
import '../../nodes/presentation/line_browser.dart';
import '../../settings/data/connection_preferences.dart';
import '../data/account_view.dart';
import '../data/home_text.dart';
import 'access_sheet.dart';
import 'connect_panel.dart';

/// 引擎上报的本次连接统计。引擎确认连上之后才有数据，界面不自己编。
final vpnStatsProvider = StreamProvider.autoDispose<VpnStats>(
    (ref) => ref.watch(vpnEngineProvider).stats);

/// 首页：状态文字、艾丽和星球、连接面板。
/// 「已连接」、时长和速度都只来自引擎的确认；失败时说清原因和下一步。
class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});
  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  Timer? _tick;
  var _autoTried = false;

  /// 面板现在多高。多一条提示、出错时多一排按钮都会变高，画面要给它让位置。
  final _panelHeight = ValueNotifier(0.0);

  @override
  void dispose() {
    _tick?.cancel();
    _panelHeight.dispose();
    super.dispose();
  }

  AccountView? get _account => ref.read(accountViewProvider).valueOrNull;

  /// 主按钮：账户不能用就先说清楚，能用才真的去连。
  Future<void> _power() async {
    final status = ref.read(connectionControllerProvider);
    final idle =
        status == VpnStatus.disconnected || status == VpnStatus.error;
    final block = _account?.block;
    if (idle && block != null) {
      await showAccessSheet(context, ref, block);
      return;
    }
    await ref.read(connectionControllerProvider.notifier).toggle();
    if (!mounted) return;
    final failed = blockOfFailure(ref.read(connectionFailureProvider),
        trial: _account?.trial ?? false);
    if (failed != null) await showAccessSheet(context, ref, failed);
  }

  void _maybeAutoConnect() {
    if (_autoTried) return;
    final prefs = ref.read(connectionPreferencesProvider).valueOrNull;
    if (prefs == null || !prefs.autoConnect) return;
    if (_account?.block != null) {
      _autoTried = true;
      return;
    }
    if (ref.read(connectionControllerProvider) != VpnStatus.disconnected) {
      return;
    }
    _autoTried = true;
    Future<void>.microtask(() {
      if (mounted) ref.read(connectionControllerProvider.notifier).toggle();
    });
  }

  void _syncClock(bool on) {
    if (on) {
      _tick ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else {
      _tick?.cancel();
      _tick = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(connectionControllerProvider);
    final failure = ref.watch(connectionFailureProvider);
    final notice = ref.watch(connectionNoticeProvider);
    final held = ref.watch(trafficHeldProvider);
    final account = ref.watch(accountViewProvider);
    final selected = ref.watch(selectedNodeProvider);
    final active = ref.watch(activeLineProvider);
    final nodes = ref.watch(nodesProvider);
    ref.watch(connectionPreferencesProvider);
    final demo = ref.watch(vpnDemoModeProvider);
    final stats = status == VpnStatus.connected
        ? ref.watch(vpnStatsProvider).valueOrNull
        : null;
    _syncClock(stats != null);
    _maybeAutoConnect();

    final view = account.valueOrNull;
    final chosen = selected == null
        ? null
        : nodes.valueOrNull?.where((n) => n.id == selected).firstOrNull;
    final busy = status != VpnStatus.disconnected;
    final line = busy ? active ?? chosen : chosen;
    final block = view?.block ??
        (status == VpnStatus.error
            ? blockOfFailure(failure, trial: view?.trial ?? false)
            : null);
    final idle =
        status == VpnStatus.disconnected || status == VpnStatus.error;
    final text = homeText(
      status: status,
      failure: failure,
      notice: notice,
      block: block,
      place: line == null ? null : countryName(line.countryCode),
      held: held,
    );
    final mode = switch (status) {
      VpnStatus.connecting || VpnStatus.reconnecting => StageMode.go,
      VpnStatus.connected => StageMode.on,
      VpnStatus.error when !(idle && block != null) => StageMode.err,
      _ => StageMode.off,
    };
    final since = stats?.since;
    final clock = status != VpnStatus.connected
        ? null
        : clockText(since == null
            ? Duration.zero
            : DateTime.now().toUtc().difference(since.toUtc()));

    final panel = ConnectPanel(
      status: status,
      failure: failure,
      held: held,
      block: block,
      view: view,
      auto: selected == null,
      selectedMissing: selected != null && nodes.hasValue && chosen == null,
      line: line,
      latency: line == null ? null : ref.watch(latencyProvider)[line.id],
      stats: stats,
      onPower: _power,
      onRelease: () =>
          ref.read(connectionControllerProvider.notifier).release(),
      onLines: () => context.go(Routes.lines),
    );

    final reduce = ref.watch(reduceConnectionMotionProvider);
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(disableAnimations: media.disableAnimations || reduce),
      child: YhCanvas(
        child: LayoutBuilder(builder: (context, box) {
          final side = media.padding.left >= sideNavWidth;
          final args = _HomeArgs(
            size: box.biggest,
            mode: mode,
            country: line?.countryCode,
            text: text,
            clock: clock,
            demo: demo,
            chip: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.25,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  _PlanChip(view: view, failed: account.hasError),
                  if (demo) ...[const SizedBox(height: 6), const _DemoTag()],
                ],
              ),
            ),
            panel: YhMeasure(
                onHeight: (h) => _panelHeight.value = h, child: panel),
            panelHeight: _panelHeight,
          );
          if (side) return _DesktopHome(args);
          if (box.maxHeight < 460 && box.maxWidth > box.maxHeight * 1.2) {
            return _LandscapeHome(args);
          }
          return _PhoneHome(args);
        }),
      ),
    );
  }
}

class _HomeArgs {
  const _HomeArgs({
    required this.size,
    required this.mode,
    required this.country,
    required this.text,
    required this.clock,
    required this.demo,
    required this.chip,
    required this.panel,
    required this.panelHeight,
  });
  final Size size;
  final StageMode mode;
  final String? country;
  final HomeText text;
  final String? clock;
  final bool demo;
  final Widget chip;
  final Widget panel;
  final ValueListenable<double> panelHeight;

  String get stageLabel => switch (mode) {
        StageMode.off => '艾丽站在星球上',
        StageMode.go => '艾丽在星球上奔跑，正在连接',
        StageMode.on => '艾丽到达目的地，已经连上',
        StageMode.err => '艾丽摸着后脑勺，没有连上',
      };

  /// 星球和艾丽。[layout] 是平时的摆法；[under] 是面板之外、下面还占掉的高度，
  /// 给了它，面板变高时画面就跟着让。
  Widget stage(StageLayout Function(Size size) layout,
          {double? bottom, double? under}) =>
      ValueListenableBuilder(
        valueListenable: panelHeight,
        builder: (_, height, __) => PlanetStage(
          mode: mode,
          country: country,
          label: stageLabel,
          bottom: bottom,
          layout: (size) => under == null || height == 0
              ? layout(size)
              : layout(size).above(size.height - height - under),
        ),
      );
}

/// 天空：未连接偏灰蓝，连上之后变亮、带一点青柠。
class HomeSky extends StatelessWidget {
  const HomeSky({super.key, required this.on});
  final bool on;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Stack(fit: StackFit.expand, children: [
      DecoratedBox(decoration: BoxDecoration(gradient: skin.sky)),
      AnimatedOpacity(
        opacity: on ? 1 : 0,
        duration: Duration(milliseconds: context.stillMotion ? 1 : 900),
        child: DecoratedBox(decoration: BoxDecoration(gradient: skin.skyOn)),
      ),
    ]);
  }
}

class _PhoneHome extends StatelessWidget {
  const _PhoneHome(this.a);
  final _HomeArgs a;

  /// 未连接时面板的高度。平时面板变高只是多盖住一点星球，人和星球不动；
  /// 高到要盖住脚了才让（见 [StageLayout.above]）。
  static const _panelHeight = 142.0;

  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.paddingOf(context).top;
    final top = safe + 7;
    final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
    final textBottom = top + 40 + 18 + 44 * scale + 30 * scale;
    // 平板和宽窗口：面板收成一张浮着的卡片，星球一直画到底。
    final wide = a.size.width > 660;
    final panelTop = a.size.height - _panelHeight - (wide ? 26 : 0);
    return Stack(children: [
      Positioned.fill(child: HomeSky(on: a.mode == StageMode.on)),
      Positioned.fill(
        child: a.stage(
          (size) => StageLayout.portrait(size, textBottom, panelTop),
          bottom: wide ? null : panelTop + 30,
          under: wide ? 44 : 16,
        ),
      ),
      Positioned(
        left: 20,
        right: 20,
        top: top,
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Padding(
              padding: EdgeInsets.only(top: 2), child: BrandLockup()),
          const SizedBox(width: 12),
          Expanded(
              child: Align(alignment: Alignment.centerRight, child: a.chip)),
        ]),
      ),
      Positioned(
          left: 24,
          right: 24,
          top: top + 40 + 18,
          child: _StatusText(a)),
      Positioned(
        left: 0,
        right: 0,
        bottom: wide ? 22 : 0,
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: wide ? 520 : 660),
            child: wide
                ? YhCard(
                    raised: true,
                    radius: 24,
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                    child: a.panel)
                : _Sheet(child: a.panel),
          ),
        ),
      ),
    ]);
  }
}

class _Sheet extends StatelessWidget {
  const _Sheet({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: skin.card,
        borderRadius:
            const BorderRadius.vertical(top: Radius.circular(YhRadius.sheet)),
        boxShadow: skin.sheetShadow,
      ),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
      child: child,
    );
  }
}

/// 横着拿手机：左边画面，右边面板。
class _LandscapeHome extends StatelessWidget {
  const _LandscapeHome(this.a);
  final _HomeArgs a;

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final half = a.size.width * .52;
    return Stack(children: [
      Positioned.fill(child: HomeSky(on: a.mode == StageMode.on)),
      Positioned(
        left: 0,
        top: 0,
        bottom: 0,
        width: a.size.width,
        child: a.stage(
          (size) {
            final person = size.height * .62;
            final foot = size.height * .84;
            return StageLayout(
                cx: half * .74,
                limb: foot - person * .118,
                radius: size.width * .62,
                foot: Offset(half * .74, foot),
                person: person);
          },
        ),
      ),
      Positioned(
          left: 20 + pad.left,
          top: 12 + pad.top,
          width: half * .62,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const BrandLockup(size: 28, font: 16),
            const SizedBox(height: 12),
            _StatusText(a, small: true),
          ])),
      Positioned(
        right: 16 + pad.right,
        top: 12 + pad.top,
        bottom: 12,
        width: a.size.width - half - 16 - pad.right,
        child: Center(
          child: SingleChildScrollView(
            child: Column(children: [
              Align(alignment: Alignment.centerRight, child: a.chip),
              const SizedBox(height: 10),
              YhCard(
                  raised: true,
                  radius: 24,
                  padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
                  child: a.panel),
            ]),
          ),
        ),
      ),
    ]);
  }
}

/// 电脑：画面铺满，左下是连接面板，右边是线路。
class _DesktopHome extends StatelessWidget {
  const _DesktopHome(this.a);
  final _HomeArgs a;

  @override
  Widget build(BuildContext context) {
    final size = a.size;
    final showLines = size.width >= 980;
    const left = sideNavWidth + 34;
    final right = showLines ? 318.0 + 24 : 24.0;
    final free = size.width - left - right - 24;
    final card = free.clamp(320.0, 480.0);
    final center = left + (free / 2).clamp(card / 2, 330.0) + 30;
    return Stack(children: [
      Positioned.fill(child: HomeSky(on: a.mode == StageMode.on)),
      Positioned.fill(
        child: a.stage(
          (s) {
            final foot = s.height - 254;
            final person = (foot - 128).clamp(150.0, 460.0);
            return StageLayout(
                cx: center + 18,
                limb: foot - person * .126,
                radius: (s.width * .574).clamp(560.0, 1400.0),
                foot: Offset(center, foot),
                person: person);
          },
          under: 48,
        ),
      ),
      Positioned(
          left: left,
          top: 58,
          width: free.clamp(200, 520),
          child: _StatusText(a, tag: a.demo)),
      Positioned(
        left: left,
        bottom: 24,
        width: card,
        child: YhCard(
            raised: true,
            radius: 24,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: a.panel),
      ),
      if (showLines)
        Positioned(
          right: 24,
          top: 24,
          bottom: 24,
          width: 318,
          child: Container(
            decoration: BoxDecoration(
                color: context.skin.card,
                borderRadius: BorderRadius.circular(24),
                boxShadow: context.skin.shadow),
            clipBehavior: Clip.antiAlias,
            child: const LineBrowser(compact: true),
          ),
        ),
    ]);
  }
}

/// 状态两行字。换状态时旧字先淡出，新字再淡入，不叠在一起。
class _StatusText extends StatelessWidget {
  const _StatusText(this.a, {this.small = false, this.tag = false});
  final _HomeArgs a;
  final bool small, tag;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final title = YhType.state
        .copyWith(color: skin.ink, fontSize: small ? 27 : null);
    final note = YhType.body.copyWith(color: skin.ink2, height: 1.45);
    return Semantics(
      container: true,
      liveRegion: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // 大字换了，两行一起换；只有小字换了，大字不动。
        _Swap(
          id: '${a.text.title}${a.clock != null}',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(a.text.title, style: title),
            SizedBox(height: small ? 2 : 5),
            if (a.clock != null)
              ExcludeSemantics(
                child: Text(a.clock!,
                    style: YhType.number(19, color: skin.ink, height: 1.4)),
              ),
            if (a.clock == null || a.text.note != null)
              _Swap(
                  id: a.text.note ?? '',
                  child: Text(a.text.note ?? '',
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: note)),
          ]),
        ),
        if (tag)
          const Padding(padding: EdgeInsets.only(top: 6), child: _DemoTag()),
      ]),
    );
  }
}

/// 演示入口里才有，提醒这不是真的连接。
class _DemoTag extends StatelessWidget {
  const _DemoTag();

  @override
  Widget build(BuildContext context) => YhTag('演示，不会真的连接',
      color: context.skin.amber, background: context.skin.amberSoft);
}

class _Swap extends StatelessWidget {
  const _Swap({required this.id, required this.child});
  final String id;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: Duration(milliseconds: context.stillMotion ? 1 : 320),
        switchInCurve: const Interval(.45, 1, curve: Curves.easeOut),
        switchOutCurve: const Interval(.55, 1, curve: Curves.easeIn),
        layoutBuilder: (now, old) => Stack(
            alignment: Alignment.topLeft,
            children: [...old, if (now != null) now]),
        child: KeyedSubtree(key: ValueKey(id), child: child),
      );
}

/// 右上角：套餐和剩余时间，点进套餐页。
class _PlanChip extends StatelessWidget {
  const _PlanChip({required this.view, required this.failed});
  final AccountView? view;
  final bool failed;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final v = view;
    if (v == null) {
      return failed
          ? _box(context, '账户没同步上', YhIcons.warningCircleFill, skin.coral,
              skin.ink, null)
          : const SizedBox(height: 36);
    }
    final text = v.chip();
    if (text.isEmpty) return const SizedBox(height: 36);
    final bad = v.block != null;
    return _box(
        context,
        text,
        bad ? YhIcons.clock : YhIcons.sealCheckFill,
        bad ? skin.amber : skin.limeText,
        bad ? skin.amber : skin.ink,
        () => context.push(Routes.plans));
  }

  Widget _box(BuildContext context, String text, IconData icon, Color tint,
          Color ink, VoidCallback? onTap) =>
      Pressable(
        onTap: onTap,
        dimWhenDisabled: false,
        radius: 12,
        hint: onTap == null ? null : '查看套餐',
        child: Container(
          constraints: const BoxConstraints(minHeight: 36),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
              color: context.skin.card.withValues(alpha: .8),
              borderRadius: BorderRadius.circular(12)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 17, color: tint),
            const SizedBox(width: 6),
            Flexible(
              child: Text(text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: YhType.section.copyWith(color: ink)),
            ),
          ]),
        ),
      );
}
