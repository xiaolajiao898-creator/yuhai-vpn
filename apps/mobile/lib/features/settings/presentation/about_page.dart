import 'package:flutter/foundation.dart' show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/safe_link.dart';
import '../../../ui/material.dart' show showLicensePage;
import '../../../ui/ui.dart';
import '../../connection/presentation/connection_controller.dart';
import '../../update/update_flow.dart';

/// 随包的字体和图标许可，启动时登记，在「开源许可」里能看到。
void registerBundledLicenses() {
  LicenseRegistry.addLicense(() async* {
    for (final (name, path) in const [
      ('Xray-core、AndroidLibXrayLite', 'assets/licenses/cores.txt'),
      ('Glow Sans SC', 'assets/fonts/GlowSans-OFL.txt'),
      ('YH Numerals (Mona Sans)', 'assets/fonts/YHNumerals-OFL.txt'),
      ('Phosphor Icons', 'assets/fonts/Phosphor-LICENSE.txt'),
      ('circle-flags', 'assets/flags/LICENSE.txt'),
      ('艾丽的 3D 模型和动作数据', 'assets/aili/NOTICE.txt'),
    ]) {
      yield LicenseEntryWithLineBreaks(
          [name], await rootBundle.loadString(path));
    }
  });
}

class AboutPage extends ConsumerWidget {
  const AboutPage({super.key});

  Future<void> _copy(BuildContext context, String url) async {
    try {
      await Clipboard.setData(ClipboardData(text: url));
      if (context.mounted) {
        showToast(context, '链接复制好了，用浏览器打开', tone: ToastTone.good);
      }
    } catch (_) {
      if (context.mounted) {
        showToast(context, '没有复制成功', tone: ToastTone.bad);
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = context.skin;
    final version = ref.watch(appVersionProvider);
    final links = [
      (YhIcons.globe, '官方网站',
          safeLink(const String.fromEnvironment('YH_OFFICIAL_URL'))),
      (YhIcons.shield, '隐私政策',
          safeLink(const String.fromEnvironment('YH_PRIVACY_URL'))),
      (YhIcons.fileText, '服务条款',
          safeLink(const String.fromEnvironment('YH_TERMS_URL'))),
    ];
    return YhPage(
      title: '关于',
      children: [
        const SizedBox(height: 18),
        const Center(child: BrandMark(size: 84)),
        const SizedBox(height: 16),
        Text('宇海VPN',
            textAlign: TextAlign.center,
            style: YhType.h1.copyWith(fontSize: 28, color: skin.ink)),
        const SizedBox(height: 6),
        Text('为宇海社区而生的VPN，\n您的安全宇海守护！',
            textAlign: TextAlign.center,
            style: YhType.body.copyWith(height: 1.6, color: skin.ink2)),
        const SizedBox(height: 26),
        YhList(children: [
          YhRow(
              icon: YhIcons.downloadSimple,
              title: '检查更新',
              strong: false,
              value: version,
              onTap: () => checkForUpdate(context,
                  engine: ref.read(vpnEngineProvider), manual: true)),
          for (final (icon, title, url) in links)
            if (url != null)
              YhRow(
                  icon: icon,
                  title: title,
                  strong: false,
                  onTap: () => _copy(context, url),
                  trailing: Icon(YhIcons.copy, size: 18, color: skin.ink3)),
          YhRow(
              icon: YhIcons.info,
              title: '开源许可',
              strong: false,
              onTap: () => showLicensePage(
                  context: context,
                  applicationName: '宇海VPN',
                  applicationVersion: version)),
        ]),
        if (ref.watch(vpnDemoModeProvider))
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 14, 4, 0),
            child: Text('这是演示版本，连接是模拟的。',
                style: YhType.note.copyWith(color: skin.amber)),
          ),
      ],
    );
  }
}
