import '../../../core/format.dart';
import 'plans_api.dart';

/// 套餐页上的换算。价格都来自服务端，这里只算「合每月」和「省多少」，不参与下单。
class PlanOffer {
  const PlanOffer(this.plan, {this.perMonth, this.saves});
  final PlanItem plan;

  /// 合每月多少钱；一个月以内的套餐为 null。
  final String? perMonth;

  /// 比按月买省多少，不省就是 null。
  final String? saves;
}

int planMonths(int? days) => days == null ? 0 : (days / 30.4).round();

/// 按时长从长到短排，方便先看到最划算的。
List<PlanOffer> planOffers(List<PlanItem> plans) {
  final time = plans.where((p) => p.type == 'TIME').toList()
    ..sort((a, b) => (b.durationDays ?? 0).compareTo(a.durationDays ?? 0));
  /// 只和「除了时长都一样」的月卡比。等级、设备数或流量不同的拿来比，省的钱就是虚标。
  double? monthlyOf(PlanItem p) {
    double? best;
    for (final m in time) {
      if (planMonths(m.durationDays) != 1 ||
          m.tier != p.tier ||
          m.deviceLimit != p.deviceLimit ||
          m.quotaBytes != p.quotaBytes) {
        continue;
      }
      final price = double.tryParse(m.listPrice);
      if (price != null && (best == null || price < best)) best = price;
    }
    return best;
  }

  return [
    for (final p in time)
      () {
        final months = planMonths(p.durationDays);
        final price = double.tryParse(p.listPrice);
        if (months < 1 || price == null) return PlanOffer(p);
        final monthly = monthlyOf(p);
        final less = monthly == null ? 0 : monthly * months - price;
        return PlanOffer(p,
            perMonth: (price / months).toStringAsFixed(2),
            saves: less < .5 ? null : priceText(less.toStringAsFixed(2)));
      }()
  ];
}
