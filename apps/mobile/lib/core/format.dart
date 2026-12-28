/// 界面上所有数字、日期的写法都在这里，免得每一页各写一套。
library;

const _units = ['B', 'KB', 'MB', 'GB', 'TB'];

/// 流量：拆成数字和单位，方便数字用大字、单位用小字。
(String, String) splitBytes(num bytes) {
  var v = bytes < 0 ? 0.0 : bytes.toDouble();
  var i = 0;
  while (v >= 1000 && i < _units.length - 1) {
    v /= 1024;
    i++;
  }
  final digits = i == 0 || v >= 100 ? 0 : (v >= 10 ? 1 : 2);
  return (v.toStringAsFixed(digits), _units[i]);
}

String bytesText(num bytes) {
  final (n, u) = splitBytes(bytes);
  return '$n $u';
}

/// 网速，单位是字节每秒。
(String, String) splitRate(int bytesPerSecond) {
  final (n, u) = splitBytes(bytesPerSecond);
  return (n, '$u/s');
}

String _two(int n) => n.toString().padLeft(2, '0');

/// 已连接时长，例如 01:24:36。
String clockText(Duration d) {
  if (d.isNegative) d = Duration.zero;
  return '${_two(d.inHours)}:${_two(d.inMinutes % 60)}:${_two(d.inSeconds % 60)}';
}

/// 倒计时，例如 14:31；超过一小时显示 1:02:03。
String countdownText(Duration d) {
  if (d.isNegative) d = Duration.zero;
  final ms = '${_two(d.inMinutes % 60)}:${_two(d.inSeconds % 60)}';
  return d.inHours > 0 ? '${d.inHours}:$ms' : ms;
}

DateTime? parseTime(Object? raw) =>
    raw is String && raw.isNotEmpty ? DateTime.tryParse(raw)?.toUtc() : null;

/// 日期按手机所在时区显示。
String dateText(DateTime utc, {DateTime Function(DateTime utc)? toLocal}) {
  final t = (toLocal ?? (v) => v.toLocal())(utc.toUtc());
  return '${t.year.toString().padLeft(4, '0')}-${_two(t.month)}-${_two(t.day)}';
}

String dateTimeText(DateTime utc, {DateTime Function(DateTime utc)? toLocal}) {
  final t = (toLocal ?? (v) => v.toLocal())(utc.toUtc());
  return '${dateText(utc, toLocal: toLocal)} ${_two(t.hour)}:${_two(t.minute)}';
}

/// 「今天 08:42」「昨天 21:10」「12 月 3 日」。
String agoText(DateTime utc, {DateTime? now}) {
  final t = utc.toLocal(), n = (now ?? DateTime.now()).toLocal();
  final days = DateTime(n.year, n.month, n.day)
      .difference(DateTime(t.year, t.month, t.day))
      .inDays;
  final hm = '${_two(t.hour)}:${_two(t.minute)}';
  if (days == 0) return '今天 $hm';
  if (days == 1) return '昨天 $hm';
  if (t.year == n.year) return '${t.month} 月 ${t.day} 日';
  return dateText(utc);
}

/// 还剩多久，取最合适的一个单位：天、小时、分钟。
(int, String) leftUntil(DateTime until, {DateTime? now}) {
  final d = until.difference(now ?? DateTime.now().toUtc());
  if (d <= Duration.zero) return (0, '天');
  if (d.inHours >= 48) return ((d.inHours / 24).ceil(), '天');
  if (d.inMinutes >= 90) return ((d.inMinutes / 60).ceil(), '小时');
  return (d.inMinutes < 1 ? 1 : d.inMinutes, '分钟');
}

/// 金额：去掉没用的 0，但至少留两位小数。
String moneyText(String raw) {
  final neg = raw.startsWith('-');
  final body = neg ? raw.substring(1) : raw;
  final parts = body.split('.');
  var frac = parts.length > 1 ? parts[1] : '';
  while (frac.length > 2 && frac.endsWith('0')) {
    frac = frac.substring(0, frac.length - 1);
  }
  return '${neg ? '-' : ''}${parts[0]}.${frac.padRight(2, '0')}';
}

/// 价格：整数就不带小数，例如 50；其余照原样去零，例如 9.90。
String priceText(String raw) {
  final m = moneyText(raw);
  return m.endsWith('.00') ? m.substring(0, m.length - 3) : m;
}

/// 34 位的波场地址分成一样长的两行，对着钱包核对时好认。
String twoLineAddress(String a) =>
    a.length == 34 ? '${a.substring(0, 17)}\n${a.substring(17)}' : a;
