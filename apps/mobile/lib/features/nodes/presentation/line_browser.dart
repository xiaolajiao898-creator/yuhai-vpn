import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/reload.dart';
import '../../../platform/vpn/egress_profile.dart';
import '../../../platform/vpn/vpn_engine.dart';
import '../../../ui/ui.dart';
import '../../connection/presentation/connection_controller.dart';
import '../../home/data/account_view.dart';
import '../../home/presentation/access_sheet.dart';
import '../../settings/data/connection_preferences.dart';
import '../data/auto_select.dart';
import '../data/countries.dart';
import '../data/line_groups.dart';
import '../data/node_probe.dart';
import '../data/node_selection.dart';
import '../data/node_shortcuts.dart';
import '../data/nodes_api.dart';

/// 选线路。手机上是「线路」页，电脑上是首页右边那一栏。
class LineBrowser extends ConsumerStatefulWidget {
  const LineBrowser({super.key, this.compact = false, this.onChosen});

  /// 电脑右栏：行更矮，不显示大标题。
  final bool compact;

  /// 选好之后要做的事，例如回首页。
  final VoidCallback? onChosen;

  @override
  ConsumerState<LineBrowser> createState() => _LineBrowserState();
}

class _LineBrowserState extends ConsumerState<LineBrowser> {
  final _search = TextEditingController();
  late final AppLifecycleListener _life;
  Timer? _timer;
  var _query = '';
  var _probing = false;
  var _round = 0;
  var _front = true;
  String? _open;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onStateChange: (s) {
      final front = s == AppLifecycleState.resumed;
      if (front == _front) return;
      _front = front;
      if (front) {
        _refresh(quiet: true);
      } else {
        _round++;
        if (mounted) setState(() => _probing = false);
      }
    });
    // 线路状态会变，看着这一页时每 30 秒核对一次。
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (_visible && !_probing) _refresh(quiet: true);
    });
  }

  @override
  void dispose() {
    _round++;
    _life.dispose();
    _timer?.cancel();
    _search.dispose();
    super.dispose();
  }

  bool get _visible =>
      mounted &&
      _front &&
      TickerMode.valuesOf(context).enabled &&
      (ModalRoute.of(context)?.isCurrent ?? true);

  Future<void> _refresh({bool quiet = false}) async {
    if (!quiet) _round++;
    final ok = await ref.reload(nodesProvider);
    if (!ok && mounted && !quiet) {
      showToast(context, '线路没有更新成功，请稍后再试', tone: ToastTone.bad);
    }
  }

  Future<void> _probe() async {
    final nodes = ref.read(nodesProvider).valueOrNull;
    if (_probing || nodes == null) return;
    final round = ++_round;
    setState(() => _probing = true);
    final engine = ref.read(vpnEngineProvider);
    bool current() => mounted && _front && round == _round;
    final quality = await probeNodeQuality(
        nodes, (host, port) => engine.probe(host, port),
        isCurrent: current);
    if (!mounted || !current()) return;
    ref.read(probeQualityProvider.notifier).state = quality;
    ref.read(latencyProvider.notifier).state = {
      for (final e in quality.entries) e.key: e.value.medianMs,
    };
    setState(() => _probing = false);
    final ok = quality.values.where((q) => q.medianMs != null).length;
    showToast(
        context,
        quality.isEmpty
            ? '现在没有能测的线路'
            : ok == 0
                ? '线路都没有响应，可以做一次连接体检'
                : '测好了，$ok 条线路有响应',
        tone: ok == 0 ? ToastTone.bad : ToastTone.good);
  }

  /// 选线路。正连着的时候换线会断几秒，先问一声。
  Future<void> _choose(NodeItem? node) async {
    final id = node?.id;
    final status = ref.read(connectionControllerProvider);
    final now = ref.read(selectedNodeProvider);
    final live =
        status == VpnStatus.connected || status == VpnStatus.reconnecting;
    if (live && id != now) {
      final to = node == null ? '自动选择' : countryName(node.countryCode);
      final kept = ref.read(vpnEngineProvider).canRecover &&
          (ref.read(connectionPreferencesProvider).valueOrNull ??
                  const ConnectionPreferences())
              .leakProtect;
      final yes = await confirmYh(context,
          title: '换到$to？',
          body: kept
              ? '网络会停几秒，这期间流量先拦住，不会漏出去。'
              : '会先断开再连上新线路，中间有几秒网络不加密。',
          confirm: '换过去',
          cancel: '先不换');
      if (!yes || !mounted) return;
      final controller = ref.read(connectionControllerProvider.notifier);
      widget.onChosen?.call();
      await controller.switchTo(id);
      return;
    }
    ref.read(selectedNodeProvider.notifier).state = id;
    widget.onChosen?.call();
  }

  void _star(NodeItem n) {
    unawaited(ref
        .read(nodeShortcutsProvider.notifier)
        .toggleFavorite(n.id)
        .catchError((Object _) {
      if (mounted) {
        showToast(context, '收藏没有保存成功，请重试', tone: ToastTone.bad);
      }
    }));
  }

  @override
  Widget build(BuildContext context) {
    final nodes = ref.watch(nodesProvider);
    final canProbe = ref.watch(vpnEngineProvider).canProbe;
    final compact = widget.compact;
    final side = compact ? 12.0 : YhSpace.page;
    final list = nodes.valueOrNull;
    final probe = canProbe && list != null && list.isNotEmpty ? _probe : null;
    final head = compact
        ? Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 14, 8),
            child: Row(children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text('线路',
                      style: YhType.title.copyWith(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          color: context.skin.ink)),
                ),
              ),
              YhLink(_probing ? '正在测' : '测延迟',
                  icon: YhIcons.gauge,
                  size: 13,
                  dense: true,
                  onTap: _probing ? null : probe),
            ]),
          )
        : Padding(
            padding: EdgeInsets.fromLTRB(
                side, MediaQuery.paddingOf(context).top + 12, side, 10),
            child: Row(children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text('线路',
                      style: YhType.h1.copyWith(color: context.skin.ink)),
                ),
              ),
              YhPill(_probing ? '正在测' : '测延迟',
                  icon: YhIcons.gauge, busy: _probing, onTap: probe),
            ]),
          );
    return Column(children: [
      Center(
          heightFactor: 1,
          child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680), child: head)),
      Expanded(
        child: YhRefresh(
          onRefresh: _refresh,
          child: CustomScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(side, 0, side, 28),
                sliver: SliverToBoxAdapter(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 640),
                      child: YhAsync<List<NodeItem>>(
                        value: nodes,
                        onRetry: _refresh,
                        loading: YhListSkeleton(rows: compact ? 7 : 6),
                        errorTitle: '线路没有加载出来',
                        builder: _content,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ]);
  }

  Widget _content(List<NodeItem> list) {
    final skin = context.skin;
    // 没有可用套餐时，服务器给的原因也是「等级不够」。照着念会让人以为要买更贵的，
    // 其实开通或续费就行；点线路也直接给出能走的路，和点「连接」一样。
    final block = ref.watch(accountViewProvider).valueOrNull?.block;
    final renew =
        block == AccessBlock.trialEnded || block == AccessBlock.expired;
    final opening = block == AccessBlock.noPlan || renew;
    final verb = renew ? '续费' : '开通';
    String why(NodeItem n) => opening && n.lockedReason == 'TIER'
        ? '$verb后就能用'
        : n.unavailableLabel;
    final selected = ref.watch(selectedNodeProvider);
    final latency = ref.watch(latencyProvider);
    final shortcuts =
        ref.watch(nodeShortcutsProvider).valueOrNull ?? const NodeShortcuts();
    final byId = {for (final n in list) n.id: n};
    final chosen = byId[selected];
    final searching = _query.trim().isNotEmpty;
    final shown = searching
        ? list
            .where((n) => matchesQuery(
                query: _query,
                countryCode: n.countryCode,
                city: n.city,
                name: n.name))
            .toList()
        : list;
    final groups = groupByCountry(shown, latency);
    final (near, rest) =
        searching ? (const <CountryGroup>[], groups) : splitNearby(groups);
    final often = <NodeItem>[
      for (final id in {...shortcuts.favorites, ...shortcuts.recents.take(2)})
        if (byId[id] != null) byId[id]!
    ].take(4).toList();
    final fast = _fastest(list, latency);
    final autoOk = list.any(
        (n) => canAutoSelect(n, egressSupported: egressPlatformSupported));

    Widget groupList(List<CountryGroup> gs) => YhList(children: [
          for (final g in gs)
            _CountryRow(
              group: g,
              latency: latency,
              compact: widget.compact,
              selected: selected,
              favorites: shortcuts.favorites,
              open: searching ? true : _open == g.code,
              onToggle: g.lines.length > 1 && !searching
                  ? () => setState(
                      () => _open = _open == g.code ? null : g.code)
                  : null,
              onPick: _choose,
              onStar: _star,
              why: why,
              upgrade: !opening,
              onUpgrade: () => opening
                  ? showAccessSheet(context, ref, block!)
                  : context.push(Routes.plans),
            ),
        ]);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SearchBox(
            controller: _search,
            compact: widget.compact,
            onChanged: (v) => setState(() => _query = v)),
        const SizedBox(height: 12),
        if (selected != null && (chosen == null || !chosen.available)) ...[
          YhCard(
            color: skin.amberSoft,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Text(
                chosen == null
                    ? '之前选的线路已经下架，重新选一条吧。'
                    : '之前选的线路现在用不了：${why(chosen)}。',
                style: YhType.note.copyWith(fontSize: 14, color: skin.amber)),
          ),
          const SizedBox(height: 12),
        ],
        if (!searching)
          _AutoRow(
            selected: selected == null,
            compact: widget.compact,
            note: !autoOk
                ? (opening ? '$verb后自动挑最快的线路' : '暂时没有能自动选的线路')
                : fast == null
                    ? '按你这边的延迟挑最快的线路'
                    : '现在最快：${countryName(fast.$1.countryCode)}，${fast.$2} 毫秒',
            onTap: autoOk ? () => _choose(null) : null,
          ),
        if (!searching && often.isNotEmpty) ...[
          const YhSection('常用'),
          YhList(children: [
            for (final n in often)
              _LineRow(
                node: n,
                flag: true,
                latency: latency,
                selected: n.id == selected,
                starred: shortcuts.favorites.contains(n.id),
                compact: widget.compact,
                why: why,
                onTap: n.available ? () => _choose(n) : null,
                onStar: () => _star(n),
              ),
          ]),
        ],
        if (near.isNotEmpty) ...[
          const YhSection('离你近'),
          groupList(near),
        ],
        if (list.isEmpty)
          const YhEmpty(
              icon: YhIcons.globe,
              title: '还没有线路',
              body: '线路上架之后，这里会自动出现。')
        else if (searching && shown.isEmpty)
          YhEmpty(
              icon: YhIcons.magnifyingGlass,
              title: '没有找到「${_query.trim()}」',
              body: '换个写法试试，比如国家名、城市名或线路编号。')
        else if (rest.isNotEmpty) ...[
          YhSection(searching ? '找到这些' : (near.isEmpty ? '全部地区' : '其他地区'),
              trailing: Text('${rest.length}',
                  style: YhType.number(13, color: skin.ink2))),
          groupList(rest),
        ],
        if (list.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 14, 4, 0),
            child: Text('延迟是连到线路要多久，不代表下载速度。满员的线路也能手选。',
                style: YhType.note.copyWith(fontSize: 12.5, color: skin.ink3)),
          ),
      ],
    );
  }

  static (NodeItem, int)? _fastest(
      List<NodeItem> list, Map<String, int?> latency) {
    final n = fastestProbed([
      for (final n in list)
        if (n.available && !n.isSaturated) n
    ], latency);
    return n == null ? null : (n, latency[n.id]!);
  }
}

