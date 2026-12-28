import 'dart:async';
import 'dart:io';

/// 直接连得上 [server] 吗。只建立 TCP 连接，什么都不发，连上就挂断。查域名的时间也算在 [timeout] 里。
Future<bool> reachable(Uri server,
    {Duration timeout = const Duration(seconds: 3)}) async {
  ConnectionTask<Socket>? task;
  try {
    task = await Socket.startConnect(server.host, server.port).timeout(timeout);
    (await task.socket.timeout(timeout)).destroy();
    return true;
  } on SocketException {
    return false;
  } on TimeoutException {
    task?.cancel();
    return false;
  }
}
