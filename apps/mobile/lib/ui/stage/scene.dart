import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../kit/page.dart';
import '../tokens.dart';
import 'stage.dart';

/// 整页的艾丽场景：上面标题，中间她站在星球上，下面一块面板。
/// 欢迎页、开通成功页都用它。
class AiliScene extends StatelessWidget {
  const AiliScene({
    super.key,
    required this.mode,
    required this.panel,
    this.title,
    this.note,
    this.header,
    this.sky = false,
    this.greet = false,
    this.country,
    this.label,
  });

  final StageMode mode;

  /// 底部面板里的内容。
  final Widget panel;
  final String? title;
  final Widget? note;

  /// 左上角的品牌标。
  final Widget? header;

  /// 用「连上之后」的亮天空。
  final bool sky;

  /// 一进来先挥手。
  final bool greet;
  final String? country, label;

  @override
  Widget build(BuildContext context) => YhCanvas(
        child: LayoutBuilder(builder: (context, box) {
          final size = box.biggest;
          final wide = size.width >= 760 && size.width > size.height * 1.05;
          final low = size.height < 460 && size.width > size.height;
          return wide || low ? _wide(context, size) : _tall(context, size);
        }),
      );

  Widget _sky(BuildContext context) => Positioned.fill(
        child: DecoratedBox(
            decoration: BoxDecoration(
                gradient: sky ? context.skin.skyOn : context.skin.sky)),
      );

  Widget _words(BuildContext context, TextAlign align) {
    final skin = context.skin;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: align == TextAlign.center
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        if (title != null)
          Semantics(
            header: true,
            child: Text(title!,
                textAlign: align,
                style: YhType.state.copyWith(color: skin.ink)),
          ),
        if (note != null) ...[
          const SizedBox(height: 4),
          DefaultTextStyle(
              textAlign: align,
              style: YhType.body.copyWith(fontSize: 16, color: skin.ink2),
              child: note!),
        ],
      ],
    );
  }

  Widget _tall(BuildContext context, Size size) {
    final skin = context.skin;
    final media = MediaQuery.of(context);
    final scale = media.textScaler.scale(10) / 10;
    final top = media.padding.top;
    final words = title == null && note == null ? 0.0 : 96 * scale;
    final textTop = top + (header == null ? 44 : 64);
    // 面板的高度不固定，画面先按常见高度摆，面板高了就多盖住一点星球。
    final floor = size.height - math.min(size.height * .3, 210 * scale);
    return Stack(children: [
      _sky(context),
      Positioned.fill(
        child: PlanetStage(
          mode: mode,
          greet: greet,
          country: country,
          label: label,
          layout: (s) => StageLayout.portrait(s, textTop + words, floor),
        ),
      ),
      if (header != null)
        Positioned(left: 20, right: 20, top: top + 7, child: header!),
      if (words > 0)
        Positioned(
            left: 24,
            right: 24,
            top: textTop,
            child: _words(context, TextAlign.center)),
      Positioned(
        left: 0,
        right: 0,
        bottom: 0,
        child: Center(
          child: Container(
            width: double.infinity,
            constraints: BoxConstraints(
                maxWidth: 620, maxHeight: size.height * .72),
            decoration: BoxDecoration(
              color: skin.card,
              borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(YhRadius.sheet)),
              boxShadow: skin.sheetShadow,
            ),
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                  22, 24, 22, 18 + media.padding.bottom),
              child: panel,
            ),
          ),
        ),
      ),
    ]);
  }

  /// 电脑窗口和横屏：左边画面，右边卡片。
  Widget _wide(BuildContext context, Size size) {
    final skin = context.skin;
    final media = MediaQuery.of(context);
    final card = math.min(420.0, size.width * .44);
    final from = media.padding.left;
    final centre = from + (size.width - from - card - 56) * .52;
    final low = size.height < 460;
    return Stack(children: [
      _sky(context),
      Positioned.fill(
        child: PlanetStage(
          mode: mode,
          greet: greet,
          country: country,
          label: label,
          layout: (s) {
            final person = (s.height * .5).clamp(110.0, 400.0);
            final foot = Offset(centre, s.height * (low ? .8 : .78));
            return StageLayout(
                cx: centre,
                limb: foot.dy - person * .118,
                radius: math.max(900.0, s.width * .9),
                foot: foot,
                person: person);
          },
        ),
      ),
      if (header != null)
        Positioned(
            left: 28 + media.padding.left,
            top: 24 + media.padding.top,
            child: header!),
      Positioned(
        right: 28 + media.padding.right,
        top: 24 + media.padding.top,
        bottom: 24 + media.padding.bottom,
        width: card,
        child: Center(
          child: Container(
            decoration: BoxDecoration(
              color: skin.card,
              borderRadius: BorderRadius.circular(YhRadius.sheet),
              boxShadow: skin.shadow,
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(26),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (title != null || note != null) ...[
                    _words(context, TextAlign.start),
                    const SizedBox(height: 22),
                  ],
                  panel,
                ],
              ),
            ),
          ),
        ),
      ),
    ]);
  }
}
