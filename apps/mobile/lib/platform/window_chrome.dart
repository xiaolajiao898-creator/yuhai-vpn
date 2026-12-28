import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../ui/ui.dart';

/// Windows 标题栏跟着界面的深浅走，和天空连成一片。Windows 11 会上色，旧系统只切深浅。
class WindowChrome extends StatefulWidget {
  const WindowChrome({super.key, required this.child});
  final Widget child;

  @override
  State<WindowChrome> createState() => _WindowChromeState();
}

class _WindowChromeState extends State<WindowChrome> {
  static const _channel = MethodChannel('yuhai/window');
  YhSkin? _skin;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final skin = context.skin;
    if (kIsWeb ||
        defaultTargetPlatform != TargetPlatform.windows ||
        identical(skin, _skin)) {
      return;
    }
    _skin = skin;
    _channel.invokeMethod<void>('setTheme', {
      'dark': skin.dark,
      'bar': skin.sky.colors.first.toARGB32() & 0xFFFFFF,
      'text': skin.ink.toARGB32() & 0xFFFFFF,
    }).catchError((Object _) {
      // 测试环境没有原生窗口。
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