class _SearchBox extends StatelessWidget {
  const _SearchBox(
      {required this.controller,
      required this.onChanged,
      required this.compact});
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final bool compact;

  @override
  Widget build(BuildContext context) => YhSearchField(
      controller: controller,
      onChanged: onChanged,
      hint: '搜国家或城市',
      height: compact ? 42 : 50,
      color: compact ? context.skin.card2 : null);
}

class _AutoRow extends StatelessWidget {
  const _AutoRow(
      {required this.selected,
      required this.note,
      required this.onTap,
      required this.compact});
  final bool selected, compact;
  final String note;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Pressable(
      onTap: onTap,
      selected: selected,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        constraints: BoxConstraints(minHeight: compact ? 56 : 68),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? skin.limeSoft : skin.card,
          borderRadius: BorderRadius.circular(YhRadius.card),
          border: Border.all(
              width: 1.5,
              color: selected
                  ? YhSkin.limeEdge.withValues(alpha: skin.dark ? .6 : .85)
                  : skin.card.withValues(alpha: 0)),
        ),
        child: Row(children: [
          RoundIcon(YhIcons.lightningFill,
              size: compact ? 32 : 38,
              background: YhSkin.lime,
              color: YhSkin.onLime),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('自动选择',
                      style: YhType.item.copyWith(color: skin.ink)),
                  Text(note, style: YhType.note.copyWith(color: skin.ink2)),
                ]),
          ),
          if (selected)
            Icon(YhIcons.checkCircleFill, size: 24, color: skin.limeText),
        ]),
      ),
    );
  }
}

