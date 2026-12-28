import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/router.dart';
import '../features/connection/presentation/connection_controller.dart';
import '../platform/vpn/vpn_engine.dart';
import 'scenario.dart';

/// 给自动测试问话用：现在什么状态、某段文字在屏幕哪里、画得多快。
///
/// 只在演示入口里，启动参数带 `control=端口` 才打开，只听本机。
/// 点按、滑动、打字都由测试脚本走系统的真实输入，这里不代劳。
class PreviewControl {
  PreviewControl(this._app, this._scenario);
  final ProviderContainer _app;
  final DemoScenario _scenario;
  final _frames = <FrameTiming>[];
  final _errors = <String>[];
  final _began = DateTime.now();
  VpnStats? _stats;

  Future<void> open(int port) async {
    SchedulerBinding.instance.addTimingsCallback(_frames.addAll);
    final report = FlutterError.onError;
    FlutterError.onError = (d) {
      _errors.add('${d.exception}');
      report?.call(d);
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      _errors.add('$error\n$stack');
      return false;
    };
    _app.read(vpnEngineProvider).stats.listen((s) => _stats = s);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    server.listen((r) async {
      final q = r.uri.queryParameters;
      Object? answer;
      try {
        answer = switch (r.uri.path) {
          '/state' => _state(),
          '/find' => _find(q['text'] ?? ''),
          '/frames' => _timing(),
          '/go' => _go(q['path']!),
          '/errors' => _errors,
          _ => {'error': '没有这个地址'},
        };
      } catch (e, s) {
        answer = {'error': '$e\n$s'};
      }
      r.response.headers.contentType = ContentType.json;
      r.response.write(jsonEncode(answer));
      await r.response.close();
    });
  }

  ui.FlutterView get _view => PlatformDispatcher.instance.views.first;

  Map<String, Object?> _state() {
    final failure = _app.read(connectionFailureProvider);
    final size = _view.physicalSize;
    return {
      'status': _app.read(connectionControllerProvider).name,
      'line': _app.read(activeLineProvider)?.id,
      'held': _app.read(trafficHeldProvider),
      'seconds': _stats == null
          ? null
          : DateTime.now().difference(_stats!.since).inSeconds,
      'down': _stats?.downBytes,
      'up': _stats?.upBytes,
      'notice': _app.read(connectionNoticeProvider),
      'failure': failure == null ? null : '${failure.code} ${failure.message}',
      'diagnostics': _scenario.lab?.diagnostics,
      'page': '${_app.read(routerProvider).state.uri}',
      'size': [size.width, size.height, _view.devicePixelRatio],
      'rss_mb': ProcessInfo.currentRss >> 20,
      'up_s': DateTime.now().difference(_began).inSeconds,
      'errors': _errors.length,
    };
  }

  Object _go(String path) {
    _app.read(routerProvider).go(path);
    return {'ok': true};
  }

  /// 看得见、点得到的文字：中心点和字高都是真实像素。完全一样的排前面，字大的排前面。
  List<Map<String, Object>> _find(String text) {
    final out = <Map<String, Object>>[];
    void walk(RenderObject o) {
      if (o is RenderParagraph && o.hasSize) {
        final own = o.text.toPlainText();
        final center = o.localToGlobal(o.size.center(Offset.zero));
        final hit = HitTestResult();
        if (own.contains(text)) {
          RendererBinding.instance.hitTestInView(hit, center, _view.viewId);
        }
        if (hit.path.any((e) => e.target == o)) {
          final dpr = _view.devicePixelRatio;
          out.add({
            'text': own,
            'x': center.dx * dpr,
            'y': center.dy * dpr,
            'h': o.size.height * dpr
          });
        }
      }
      o.visitChildren(walk);
    }

    for (final v in RendererBinding.instance.renderViews) {
      walk(v);
    }
    num rank(Map<String, Object> m) =>
        (m['text'] == text ? 1e6 : 0) + (m['h']! as num);
    return out..sort((a, b) => rank(b).compareTo(rank(a)));
  }

  /// 上次问过以后画了多少帧，每帧用了几毫秒。
  Map<String, Object?> _timing() {
    final all = List.of(_frames);
    _frames.clear();
    if (all.isEmpty) return {'frames': 0};
    List<double> sorted(Duration Function(FrameTiming) of) =>
        [for (final f in all) of(f).inMicroseconds / 1000]..sort();
    Map<String, double> sum(List<double> v) => {
          'p50': v[v.length ~/ 2],
          'p90': v[v.length * 9 ~/ 10],
          'max': v.last
        };
    final span = all.last.timestampInMicroseconds(ui.FramePhase.rasterFinish) -
        all.first.timestampInMicroseconds(ui.FramePhase.vsyncStart);
    return {
      'frames': all.length,
      'seconds': span / 1e6,
      'fps': span == 0 ? null : all.length * 1e6 / span,
      'build_ms': sum(sorted((f) => f.buildDuration)),
      'raster_ms': sum(sorted((f) => f.rasterDuration)),
    };
  }
}
