import '../../../ui/ui.dart';
import '../data/orders_api.dart';

/// 订单状态的说法和颜色，付款页和付款记录共用。
(String, Color, Color) orderStatus(OrderView o, YhSkin skin) =>
    switch (o.status) {
      'PENDING' when o.statusHint == 'EXCEPTION_REVIEW' => (
          '人工处理中',
          skin.amber,
          skin.amberSoft
        ),
      'PENDING' => ('等付款', skin.amber, skin.amberSoft),
      'CONFIRMING' => ('确认中', skin.sea, skin.seaSoft),
      'PAID' => ('开通中', skin.sea, skin.seaSoft),
      'COMPLETED' when o.fulfillmentResult == 'CREDITED_TO_BALANCE' => (
          '进了余额',
          skin.limeText,
          skin.limeSoft
        ),
      'COMPLETED' => ('已开通', skin.limeText, skin.limeSoft),
      'EXPIRED' => ('已过期', skin.ink2, skin.card2),
      'CANCELLED' => ('已取消', skin.ink2, skin.card2),
      _ => (o.status, skin.ink2, skin.card2),
    };

/// 还能点进去看付款信息的订单。
bool orderOpen(OrderView o) =>
    const {'PENDING', 'CONFIRMING', 'PAID'}.contains(o.status);