/// 一个国家一行。点行选里面最快的一条；有多条时右边可以展开。
class _CountryRow extends StatelessWidget {
  const _CountryRow({
    required this.group,
    required this.latency,
    required this.selected,
    required this.favorites,
    required this.open,
    required this.onToggle,
    required this.onPick,
    required this.onStar,
    required this.onUpgrade,
    required this.why,
    required this.upgrade,
    required this.compact,
  });

  /// 线路用不了的原因。
  final String Function(NodeItem node) why;

  /// 用不了是因为套餐等级不够，标一个「升级」。
  final bool upgrade;
  final CountryGroup group;
  final Map<String, int?> latency;
  final String? selected;
  final List<String> favorites;
  final bool open, compact;
  final VoidCallback? onToggle;
  final ValueChanged<NodeItem> onPick, onStar;
  final VoidCallback onUpgrade;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final g = group;
    final mine = g.lines.where((n) => n.id == selected).firstOrNull;
    final ms = g.best(latency);
    final only = g.lines.length == 1 ? g.lines.first : null;
    final usable = g.usable.length;
    final locked = g.lines.any((n) => n.lockedReason == 'TIER');
    final note = !g.available
        // 有的离线、有的等级不够时，说能解决的那个原因。
        ? why(g.lines.firstWhere((n) => n.lockedReason == 'TIER',
            orElse: () => g.lines.first))
        : mine != null && g.lines.length > 1
            ? '已选 ${mine.name}'
            : only != null
                ? _lineNote(only, countryName(g.code), why)
                : usable == g.lines.length
                    ? '$usable 条线路'
                    : '$usable 条能用，共 ${g.lines.length} 条';
    final head = Container(
      color: mine != null ? skin.limeSoft : null,
      constraints: BoxConstraints(minHeight: compact ? 56 : 62),
      padding: const EdgeInsets.only(left: 16, right: 4),
      child: Row(children: [
        Expanded(
          child: Pressable(
            onTap: g.available
                ? () => onPick(g.pick(latency)!)
                : locked
                    ? onUpgrade
                    : null,
            dimWhenDisabled: true,
            selected: mine != null ? true : null,
            hint: g.available ? '选这个地区最快的线路' : null,
            scale: 1,
            radius: 12,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(children: [
                CountryFlag(g.code, size: compact ? 32 : 38),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(countryName(g.code),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: YhType.item.copyWith(
                                fontSize: compact ? 15 : null,
                                color: skin.ink)),
                        Text(note,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: YhType.note.copyWith(color: skin.ink2)),
                      ]),
                ),
                const SizedBox(width: 8),
                _Latency(ms: ms, tested: _tested(g)),
                if (locked && upgrade && !g.available)
                  YhTag('升级',
                      color: skin.amber, background: skin.amberSoft),
              ]),
            ),
          ),
        ),
        if (onToggle != null)
          YhIconButton(open ? YhIcons.caretUp : YhIcons.caretDown,
              label: open
                  ? '收起${countryName(g.code)}的线路'
                  : '展开${countryName(g.code)}的线路',
              size: 17,
              color: skin.ink3,
              onTap: onToggle)
        else
          // 只有一条线路时没有展开按钮，留出位置，延迟那一列才对得齐。
          const SizedBox(width: 44),
      ]),
    );
    if (!open || g.lines.length < 2) return head;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      head,
      for (final n in g.lines) ...[
        const Hairline(indent: 16),
        _LineRow(
          node: n,
          latency: latency,
          selected: n.id == selected,
          starred: favorites.contains(n.id),
          compact: true,
          why: why,
          onTap: n.available
              ? () => onPick(n)
              : n.lockedReason == 'TIER'
                  ? onUpgrade
                  : null,
          onStar: () => onStar(n),
        ),
      ],
    ]);
  }

  bool _tested(CountryGroup g) => g.lines.any((n) => latency.containsKey(n.id));
}

