import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuhai_vpn/ui/tokens.dart';

double _lum(Color c) {
  double f(double v) =>
      v <= .04045 ? v / 12.92 : math.pow((v + .055) / 1.055, 2.4).toDouble();
  return .2126 * f(c.r) + .7152 * f(c.g) + .0722 * f(c.b);
}

double contrast(Color a, Color b) {
  final x = _lum(a), y = _lum(b);
  return (math.max(x, y) + .05) / (math.min(x, y) + .05);
}

/// 两套配色里，每种文字压在会出现的每种底色上，对比度都要够（WCAG AA，4.5:1）。
void main() {
  for (final skin in [YhSkin.light, YhSkin.darkSkin]) {
    test('${skin.dark ? '深色' : '浅色'}：正文、次要、更次要都看得清', () {
      for (final (name, ink) in [
        ('ink', skin.ink),
        ('ink2', skin.ink2),
        ('ink3', skin.ink3)
      ]) {
        for (final (on, bg) in [
          ('bg', skin.bg),
          ('card', skin.card),
          ('card2', skin.card2)
        ]) {
          expect(contrast(ink, bg), greaterThanOrEqualTo(4.5),
              reason: '$name 在 $on 上');
        }
      }
    });

    test('${skin.dark ? '深色' : '浅色'}：带颜色的字和它的浅底配得上', () {
      for (final (name, ink, bg) in [
        ('青柠字', skin.limeText, skin.limeSoft),
        ('青柠字在卡片上', skin.limeText, skin.card),
        ('海蓝', skin.sea, skin.card),
        ('海蓝在页面上', skin.sea, skin.bg),
        ('海蓝标签', skin.sea, skin.seaSoft),
        ('珊瑚', skin.coral, skin.card),
        ('珊瑚在页面上', skin.coral, skin.bg),
        ('珊瑚标签', skin.coral, skin.coralSoft),
        ('琥珀', skin.amber, skin.amberSoft),
        ('琥珀在页面上', skin.amber, skin.bg),
        ('次要字在青柠底上', skin.ink2, skin.limeSoft),
        ('次要字在珊瑚底上', skin.ink2, skin.coralSoft),
        ('次要字在琥珀底上', skin.ink2, skin.amberSoft),
        ('深底按钮', skin.card, skin.ink),
      ]) {
        expect(contrast(ink, bg), greaterThanOrEqualTo(4.5), reason: name);
      }
    });
  }

  test('主按钮的字压在青柠上', () {
    expect(contrast(YhSkin.onLime, YhSkin.lime), greaterThan(7));
  });

  test('首页的字压在天空上，天空每一段都要够', () {
    for (final skin in [YhSkin.light, YhSkin.darkSkin]) {
      for (final sky in [skin.sky, skin.skyOn]) {
        for (final c in sky.colors) {
          expect(contrast(skin.ink, c), greaterThan(7));
          expect(contrast(skin.ink2, c), greaterThanOrEqualTo(4.5));
        }
      }
    }
  });
}
