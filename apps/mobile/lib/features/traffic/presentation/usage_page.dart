import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format.dart';
import '../../../core/reload.dart';
import '../../../ui/ui.dart';
import '../../account/data/account_api.dart';
import '../data/traffic_api.dart';

/// 用量：一共多少、每天多少、每台设备多少。
class UsagePage extends ConsumerStatefulWidget {
  const UsagePage({super.key});
  @override
  ConsumerState<UsagePage> createState() => _UsagePageState();
}

final usageProvider = FutureProvider.autoDispose
    .family<List<TrafficDay>, int>(
        (ref, days) => ref.watch(trafficApiProvider).daily(days));

class _UsagePageState extends ConsumerState<UsagePage> {
  var _range = 7;
  int? _picked;

  Future<void> _refresh() async {
    ref.invalidate(devicesProvider);
    await ref.reload(usageProvider(_range));
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return YhPage(
      title: '用量',
      onRefresh: _refresh,
      children: [
        Row(children: [
          for (final n in const [7, 30]) ...[
            YhPill('$n 天',
                selected: _range == n,
                onTap: () => setState(() {
                      _range = n;
                      _picked = null;
                    })),
            const SizedBox(width: 8),
          ],
        ]),
        const SizedBox(height: YhSpace.gap),
        YhAsync<List<TrafficDay>>(
          value: ref.watch(usageProvider(_range)),
          onRetry: () => ref.invalidate(usageProvider(_range)),
          loading: const YhListSkeleton(rows: 4, avatar: false),
          errorTitle: '用量没有加载出来',
          builder: _content,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 14, 4, 0),
          child: Text('按 UTC 日期统计，可能晚几分钟更新。',
              style: YhType.note.copyWith(fontSize: 12.5, color: skin.ink3)),
        ),
      ],
    );
  }

  Widget _content(List<TrafficDay> days) {
    final skin = context.skin;
    final up = days.fold<int>(0, (s, d) => s + d.upBytes);
    final down = days.fold<int>(0, (s, d) => s + d.downBytes);
    final total = up + down;
    if (total == 0) {
      return const YhEmpty(
          icon: YhIcons.chartBar,
          title: '这段时间没有用过',
          body: '连上之后，用了多少流量会显示在这里。');
    }
    final picked = _picked == null || _picked! >= days.length ? null : _picked;
    final day = picked == null ? null : days[picked];
    final (n, unit) = splitBytes(day?.totalBytes ?? total);
    Widget side(String text, int bytes) => Text.rich(TextSpan(children: [
          TextSpan(
              text: '$text ',
              style: YhType.note.copyWith(color: skin.ink2)),
          TextSpan(
              text: bytesText(bytes),
              style: YhType.number(13, color: skin.ink, height: 1.6)),
        ]));
    final names = {
      for (final d in ref.watch(devicesProvider).valueOrNull?.devices ??
          const <AccountDevice>[])
        d.id: d
    };
    final byDevice = aggregateDeviceTraffic(day == null ? days : [day]);
    final most = byDevice.isEmpty ? 1 : byDevice.first.bytes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        YhCard(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(day == null ? '$_range 天一共' : _dayName(day.date),
                          style: YhType.note.copyWith(color: skin.ink2)),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Measure(n, unit,
                            size: 36,
                            unitSize: 16,
                            weight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    side('下载', day?.downBytes ?? down),
                    side('上传', day?.upBytes ?? up),
                  ],
                ),
              ]),
              const SizedBox(height: 18),
              _Bars(
                days: days,
                picked: picked,
                onPick: (i) => setState(() => _picked = i == picked ? null : i),
              ),
            ],
          ),
        ),
        if (byDevice.isNotEmpty) ...[
          YhSection(day == null ? '按设备看' : '这一天按设备看'),
          YhList(children: [
            for (final d in byDevice)
              _DeviceBar(
                device: names[d.deviceId],
                id: d.deviceId,
                bytes: d.bytes,
                part: d.bytes / most,
              ),
          ]),
        ],
      ],
    );
  }

  static String _dayName(String date) {
    final d = DateTime.parse(date);
    return '${d.month} 月 ${d.day} 日';
  }
}

/// 柱状图。点一根看那一天，再点一次回到合计。
class _Bars extends StatelessWidget {
  const _Bars({required this.days, required this.picked, required this.onPick});
  final List<TrafficDay> days;
  final int? picked;
  final ValueChanged<int> onPick;

