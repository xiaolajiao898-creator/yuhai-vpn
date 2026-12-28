import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:yuhai_vpn/platform/vpn/tunnel_dns.dart';

/// 照着请求做一个回答：先来一条别名，再来两个地址，名字都用指针写。
Uint8List _reply(Uint8List question, {int? id, int code = 0}) {
  final alias = [3, ...'www'.codeUnits, 1, ...'x'.codeUnits, 0];
  return Uint8List.fromList([
    if (id == null) ...question.sublist(0, 2) else ...[id >> 8, id & 0xff],
    0x81, 0x80 | code, 0, 1, 0, code == 0 ? 3 : 0, 0, 0, 0, 0, //
    ...question.sublist(12),
    if (code == 0) ...[
      0xc0, 12, 0, 5, 0, 1, 0, 0, 0, 60, 0, alias.length, ...alias, //
      0xc0, 12, 0, 1, 0, 1, 0, 0, 0, 60, 0, 4, 142, 250, 1, 2, //
      0xc0, 12, 0, 1, 0, 1, 0, 0, 0, 60, 0, 4, 142, 250, 1, 3,
    ],
  ]);
}

void main() {
  test('问一个域名：请求和回答都按标准来', () {
    final q = dnsQuestion('www.gstatic.com', 0x1234);
    expect(q.sublist(0, 12), [0x12, 0x34, 1, 0, 0, 1, 0, 0, 0, 0, 0, 0]);
    expect(q.length, 12 + 17 + 4);
    expect(dnsAnswers(_reply(q), 0x1234)!.map((a) => a.address),
        ['142.250.1.2', '142.250.1.3']);
    expect(dnsAnswers(_reply(q, code: 3), 0x1234), isEmpty);
  });

  test('别人的回答、半截的回答、乱来的内容：不当真，也不出错', () {
    final q = dnsQuestion('www.gstatic.com', 7);
    expect(dnsAnswers(_reply(q, id: 8), 7), isNull);
    expect(dnsAnswers(q, 7), isNull); // 自己的请求原样弹回来
    final whole = _reply(q);
    for (var n = 0; n < whole.length; n++) {
      expect(dnsAnswers(whole.sublist(0, n), 7), isNull);
    }
  });

  group('真的发一次', () {
    late RawDatagramSocket server;
    var asked = 0, silent = 0;
    setUp(() async {
      asked = 0;
      silent = 0;
      server = await RawDatagramSocket.bind('127.0.0.1', 0);
      server.listen((event) {
        final got = event == RawSocketEvent.read ? server.receive() : null;
        if (got == null || asked++ < silent) return;
        server.send(_reply(got.data), got.address, got.port);
      });
      addTearDown(server.close);
    });

    Future<List<InternetAddress>> ask({String source = '127.0.0.1'}) =>
        lookupThroughTunnel('www.gstatic.com',
            source: source,
            server: '127.0.0.1',
            port: server.port,
            timeout: const Duration(milliseconds: 1500));

    test('头一个丢了会再问', () async {
      silent = 1;
      expect((await ask()).first.address, '142.250.1.2');
      expect(asked, 2);
    });

    test('一直没人答：到时间就算了', () async {
      silent = 99;
      expect(await ask(), isEmpty);
    });

    test('隧道网卡还没建好：马上返回，不等', () async {
      final watch = Stopwatch()..start();
      expect(await ask(source: '192.0.2.1'), isEmpty);
      expect(watch.elapsedMilliseconds, lessThan(1000));
      expect(asked, 0);
    });
  });
}