String _lineNote(
    NodeItem n, String country, String Function(NodeItem node) why) {
  if (!n.available) return why(n);
  final parts = [
    if (n.name != country) n.name,
    if (n.city.isNotEmpty && !n.name.contains(n.city) && n.city != country)
      n.city,
    if (n.isEgress && n.protocols.isNotEmpty)
      egressProtocolLabel(n.protocols.first),
    if (n.isEgress && n.supportsUdp == false) '不支持 UDP',
    if (n.isSaturated) '满员',
  ];
  return parts.isEmpty ? '1 条线路' : parts.join(' · ');
}

class _LineRow extends StatelessWidget {
  const _LineRow({
    required this.node,
    required this.latency,
    required this.selected,
    required this.starred,
    required this.onTap,
    required this.onStar,
    required this.why,
    this.flag = false,
    this.compact = false,
  });
  final NodeItem node;
  final Map<String, int?> latency;
  final bool selected, starred, flag, compact;
  final VoidCallback? onTap;
  final VoidCallback onStar;
  final String Function(NodeItem node) why;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final country = countryName(node.countryCode);
    final title = flag ? country : node.name;
    final note = flag
        ? _lineNote(node, country, why)
        : !node.available
            ? why(node)
            : [
                if (node.city.isNotEmpty && !node.name.contains(node.city))
                  node.city,
                if (node.isEgress && node.protocols.isNotEmpty)
                  egressProtocolLabel(node.protocols.first),
                if (node.isEgress && node.supportsUdp == false) '不支持 UDP',
                if (node.isSaturated) '满员',
              ].join(' · ');
    return Container(
      color: selected ? skin.limeSoft : null,
      constraints: BoxConstraints(minHeight: flag && !compact ? 62 : 52),
      padding: const EdgeInsets.only(left: 16, right: 4),
      child: Row(children: [
        Expanded(
          child: Pressable(
            onTap: onTap,
            selected: selected ? true : null,
            scale: 1,
            radius: 12,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(children: [
                if (flag)
                  CountryFlag(node.countryCode, size: compact ? 32 : 38)
                else
                  SizedBox(
                    width: compact ? 32 : 38,
                    child: selected
                        ? Icon(YhIcons.checkCircleFill,
                            size: 20, color: skin.limeText)
                        : null,
                  ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: YhType.item.copyWith(
                                fontSize: 15,
                                fontWeight: flag
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: skin.ink)),
                        if (note.isNotEmpty)
                          Text(note,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style:
                                  YhType.note.copyWith(color: skin.ink2)),
                      ]),
                ),
                const SizedBox(width: 8),
                _Latency(
                    ms: latency[node.id],
                    tested: latency.containsKey(node.id)),
              ]),
            ),
          ),
        ),
        YhIconButton(starred ? YhIcons.starFill : YhIcons.star,
            label: starred ? '取消收藏 ${node.name}' : '收藏 ${node.name}',
            size: 19,
            color: starred ? YhSkin.star : skin.ink3,
            onTap: onStar),
      ]),
    );
  }
}

class _Latency extends StatelessWidget {
  const _Latency({required this.ms, required this.tested});
  final int? ms;
  final bool tested;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final v = ms;
    if (v == null) {
      return tested
          ? Text('没响应', style: YhType.note.copyWith(color: skin.coral))
          : const SizedBox.shrink();
    }
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Measure('$v', 'ms', size: 14),
      const SizedBox(width: 8),
      SignalBars(SignalBars.of(v)),
    ]);
  }
}
