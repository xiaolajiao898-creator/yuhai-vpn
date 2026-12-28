import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/support_config.dart';
import '../../../core/support_link.dart';
import '../../../ui/material.dart' show SelectableText;
import '../../../ui/ui.dart';
import '../../home/data/account_view.dart';

/// 没配置客服链接时什么也不做；调用方先用 [kSupportAvailable] 决定要不要显示入口。
Future<void> showSupportSheet(BuildContext context) async {
  if (!kSupportAvailable) return;
  // 登录了就把账号写出来：客服拿到账号才查得到是谁。
  String account = '';
  try {
    final scope = ProviderScope.containerOf(context, listen: false);
    // 没登录时不去读：读了就会带着空会话问一次服务器。
    if (scope.exists(accountViewProvider)) {
      account = scope.read(accountViewProvider).valueOrNull?.accountNo ?? '';
    }
  } catch (_) {}
  return showYhSheet<void>(context, builder: (sheet) {
    final skin = sheet.skin;
    Future<void> copy(String text, String done) async {
      await Clipboard.setData(ClipboardData(text: text));
      if (!sheet.mounted) return;
      Navigator.of(sheet).pop();
      if (context.mounted) showToast(context, done, tone: ToastTone.good);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetTitle(kSupportLabel,
            note: account.isEmpty
                ? '不要把密码或账户密钥发给任何人，客服也不会问你要。'
                : '说一下你的账号 $account，查得更快。不要把密码或账户密钥发给任何人，客服也不会问你要。'),
        YhCard(
          color: skin.card2,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          radius: YhRadius.field,
          child: SelectableText(kSupportUrl,
              style: YhType.number(15,
                  weight: FontWeight.w500, color: skin.ink, spacing: 0)),
        ),
        const SizedBox(height: 14),
        YhButton('打开 Telegram', icon: YhIcons.chatCircleDots,
            onTap: () async {
          if (await openSupport()) {
            if (sheet.mounted) Navigator.of(sheet).pop();
          } else {
            await copy(kSupportUrl, '没能直接打开，链接复制好了，去 Telegram 打开');
          }
        }),
        const SizedBox(height: 4),
        Center(
            child: YhLink('复制链接',
                onTap: () => copy(kSupportUrl, '链接复制好了，去 Telegram 打开'))),
      ],
    );
  });
}
