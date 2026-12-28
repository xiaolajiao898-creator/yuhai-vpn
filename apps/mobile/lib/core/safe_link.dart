/// 编进安装包的网址：只认普通的 HTTPS 地址，别的一律当没有。
String? safeLink(Object? value) {
  if (value is! String) return null;
  final Uri? uri;
  try {
    uri = Uri.tryParse(value);
    return uri != null &&
            uri.scheme == 'https' &&
            uri.host.isNotEmpty &&
            uri.userInfo.isEmpty &&
            uri.port > 0 &&
            uri.port <= 65535
        ? uri.toString()
        : null;
  } on FormatException {
    return null;
  }
}
