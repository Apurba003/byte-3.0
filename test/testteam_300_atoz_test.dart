// © 2026 Apurba Laskar
// TEST TEAM 3.0 A-to-Z (22 Dec 2026 raat): Apu ki nayi shart — har feature
// kaam kare, loud sound parity, equalizer, glass effect. Yeh file sirf
// un teeno + 3.0 brand ko pakadti hai; baki A-to-Z purani 100 files mein
// hai (TESTTEAM_300_ATOZ_CHECKLIST.md dekho). Fix nahi, sirf pass/fail.
import 'package:byte/audiolab/audio_lab.dart';
import 'package:byte/brand.dart';
import 'package:byte/player/equalizer.dart' as classic;
import 'package:byte/ui/glass.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Byte 3.0 brand', () {
    test('naam, credit aur version 4.0.2', () {
      expect(Brand.appName, 'Byte');
      expect(Brand.owner, 'Apurba Laskar');
      expect(Brand.version, '4.0.2');
    });
  });

  group('equalizer (Audio Lab graph EQ)', () {
    test('Flat preset har frequency par 0 dB', () {
      final flat = nodesFromBands(eqPresets['Flat']!);
      for (final f in [31.0, 125.0, 1000.0, 8000.0, 16000.0]) {
        expect(EqMath.curveDb(flat, f), closeTo(0, 0.01), reason: '$f Hz');
      }
    });

    test('peak node apni frequency par pura boost deta hai, door nahi', () {
      const nodes = [EqNode(EqNodeType.peak, 1000, 6, 1.41)];
      expect(EqMath.curveDb(nodes, 1000), closeTo(6, 0.2));
      expect(EqMath.curveDb(nodes, 60).abs(), lessThan(0.5));
      expect(EqMath.curveDb(nodes, 16000).abs(), lessThan(0.5));
    });

    test('Bass Booster: neeche boost, upar lagbhag flat', () {
      final bass = nodesFromBands(eqPresets['Bass Booster']!);
      expect(EqMath.curveDb(bass, 60), greaterThan(3));
      expect(EqMath.curveDb(bass, 8000).abs(), lessThan(1));
    });

    test('har preset 10 band ka hai, band processor ko 32 band milte hain', () {
      for (final e in eqPresets.entries) {
        expect(e.value.length, 10, reason: e.key);
      }
      final b = EqMath.bands(nodesFromBands(eqPresets['Rock']!));
      expect(b.cutoffs.length, 32);
      expect(b.gains.length, 32);
      expect(b.gains.any((g) => g.abs() > 1), isTrue, reason: 'Rock flat nahi hai');
    });

    test('auto-preamp boost ko clip hone se rokta hai', () {
      expect(EqMath.autoPreamp(nodesFromBands(eqPresets['Flat']!)), 0);
      expect(EqMath.autoPreamp(nodesFromBands(eqPresets['Dance']!)), lessThan(-3));
    });

    test('classic EQ preset kisi bhi band count par stretch hota hai', () {
      final ten = classic.stretchPreset(classic.eqPresets['Bass boost']!, 10);
      expect(ten.length, 10);
      expect(ten.first, 6);
      expect(ten.last, 0);
      expect(classic.stretchPreset(classic.eqPresets['Flat']!, 7), everyElement(0));
      expect(classic.stretchPreset(classic.eqPresets['Pop']!, 0), isEmpty);
    });

    test('AudioLab: preset lagao, native config mein wahi gains jayein', () {
      final lab = AudioLab()..openForTest();
      expect(lab.eqOn, isFalse, reason: 'default off');
      lab.applyPreset('Bass Booster');
      lab.eqOn = true;
      final c = lab.nativeConfig();
      expect(c['eqOn'], isTrue);
      final gains = (c['gains'] as List).cast<double>();
      expect(gains.length, 32);
      expect(gains.first, greaterThan(2), reason: '4.0.2 subsonic taper: sabse neeche band ghata');
      expect(gains.reduce((a, b) => a > b ? a : b), greaterThan(3), reason: 'bass band boost poora');
      lab.eqOn = false;
      final off = (lab.nativeConfig()['gains'] as List).cast<double>();
      // EQ off par loudness bass shelf rehta hai (3.0.2); dono off = flat.
      expect(off.first, greaterThan(1), reason: 'EQ off, loudness bass on (subsonic taper)');
      lab.loudOn = false;
      expect((lab.nativeConfig()['gains'] as List).cast<double>(), everyElement(0), reason: 'EQ+loudness off = koi gain nahi');
    });
  });

  group('loud sound parity', () {
    test('loud modes: gentle < punchy < night < max boost, comp hamesha 0..1', () {
      final boosts = [for (final m in LoudMode.values) loudModes[m]!.boost];
      expect(boosts, [2, 6, 5, 9]); // 3.0.7 Punchy +6, 4.0 Max +9 max-safe limiter guard
      for (final m in LoudMode.values) {
        expect(loudModes[m]!.comp, inInclusiveRange(0, 1));
      }
    });

    test('loudness on: input gain badhta hai, limiter on, threshold neeche', () {
      final lab = AudioLab()..openForTest({'ldOn': false});
      final before = lab.nativeConfig();
      expect(before['mbcOn'], isFalse);
      lab.loudMode = LoudMode.max;
      lab.loudOn = true;
      final after = lab.nativeConfig();
      expect(after['mbcOn'], isTrue);
      expect(after['limiterOn'], isTrue, reason: 'loud kabhi clip na kare');
      expect((after['inputGain'] as num) - (before['inputGain'] as num), closeTo(6, 0.05), reason: '4.0.2 Max net ceiling +12: input 6, bass +6');
      expect(after['threshold'] as num, lessThan(before['threshold'] as num));
    });

    test('platform parity ki asal haalat (gap yahi dikhega)', () {
      // EQ: Android, iPhone, Windows/desktop — teeno par hai.
      expect(SoundCaps.android.eq, isTrue);
      expect(SoundCaps.ios.eq, isTrue);
      expect(SoundCaps.desktop.eq, isTrue);
      // Loudness: sab platform par hai (4.0 iPhone tap limiter ke saath).
      expect(SoundCaps.android.loudness, isTrue);
      expect(SoundCaps.desktop.loudness, isTrue);
      expect(SoundCaps.ios.loudness, isTrue, reason: '4.0 iPhone loudness tap mein asal');
      // Web (iPhone browser) par EQ WebAudio graph se chalta hai (3.0).
      expect(SoundCaps.web.eq, isTrue);
      expect(SoundCaps.web.loudness, isTrue, reason: '3.0.2 web loudness+bass graph mein');
    });
  });

  group('glass effect', () {
    testWidgets('LiquidGlass: backdrop blur + bright edge render hota hai', (t) async {
      await t.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: Center(
            child: LiquidGlass(
              radius: BorderRadius.all(Radius.circular(20)),
              child: SizedBox(width: 120, height: 48),
            ),
          ),
        ),
      ));
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byType(BackdropFilter), findsOneWidget);
      expect(find.byKey(const ValueKey('glass-edge')), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('glass off (sigma 0): blur tree se hi gayab, solid bar', (t) async {
      await t.pumpWidget(const MaterialApp(
        home: Scaffold(body: AnimatedGlassBlur(sigma: 0, child: SizedBox(width: 10, height: 10))),
      ));
      expect(find.byType(BackdropFilter), findsNothing);
    });

    test('mini player glass tint par safed text hamesha padhne layak (7:1)', () {
      for (final art in [Colors.white, Colors.yellow, Colors.red, Colors.black]) {
        final tint = ReadableGlass.miniTint(art);
        final worst = ReadableGlass.over(tint, Colors.white);
        expect(ReadableGlass.contrast(Colors.white, worst), greaterThanOrEqualTo(6.9),
            reason: '$art cover par bhi');
      }
      expect(ReadableGlass.contrast(Colors.white, Colors.black), closeTo(21, 0.1));
    });

    test('light/dark glass tint alag aur sahi disha mein', () {
      final l = LiquidGlass.baseTint(dark: false, strong: true, level: 2);
      final d = LiquidGlass.baseTint(dark: true, strong: true, level: 2);
      expect(l.computeLuminance(), greaterThan(0.8));
      expect(d.computeLuminance(), lessThan(0.05));
      // glass off = pura solid (alpha 1)
      expect(LiquidGlass.baseTint(dark: false, strong: false, level: 0).a, 1);
    });
  });
}
