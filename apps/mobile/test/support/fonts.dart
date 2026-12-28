import 'dart:convert';

import 'package:flutter/services.dart';

var _done = false;

/// 按 FontManifest 把 pubspec 里声明的字体都装进测试环境。
Future<void> loadAppFonts() async {
  if (_done) return;
  _done = true;
  final manifest = jsonDecode(
      await rootBundle.loadString('FontManifest.json')) as List<dynamic>;
  for (final family in manifest.cast<Map<String, dynamic>>()) {
    final loader = FontLoader(family['family'] as String);
    for (final font in (family['fonts'] as List).cast<Map<String, dynamic>>()) {
      loader.addFont(rootBundle.load(font['asset'] as String));
    }
    await loader.load();
  }
}
