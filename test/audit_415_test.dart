// © 2026 Apurba Laskar
// 4.0.4 DEV fix (TEST verdict: Mix FAIL) + Apu add (laptop lyrics):
// 1) Automix ON par asal overlap — planFor ka plan _automixTick se
//    _startTransition tak (Smart beat/tempo/bass-swap, warna MixStyle
//    crossfade), buffer-healthy gate ke saath ruk-ruk guard.
// 2) Player 3-dots + output sheet mein Mix toggle (Off/Smart/Simple +
//    style + length), gaana bajte hue change, agle blend par asar.
//    Web single element hai — waha chips band + sach note, dummy nahi.
// 3) Output sheet stats mein asal Atmos par "Dolby Atmos" prefix.
// 4) Laptop/wide par lyrics tap karte hi immersive full-screen lyrics
//    (koi white bar nahi), Esc/tap se wapas, minimal controls.
import 'dart:io';

import 'package:byte/audiolab/audio_lab.dart' show MixStyle;
import 'package:byte/core/platform_caps.dart' show debugPretendWeb;
import 'package:byte/core/streams.dart' show AudioStream;
import 'package:byte/player/crossfade.dart' show automixBufferHealthy;
import 'package:byte/services.dart';
import 'package:byte/ui/lyrics_view.dart' show lyricsBaseFontSize;
import 'package:byte/ui/now_playing.dart' show lyricsTapImmersive;
import 'package:byte/ui/player_parts.dart' show MixControls, showOutputSheet;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

String src(String p) => File(p).readAsStringSync().replaceAll('\r\n', '\n');

