// © 2026 Apurba Laskar
// 4.0.3 DEV team (Apu: awaaz fat fat, koi noise nahi, gana ruk ruk,
// Auris jaisa animation nahi dala): default hotness kam + ceilings,
// overlap sum normalization, stutter gates, Auris-feel animation.
import 'dart:io';

import 'package:byte/audiolab/audio_lab.dart';
import 'package:byte/audiolab/mpv_filters.dart';
import 'package:byte/automix/planner.dart';
import 'package:byte/brand.dart';
import 'package:byte/core/models.dart';
import 'package:byte/player/chunked_source.dart';
import 'package:byte/player/crossfade.dart';
import 'package:byte/services.dart';
import 'package:byte/ui/motion.dart';
import 'package:byte/ui/now_playing.dart';
import 'package:byte_desktop_audio/byte_desktop_audio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

String src(String p) => File(p).readAsStringSync().replaceAll('\r\n', '\n');

void main() {
  late Services sv;
  setUpAll(() async {
    sv = await makeServices();
    sv.settings.autoplay = false;
  });

  test('version 5.0.0 hai, pubspec 5.0.0+500, credit Apurba Laskar', () {
    expect(Brand.version, '5.0.0');
    expect(Brand.owner, 'Apurba Laskar');
    expect(src('pubspec.yaml'), contains('version: 5.0.0+500'));
  });

  group('noise: default hotness + ceilings', () {
    test('Punchy net <= 7: boost 4.5, bass 2.475, input 4.5', () {
      final lab = AudioLab()..openForTest({});
      expect(lab.loudBoost, 4.5);
      expect(lab.loudComp, 0.3);
      expect(lab.loudBassDb, closeTo(2.475, 0.001));
      final c = lab.nativeConfig();
      expect(c['inputGain'], closeTo(4.5, 0.05));
      expect(
        (c['inputGain'] as num) + lab.stackedPeakDb(),
        lessThanOrEqualTo(7.01),
      );
      expect(c['limiterThreshold'], -3.0);
    });

    test('modes naram: Gentle 2/0.15, Night 4/0.6, Max 7/0.45', () {
      expect(loudModes[LoudMode.gentle], (boost: 2.0, comp: 0.15));
      expect(loudModes[LoudMode.night], (boost: 4.0, comp: 0.6));
      expect(loudModes[LoudMode.max], (boost: 7.0, comp: 0.45));
      final lab = AudioLab()
        ..openForTest({})
        ..loudMode = LoudMode.max;
      expect(lab.loudBassDb, 3.5, reason: 'bass cap 3.5');
      expect(
        lab.nativeConfig()['inputGain'],
        closeTo(4.5, 0.05),
        reason: 'hard ceiling 8: input 4.5 + bass 3.5',
      );
    });

    test('ceilings: net 7, hard 8, guarded 6, slider cap 9', () {
      expect(AudioLab.stackedNetCeilingDb, 7.0);
      expect(AudioLab.stackedHardCeilingDb, 8.0);
      expect(AudioLab.guardedBoostCapDb, 6.0);
      expect(AudioLab.loudBassRatio, 0.55);
      expect(AudioLab.loudBassMaxDb, 3.5);
      expect(AudioLab.shelfMaxDb, 9.0);
      expect(AudioLab.tiltMaxDb, 4.5);
      expect(AudioLab.cascadeBandCapDb, 9.0);
      expect(AudioLab.cascadeMarginDb, 1.5);
      final lab = AudioLab()..openForTest({});
      lab.loudBoost = 12;
      expect(lab.loudBoost, 9, reason: 'boost slider cap 9');
      final c = lab.nativeConfig();
      expect(
        (c['inputGain'] as num) + lab.stackedPeakDb(),
        lessThanOrEqualTo(AudioLab.stackedHardCeilingDb + 0.01),
      );
    });

    test('MBC halka: Punchy ratio 1.6 threshold -6.4 knee 12', () {
      final lab = AudioLab()..openForTest({});
      final c = lab.nativeConfig();
      expect(c['ratio'], closeTo(1.6, 0.001));
      expect(c['threshold'], closeTo(-6.4, 0.001));
      expect(c['knee'], 12.0);
    });

    test('unknown loudness gain 0.71, known waisa hi', () {
      expect(normalisationGain(null), 0.71);
      expect(normalisationGain(0), 1.0);
      expect(normalisationGain(6), closeTo(0.501, 0.001));
    });

    test('migration: purana Punchy default safe par, custom untouched', () {
      final old = AudioLab()
        ..openForTest({'ldMode': 1, 'ldBoost': 6.0, 'ldComp': 0.5});
      expect(old.loudBoost, 4.5);
      expect(old.loudComp, 0.3);
      final custom = AudioLab()
        ..openForTest({'ldMode': 1, 'ldBoost': 5.0, 'ldComp': 0.5});
      expect(custom.loudBoost, 5.0, reason: 'custom slider untouched');
      final maxStored = AudioLab()
        ..openForTest({'ldMode': 3, 'ldBoost': 6.0, 'ldComp': 0.5});
      expect(maxStored.loudBoost, 6.0, reason: 'dusra mode untouched');
    });

    test('reverb wet -12dB, reflections -18dB, dry -3dB limiter par', () {
      final lab = AudioLab()..openForTest({});
      lab.reverbOn = true;
      lab.setRv('mix', 1);
      lab.setRv('wet', 1);
      final r = AudioLab.reverbNative(lab.nativeConfig());
      expect(r['reverbLevel']!, lessThanOrEqualTo(-1200));
      expect(r['reflectionsLevel']!, lessThanOrEqualTo(-1800));
      expect(r['roomLevel']!, lessThanOrEqualTo(-300));
    });

    test('spatial gentler: width 1.18, compDb extra -1, 8D depth 0.52', () {
      final lab = AudioLab()..openForTest({});
      final p = lab.spatialParams;
      expect(p.width, closeTo(1.18, 0.01));
      expect(p.compDb, closeTo(-1.78, 0.05));
      lab.spatialMode = SpatialMode.eightD;
      expect(lab.spatialParams.rotateDepth, closeTo(0.52, 0.01));
    });

    test('Windows ceiling 84.1 sirf boost>0 par, boost 0 par 100', () {
      expect(ByteDesktopAudio.volumeCeiling, 84.1);
      expect(ByteDesktopAudio.boostedVolume(1, 6), closeTo(84.1, 0.5));
      expect(
        ByteDesktopAudio.boostedVolume(1, 12),
        closeTo(84.1, 0.5),
        reason: 'boost cap 6, ceiling 84.1',
      );
      expect(ByteDesktopAudio.boostedVolume(0.25, 6), closeTo(49.9, 0.5));
      expect(ByteDesktopAudio.boostedVolume(0, 6), 0);
      // Loudness OFF (boost 0): poora reference level, upar wali
      // range mein -1.5 dB ki dead range nahi.
      expect(ByteDesktopAudio.boostedVolume(1, 0), 100);
      expect(ByteDesktopAudio.boostedVolume(0.9, 0), closeTo(90, 0.001));
      expect(
        ByteDesktopAudio.boostedVolume(1, -3),
        100,
        reason: 'negative boost clamp 0 = untouched',
      );
    });

    test('Linux mpv: aecho out 0.7, decay sum cap, alimiter 2ms, crossfeed level_out', () {
      final lab = AudioLab()..openForTest({});
      lab.reverbOn = true;
      lab.setRv('mix', 1);
      lab.setRv('wet', 1);
      lab.crossfeedOn = true;
      final g = mpvFilterGraph(lab);
      expect(g, contains(':0.7:'));
      expect(g, contains('alimiter=limit=0.71:attack=2:release=200'));
      expect(g, contains('level_out=0.85'));
      expect(g, contains('knee=12'));
    });

    test('native wiring: softCeil knee, feedback, 8D norm, iOS/web guard', () {
      final core = src(
        'packages/just_audio/android/src/main/java/com/ryanheise/just_audio/ByteFxCore.java',
      );
      expect(core, contains('0.92f'));
      expect(core, contains('0.18f * fb'));
      expect(core, contains('1f - cRoom'));
      expect(core, contains('final float norm = 1.0f'));
      final m = src('ios/Runner/ByteEQ.m');
      expect(m, contains('0.70f'));
      expect(
        m,
        contains('0.78f'.replaceAll('0.78f', '0.08f')),
      ); // asymptote 0.70+0.08
      expect(m, contains('inst = ceiling / peak'), reason: 'instant peak cap');
      expect(m, contains('boostDb > 6.0f'));
      final html = src('web/index.html');
      expect(html, contains('lim.attack.value = 0.0003'));
      expect(html, contains('spatial.room * 0.45'));
      expect(html, contains('roomFb.gain.value = 0.18'));
      expect(html, contains('Math.min(6, state.enabled'));
      expect(html, contains('Math.max(-9, Math.min(9'));
      final eq = src('lib/player/equalizer.dart');
      expect(
        eq,
        contains('headroom'),
        reason: 'Android classic headroom compensation',
      );
      expect(eq, contains('clamp(-9.0, 9.0)'));
    });
  });

  group('overlap sum normalization', () {
    test('crossfade/automix/mixstyle sum <= 1 har t par', () {
      for (var i = 0; i <= 20; i++) {
        final t = i / 20;
        final (o, n) = CrossfadePlan.volumes(t);
        expect(o + n, lessThanOrEqualTo(1.0001), reason: 'crossfade t=$t');
        for (final s in MixStyle.values) {
          final (mo, mi) = MixStyleMath.volumes(s, t);
          expect(mo + mi, lessThanOrEqualTo(1.0001), reason: '$s t=$t');
        }
        const plan = TransitionPlan(
          startAtMs: 0,
          incomingFromMs: 0,
          fadeMs: 4000,
          kind: 'smart',
        );
        final (po, pi) = plan.volumes(t);
        expect(po + pi, lessThanOrEqualTo(1.0001), reason: 'automix t=$t');
      }
      expect(CrossfadePlan.volumes(0), (1.0, 0.0));
      final (om, im) = CrossfadePlan.volumes(0.5);
      expect(om, closeTo(0.5, 0.01));
      expect(im, closeTo(0.5, 0.01));
    });
  });

  group('stutter wiring', () {
    test('downgrade load reset + skip invalidate + clear Web avoid', () {
      final h = src('lib/player/byte_handler.dart');
      expect(h, contains('downgrade recovery ko bhi fresh load window'));
      expect(h, contains("_failedClients.remove('Web')"));
      expect(h, contains('if (!isDowngradeTry)'));
      expect(h, contains('transition par load bookkeeping reset'));
      expect(
        h,
        contains('_loadStartedMs = DateTime.now().millisecondsSinceEpoch;'),
      );
    });

    test('stall timeout 20s > after-rebuffer 12s, buffered advancing par reload nahi', () {
      final h = src('lib/player/byte_handler.dart');
      expect(h, contains('stallTimeout = const Duration(seconds: 20)'));
      expect(
        h,
        contains(
          'bufferForPlaybackAfterRebufferDuration: Duration(seconds: 12)',
        ),
      );
      expect(h, contains('bufferedAdvancing'));
      expect(
        h,
        contains('Duration(milliseconds: 500)'),
        reason: 'episode >=500ms',
      );
    });

    test('chunked 206-only: 200 refusal, probe abort not drain', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final sub = server.listen((req) async {
        req.response.statusCode = 200;
        req.response.add(List<int>.filled(100000, 7));
        await req.response.close();
      });
      addTearDown(() async {
        await sub.cancel();
        await server.close(force: true);
      });
      final url = Uri.parse('http://127.0.0.1:${server.port}/s_160.mp4');
      final len = await HttpOverrides.runWithHttpOverrides(
        () => probeContentLength(url),
        _RealHttpOverrides(),
      );
      expect(len, isNull, reason: '200 probe = plain fallback, drain nahi');
      final chunked = ChunkedHttpSource(url, length: 100000, mime: 'audio/mp4');
      await expectLater(
        HttpOverrides.runWithHttpOverrides(
          () => chunked.pieces(0, 100000).toList(),
          _RealHttpOverrides(),
        ),
        throwsA(isA<StreamRefused>()),
        reason: 'piece 200 = refusal, sirf 206 accepted',
      );
      final cs = src('lib/player/chunked_source.dart');
      expect(cs, contains('res.statusCode != 206'));
      expect(cs, contains('Duration(seconds: 7)'), reason: 'idle timeout 7s');
      expect(
        cs,
        contains('buffered > chunk'),
        reason: 'next piece prefetch gate',
      );
    });

    test('automix gate + background cap + proxy backpressure wiring', () {
      final h = src('lib/player/byte_handler.dart');
      expect(h, contains('_bufferAheadMs < 45000'));
      expect(
        h,
        contains('bufferedToEnd'),
        reason: 'buffer gate + poora-buffer exception',
      );
      expect(h, contains('_earnCooldownUntil'));
      expect(h, contains('_rampGain'), reason: 'kickLoudness 300ms ramp');
      expect(h, contains('max(0, startAt.inMilliseconds - 250)'));
      final main = src('lib/main.dart');
      // 4.0.4: background cap ek jagah backgroundFetchCap mein.
      expect(main, contains('backgroundFetchCap('));
      expect(main, contains('bufferAheadMs: handler.bufferAheadMs'));
      final proxy = src('packages/just_audio/lib/just_audio.dart');
      expect(proxy, contains('await request.response.addStream(stream)'));
      expect(proxy, contains('request.response.bufferOutput = false'));
      expect(proxy, contains('socket.destroy()'));
      final desk = src(
        'packages/byte_desktop_audio/lib/byte_desktop_audio.dart',
      );
      expect(desk, contains("'cache-pause': 'yes'"));
      expect(desk, contains("'cache-pause-wait': '5'"));
    });
  });

  group('animation Auris feel', () {
    test('spring curve recalibrated: gentle t=0.5 ~0.75', () {
      expect(ByteMotion.gentle.zeta, 0.92);
      expect(ByteMotion.gentle.omega, 5.0);
      expect(ByteMotion.snappy.zeta, 0.78);
      expect(ByteMotion.snappy.omega, 5.9);
      expect(ByteMotion.bouncy.zeta, 0.55);
      expect(ByteMotion.bouncy.omega, 7.0);
      // zeta .92 / omega 5 ka asal step response t=0.5 par ~0.75 hai
      // (pehle omega 9 par 0.97 — bahut tez, Auris jaisa bhaari nahi).
      expect(ByteMotion.gentle.transform(0.5), closeTo(0.75, 0.02));
      expect(ByteMotion.staggerCap, 8);
    });

    test('hero present: FullBleedCover np-art + flightShuttle radius lerp', () {
      final np = src('lib/ui/now_playing.dart');
      expect(np, contains("tag: 'np-art'"));
      expect(np, contains('flightShuttleBuilder'));
      expect(np, contains('createRectTween: ByteMotion.heroRect'));
      expect(np, contains('ByteMotion.titleSwitch'));
      expect(np, contains('SegmentedPill('), reason: '_Segments spring lens');
    });

    testWidgets(
      'np-art Hero exactly ek: track change + mode switch mid-transition',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.reset);
        sv.settings
          ..fullScreenCover = true
          ..reduceMotion = false
          ..lyricsAutoFullScreen = false;
        const a = Item(
          kind: ItemKind.song,
          id: 'heroA000001',
          title: 'Pehla Gaana',
          artists: [ArtistRef('A')],
          durationSec: 200,
        );
        const b = Item(
          kind: ItemKind.song,
          id: 'heroB000002',
          title: 'Dusra Gaana',
          artists: [ArtistRef('B')],
          durationSec: 210,
        );
        int heroes() => find
            .byWidgetPredicate((w) => w is Hero && w.tag == 'np-art')
            .evaluate()
            .length;

        sv.player.current.value = a;
        await tester.pumpWidget(const MaterialApp(home: NowPlayingScreen()));
        await tester.pump(const Duration(milliseconds: 50));
        expect(heroes(), 1, reason: 'bleed song');

        // Track change: art switch (460ms) ke beech mein bhi ek hi Hero
        // (FullBleedCover ka Hero switcher ke bahar hai).
        sv.player.current.value = b;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        expect(heroes(), 1, reason: 'track change mid-transition (bleed)');
        await tester.pump(const Duration(milliseconds: 500));
        expect(heroes(), 1, reason: 'track change ke baad (bleed)');

        // Mode switches: content switch (300ms) ke beech mein bhi ek
        // hi Hero (outgoing ka gate se usi frame hat jata hai).
        for (final (tip, why) in [
          ('Lyrics', 'bleed song -> lyrics'),
          ('Queue', 'lyrics -> queue'),
          ('Queue', 'queue -> bleed song'),
        ]) {
          await tester.tap(find.byTooltip(tip));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
          expect(heroes(), 1, reason: '$why mid-transition');
          await tester.pump(const Duration(milliseconds: 400));
          expect(heroes(), 1, reason: '$why ke baad');
        }

        // Non-bleed (_SongArt <-> _ModeHeader) bhi waisa hi.
        sv.settings.fullScreenCover = false;
        await tester.pumpWidget(
          const MaterialApp(
            home: NowPlayingScreen(key: ValueKey('np-nonbleed')),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(heroes(), 1, reason: 'non-bleed song');
        sv.player.current.value = a;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        expect(heroes(), 1, reason: 'track change mid-transition (non-bleed)');
        await tester.pump(const Duration(milliseconds: 500));
        for (final (tip, why) in [
          ('Lyrics', 'non-bleed song -> lyrics'),
          ('Queue', 'lyrics -> queue (non-bleed)'),
          ('Queue', 'queue -> non-bleed song'),
        ]) {
          await tester.tap(find.byTooltip(tip));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
          expect(heroes(), 1, reason: '$why mid-transition');
          await tester.pump(const Duration(milliseconds: 400));
          expect(heroes(), 1, reason: '$why ke baad');
        }

        sv.player.current.value = null;
        sv.settings.fullScreenCover = true;
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 2));
      },
    );

    test('drag follow present: player + mini', () {
      final np = src('lib/ui/now_playing.dart');
      expect(np, contains('_dragY'));
      expect(np, contains('_onDragUpdate'));
      expect(np, contains('BorderRadius.circular(28 * k)'));
      final shell = src('lib/ui/shell.dart');
      expect(shell, contains('onHorizontalDragUpdate'));
      expect(shell, contains('_springBack'));
      expect(shell, contains('_visited'), reason: 'lazy tab build');
      expect(shell, contains('AnimatedSize'), reason: 'mini appear');
      final motion = src('lib/ui/motion.dart');
      expect(motion, contains('0.09 * (1 - spring)'), reason: 'page slide');
      expect(motion, contains('0.20 * (1 - spring)'), reason: 'player slide');
      expect(motion, contains('distance > 18'), reason: 'PressScale cancel');
    });
  });
}

class _RealHttpOverrides extends HttpOverrides {}
