// © 2026 Apurba Laskar
// 3.0.2 (Apu: loudness ke saath bass bhi lagatar badhe): the loudness
// boost carries a proportional low-shelf bass (75% of the boost, capped
// +6 dB at 100 Hz) on Android (native band gains), Linux (mpv lowshelf
// before compressor/limiter) and web (WebAudio gains + preamp, limiter
// compressor in the graph). Windows' bundled player has no filters, so
// there the proportional bass value is wired alongside the volume boost
// and the shelf joins the chain wherever filters run.
import 'dart:io';

import 'package:byte/audiolab/audio_lab.dart';
import 'package:byte/audiolab/desktop_sound_backend.dart';
import 'package:byte/audiolab/mpv_filters.dart';
import 'package:byte_desktop_audio/byte_desktop_audio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('bass proportional hai: boost badha toh bass badha, cap +3.5, off = 0', () {
    final lab = AudioLab()..openForTest({});
    expect(lab.loudBoost, 4.5);
    expect(lab.loudBassDb, closeTo(2.475, 0.001), reason: 'Punchy +4.5 boost -> 55% bass');
    lab.loudBoost = 2;
    expect(lab.loudBassDb, closeTo(1.1, 0.001));
    lab.loudBoost = 8;
    expect(lab.loudBassDb, 3.5);
    lab.loudBoost = 12;
    expect(lab.loudBassDb, 3.5, reason: 'slider cap 9 par bhi bass cap +3.5');
    lab.loudOn = false;
    expect(lab.loudBassDb, 0);
  });

  test('Android native config: band gains mein bass shelf, limiter on', () {
    final lab = AudioLab()..openForTest({});
    final c = lab.nativeConfig();
    expect(c['loudBassDb'], closeTo(2.475, 0.001));
    expect(c['limiterOn'], isTrue, reason: 'bass+boost clip na kare');
    final gains = (c['gains'] as List).cast<double>();
    final cutoffs = (c['cutoffs'] as List).cast<double>();
    expect(gains.first, greaterThan(0.5), reason: 'subsonic taper + naram bass: sabse neeche band ghata hua');
    expect(gains.first, lessThan(2.5), reason: 'rumble boost band hai, bass 40Hz+ par poora');
    expect(gains.last.abs(), lessThan(0.1), reason: 'treble untouched');
    // Bass sirf low end: 1 kHz ke upar lagbhag kuch nahi.
    final mid = gains[cutoffs.indexWhere((f) => f > 1000)];
    expect(mid.abs(), lessThan(0.5));
    lab.loudOn = false;
    final off = (lab.nativeConfig()['gains'] as List).cast<double>();
    expect(off.every((g) => g == 0), isTrue, reason: 'loudness off, EQ off = flat');
  });

  test('Linux mpv chain: lowshelf compressor/limiter se pehle', () {
    final lab = AudioLab()..openForTest({});
    final g = mpvFilterGraph(lab);
    expect(g, contains('lowshelf=f=100'));
    expect(g, contains('g=2.48'));
    expect(g.indexOf('lowshelf'), lessThan(g.indexOf('acompressor')));
    expect(g.indexOf('lowshelf'), lessThan(g.indexOf('alimiter')));
    lab.loudBoost = 8;
    expect(mpvFilterGraph(lab), contains('g=3.50'));
    lab.loudOn = false;
    expect(mpvFilterGraph(lab), isNot(contains('lowshelf')));
  });

  test('web: loudness caps on, gains mein bass, preamp mein boost', () async {
    expect(SoundCaps.web.loudness, isTrue);
    expect(SoundCaps.web.skippedIn({'ldOn': true}), isNot(contains('loudness')));
    // Default-on loudness web par graph route nahi karti (iPhone lock
    // screen plain rahe); user khud on kare tabhi.
    final lab = AudioLab()..openForTest({});
    final backend = WebSoundBackend();
    await backend.apply(lab, lab.nativeConfig());
    expect(backend.lastEq, isNull, reason: 'default loudness se web graph nahi khulta');
    lab.loudOn = true; // explicit
    await backend.apply(lab, lab.nativeConfig());
    expect(backend.lastEq?['enabled'], true);
    final gains = (backend.lastEq?['gains'] as List).cast<double>();
    expect(gains.first, greaterThan(1.5), reason: '32 Hz band par bass shelf');
    expect(gains.last.abs(), lessThan(0.1));
    expect(backend.lastEq?['preampDb'], closeTo(3.025, 0.05), reason: 'Punchy preamp cascade margin ke saath');
    lab.loudBoost = 8;
    await backend.apply(lab, lab.nativeConfig());
    final g2 = (backend.lastEq?['gains'] as List).cast<double>();
    expect(g2.first, greaterThan(gains.first), reason: 'boost badha toh bass badha');
    expect(backend.lastEq?['preampDb'], closeTo(3, 0.05), reason: '4.0.3 hard ceiling +8 - margin 1.5: boost6+bass3.5 par preamp 3');
    lab.loudOn = false;
    lab.eqOn = false;
    await backend.apply(lab, lab.nativeConfig());
    expect(backend.lastEq?['enabled'], false);
  });

  test('web JS graph mein limiter compressor hai (clipping guard)', () {
    final html = File('web/index.html').readAsStringSync();
    expect(html, contains('createDynamicsCompressor'));
    expect(html, contains('threshold.value = -3')); // 3.0.3 strong limiter
  });

  group('Windows (no filters)', () {
    setUp(() {
      ByteDesktopAudio.available = true;
      ByteDesktopAudio.filtersSupported = false;
      ByteDesktopAudio.effects = '';
      ByteDesktopAudio.loudnessBoostDb = 0;
      ByteDesktopAudio.loudnessBassDb = 0;
    });
    tearDown(() {
      ByteDesktopAudio.filtersSupported = ByteDesktopAudio.defaultFiltersSupported();
      ByteDesktopAudio.effects = '';
      ByteDesktopAudio.loudnessBoostDb = 0;
      ByteDesktopAudio.loudnessBassDb = 0;
    });

    test('bass value boost ke saath proportional wired, chain nahi jaati', () async {
      final lab = AudioLab()..openForTest({});
      await const DesktopSoundBackend().apply(lab, lab.nativeConfig());
      expect(ByteDesktopAudio.usableEffects, '', reason: 'chain Windows par gaana silent karti hai');
      expect(ByteDesktopAudio.loudnessBoostDb, 4.5);
      expect(ByteDesktopAudio.loudnessBassDb, closeTo(2.475, 0.001));
      lab.loudBoost = 12;
      await const DesktopSoundBackend().apply(lab, lab.nativeConfig());
      expect(ByteDesktopAudio.loudnessBoostDb, 6, reason: '4.0.3 Windows boost cap +6');
      expect(ByteDesktopAudio.loudnessBassDb, 3.5, reason: 'bass cap +3.5');
      lab.loudOn = false;
      await const DesktopSoundBackend().apply(lab, lab.nativeConfig());
      expect(ByteDesktopAudio.loudnessBassDb, 0);
    });
  });
}
