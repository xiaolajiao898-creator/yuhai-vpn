import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';

/// GET /v1/me 首页聚合（方案 11.4）。阶段一先原样返回 Map，第 3–4 周随 freezed 模型替换。
/// 套餐（含试用）到期那一刻自动重取一次：首页马上变成「试用已结束」，点连接直接给续费入口，
/// 不会拿着到期前的缓存去连，再被线路列表告知「请先选择一条出口线路」。
final meProvider = FutureProvider.autoDispose<Map<String, dynamic>>((ref) async {
  // 请求还没回来，页面可能已经关了：那时再定时就没人取消它了。
  var gone = false;
  Timer? timer;
  ref.onDispose(() {
    gone = true;
    timer?.cancel();
  });
  final me = await ref.watch(apiClientProvider).call('GET', '/v1/me');
  final delay = refreshDelayForExpiry(me, DateTime.now());
  if (delay != null && !gone) timer = Timer(delay, ref.invalidateSelf);
  return me;
});

/// 到期前还能连时，返回距离到期（多留 2 秒）的时长；已经到期、没有到期时间或超过 30 天返回 null。
Duration? refreshDelayForExpiry(Map<String, dynamic> me, DateTime now) {
  final ent = me['entitlement'];
  if (ent is! Map || ent['can_connect'] != true) return null;
  final raw = ent['expire_at'];
  final expire = raw is String ? DateTime.tryParse(raw) : null;
  if (expire == null) return null;
  final left = expire.difference(now);
  if (left <= Duration.zero || left > const Duration(days: 30)) return null;
  return left + const Duration(seconds: 2);
}
