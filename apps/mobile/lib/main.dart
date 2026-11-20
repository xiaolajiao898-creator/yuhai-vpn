import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'app/app_version.dart';
import 'app/register_smoke.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.environment['YH_SMOKE_REGISTER'] == '1') {
    exit(await runRegisterSmoke());
  }
  // 请求头 X-App-Version、设置页和关于页都用安装包里真实的版本号。
  final version = await readAppVersion();
  runApp(ProviderScope(
      overrides: [appVersionProvider.overrideWithValue(version)],
      child: const YuhaiApp()));
}
