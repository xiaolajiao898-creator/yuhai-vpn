import 'package:yuhai_vpn/ui/material.dart';
import 'package:yuhai_vpn/ui/stage/stage.dart';
import 'package:yuhai_vpn/ui/theme.dart';
import 'package:yuhai_vpn/ui/ui.dart';

/// Windows 安装向导左边的大图：和 App 首页同一片天空、同一颗星球。
///
/// 用法：flutter run -d chrome -t tool/design/wizard_art.dart，窗口开成 328×628，
/// 等她挥手时截图，存成 tool/design/wizard_art.png，再跑 python3 tool/brand_icons.py windows。
void main() => runApp(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildYhTheme(YhSkin.light),
      home: Builder(
        builder: (context) => Stack(children: [
          Positioned.fill(
            child: DecoratedBox(
                decoration: BoxDecoration(gradient: context.skin.skyOn)),
          ),
          Positioned.fill(
            child: PlanetStage(
              mode: StageMode.off,
              greet: true,
              layout: (s) {
                final person = s.height * .45;
                final foot = Offset(s.width * .5, s.height * .795);
                return StageLayout(
                    cx: foot.dx,
                    limb: foot.dy - person * .118,
                    radius: s.width * 1.55,
                    foot: foot,
                    person: person);
              },
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 44,
            child: Column(children: [
              const BrandMark(size: 62),
              const SizedBox(height: 14),
              Text('宇海VPN',
                  style: YhType.h1.copyWith(
                      fontSize: 34,
                      height: 1.2,
                      color: context.skin.ink,
                      decoration: TextDecoration.none)),
            ]),
          ),
        ]),
      ),
    ));
