import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 体检用的几个网络小测试。只连公共服务器，不带账户信息。
/// 测试和预览换成假的，所以单独抽出来。
abstract interface class NetProbes {
  /// 能不能上网：到公共服务器的连接耗时，毫秒；上不了网为 null。
  Future<int?> internet();

  /// 能不能查到域名。
  Future<bool> dns();

  /// UDP 有没有被拦：发一个 STUN 请求，收到回应的耗时；没回应为 null。
  Future<int?> udp();
}

final netProbesProvider = Provider<NetProbes>((_) => const LiveNetProbes());

class LiveNetProbes implements NetProbes {
  const LiveNetProbes({this.timeout = const Duration(seconds: 3)});
  final Duration timeout;

  /// 直接用地址，不经过域名解析。三家都连不上才算没网。
  static const _anchors = ['1.1.1.1', '8.8.8.8', '223.5.5.5'];
  static const _names = ['www.cloudflare.com', 'www.apple.com', 'www.qq.com'];
  static const _stun = [
    ('stun.cloudflare.com', 3478),
    ('stun.l.google.com', 19302),
    ('stun.miwifi.com', 3478),
  ];

  /// 几个一起跑，第一个成功的算数。
  static Future<T?> _first<T>(Iterable<Future<T?>> tasks) {
    final done = Completer<T?>();
    var left = 0;
    void finish(T? value) {
      left--;
      if (done.isCompleted) return;
      if (value != null) {
        done.complete(value);
      } else if (left == 0) {
        done.complete(null);
      }
    }

    for (final t in tasks) {
      left++;
      t.then(finish, onError: (Object _) => finish(null));
    }
    if (left == 0) done.complete(null);
    return done.future;
  }

  @override
  Future<int?> internet() => _first([
        for (final host in _anchors)
          () async {
            final watch = Stopwatch()..start();
            final socket = await Socket.connect(host, 443, timeout: timeout);
            watch.stop();
            socket.destroy();
            return watch.elapsedMilliseconds;
          }()
      ]);

  @override
  Future<bool> dns() async =>
      await _first<bool>([
        for (final name in _names)
          () async {
            final list = await InternetAddress.lookup(name).timeout(timeout);
            return list.isEmpty ? null : true;
          }()
      ]) ??
      false;

  @override
  Future<int?> udp() async {
    final socket =
        await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    final done = Completer<int?>();
    final id = Uint8List.fromList(
        List.generate(12, (_) => Random.secure().nextInt(256)));
    final packet = stunRequest(id);
    final watch = Stopwatch()..start();
    socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      final got = socket.receive();
      if (got != null && isStunReply(got.data, id) && !done.isCompleted) {
        done.complete(watch.elapsedMilliseconds);
      }
    }, onError: (Object _) {
      if (!done.isCompleted) done.complete(null);
    });
    for (final (host, port) in _stun) {
      unawaited(() async {
        try {
          final list = await InternetAddress.lookup(host,
                  type: InternetAddressType.IPv4)
              .timeout(timeout);
          // UDP 会丢包，每家发三次。
          for (var i = 0; i < 3 && !done.isCompleted; i++) {
            socket.send(packet, list.first, port);
            await Future<void>.delayed(const Duration(milliseconds: 500));
          }
        } catch (_) {
          // 这一家查不到，等别家。
        }
      }());
    }
    final ms = await done.future
        .timeout(timeout + const Duration(seconds: 1), onTimeout: () => null);
    if (!done.isCompleted) done.complete(null);
    socket.close();
    return ms;
  }
}

const _cookie = [0x21, 0x12, 0xA4, 0x42];

/// STUN 绑定请求（RFC 5389）：20 字节的头，没有属性。
Uint8List stunRequest(List<int> id) =>
    Uint8List.fromList([0x00, 0x01, 0x00, 0x00, ..._cookie, ...id]);

/// 是不是对这次请求的成功回应。
bool isStunReply(List<int> data, List<int> id) {
  if (data.length < 20 || data[0] != 0x01 || data[1] != 0x01) return false;
  for (var i = 0; i < 4; i++) {
    if (data[4 + i] != _cookie[i]) return false;
  }
  for (var i = 0; i < 12; i++) {
    if (data[8 + i] != id[i]) return false;
  }
  return true;
}
