import 'package:flutter/widgets.dart';

import '../icons.dart';
import '../tokens.dart';
import 'button.dart';
import 'card.dart';
import 'page.dart';
import 'states.dart';

/// 一页一页往下加载的记录：订单、账单、奖励都用它。
class YhPagedPage<T> extends StatefulWidget {
  const YhPagedPage({
    super.key,
    required this.title,
    required this.load,
    required this.idOf,
    required this.row,
    required this.empty,
    this.header = const [],
    this.token,
  });

  final String title;

  /// 传上一页给的游标，返回这一页和下一个游标（没有更多时为 null）。
  final Future<(List<T>, String?)> Function(String? cursor) load;
  final String Function(T item) idOf;
  final Widget Function(BuildContext context, T item) row;
  final Widget empty;
  final List<Widget> header;

  /// 换了筛选条件就从头加载。
  final Object? token;

  @override
  State<YhPagedPage<T>> createState() => _YhPagedPageState<T>();
}

class _YhPagedPageState<T> extends State<YhPagedPage<T>> {
  final _items = <T>[];
  String? _cursor;
  var _loading = false, _failed = false, _first = true;
  var _round = 0;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  @override
  void didUpdateWidget(YhPagedPage<T> old) {
    super.didUpdateWidget(old);
    if (old.token != widget.token) {
      _items.clear();
      _first = true;
      _load(reset: true);
    }
  }

  Future<void> _load({bool reset = false}) async {
    if (_loading && !reset) return;
    final round = reset ? ++_round : _round;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final (items, cursor) = await widget.load(reset ? null : _cursor);
      if (!mounted || round != _round) return;
      setState(() {
        if (reset) _items.clear();
        final known = _items.map(widget.idOf).toSet();
        _items.addAll(items.where((e) => known.add(widget.idOf(e))));
        _cursor = cursor;
        _loading = _first = false;
      });
    } catch (_) {
      if (!mounted || round != _round) return;
      setState(() {
        _loading = _first = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return YhPage(
      title: widget.title,
      onRefresh: () => _load(reset: true),
      children: [
        ...widget.header,
        if (_first && _loading)
          const YhListSkeleton(avatar: false)
        else if (_items.isEmpty && _failed)
          YhLoadError(onRetry: () => _load(reset: true))
        else if (_items.isEmpty)
          widget.empty
        else ...[
          YhList(children: [for (final e in _items) widget.row(context, e)]),
          const SizedBox(height: 10),
          if (_failed)
            YhLink('这一页没有加载出来，点这里重试',
                icon: YhIcons.arrowsClockwise, onTap: _load)
          else if (_cursor != null)
            YhButton('加载更多',
                kind: YhButtonKind.quiet,
                size: YhButtonSize.medium,
                busy: _loading,
                onTap: _load)
          else
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('就这些了',
                  textAlign: TextAlign.center,
                  style: YhType.note.copyWith(color: skin.ink3)),
            ),
        ],
      ],
    );
  }
}
