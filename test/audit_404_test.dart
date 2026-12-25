import 'dart:convert';
import 'dart:io';

import 'package:byte/audiolab/audio_lab.dart';
import 'package:byte/ui/cards/card_capture.dart';
import 'package:byte/ui/motion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// 4.0 test-team fail/risk round: spatial dummy-feel (web slider), 8D
// strength 0 par rotation, party spatial default, stacked gain clipping
// risk, profile stale label, card artwork wait, reduce-animation gaps,
// direct dialogs par spring pop, aur 'Gaana' shabd (v131).
void main() {
  test('1. audio lab screen par Gaana shabd nahi, Song chauda hai', () {
    final s = File('lib/ui/screens/audio_lab_screen.dart').readAsStringSync();
    expect(s, isNot(contains('Gaana chauda')));
    expect(s, contains('Song chauda'));
  });

  test('2. web spatial: slider ghumana explicit-on, graph route; mode tap strength reset nahi', () {
    final lab = AudioLab()..openForTest({});
    lab.loudOn = false;
    // Default Wide UI ON dikhta hai par graph route nahi (lock-screen plain).
    expect(lab.spatialMode, SpatialMode.wide);
    expect(WebSoundBackend.spatialFor(lab), isNull);
    // Slider akela ghumaya = user ka explicit action, ab graph route ho.
    lab.spatialStrength = 0.7;
    expect(lab.spatialExplicit, isTrue);
    expect(WebSoundBackend.spatialFor(lab), isNotNull);
    expect(WebSoundBackend.spatialFor(lab)!.width, greaterThan(1.4));
    expect(WebSoundBackend.ownsGraph(lab), isTrue);
    // Mode tap par user ki strength reset na ho.
    lab.spatialMode = SpatialMode.concert;
    expect(lab.spatialStrength, 0.7);
    lab.spatialMode = SpatialMode.threeD;
    expect(lab.spatialStrength, 0.7);
    // Slider kabhi na chhua ho toh mode ka apna default strength mile.
    final fresh = AudioLab()..openForTest({});
    fresh.spatialMode = SpatialMode.concert;
    expect(fresh.spatialStrength, spatialModeStrength[SpatialMode.concert]);
    fresh.spatialMode = SpatialMode.threeD;
    expect(fresh.spatialStrength, spatialModeStrength[SpatialMode.threeD]);
  });

  test('3. 8D strength 0 par rotation bilkul band', () {
    final lab = AudioLab()..openForTest({});
    lab.spatialMode = SpatialMode.eightD;
    lab.spatialStrength = 0;
    expect(lab.spatialParams.rotateHz, 0);
    expect(lab.spatialParams.rotateDepth, 0);
    expect(lab.spatialParams.width, 1.0);
    lab.spatialStrength = 0.8;
    expect(lab.spatialParams.rotateHz, greaterThan(0));
    expect(lab.spatialParams.rotateDepth, greaterThan(0));
  });

  test('5. party: host ne spatial kabhi chhua nahi toh guest ka Off na badle', () {
    final host = AudioLab()..openForTest({}); // spMode key hi nahi
    final guest = AudioLab()..openForTest({});
    guest.spatialMode = SpatialMode.off;
    guest.borrow(host.partySound());
    expect(guest.spatialMode, SpatialMode.off);
    guest.restoreOwn();
    expect(guest.spatialMode, SpatialMode.off);
    // Host ne khud chuna ho toh guest ko wahi mile.
    host.spatialMode = SpatialMode.concert;
    host.spatialStrength = 0.9;
    guest.borrow(host.partySound());
    expect(guest.spatialMode, SpatialMode.concert);
    expect(guest.spatialStrength, 0.9);
    guest.restoreOwn();
    // iOS skipped list: host untouched = spatial skipped nahi ginna.
    final untouched = AudioLab()..openForTest({});
    expect(SoundCaps.ios.skippedIn(untouched.partySound()), isNot(contains('spatial audio')));
  });

  test('6. stacked gain guard: band cap + net peak ceiling, loudness normal waisi', () {
    final lab = AudioLab()..openForTest({});
    // Normal Punchy loudness: input gain wahi +6 (awaaz kam nahi hui).
    expect(lab.nativeConfig()['inputGain'], 6);
    // Sab kuch ek saath max: EQ manual preamp, AutoEQ, tilt, bass shelf,
    // treble shelf, loudness max boost+bass.
    lab.eqOn = true;
    lab.autoPreamp = false;
    lab.preamp = 6;
    lab.nodes = nodesFromBands([15, 15, 15, 0, 0, 0, 0, 0, 15, 15]);
    lab.autoEqName = autoEqPresets.keys.first;
    lab.tiltDb = 6;
    lab.bassShelfDb = 12;
    lab.trebleShelfDb = 12;
    lab.loudOn = true;
    lab.loudBoost = 12;
    lab.loudBassManualDb = 6;
    final c = lab.nativeConfig();
    final gains = (c['gains'] as List).cast<num>();
    for (final g in gains) {
      expect(g, lessThanOrEqualTo(AudioLab.stackedBandCapDb));
      expect(g, greaterThanOrEqualTo(-AudioLab.stackedBandCapDb));
    }
    // Net peak (band cap ke baad bhi) ceiling se upar na jaye:
    // inputGain + capped peak <= max(10.5, boost+bass) = 18 yaha,
    // par asal guard input ko pehle wale hisaab se kaafi neeche laye.
    final input = (c['inputGain'] as num).toDouble();
    expect(input + AudioLab.stackedBandCapDb, lessThanOrEqualTo(18.01));
    expect(input, lessThan(0), reason: 'stacked max par auto-preamp strong ho');
    expect(c['limiterOn'], isTrue);
    // Web/iOS band gains bhi cap mein.
    for (final g in WebSoundBackend.gainsFor(lab)) {
      expect(g.abs(), lessThanOrEqualTo(AudioLab.stackedBandCapDb));
    }
    for (final g in IosSoundBackend.gainsFor(lab)) {
      expect(g.abs(), lessThanOrEqualTo(AudioLab.stackedBandCapDb));
    }
    // Loudness off + manual EQ boost akela bhi net ceiling mein rahe.
    final manual = AudioLab()..openForTest({});
    manual.loudOn = false;
    manual.eqOn = true;
    manual.autoPreamp = false;
    manual.preamp = 6;
    manual.nodes = nodesFromBands([15, 15, 15, 0, 0, 0, 0, 0, 0, 0]);
    final mc = manual.nativeConfig();
    expect((mc['inputGain'] as num) + manual.stackedPeakDb(), lessThanOrEqualTo(AudioLab.stackedNetCeilingDb + 0.01));
  });

  test('7. profile stale label: setting badle toh Modified, reload par saaf', () {
    final lab = AudioLab()..openForTest({});
    lab.tiltDb = 2;
    lab.saveProfile('Mera');
    expect(lab.activeProfile, 'Mera');
    expect(lab.activeProfileModified, isFalse);
    lab.tiltDb = -3;
    expect(lab.activeProfileModified, isTrue);
    expect(lab.loadProfile('Mera'), isTrue);
    expect(lab.tiltDb, 2);
    expect(lab.activeProfileModified, isFalse);
    // UI sach dikhaye.
    final s = File('lib/ui/screens/audio_lab_screen.dart').readAsStringSync();
    expect(s, contains('Modified'));
    expect(s, contains('activeProfileModified'));
  });

  test('4. reduce gaps: 7 files ke Animated* ByteMotion.dur se, dialogs spring pop se', () {
    const files = [
      'lib/ui/screens/onboarding_screen.dart',
      'lib/ui/lyrics_view.dart',
      'lib/ui/screens/home_screen.dart',
      'lib/ui/screens/search_screen.dart',
      'lib/ui/screens/dj_screen.dart',
      'lib/ui/page.dart',
      'lib/ui/player_parts.dart',
    ];
    for (final f in files) {
      final s = File(f).readAsStringSync();
      expect(s, contains('motion.dart'), reason: '$f motion import kare');
      expect(s, contains('ByteMotion.dur(context'), reason: '$f reduce par instant ho');
    }
    // Hard-coded Animated durations in files mein na bachein
    // (lyrics loading controller 1100 alag hai, woh reduce setting dekhta hai).
    for (final f in files) {
      final s = File(f).readAsStringSync();
      for (final ms in [200, 220, 250, 300, 350, 380, 400, 450, 550]) {
        expect(s, isNot(contains('duration: const Duration(milliseconds: $ms)')), reason: '$f mein $ms hard-coded');
        expect(s, isNot(contains('duration: d <= 4 ? const Duration(milliseconds: $ms)')), reason: '$f lyrics $ms');
      }
    }
    // Direct showDialog sirf motion helper ke andar; baaki sab showByteDialog.
    var byteDialogs = 0;
    for (final e in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!e.path.endsWith('.dart')) continue;
      final s = e.readAsStringSync();
      byteDialogs += 'showByteDialog<'.allMatches(s).length;
      if (e.path.replaceAll('\\', '/').endsWith('lib/ui/motion.dart')) continue; // Windows path separator
      expect(s, isNot(contains('showDialog<')), reason: '${e.path} direct showDialog na kare');
    }
    expect(byteDialogs, greaterThanOrEqualTo(13)); // 12 + glass confirm
    final motion = File('lib/ui/motion.dart').readAsStringSync();
    expect(motion, contains('showByteDialog'));
    expect(motion, contains('DialogEntrance(child: builder(ctx))'));
  });

  testWidgets('4b. showByteDialog spring pop de, reduce par instant', (tester) async {
    Future<void> pump(bool reduce) async {
      await tester.pumpWidget(
        MaterialApp(
          // Asal app mein bhi reduce Navigator ke upar fold hota hai (app.dart).
          builder: (context, child) => MediaQuery(data: MediaQueryData(disableAnimations: reduce), child: child!),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showByteDialog<void>(context: context, builder: (_) => const AlertDialog(content: Text('Namaste'))),
                child: const Text('Kholo'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Kholo'));
      await tester.pump();
    }

    await pump(false);
    expect(find.byType(DialogEntrance), findsOneWidget);
    expect(find.text('Namaste'), findsOneWidget);
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    await pump(true);
    // Reduce: entrance instant, koi TweenAnimationBuilder layer nahi.
    expect(find.text('Namaste'), findsOneWidget);
    expect(find.descendant(of: find.byType(DialogEntrance), matching: find.byType(TweenAnimationBuilder<double>)), findsNothing);
  });

  testWidgets('8. card capture artwork load hone tak ruke, timeout par atke nahi', (tester) async {
    final key = GlobalKey();
    final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8Xw8AAwMCAO+ip1sAAAAASUVORK5CYII=');
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(key: key, child: Image.memory(png, width: 40, height: 40)),
      ),
    );
    await tester.runAsync(() async {
      final sw = Stopwatch()..start();
      await waitForCardArtwork(key, timeout: const Duration(seconds: 3));
      expect(sw.elapsed, lessThan(const Duration(seconds: 3)));
    });
    // Artwork kabhi na aaye (galat URL) toh timeout par wapas, hang nahi.
    final key2 = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          key: key2,
          child: Image.network(
            'https://example.invalid/art.png',
            width: 40,
            height: 40,
            errorBuilder: (_, _, _) => const SizedBox(width: 40, height: 40),
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      final sw = Stopwatch()..start();
      await waitForCardArtwork(key2, timeout: const Duration(milliseconds: 400));
      expect(sw.elapsed, lessThan(const Duration(seconds: 3)));
    });
    // Sheet 60ms wali andhi wait na kare, asal artwork wait kare.
    final sheet = File('lib/ui/cards/card_sheet.dart').readAsStringSync();
    expect(sheet, contains('waitForCardArtwork'));
    expect(sheet, isNot(contains('milliseconds: 60')));
  });
}
