import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

/// 直接问隧道里的 DNS：[host] 的 IPv4 地址是什么。从隧道自己的地址 [source] 发出去，问不到返回空。
///
/// 连接检查用它，不让系统去查。断网保护拦着的时候（重连、换线路），系统会先去等被拦住的旧网卡，
/// 等满十来秒才肯放弃：隧道一秒就通了，界面却还停在「正在连接」。
Future<List<InternetAddress>> lookupThroughTunnel(
  String host, {
  required String source,
  required String server,
  int port = 53,
  Duration timeout = const Duration(seconds: 3),
}) async {
  final RawDatagramSocket socket;
  try {
    socket = await RawDatagramSocket.bind(source, 0);
  } on SocketException {
    return const []; // 隧道网卡还没建好
  }
  final id = Random().nextInt(0x10000);
  final done = Completer<List<InternetAddress>>();
  socket.listen((event) {
    if (event != RawSocketEvent.read) return;
    final got = socket.receive();
    final found = got == null ? null : dnsAnswers(got.data, id);
    if (found != null && !done.isCompleted) done.complete(found);
  }, onError: (Object _) {});
  final question = dnsQuestion(host, id);
  void ask() {
    try {
      socket.send(question, InternetAddress(server), port);
    } catch (_) {
      // 网卡刚好没了：等不到回答，按问不到算。
    }
  }

  ask();
  // UDP 会丢，隧道刚起来时头一个也可能没人接。
  final again =
      Timer.periodic(const Duration(milliseconds: 600), (_) => ask());
  try {
    return await done.future.timeout(timeout, onTimeout: () => const []);
  } finally {
    again.cancel();
    socket.close();
  }
}

/// 一个问 IPv4 地址的 DNS 请求（RFC 1035）。
Uint8List dnsQuestion(String host, int id) {
  final out = BytesBuilder()
    ..add([id >> 8, id & 0xff, 0x01, 0x00, 0, 1, 0, 0, 0, 0, 0, 0]);
  for (final label in host.split('.')) {
    out
      ..addByte(label.length)
      ..add(label.codeUnits);
  }
  out.add([0, 0, 1, 0, 1]);
  return out.toBytes();
}

/// 对这次请求的回答里有哪些 IPv4 地址。不是这次的回答，或者看不懂，返回 null。
List<InternetAddress>? dnsAnswers(Uint8List data, int id) {
  int u16(int at) => data[at] << 8 | data[at + 1];
  try {
    if (u16(0) != id || data[2] & 0x80 == 0) return null;
    if (data[3] & 0x0f != 0) return const []; // 说没有这个名字，或者它自己出错了
    var at = 12;
    void name() {
      while (data[at] != 0) {
        if (data[at] >= 0xc0) {
          at += 2; // 指到前面出现过的名字
          return;
        }
        at += data[at] + 1;
      }
      at++;
    }

    for (var i = u16(4); i > 0; i--) {
      name();
      at += 4;
    }
    final found = <InternetAddress>[];
    for (var i = u16(6); i > 0; i--) {
      name();
      final type = u16(at), size = u16(at + 8);
      at += 10;
      if (type == 1 && size == 4) {
        found.add(InternetAddress.fromRawAddress(
            Uint8List.fromList(data.sublist(at, at + 4))));
      }
      at += size;
    }
    return found;
  } on RangeError {
    return null;
  }
}
