/// 客服入口。默认就是我们自己的 Telegram 客服；换人时改这里，或者构建时用
/// --dart-define=YH_SUPPORT_TG=https://t.me/<用户名> 覆盖。
/// 格式不对（或传了空值）时，App 里所有「联系客服」入口都隐藏，以免把用户带到不属于我们的账号。
const kSupportUrl = String.fromEnvironment('YH_SUPPORT_TG',
    defaultValue: 'https://t.me/nnuu0099');
const kSupportLabel = 'Telegram 客服';

/// 只接受 https://t.me/<用户名>（5–32 位字母、数字、下划线），不接受其它域名或带参数的链接。
final bool kSupportAvailable =
    RegExp(r'^https://t\.me/[A-Za-z][A-Za-z0-9_]{4,31}$').hasMatch(kSupportUrl);

/// 链接里的用户名，例如 nnuu0099。
String get kSupportUser => kSupportUrl.split('/').last;