  static const _week = ['一', '二', '三', '四', '五', '六', '日'];

  /// 每根柱子上的数用同一个单位，跟着最高的那天走，不会把 800 MB 和 1.2 GB 混着看。
  static String _short(int bytes, int top) {
    var scale = 1.0;
    while (top / scale >= 1000) {
      scale *= 1024;
    }
    final v = bytes / scale;
    return v >= 100
        ? v.toStringAsFixed(0)
        : v.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final top = days.fold<int>(1, (m, d) => math.max(m, d.totalBytes));
    final many = days.length > 10;
    final peak = days.indexWhere((d) => d.totalBytes == top);
    return Semantics(
      container: true,
      label: '每天的用量，最多的一天是 ${days[math.max(0, peak)].date}，'
          '${bytesText(top)}',
      child: LayoutBuilder(builder: (context, box) {
        final gap = many ? 3.0 : 10.0;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var i = 0; i < days.length; i++) ...[
              if (i > 0) SizedBox(width: gap),
              Expanded(child: _bar(context, skin, i, top, many, peak)),
            ],
          ],
        );
      }),
    );
  }

  Widget _bar(BuildContext context, YhSkin skin, int i, int top, bool many,
      int peak) {
    final d = days[i];
    final strong = picked == null ? i == peak : i == picked;
    final h = d.totalBytes == 0 ? 2.0 : math.max(3.0, d.totalBytes / top * 128);
    final date = DateTime.parse(d.date);
    final label = !many
        ? (i == days.length - 1 ? '今天' : _week[date.weekday - 1])
        : (i == 0 || i == days.length - 1 || i == days.length ~/ 2)
            ? '${date.month}/${date.day}'
            : '';
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: Semantics(
        button: true,
        label: '${date.month} 月 ${date.day} 日，${bytesText(d.totalBytes)}',
        excludeSemantics: true,
        onTap: () => onPick(i),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            HapticFeedback.selectionClick();
            onPick(i);
          },
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(
              height: 152,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (!many || strong)
                    SizedBox(
                      height: 15,
                      child: OverflowBox(
                        maxWidth: 72,
                        child: Text(
                            d.totalBytes == 0
                                ? ''
                                : i == peak
                                    ? '${_short(d.totalBytes, top)} ${splitBytes(top).$2}'
                                    : _short(d.totalBytes, top),
                            maxLines: 1,
                            softWrap: false,
                            textScaler: TextScaler.noScaling,
                            style: YhType.number(11,
                                color: strong ? skin.ink : skin.ink3)),
                      ),
                    ),
                  const SizedBox(height: 4),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeOutCubic,
                    height: h,
                    decoration: BoxDecoration(
                      color:
                          strong ? skin.sea : skin.sea.withValues(alpha: .34),
                      borderRadius: BorderRadius.vertical(
                          top: Radius.circular(many ? 2.5 : 5)),
                    ),
                  ),
                ],
              ),
            ),
            Container(height: 1, color: skin.line),
            const SizedBox(height: 7),
            SizedBox(
              height: 18,
              child: OverflowBox(
                maxWidth: 60,
                child: Text(label,
                    softWrap: false,
                    textScaler: TextScaler.noScaling,
                    style: YhType.note.copyWith(
                        fontSize: 12,
                        fontWeight:
                            strong ? FontWeight.w700 : FontWeight.w500,
                        color: strong ? skin.ink : skin.ink2)),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _DeviceBar extends StatelessWidget {
  const _DeviceBar(
      {required this.device,
      required this.id,
      required this.bytes,
      required this.part});
  final AccountDevice? device;
  final String id;
  final int bytes;
  final double part;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final desk = device?.platform == 'WINDOWS' || device?.platform == 'MACOS';
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 13, 16, 14),
        child: Row(children: [
          Icon(desk ? YhIcons.desktop : YhIcons.deviceMobile,
              size: 22, color: skin.ink2),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  Expanded(
                    child: Text(device?.displayName ?? '已移除的设备',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: YhType.item.copyWith(color: skin.ink)),
                  ),
                  const SizedBox(width: 10),
                  Text(bytesText(bytes),
                      style: YhType.number(14, color: skin.ink)),
                ]),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: Container(
                    height: 6,
                    color: skin.card2,
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: part.clamp(.02, 1.0),
                      child: ColoredBox(
                          color: skin.sea, child: const SizedBox.expand()),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}
