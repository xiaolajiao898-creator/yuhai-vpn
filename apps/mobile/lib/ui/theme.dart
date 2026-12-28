import 'package:flutter/widgets.dart';

import 'material.dart';
import 'tokens.dart';

/// Material 只用来提供输入框、文字选择和路由切换，外观都来自 [YhSkin]。
ThemeData buildYhTheme(YhSkin skin) {
  final scheme = ColorScheme.fromSeed(
    seedColor: skin.sea,
    brightness: skin.dark ? Brightness.dark : Brightness.light,
  ).copyWith(
    primary: skin.sea,
    surface: skin.card,
    onSurface: skin.ink,
    error: skin.coral,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    brightness: scheme.brightness,
    scaffoldBackgroundColor: skin.bg,
    canvasColor: skin.bg,
    fontFamily: YhType.family,
    splashFactory: NoSplash.splashFactory,
    visualDensity: VisualDensity.standard,
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: skin.sea,
      selectionColor: skin.sea.withValues(alpha: .24),
      selectionHandleColor: skin.sea,
    ),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 500),
      decoration: BoxDecoration(
          color: skin.ink, borderRadius: BorderRadius.circular(9)),
      textStyle: YhType.note.copyWith(color: skin.card),
    ),
  );
}
