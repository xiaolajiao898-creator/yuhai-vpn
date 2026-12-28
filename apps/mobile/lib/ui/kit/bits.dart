import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../icons.dart';
import '../tokens.dart';
import 'pressable.dart';

/// 三道波浪。
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 32});
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
              color: YhSkin.lime,
              borderRadius: BorderRadius.circular(size * .31)),
          child: const CustomPaint(painter: _WavePainter()),
        ),
      );
}

class _WavePainter extends CustomPainter {
  const _WavePainter();

  /// 和程序图标（tool/brand_icons.py）同一组曲线，画在 64×64 的格子里。
  /// 小尺寸时线条加粗一点才认得出三道波浪。
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = size.width <= 24
          ? 5.4
          : size.width <= 48
              ? 4.8
              : 4
      ..color = const Color(0xFF12241B);
    canvas.scale(size.width / 64);
    for (final y in const [22.0, 32.0, 42.0]) {
      canvas.drawPath(
          Path()
            ..moveTo(13, y)
            ..relativeQuadraticBezierTo(9, -8, 19, 0)
            ..relativeQuadraticBezierTo(10, 8, 19, 0),
          paint);
    }
  }

  @override
  bool shouldRepaint(_WavePainter old) => false;
}

/// 品牌标加名字。
class BrandLockup extends StatelessWidget {
  const BrandLockup({super.key, this.size = 32, this.font = 18});
  final double size, font;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          BrandMark(size: size),
          const SizedBox(width: 10),
          Text('宇海VPN',
              style: YhType.title.copyWith(
                  fontSize: font,
                  fontWeight: FontWeight.w800,
                  color: context.skin.ink)),
        ],
      );
}

/// 圆形国旗。没有这个国家的图时用首字母。
class CountryFlag extends StatelessWidget {
  const CountryFlag(this.code, {super.key, this.size = 38});
  final String code;
  final double size;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final c = code.trim().toLowerCase();
    final fallback = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: skin.seaSoft, shape: BoxShape.circle),
      child: c.length == 2 && c != 'zz'
          ? Text(c.toUpperCase(),
              textScaler: TextScaler.noScaling,
              style: YhType.number(size * .36, color: skin.sea))
          : Icon(YhIcons.globe, size: size * .56, color: skin.sea),
    );
    if (!RegExp(r'^[a-z]{2}$').hasMatch(c) || c == 'zz' || c == 'xx') {
      return ExcludeSemantics(child: fallback);
    }
    return ExcludeSemantics(
      child: ClipOval(
        child: Image.asset('assets/flags/$c.webp',
            width: size,
            height: size,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.medium,
            gaplessPlayback: true,
            // 图还没解出来的那一瞬间先垫一个色块，不留空洞。
            frameBuilder: (_, image, frame, sync) => frame == null && !sync
                ? ColoredBox(color: skin.seaSoft, child: image)
                : image,
            errorBuilder: (_, __, ___) => fallback),
      ),
    );
  }
}

/// 圆底图标：自动选择、设备等。
class RoundIcon extends StatelessWidget {
  const RoundIcon(this.icon,
      {super.key,
      this.size = 42,
      this.color,
      this.background,
      this.square = false});
  final IconData icon;
  final double size;
  final Color? color, background;
  final bool square;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
            color: background ?? skin.limeSoft,
            shape: square ? BoxShape.rectangle : BoxShape.circle,
            borderRadius: square ? BorderRadius.circular(size * .32) : null),
        child: Icon(icon, size: size * .55, color: color ?? skin.limeText),
      ),
    );
  }
}

/// 三格信号。只说明延迟高低，不代表网速。
class SignalBars extends StatelessWidget {
  const SignalBars(this.level, {super.key});

  /// 0 未知、1 差、2 一般、3 好。
  final int level;

  static int of(int? ms) => ms == null
      ? 0
      : ms < 100
          ? 3
          : ms < 200
              ? 2
              : 1;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final off = skin.ink.withValues(alpha: .15);
    final on = switch (level) {
      3 => YhSkin.good,
      2 => YhSkin.star,
      _ => skin.coral,
    };
    return ExcludeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < 3; i++)
            Container(
              width: 4,
              height: 6.0 + i * 4,
              margin: EdgeInsets.only(left: i == 0 ? 0 : 2.5),
              decoration: BoxDecoration(
                  color: i < level ? on : off,
                  borderRadius: BorderRadius.circular(1.5)),
            ),
        ],
      ),
    );
  }
}

/// 数字加小一号的单位：12 ms、8.42 MB/s。
class Measure extends StatelessWidget {
  const Measure(this.value, this.unit,
      {super.key,
      this.size = 14,
      this.weight = FontWeight.w600,
      this.color,
      this.unitColor,
      this.unitSize});
  final String value, unit;
  final double size;
  final double? unitSize;
  final FontWeight weight;
  final Color? color, unitColor;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Text.rich(
      TextSpan(children: [
        TextSpan(
            text: value,
            style: YhType.number(size,
                weight: weight, color: color ?? skin.ink)),
        TextSpan(
            text: ' $unit',
            style: YhType.number(unitSize ?? size * .84,
                weight: FontWeight.w500, color: unitColor ?? skin.ink2)),
      ]),
      maxLines: 1,
      softWrap: false,
    );
  }
}

