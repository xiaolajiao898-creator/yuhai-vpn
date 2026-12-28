import 'nodes_api.dart';

/// A line can be chosen automatically when this device can actually connect it.
/// WireGuard nodes need a probe endpoint. Egress lines have no public host, so
/// they count only where the Xray engine exists.
bool canAutoSelect(NodeItem node, {required bool egressSupported}) {
  if (!node.available || node.isSaturated) return false;
  if (node.isEgress) return egressSupported;
  return node.probeHost != null &&
      node.probePort != null &&
      node.protocols.isNotEmpty;
}

/// Lowest successful probe. Nodes that did not answer are skipped.
///
/// [last]：最近没连上的，别的都没有了才轮到它们。端口有回应不等于隧道能通：WireGuard 走 UDP，
/// 只拦 UDP 的网络里，最快的那条可以一直「最快」，又一直连不上。
NodeItem? fastestProbed(List<NodeItem> nodes, Map<String, int?> latency,
    {Set<String> last = const {}}) {
  final candidates = [
    for (final node in nodes)
      if (latency[node.id] != null) node
  ]..sort((a, b) {
      final late = last.contains(a.id);
      if (late != last.contains(b.id)) return late ? 1 : -1;
      return latency[a.id]!.compareTo(latency[b.id]!);
    });
  return candidates.firstOrNull;
}

/// Stable choice when latency cannot be measured: recommended, then name, then id.
NodeItem? preferredEgress(List<NodeItem> nodes) {
  final list = nodes
      .where((node) => node.available && node.isEgress && !node.isSaturated)
      .toList()
    ..sort((a, b) {
      if (a.isRecommended != b.isRecommended) {
        return a.isRecommended ? -1 : 1;
      }
      final byName = a.name.compareTo(b.name);
      return byName != 0 ? byName : a.id.compareTo(b.id);
    });
  return list.firstOrNull;
}
