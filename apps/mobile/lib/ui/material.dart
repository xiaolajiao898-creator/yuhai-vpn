/// 全项目只有这一个文件引用 Material。
///
/// Flutter 3.47 起把 `package:flutter/material.dart` 标为弃用，改由独立的 material_ui 包提供；
/// 项目要同时支持旧一点的稳定版，所以先在这里转一手。以后要换成 material_ui，只改这一行。
library;

// ignore: deprecated_member_use
export 'package:flutter/material.dart'
    show
        Brightness,
        ColorScheme,
        DefaultMaterialLocalizations,
        FloatingLabelBehavior,
        InputBorder,
        InputDecoration,
        Material,
        MaterialApp,
        MaterialLocalizations,
        MaterialPage,
        MaterialType,
        NoSplash,
        PageTransitionsTheme,
        SelectableText,
        TextField,
        TextSelectionThemeData,
        Theme,
        ThemeData,
        ThemeMode,
        Tooltip,
        TooltipThemeData,
        VisualDensity,
        showLicensePage;
