import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuhai_vpn/ui/stage/pace.dart';
import 'package:yuhai_vpn/ui/stage/places.dart';
import 'package:yuhai_vpn/ui/stage/planet_math.dart';
import 'package:yuhai_vpn/ui/stage/sprite.dart';
import 'package:yuhai_vpn/ui/stage/stage.dart';

final _clips = [
  'idle', 'hi', 'look', 'start', 'run', 'arrive', 'bye', 'stop', 'oops', //
  'think', for (var i = 1; i <= 4; i++) ...['start_$i', 'bye_$i'],
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('艾丽的动作文件', () {
    for (final name in _clips) {
      testWidgets('$name：头写得对，首尾和中间的帧都能解出来，大小一致', (tester) async {
        await tester.runAsync(() async {
          final clip = await SpriteClip.load(name);
          expect(clip.count, greaterThan(10));
          expect(clip.fps, inInclusiveRange(10, 60));
          // 「查线路」是半身近景，脚在画布外面；其余都要看得到全身。
          if (name == 'think') {
            expect(clip.person, greaterThan(clip.height));
          } else {
            expect(clip.person, inInclusiveRange(100, clip.height));
            expect(clip.footY, inInclusiveRange(0, clip.height));
          }
          expect(clip.footX, inInclusiveRange(0, clip.width));
          for (final i in {0, clip.count ~/ 2, clip.count - 1}) {
            final image = await clip.decode(i);
            expect((image.width, image.height),
                (clip.width.round(), clip.height.round()));
            image.dispose();
          }
        });
      });
    }

    testWidgets('动得快的地方一秒 60 帧，动得慢的地方也不少于 15 帧', (tester) async {
      await tester.runAsync(() async {
        for (final name in _clips.where((n) => n != 'think')) {
          final clip = await SpriteClip.load(name);
          expect(clip.fps, 60, reason: name);
          // 每一格看到第几帧：从 0 开始，一帧一帧往后，不跳、不倒退。
          var last = 0, held = 0;
          for (var tick = 0; tick < clip.ticks; tick++) {
            final i = clip.frameAt(tick / clip.fps);
            expect(i, inInclusiveRange(last, last + 1), reason: '$name $tick');
            held = i == last ? held + 1 : 1;
            expect(held, lessThanOrEqualTo(5), reason: '$name 第 $tick 格停太久');
            last = i;
          }
          expect(last, clip.count - 1, reason: '$name 每一帧都放得到');
        }
        final run = await SpriteClip.load('run');
        expect(run.count, run.ticks, reason: '跑步要和星球一样顺，脚才踩得住');
      });
    });

    testWidgets('待机的每一刻都写了接几号开头，那几段都在', (tester) async {
      await tester.runAsync(() async {
        final idle = await SpriteClip.load('idle');
        expect(idle.leave.length, (idle.seconds * 10).round());
        for (final n in idle.leave.split('').toSet()) {
          if (n == '0') continue;
          for (final name in ['start_$n', 'bye_$n']) {
            expect(_clips, contains(name));
          }
        }
      });
    });

    testWidgets('循环一圈回到开头时告诉外面一次，换成别的动作不会多走', (tester) async {
      await tester.runAsync(() async {
        final rounds = <String>[];
        late final SpritePlayer player;
        player = SpritePlayer(
            onFrame: () {},
            onLoop: (name) {
              rounds.add(name);
              if (rounds.length == 2) player.play('look', blend: false);
            });
        await SpriteClip.load('look');
        await player.play('idle');
        for (var i = 0; i < 100 && player.shown == null; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          player.advance(0);
        }
        for (var t = 0.0; t < 18.2; t += .05) {
          player.advance(.05);
          if (player.clip!.name == 'look') break;
        }
        expect(rounds, ['idle', 'idle']);
        expect(player.clip!.name, 'look');
        expect(player.clip!.next, 'idle');
        player.dispose();
      });
    });

    testWidgets('不循环的动作播完有下一段可接，接的时间点在那一段里面', (tester) async {
      await tester.runAsync(() async {
        for (final name in _clips) {
          final clip = await SpriteClip.load(name);
          if (clip.loop) {
            expect(clip.next, isNull, reason: name);
            continue;
          }
          expect(_clips, contains(clip.next), reason: name);
          final next = await SpriteClip.load(clip.next!);
          expect(clip.nextAt, lessThan(next.seconds), reason: name);
        }
      });
    });

    testWidgets('每一帧都有两只脚的影子位置；跑起来的地面速度接得上，不会突然变快变慢', (tester) async {
      await tester.runAsync(() async {
        for (final name in _clips.where((n) => n != 'think')) {
          final clip = await SpriteClip.load(name);
          for (var i = 0; i < clip.count; i++) {
            final feet = clip.feetAt(i).toList();
            expect(feet, hasLength(2), reason: '$name 第 $i 帧');
            for (final (x, y, lift) in feet) {
              expect(x, inInclusiveRange(-clip.width * .2, clip.width * 1.2));
              expect(y, inInclusiveRange(clip.height * .75, clip.height * 1.1));
              expect(lift, inInclusiveRange(0, clip.person * .5));
            }
          }
        }
        final run = await SpriteClip.load('run');
        final start = await SpriteClip.load('start');
        final stop = await SpriteClip.load('stop');
        final idle = await SpriteClip.load('idle');
        final v = run.speedAt(0);
        expect(v, greaterThan(1));
        expect(start.speedAt(0), 0);
        expect(start.speedAt(start.seconds), closeTo(v, .1));
        expect(stop.speedAt(0), closeTo(v, .1));
        expect(stop.speedAt(stop.seconds), 0);
        expect(idle.speedAt(3), 0);
      });
    });

    testWidgets('站着的时候没连上：跳过开头的刹停，不会突然跑两步', (tester) async {
      await tester.runAsync(() async {
        final player = SpritePlayer(onFrame: () {});
        await player.play('oops', standing: true);
        expect(player.time, greaterThan(.5));
        expect(player.clip!.speedAt(player.time), lessThan(.2));
        player.dispose();
      });
    });

    testWidgets('播放：到点换帧，播完自动接下一段，换动作不闪空', (tester) async {
      await tester.runAsync(() async {
        var frames = 0;
        final player = SpritePlayer(onFrame: () => frames++);
        Future<void> run(double seconds) async {
          for (var t = 0.0; t < seconds; t += 1 / 30) {
            player.advance(1 / 30);
            // 给解码让出时间；慢的时候播放器自己会等。
            await Future<void>.delayed(const Duration(milliseconds: 4));
          }
        }

        await player.play('start');
        for (var i = 0; i < 100 && player.shown == null; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          player.advance(0);
        }
        expect(player.shown, isNotNull);
        final start = await SpriteClip.load('start');
        await run(start.seconds + .3);
        expect(player.clip!.name, start.next);
        expect(player.shown, isNotNull);
        final before = frames;
        await player.play('idle');
        expect(player.shown, isNotNull, reason: '新动作还没解出来时留着旧画面');
        await run(.4);
        expect(frames, greaterThan(before));
        player.dispose();
        expect(player.shown, isNull);
      });
    });

    testWidgets('素材缺了不会报错，画面保持原样', (tester) async {
      await tester.runAsync(() async {
        final player = SpritePlayer(onFrame: () {});
        await player.play('没有这一段');
        player.advance(.1);
        expect(player.clip, isNull);
        player.dispose();
      });
    });
  });

  group('没有显卡加速的机器', () {
    tearDown(StagePace.reset);
    List<Duration> ms(int each, int count) =>
        List.filled(count, Duration(milliseconds: each));

    test('头几帧慢不算；量够了就定下来，不再改', () {
      StagePace.reset();
      StagePace.note([...ms(300, 10), ...ms(8, 90)]); // 三轮都画得动
      StagePace.note(ms(200, 100)); // 后来偶尔卡住，不改主意
      expect(StagePace.slow, isFalse);

      // 头一轮画的东西还少，后面才慢下来：照样认得出。
      StagePace.reset();
      StagePace.note([...ms(8, 40), ...ms(92, 30)]);
      expect(StagePace.slow, isTrue);

      StagePace.reset();
      StagePace.note(ms(92, 39));
      expect(StagePace.slow, isFalse);
      StagePace.note(ms(92, 1));
      expect(StagePace.slow, isTrue);
    });

    test('知道用了多少 CPU 的：看每画一帧用掉多少，连着三轮才定', () {
      // 每秒 24 帧，每秒问一次。[each]：每一帧用掉几毫秒的 CPU。
      var total = Duration.zero;
      void run(int seconds, int each) {
        for (var i = 0; i < seconds; i++) {
          StagePace.noteCpu(24, total += Duration(milliseconds: 24 * each));
        }
      }

      StagePace.reset();
      run(6, 65); // 第一次问只当起点，之后两秒一轮
      expect(StagePace.slow, isFalse);
      run(1, 65);
      expect(StagePace.slow, isTrue);

      // 刚启动那几秒别的事也在用 CPU，后面就下来了：不算。定下来以后也不再改。
      StagePace.reset();
      run(5, 80);
      run(6, 8);
      run(20, 80);
      expect(StagePace.slow, isFalse);
    });

    for (final slow in [false, true]) {
      testWidgets(slow ? '站着的时候停住不动，点连接照样跑起来' : '一般的机器站着的时候也在动',
          (tester) async {
        await tester.runAsync(() async {
          StagePace.reset(slow);
          final stage = StageController(vsync: tester, still: false);
          var frames = 0;
          stage
            ..addListener(() => frames++)
            ..setLayout(const StageLayout(
                cx: 200,
                limb: 300,
                radius: 900,
                foot: Offset(200, 310),
                person: 250))
            ..start(
                mode: StageMode.off,
                place: placeOf('SG'),
                home: placeOf('MY'));
          Future<int> during(int ms) async {
            await Future<void>.delayed(Duration(milliseconds: ms));
            final n = frames;
            frames = 0;
            return n;
          }

          await during(2500); // 第一次解码、接上待机
          expect(await during(1200), slow ? 0 : greaterThan(5));
          stage.setMode(StageMode.go, placeOf('SG'));
          for (var i = 0; i < 40; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 20));
            await tester.pump(const Duration(milliseconds: 20));
          }
          expect(frames, greaterThan(5));
          stage.dispose();
        });
      });
    }
  });

  group('星球', () {
    test('每个国家的落脚点都在地球上，每面国旗都随包', () async {
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      final flags = manifest.listAssets().toSet();
      for (final e in countryPlaces.entries) {
        final (lat, lon) = e.value;
        expect(lat, inInclusiveRange(-90, 90), reason: e.key);
        expect(lon, inInclusiveRange(-180, 180), reason: e.key);
      }
      // 常见线路所在的国家和地区，落脚点和国旗缺一不可。
      for (final c in 'JP KR SG HK TW US CA GB DE FR NL AU IN TH VN MY PH ID '
              'TR AE BR RU IT ES SE CH PL UA ZA MX AR'
          .split(' ')) {
        expect(countryPlaces, contains(c));
        expect(flags, contains('assets/flags/${c.toLowerCase()}.webp'));
      }
    });

    test('转到东京，东京就在艾丽脚下；转的过程不走样', () {
      final tokyo = V3.geo(35.7, 139.7), london = V3.geo(51.5, -.1);
      expect(tokyo.length, closeTo(1, 1e-9));
      final angle = math.acos(tokyo.dot(london)) * 180 / math.pi;
      expect(angle, closeTo(86, 1.5), reason: '东京到伦敦约 9560 公里');
      // 她往画面左前方跑：方向贴着地面，不会钻进去也不会飘起来。
      const foot = V3(-.05, .96, .275);
      final way = runWay(foot.unit);
      expect(way.length, closeTo(1, 1e-9));
      expect(way.dot(foot.unit), closeTo(0, 1e-9));
      expect(way.x, lessThan(-.5));
      expect(way.z, greaterThan(.3));
      // 目的地转到脚下。
      final here = orientPlanet(tokyo, headingTo(tokyo, london), foot.unit);
      expect((here.rotate(foot.unit) + tokyo * -1).length, closeTo(0, 1e-6));
      final q = Quat.axis(tokyo.cross(london).unit, angle * math.pi / 180);
      final (x, y, z) = q.basis;
      for (final v in [x, y, z]) {
        expect(v.length, closeTo(1, 1e-9));
      }
      expect(x.dot(y), closeTo(0, 1e-9));
      expect(y.dot(z), closeTo(0, 1e-9));
    });

    test('她站的位置挪了，脚下还是同一块地', () {
      final tokyo = V3.geo(35.7, 139.7);
      final before = const V3(-.05, .96, .275).unit;
      final after = const V3(-.03, .93, .36).unit;
      final q = orientPlanet(tokyo, headingTo(tokyo, V3.geo(-12, 60)), before);
      final moved = q * Quat.between(after, before);
      expect((moved.rotate(after) + tokyo * -1).length, closeTo(0, 1e-9));
      final same = Quat.between(before, before);
      expect(same.w, closeTo(1, 1e-12));
      expect(same.x, closeTo(0, 1e-12));
    });

    test('面板变高：没挡住脚就不动；要挡住了，人往上挪、缩小一点，头顶不会顶上去', () {
      final l = StageLayout.portrait(const Size(390, 844), 200, 700);
      expect(l.above(700), same(l));
      final tight = l.above(l.foot.dy - 40);
      expect(tight.foot.dy, lessThan(l.foot.dy - 40));
      expect(tight.person, lessThan(l.person));
      final head = l.foot.dy - l.person, now = tight.foot.dy - tight.person;
      expect(now, greaterThan(head - 12));
      // 面板再高也不会把人缩没。
      expect(l.above(120).person, 88);
    });
  });
}
