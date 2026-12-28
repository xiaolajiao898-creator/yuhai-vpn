import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format.dart';
import 'access_state.dart';
import 'me_api.dart';

/// 账户现在能不能连，为什么不能。
enum AccessBlock {
  noPlan('NO_PLAN'),
  trialEnded('EXPIRED'),
  expired('EXPIRED'),
  quota('QUOTA_EXHAUSTED'),
  suspended('SUSPENDED');

  const AccessBlock(this.code);
  final String code;

  static AccessBlock? of(String? code, {required bool trial}) => switch (code) {
        'NO_PLAN' => noPlan,
        'EXPIRED' => trial ? trialEnded : expired,
        'QUOTA_EXHAUSTED' => quota,
        'SUSPENDED' => suspended,
        _ => null,
      };
}

/// `GET /v1/me` 里界面要用的部分。字段缺了就当没有，不猜。
class AccountView {
  AccountView(this.raw)
      : _ent = raw['entitlement'] is Map
            ? Map<String, dynamic>.from(raw['entitlement'] as Map)
            : const {};

  final Map<String, dynamic> raw;
  final Map<String, dynamic> _ent;

  String get accountNo =>
      raw['account_no'] is String ? raw['account_no'] as String : '';
  String get balance =>
      raw['balance'] is String ? raw['balance'] as String : '0';

  bool get trial => isTrialEntitlement(_ent);
  AccessBlock? get block =>
      AccessBlock.of(_ent['blocked_reason'] as String?, trial: trial);

  /// 套餐名。服务端没给名字时按等级说。
  String get planName {
    if (trial) return '免费试用';
    final name = _ent['plan_name'];
    if (name is String && name.trim().isNotEmpty) return name.trim();
    final tier = _ent['tier'];
    return tier is int && tier > 0 ? 'L$tier 套餐' : '';
  }

  DateTime? get expireAt => parseTime(_ent['expire_at']);
  int get deviceCount => _int('device_count');
  int get deviceLimit => _int('device_limit');

  /// 负数或缺失都表示不限量。
  int? get quotaBytes {
    final q = _ent['period_quota_bytes'];
    return q is int && q >= 0 ? q : null;
  }

  int get usedBytes => _int('period_used_bytes');

  String? get pendingOrder {
    final p = raw['pending_order'];
    return p is Map && p['order_no'] is String ? p['order_no'] as String : null;
  }

  int _int(String key) {
    final v = _ent[key];
    return v is int && v > 0 ? v : 0;
  }

  /// 首页右上角的一句话。
  String chip({DateTime? now}) {
    switch (block) {
      case AccessBlock.noPlan:
        return '还没开通';
      case AccessBlock.trialEnded:
        return '试用已结束';
      case AccessBlock.expired:
        return '套餐已到期';
      case AccessBlock.quota:
        return '流量已用完';
      case AccessBlock.suspended:
        return '账户已停用';
      case null:
        final end = expireAt;
        if (end == null) return planName;
        final (n, unit) = leftUntil(end, now: now);
        final name = trial ? '试用' : planName;
        return name.isEmpty ? '还有 $n $unit' : '$name · 还有 $n $unit';
    }
  }
}

final accountViewProvider = Provider.autoDispose<AsyncValue<AccountView>>(
    (ref) => ref.watch(meProvider).whenData(AccountView.new));
