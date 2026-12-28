import 'package:flutter/widgets.dart';

import 'material.dart';

/// 一套配色。浅色和深色各一份，页面只取名字，不写色号。
class YhSkin {
  const YhSkin._({
    required this.dark,
    required this.ink,
    required this.ink2,
    required this.ink3,
    required this.bg,
    required this.card,
    required this.card2,
    required this.line,
    required this.limeSoft,
    required this.limeText,
    required this.sea,
    required this.seaSoft,
    required this.coral,
    required this.coralSoft,
    required this.amber,
    required this.amberSoft,
    required this.sky,
    required this.skyOn,
    required this.shadow,
    required this.sheetShadow,
  });

  final bool dark;

  /// 正文、次要、更次要。三档在卡片和页面底色上都达到 4.5:1。
  final Color ink, ink2, ink3;

  /// 页面底、卡片、卡片里的浅底。
  final Color bg, card, card2, line;

  /// 青柠的浅底和文字用色。大色块用 [lime]。
  final Color limeSoft, limeText;

  /// 海蓝：链接、图标、图表。
  final Color sea, seaSoft;

  /// 珊瑚红：出错和危险操作。琥珀：提醒。
  final Color coral, coralSoft, amber, amberSoft;

  /// 首页天空：未连接、已连接。
  final Gradient sky, skyOn;
  final List<BoxShadow> shadow, sheetShadow;

  /// 品牌青柠，两种主题一样。压在上面的字用 [onLime]。
  static const lime = Color(0xFFB9EC4A);
  static const limeEdge = Color(0xFF8CCB1E);
  static const onLime = Color(0xFF17320B);
  static const good = Color(0xFF79B80F);
  static const star = Color(0xFFE3A21A);

  static const light = YhSkin._(
    dark: false,
    ink: Color(0xFF0B2233),
    ink2: Color(0xFF476070),
    ink3: Color(0xFF5A7180),
    bg: Color(0xFFEAF2F6),
    card: Color(0xFFFFFFFF),
    card2: Color(0xFFF2F7F9),
    line: Color(0x170B2233),
    limeSoft: Color(0xFFEBF8CF),
    limeText: Color(0xFF3F6E10),
    sea: Color(0xFF186D9E),
    seaSoft: Color(0xFFDDEFF7),
    coral: Color(0xFFBC3B1A),
    coralSoft: Color(0xFFFDE8E1),
    amber: Color(0xFF8F5400),
    amberSoft: Color(0xFFFFF1D6),
    sky: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      stops: [0, .46, 1],
      colors: [Color(0xFFD3E4ED), Color(0xFFE9F1F5), Color(0xFFF4F8FA)],
    ),
    skyOn: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      stops: [0, .4, 1],
      colors: [Color(0xFFBFE3F0), Color(0xFFDDF1EC), Color(0xFFF1F9E4)],
    ),
    shadow: [
      BoxShadow(color: Color(0x0D0B2233), blurRadius: 2, offset: Offset(0, 1)),
      BoxShadow(
          color: Color(0x290B2233),
          blurRadius: 30,
          spreadRadius: -14,
          offset: Offset(0, 14)),
    ],
    sheetShadow: [
      BoxShadow(
          color: Color(0x420B2233),
          blurRadius: 38,
          spreadRadius: -18,
          offset: Offset(0, -14)),
    ],
  );

  static const darkSkin = YhSkin._(
    dark: true,
    ink: Color(0xFFEAF3F7),
    ink2: Color(0xFFA6BBC8),
    ink3: Color(0xFF849CAB),
    bg: Color(0xFF07151F),
    card: Color(0xFF0F2433),
    card2: Color(0xFF152E3F),
    line: Color(0x1AEAF3F7),
    limeSoft: Color(0xFF23390F),
    limeText: Color(0xFFC4F060),
    sea: Color(0xFF5CB9E2),
    seaSoft: Color(0xFF113349),
    coral: Color(0xFFFF7E5C),
    coralSoft: Color(0xFF3B1D16),
    amber: Color(0xFFF2B441),
    amberSoft: Color(0xFF3A2A0C),
    sky: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      stops: [0, .55, 1],
      colors: [Color(0xFF040D15), Color(0xFF081A27), Color(0xFF0B2333)],
    ),
    skyOn: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      stops: [0, .55, 1],
      colors: [Color(0xFF041019), Color(0xFF0A2226), Color(0xFF132C1C)],
    ),
    shadow: [
      BoxShadow(
          color: Color(0x73000000),
          blurRadius: 34,
          spreadRadius: -16,
          offset: Offset(0, 18)),
    ],
    sheetShadow: [
      BoxShadow(
          color: Color(0x80000000),
          blurRadius: 38,
          spreadRadius: -18,
          offset: Offset(0, -14)),
    ],
  );

  static YhSkin of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? darkSkin : light;
}