class YhTag extends StatelessWidget {
  const YhTag(this.text,
      {super.key, this.icon, this.color, this.background, this.numeric = false});
  final String text;
  final IconData? icon;
  final Color? color, background;
  final bool numeric;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final c = color ?? skin.limeText;
    return Container(
      constraints: const BoxConstraints(minHeight: 23),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
          color: background ?? skin.limeSoft,
          borderRadius: BorderRadius.circular(YhRadius.tag)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[
          Icon(icon, size: 14, color: c),
          const SizedBox(width: 4),
        ],
        Flexible(
          child: Text(text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: numeric
                  ? YhType.number(12.5, color: c, height: 1.4)
                  : YhType.section.copyWith(fontSize: 12, color: c)),
        ),
      ]),
    );
  }
}

/// 小圆角按钮：测延迟、7 天 / 30 天。
class YhPill extends StatelessWidget {
  const YhPill(this.text,
      {super.key,
      required this.onTap,
      this.icon,
      this.selected = false,
      this.busy = false,
      this.background,
      this.color});
  final String text;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool selected, busy;
  final Color? background, color;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final fg = selected ? skin.card : color ?? skin.ink2;
    return Pressable(
      onTap: busy ? null : onTap,
      dimWhenDisabled: !busy,
      selected: selected ? true : null,
      radius: YhRadius.chip,
      child: Container(
        constraints: const BoxConstraints(minHeight: 38),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
        decoration: BoxDecoration(
            color: selected ? skin.ink : background ?? skin.card,
            borderRadius: BorderRadius.circular(YhRadius.chip)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (busy) ...[
            YhSpinner(size: 15, color: fg),
            const SizedBox(width: 7),
          ] else if (icon != null) ...[
            Icon(icon, size: 18, color: fg),
            const SizedBox(width: 6),
          ],
          Text(text,
              style: YhType.section.copyWith(fontSize: 14, color: fg)),
        ]),
      ),
    );
  }
}

/// 转圈。减少动画时停在一个缺口的圆环上，读屏由外面的文字说明。
class YhSpinner extends StatefulWidget {
  const YhSpinner({super.key, this.size = 20, this.color, this.stroke});
  final double size;
  final double? stroke;
  final Color? color;

  @override
  State<YhSpinner> createState() => _YhSpinnerState();
}

class _YhSpinnerState extends State<YhSpinner>
    with SingleTickerProviderStateMixin {
  late final _spin = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    context.stillMotion ? _spin.stop() : _spin.repeat();
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: CustomPaint(
          size: Size.square(widget.size),
          painter: _SpinnerPainter(_spin, widget.color ?? context.skin.sea,
              widget.stroke ?? math.max(2, widget.size * .13)),
        ),
      );
}

class _SpinnerPainter extends CustomPainter {
  _SpinnerPainter(this.turn, this.color, this.stroke) : super(repaint: turn);
  final Animation<double> turn;
  final Color color;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, 0, math.pi * 2, false,
        paint..color = color.withValues(alpha: .2));
    canvas.drawArc(rect, turn.value * math.pi * 2 - math.pi / 2, math.pi * .6,
        false, paint..color = color);
  }

  @override
  bool shouldRepaint(_SpinnerPainter old) =>
      old.color != color || old.stroke != stroke;
}

/// 内容还没到时的占位条。
class Skeleton extends StatelessWidget {
  const Skeleton({super.key, this.width, this.height = 14, this.radius = 7});
  final double? width;
  final double height, radius;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
              color: context.skin.ink.withValues(alpha: .08),
              borderRadius: BorderRadius.circular(radius)),
        ),
      );
}

/// 单选圆点。
class YhRadio extends StatelessWidget {
  const YhRadio({super.key, required this.selected, this.size = 24});
  final bool selected;
  final double size;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return ExcludeSemantics(
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: selected ? skin.limeText : skin.limeText.withValues(alpha: 0),
          border: selected
              ? null
              : Border.all(width: 2, color: skin.ink.withValues(alpha: .24)),
        ),
        child: selected
            ? Icon(YhIcons.check,
                size: size * .58,
                color: skin.dark ? skin.bg : const Color(0xFFFFFFFF))
            : null,
      ),
    );
  }
}

/// 正在等待的小圆点，外圈一呼一吸。
class YhPulse extends StatefulWidget {
  const YhPulse({super.key, this.size = 11, this.color = YhSkin.limeEdge});
  final double size;
  final Color color;

  @override
  State<YhPulse> createState() => _YhPulseState();
}

class _YhPulseState extends State<YhPulse> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1700));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    context.stillMotion ? _c.value = .5 : _c.repeat(reverse: true);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: RepaintBoundary(
          child: SizedBox.square(
            dimension: widget.size * 2,
            child: CustomPaint(painter: _PulsePainter(_c, widget.color)),
          ),
        ),
      );
}

class _PulsePainter extends CustomPainter {
  _PulsePainter(this.t, this.color) : super(repaint: t);
  final Animation<double> t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero), r = size.width / 4;
    canvas.drawCircle(c, r * (1.45 + .55 * Curves.easeInOut.transform(t.value)),
        Paint()..color = color.withValues(alpha: .24));
    canvas.drawCircle(c, r, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_PulsePainter old) => old.color != color;
}
