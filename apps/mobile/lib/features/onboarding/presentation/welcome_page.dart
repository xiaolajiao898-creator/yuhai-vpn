import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/support_config.dart';
import '../../../ui/stage/scene.dart';
import '../../../ui/stage/stage.dart';
import '../../../ui/ui.dart';
import '../../account/presentation/support_sheet.dart';

/// 欢迎页：艾丽挥手，一句话说清是什么，一个按钮注册。
class WelcomePage extends StatelessWidget {
  const WelcomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return AiliScene(
      mode: StageMode.off,
      sky: true,
      greet: true,
      label: '艾丽在星球上向你挥手',
      header: const BrandLockup(),
      panel: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text('为宇海社区而生的VPN，\n您的安全宇海守护！',
                style: YhType.h1
                    .copyWith(fontSize: 27, height: 1.3, color: skin.ink)),
          ),
          const SizedBox(height: 9),
          Text('注册就能免费用 24 小时，不要手机号和邮箱。',
              style: YhType.body.copyWith(color: skin.ink2)),
          const SizedBox(height: 20),
          YhButton('注册，先免费试用', onTap: () => context.push(Routes.register)),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            children: [
              YhLink('登录', onTap: () => context.push(Routes.login)),
              Container(width: 1, height: 14, color: skin.line),
              YhLink('用账户密钥恢复', onTap: () => context.push(Routes.restore)),
              if (kSupportAvailable) ...[
                Container(width: 1, height: 14, color: skin.line),
                YhLink('联系客服', onTap: () => showSupportSheet(context)),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