extension YhSkinContext on BuildContext {
  YhSkin get skin => YhSkin.of(this);

  /// 系统或 App 里要求少动画。
  bool get stillMotion => MediaQuery.maybeDisableAnimationsOf(this) ?? false;
}

/// 圆角：面板 28、卡片 20、按钮和输入框 16–20、小标签 7–12。
abstract final class YhRadius {
  static const sheet = 28.0;
  static const card = 20.0;
  static const field = 16.0;
  static const chip = 12.0;
  static const tag = 7.0;
}

abstract final class YhSpace {
  static const page = 20.0;
  static const gap = 14.0;
  static const section = 22.0;

  /// 平板和电脑上，二级页面的内容最宽这么多。
  static const readable = 560.0;
}

/// 文字样式。中文用未来荧黑，数字和英文账号用 [digit]。
abstract final class YhType {
  static const family = 'GlowSC';
  static const digit = 'YHNumerals';

  static const _even = TextLeadingDistribution.even;

  static const body = TextStyle(
      fontFamily: family,
      fontSize: 15,
      height: 1.5,
      fontWeight: FontWeight.w500,
      leadingDistribution: _even,
      letterSpacing: .1);

  /// 页面大标题。
  static const h1 = TextStyle(
      fontFamily: family,
      fontSize: 32,
      height: 1.18,
      fontWeight: FontWeight.w800,
      leadingDistribution: _even,
      letterSpacing: -.2);

  /// 首页状态。
  static const state = TextStyle(
      fontFamily: family,
      fontSize: 38,
      height: 1.14,
      fontWeight: FontWeight.w800,
      leadingDistribution: _even,
      letterSpacing: -.3);

  static const title = TextStyle(
      fontFamily: family,
      fontSize: 17,
      height: 1.35,
      fontWeight: FontWeight.w700,
      leadingDistribution: _even);

  static const item = TextStyle(
      fontFamily: family,
      fontSize: 16,
      height: 1.35,
      fontWeight: FontWeight.w700,
      leadingDistribution: _even);

  static const note = TextStyle(
      fontFamily: family,
      fontSize: 13,
      height: 1.45,
      fontWeight: FontWeight.w500,
      leadingDistribution: _even);

  static const section = TextStyle(
      fontFamily: family,
      fontSize: 13,
      height: 1.4,
      fontWeight: FontWeight.w700,
      leadingDistribution: _even);

  /// 数字：等宽，换数时不跳。
  static TextStyle number(double size,
          {FontWeight weight = FontWeight.w600,
          Color? color,
          double height = 1.2,
          double spacing = -.01}) =>
      TextStyle(
          fontFamily: digit,
          fontFamilyFallback: const [family],
          fontSize: size,
          height: height,
          fontWeight: weight,
          color: color,
          letterSpacing: size * spacing,
          leadingDistribution: _even,
          fontFeatures: const [FontFeature.tabularFigures()]);
}
