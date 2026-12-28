import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:yuhai_vpn/ui/stage/stage.dart';

import 'support/fonts.dart';

/// 所有测试都用 App 自己的字体。flutter_test 自带的字体每个字都是方块，
/// 量出来的宽度不对，测不出真正的溢出。
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  // 画面固定在一帧，免得定时器一直跑。
  PlanetStage.debugStill = true;
  setUpAll(loadAppFonts);
  await testMain();
}
