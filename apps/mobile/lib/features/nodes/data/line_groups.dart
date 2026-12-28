import 'node_probe.dart';
import 'nodes_api.dart';

/// 一个国家/地区下的所有线路。
class CountryGroup {
  const CountryGroup(this.code, this.lines);
  final String code;
  final List<NodeItem> lines;

  Iterable<NodeItem> get usable => lines.where((n) => n.available);
  bool get available => lines.any((n) => n.available);

  /// 这个地区里最低的延迟；没测过或都没响应时为 null。
  int? best(Map<String, int?> latency) {
    int? low;
    for (final n in usable) {
      final ms = latency[n.id];
      if (ms != null && (low == null || ms < low)) low = ms;
    }
    return low;
  }

  /// 点国家时选哪一条：没满的优先，再比延迟，再看推荐，最后按名字。
  NodeItem? pick(Map<String, int?> latency) {
    final list = usable.toList()
      ..sort((a, b) {
        if (a.isSaturated != b.isSaturated) return a.isSaturated ? 1 : -1;
        final x = latency[a.id] ?? 1 << 30, y = latency[b.id] ?? 1 << 30;
        if (x != y) return x.compareTo(y);
        if (a.isRecommended != b.isRecommended) return a.isRecommended ? -1 : 1;
        final byName = a.name.compareTo(b.name);
        return byName != 0 ? byName : a.id.compareTo(b.id);
      });
    return list.firstOrNull;
  }
}

/// 按国家分组。能用的在前；测过延迟的按快慢排，没测过的按线路多少排。
List<CountryGroup> groupByCountry(
    List<NodeItem> nodes, Map<String, int?> latency) {
  final map = <String, List<NodeItem>>{};
  for (final n in nodes) {
    map.putIfAbsent(n.countryCode.trim().toUpperCase(), () => []).add(n);
  }
  final groups = [
    for (final e in map.entries)
      CountryGroup(
          e.key,
          e.value
            ..sort((a, b) {
              if (a.available != b.available) return a.available ? -1 : 1;
              final byName = a.name.compareTo(b.name);
              return byName != 0 ? byName : a.id.compareTo(b.id);
            }))
  ];
  final best = {for (final g in groups) g.code: g.best(latency)};
  groups.sort((a, b) {
    if (a.available != b.available) return a.available ? -1 : 1;
    final x = best[a.code] ?? 1 << 30, y = best[b.code] ?? 1 << 30;
    if (x != y) return x.compareTo(y);
    final n = b.lines.length.compareTo(a.lines.length);
    return n != 0 ? n : a.code.compareTo(b.code);
  });
  return groups;
}

/// 分成「离你近」和其余地区。离得近只按时区估计，不定位；最多 [take] 个。
(List<CountryGroup>, List<CountryGroup>) splitNearby(List<CountryGroup> groups,
    {Duration? offset, int take = 3}) {
  final order =
      nearbyCountryCodes(offset ?? DateTime.now().timeZoneOffset).toList();
  final near = [
    for (final code in order)
      for (final g in groups)
        if (g.code == code && g.available) g
  ].take(take).toList();
  if (near.length < 2 || groups.length <= take + 1) return (const [], groups);
  return (near, [for (final g in groups) if (!near.contains(g)) g]);
}
