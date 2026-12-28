import 'package:flutter/widgets.dart';

import '../tokens.dart';
import 'bits.dart';
import 'pressable.dart';

enum YhButtonKind {
  /// 青柠：一页只有一个，做最重要的事。
  primary,

  /// 浅底：取消、断开、次要操作。
  quiet,

  /// 深底：放在青柠色块上时用。
  dark,

  /// 删除、移除、退出。
  danger,

  /// 没有底色。
  ghost,
}

enum YhButtonSize { large, medium, small }

class YhButton extends StatelessWidget {
  const YhButton(
    this.text, {
    super.key,
    required this.onTap,
    this.kind = YhButtonKind.primary,
    this.size = YhButtonSize.large,
    this.icon,
    this.busy = false,
    this.expand = true,
    this.haptic = false,
    this.label,
  });

  final String text;
  final VoidCallback? onTap;
  final YhButtonKind kind;
  final YhButtonSize size;
  final IconData? icon;

  /// 正在处理：转圈，不能再点，但不变灰。
  final bool busy;
  final bool expand;
  final bool haptic;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final (bg, fg) = switch (kind) {
      YhButtonKind.primary => (YhSkin.lime, YhSkin.onLime),
      YhButtonKind.quiet => (skin.card2, skin.ink),
      YhButtonKind.dark => (skin.ink, skin.card),
      YhButtonKind.danger => (skin.coralSoft, skin.coral),
      YhButtonKind.ghost => (const Color(0x00000000), skin.ink),
    };
    final (height, radius, font, glyph) = switch (size) {
      YhButtonSize.large => (60.0, 20.0, 18.0, 22.0),
      YhButtonSize.medium => (50.0, 16.0, 16.0, 19.0),
      YhButtonSize.small => (40.0, 13.0, 14.0, 17.0),
    };
    final weight = kind == YhButtonKind.primary || kind == YhButtonKind.dark
        ? FontWeight.w800
        : FontWeight.w700;
    return Pressable(
      onTap: busy ? null : onTap,
      dimWhenDisabled: !busy,
      radius: radius,
      haptic: haptic,
      label: label,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        constraints: BoxConstraints(
            minHeight: height,
            minWidth: expand ? double.infinity : height),
        padding: EdgeInsets.symmetric(
            horizontal: size == YhButtonSize.small ? 15 : 18, vertical: 8),
        decoration: BoxDecoration(
            color: bg, borderRadius: BorderRadius.circular(radius)),
        child: Row(
          mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (busy) ...[
              YhSpinner(size: glyph - 2, color: fg),
              const SizedBox(width: 9),
            ] else if (icon != null) ...[
              Icon(icon, size: glyph, color: fg),
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Text(text,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontFamily: YhType.family,
                      fontSize: font,
                      height: 1.25,
                      fontWeight: weight,
                      color: fg,
                      letterSpacing: .3,
                      leadingDistribution: TextLeadingDistribution.even)),
            ),
          ],
        ),
      ),
    );
  }
}

/// 一行字的操作，例如「去登录」「我有兑换码」。点按区域至少 44 高。
class YhLink extends StatelessWidget {
  const YhLink(this.text,
      {super.key,
      required this.onTap,
      this.color,
      this.icon,
      this.size = 15,
      this.dense = false});
  final String text;
  final VoidCallback? onTap;
  final Color? color;
  final IconData? icon;
  final double size;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final c = color ?? context.skin.sea;
    return Pressable(
      onTap: onTap,
      radius: 10,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: dense ? 32 : 44, minWidth: 44),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: dense ? 2 : 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, size: size + 3, color: c),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(text,
                    textAlign: TextAlign.center,
                    style: YhType.body.copyWith(
                        fontSize: size,
                        fontWeight: FontWeight.w700,
                        color: c)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 只有图标的按钮，必须给读屏一句话。
class YhIconButton extends StatelessWidget {
  const YhIconButton(this.icon,
      {super.key,
      required this.label,
      required this.onTap,
      this.color,
      this.size = 22,
      this.box = 44,
      this.background});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final Color? color, background;
  final double size, box;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        label: label,
        radius: 12,
        child: Container(
          width: box,
          height: box,
          alignment: Alignment.center,
          decoration: BoxDecoration(
              color: background, borderRadius: BorderRadius.circular(12)),
          child: Icon(icon, size: size, color: color ?? context.skin.ink),
        ),
      );
}
