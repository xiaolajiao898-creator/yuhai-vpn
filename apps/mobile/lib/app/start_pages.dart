import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/onboarding/presentation/onboarding_controller.dart';
import '../ui/ui.dart';

/// 启动页：读本机登录状态的这一小会儿显示品牌标，和系统启动画面同色。
class SplashPage extends StatelessWidget {
  const SplashPage({super.key});

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return YhCanvas(
      child: DecoratedBox(
        decoration: BoxDecoration(gradient: skin.sky),
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const BrandMark(size: 84),
            const SizedBox(height: 20),
            Text('宇海VPN',
                style: YhType.state.copyWith(fontSize: 30, color: skin.ink)),
          ]),
        ),
      ),
    );
  }
}

/// 本机安全存储读不出来时停在这里。重试不会丢账户；重新登录要用户自己选。
class SessionUnavailablePage extends ConsumerWidget {
  const SessionUnavailablePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => YhPage(
        back: false,
        footer: Column(mainAxisSize: MainAxisSize.min, children: [
          YhButton('重试', onTap: () => ref.invalidate(sessionProvider)),
          const SizedBox(height: 4),
          YhLink('还是不行，重新登录',
              onTap: () => ref.read(sessionProvider.notifier).signOut()),
        ]),
        children: const [
          SizedBox(height: 60),
          YhEmpty(
              icon: YhIcons.lockKey,
              title: '暂时读不到登录状态',
              body: '是这台设备的安全存储出了点问题，账户没有退出，套餐也还在。先重试一次。'),
        ],
      );
}
