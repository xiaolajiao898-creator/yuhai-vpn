import 'package:flutter/widgets.dart';

import '../icons.dart';
import '../tokens.dart';
import 'pressable.dart';
import 'switch.dart';

/// 白色圆角卡片。
class YhCard extends StatelessWidget {
  const YhCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.color,
    this.border,
    this.raised = false,
    this.radius = YhRadius.card,
    this.onTap,
    this.label,
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color, border;

  /// 浮起来的卡片带影子；列表卡片不带。
  final bool raised;
  final double radius;
  final VoidCallback? onTap;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final box = AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? skin.card,
        borderRadius: BorderRadius.circular(radius),
        border: border == null ? null : Border.all(color: border!, width: 2),
        boxShadow: raised ? skin.shadow : null,
      ),
      child: child,
    );
    return onTap == null
        ? box
        : Pressable(onTap: onTap, label: label, radius: radius, child: box);
  }
}

/// 一组行，中间用细线隔开。
class YhList extends StatelessWidget {
  const YhList({super.key, required this.children, this.raised = false});
  final List<Widget> children;
  final bool raised;

  @override
  Widget build(BuildContext context) => YhCard(
        padding: EdgeInsets.zero,
        raised: raised,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(YhRadius.card),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0) const Hairline(),
                children[i],
              ],
            ],
          ),
        ),
      );
}

class Hairline extends StatelessWidget {
  const Hairline({super.key, this.indent = 0});
  final double indent;

  @override
  Widget build(BuildContext context) => Container(
      height: 1,
      margin: EdgeInsets.symmetric(horizontal: indent),
      color: context.skin.line);
}

/// 一行：左边图标或图片，中间标题和说明，右边数值和箭头。
class YhRow extends StatelessWidget {
  const YhRow({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.leading,
    this.value,
    this.trailing,
    this.onTap,
    this.chevron,
    this.strong = true,
    this.minHeight = 60,
    this.titleColor,
    this.selected,
    this.label,
    this.color,
  });

  final String title;
  final String? subtitle, value, label;
  final IconData? icon;
  final Widget? leading, trailing;
  final VoidCallback? onTap;

  /// 不传时：能点就有箭头。
  final bool? chevron;
  final bool strong;
  final double minHeight;
  final Color? titleColor, color;
  final bool? selected;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final arrow = chevron ?? (onTap != null && trailing == null);
    final row = Container(
      constraints: BoxConstraints(minHeight: minHeight),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      color: color,
      child: Row(
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 13)],
          if (icon != null) ...[
            Icon(icon, size: 22, color: titleColor ?? skin.ink2),
            const SizedBox(width: 13),
          ],
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: YhType.item.copyWith(
                        color: titleColor ?? skin.ink,
                        fontWeight:
                            strong ? FontWeight.w700 : FontWeight.w500)),
                if (subtitle != null)
                  Text(subtitle!,
                      style: YhType.note.copyWith(color: skin.ink2)),
              ],
            ),
          ),
          if (value != null) ...[
            const SizedBox(width: 10),
            Flexible(
              flex: 0,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 170),
                child: Text(value!,
                    textAlign: TextAlign.end,
                    style: YhType.body
                        .copyWith(fontSize: 14, color: skin.ink2)),
              ),
            ),
          ],
          if (trailing != null) ...[const SizedBox(width: 10), trailing!],
          if (arrow) ...[
            const SizedBox(width: 8),
            Icon(YhIcons.caretRight, size: 17, color: skin.ink3),
          ],
        ],
      ),
    );
    if (onTap == null) return MergeSemantics(child: row);
    return Pressable(
        onTap: onTap,
        selected: selected,
        label: label,
        radius: YhRadius.card,
        scale: 1,
        child: row);
  }
}

/// 带开关的一行，点整行都能切换。
class YhSwitchRow extends StatelessWidget {
  const YhSwitchRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });
  final String title, subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final tap = onChanged == null ? null : () => onChanged!(!value);
    return Semantics(
      container: true,
      toggled: value,
      enabled: onChanged != null,
      label: '$title。$subtitle',
      onTap: tap,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: tap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 74),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Row(children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: YhType.item.copyWith(color: skin.ink)),
                  Text(subtitle,
                      style: YhType.note.copyWith(color: skin.ink2)),
                ],
              ),
            ),
            const SizedBox(width: 14),
            YhSwitch(value: value, onChanged: onChanged),
          ]),
        ),
      ),
    );
  }
}

/// 分组标题。
class YhSection extends StatelessWidget {
  const YhSection(this.text, {super.key, this.trailing, this.first = false});
  final String text;
  final Widget? trailing;
  final bool first;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(4, first ? 0 : YhSpace.section, 4, 9),
        child: Row(children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(text,
                  style: YhType.section.copyWith(color: context.skin.ink2)),
            ),
          ),
          if (trailing != null) trailing!,
        ]),
      );
}
