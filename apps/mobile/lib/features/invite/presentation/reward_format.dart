import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../account/data/account_api.dart';
import '../../traffic/data/traffic_api.dart';
import '../data/invite_api.dart';

final inviteNowProvider = Provider<DateTime Function()>((_) => DateTime.now);

String inviteRewardValue(InviteReward reward) => switch (reward.kind) {
      'DAYS' when reward.days != null && reward.days! >= 0 =>
        '${reward.days} 天',
      'TRAFFIC' when reward.bytes != null && reward.bytes! >= 0 =>
        formatTrafficBytes(reward.bytes!),
      'BALANCE' when reward.amount != null =>
        '${accountBalanceLabel(reward.amount)} USDT',
      _ => '奖励内容待确认',
    };

String inviteRewardStatus(InviteReward reward, DateTime now) =>
    switch (reward.status) {
      'PENDING' => reward.releaseAt?.isAfter(now) == true ? '冻结中' : '待发放',
      'REVIEW' => '审核中',
      'RELEASED' => '已发放',
      'REJECTED' => '已取消',
      _ => '处理中',
    };

String inviteRewardHint(InviteReward reward) => switch (reward.status) {
      'PENDING' => reward.releaseAt == null
          ? '冻结期过后核对，没问题就发放。'
          : '${accountDateLabel(reward.releaseAt)} 之后核对，没问题就发放。',
      'REVIEW' => '正在核对，还没有到账。',
      'RELEASED' => '已经到账，在「余额和账单」里能看到。',
      'REJECTED' => '这一笔没有通过，没有到账。',
      _ => '结果以最后的记录为准。',
    };