void main() {
  group('Mix wiring (plan caller asal hai, dummy nahi)', () {
    test('_automixTick planFor ko _startTransition tak le jata hai', () {
      final h = src('lib/player/byte_handler.dart');
      final tick = h.substring(h.indexOf('void _automixTick'));
      final body = tick.substring(0, tick.indexOf('int tailFadeMs'));
      expect(body, contains('final plan = planFor(cur, next, ms);'));
      expect(body, contains('_startTransition(eff, eff.fadeMs)'));
      expect(body, contains('automixBufferHealthy('), reason: 'ruk-ruk buffer gate');
      expect(body, contains('plan.startingLate(pos, endAt)'), reason: 'seek ke baad chhota blend');
      expect(body, contains('keepTogether(cur, next)'), reason: 'gapless album par overlap nahi');
      // purana no-overlap behaviour gaya
      expect(h, isNot(contains('Automix no longer overlaps')));
      expect(h, isNot(contains('never overlaps')));
    });

    test('buffer gate: outro buffer mein ho tabhi overlap, warna fallback', () {
      // streamed, outro (20 s) buffer mein hai -> overlap chalega
      expect(automixBufferHealthy(streaming: true, bufferedMs: 19500, endMs: 20000), isTrue);
      expect(automixBufferHealthy(streaming: true, bufferedMs: 20000, endMs: 20000), isTrue);
      // buffer peeche hai -> overlap skip, gaana atke nahi
      expect(automixBufferHealthy(streaming: true, bufferedMs: 12000, endMs: 20000), isFalse);
      // local/downloaded: competition hi nahi
      expect(automixBufferHealthy(streaming: false, bufferedMs: 0, endMs: 20000), isTrue);
    });

    test('Mix UI dono jagah hai: output sheet + 3-dots, sach text ke saath', () {
      final pp = src('lib/ui/player_parts.dart');
      expect(pp, contains('const MixControls(),'), reason: 'output sheet');
      expect(pp, contains('const _PlayerMix(),'), reason: 'player 3-dots');
      expect(pp, contains('Web par ek hi audio element hai'), reason: 'web sach note');
      expect(pp, contains('Buffer kam ho toh overlap skip'));
      final sp = src('lib/ui/screens/settings_pages.dart');
      expect(sp, isNot(contains('a short pause before the next song')));
      expect(sp, contains('overlap-blend'));
    });

    test('Atmos prefix: output sheet stats ko atmos param milta hai', () {
      final pp = src('lib/ui/player_parts.dart');
      expect(pp, contains('atmos: stream.atmos,'));
    });
  });

  group('Mix toggle widget (gaana bajte hue change)', () {
    setUp(() async {
      Services.i = await makeServices();
      Services.i.lab.openForTest();
      Services.i.settings.automix = true;
      Services.i.settings.automixSmart = true;
      Services.i.settings.crossfadeSeconds = 0;
    });
    tearDown(() => debugPretendWeb = false);

    Future<void> pumpMix(WidgetTester t) async {
      await t.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: MixControls())),
        ),
      );
      await t.pump();
    }

    testWidgets('Off/Smart/Simple + style + length asal settings badalte hain', (t) async {
      await pumpMix(t);
      expect(find.byKey(const ValueKey('mix-controls')), findsOneWidget);
      expect(find.byKey(const ValueKey('mix-length')), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('mix-mode-simple')));
      await t.pump();
      expect(Services.i.settings.automix, isTrue);
      expect(Services.i.settings.automixSmart, isFalse, reason: 'Simple turant set');

      await t.tap(find.byKey(const ValueKey('mix-style-tapeStop')));
      await t.pump();
      expect(Services.i.lab.mixStyle, MixStyle.tapeStop, reason: 'style agle blend ke liye set');

      await t.tap(find.byKey(const ValueKey('mix-mode-off')));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pump(); // settings notify Hive write ke baad
      expect(Services.i.settings.automix, isFalse);
      expect(Services.i.settings.crossfadeSeconds, 0, reason: 'Mix Off = koi overlap nahi');
      expect(find.byKey(const ValueKey('mix-length')), findsNothing);

      await t.tap(find.byKey(const ValueKey('mix-mode-smart')));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pump();
      expect(Services.i.settings.automix, isTrue);
      expect(Services.i.settings.automixSmart, isTrue);
    });

    testWidgets('web par chips band + sach note (dummy toggle nahi)', (t) async {
      debugPretendWeb = true;
      await pumpMix(t);
      expect(find.byKey(const ValueKey('mix-web-note')), findsOneWidget);
      expect(find.textContaining('ek hi audio element'), findsOneWidget);
      final chip = t.widget<ChoiceChip>(find.byKey(const ValueKey('mix-mode-smart')));
      expect(chip.onSelected, isNull, reason: 'web par overlap hota hi nahi, chip band');
      expect(find.byKey(const ValueKey('mix-length')), findsNothing);
    });

    testWidgets('output sheet: Mix section + asal Atmos stats prefix', (t) async {
      t.view.physicalSize = const Size(390 * 2, 3000 * 2);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      Services.i.player.currentStream.value = AudioStream(
        itag: 0,
        url: 'https://example.com/a.m4a',
        mime: 'audio/mp4; codecs="ec-3-joc"',
        bitrate: 768000,
        sampleRate: 48000,
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
        client: 'Addon',
      );
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) => Scaffold(
              body: Center(
                child: TextButton(onPressed: () => showOutputSheet(c), child: const Text('open')),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('open'));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(find.byKey(const ValueKey('mix-controls')), findsOneWidget, reason: 'output sheet mein Mix');
      final stats = t.widget<Text>(find.byKey(const ValueKey('output-stats')));
      expect(stats.data, startsWith('Dolby Atmos'), reason: 'asal Atmos par prefix');
      expect(stats.data, contains('768 kbps'));
      Navigator.of(t.element(find.text('Audio output'))).pop();
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      Services.i.player.currentStream.value = null;
    });
  });

  group('laptop lyrics tap full-screen', () {
    test('tap immersive sirf desktop/wide par, phone narrow par purana behaviour', () {
      expect(lyricsTapImmersive(desktop: true, wide: false), isTrue, reason: 'laptop narrow window bhi');
      expect(lyricsTapImmersive(desktop: true, wide: true), isTrue);
      expect(lyricsTapImmersive(desktop: false, wide: true), isTrue, reason: 'tablet / web desktop');
      expect(lyricsTapImmersive(desktop: false, wide: false), isFalse, reason: 'phone regression nahi');
    });

    test('immersive mein bade lyrics, size setting respect', () {
      expect(lyricsBaseFontSize(1280, 1, immersive: true), 44);
      expect(lyricsBaseFontSize(1280, 1, immersive: false), 36);
      expect(lyricsBaseFontSize(1280, 2, immersive: true), closeTo(44 * 1.18, 0.01));
      expect(lyricsBaseFontSize(390, 1, immersive: true), 33, reason: 'phone size waisa hi');
    });

    test('wiring: tap enter, Esc/tap exit, minimal controls, kala window background', () {
      final np = src('lib/ui/now_playing.dart');
      expect(np, contains('_enterTapFull()'));
      expect(np, contains('_toggleTapFull'));
      expect(np, contains("ValueKey('lyrics-full-controls')"));
      expect(np, contains("ValueKey('lyrics-exit-full')"));
      expect(np, contains('AppFullscreen.enter()'));
      final main = src('lib/main.dart');
      expect(main, contains('windowManager.setBackgroundColor(Colors.black)'), reason: 'white bar/flash nahi');
      expect(main, contains('windowManager.setFullScreen(on)'));
    });
  });
}
