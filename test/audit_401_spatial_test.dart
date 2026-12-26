import 'dart:io';
import 'dart:math' as math;

import 'package:byte/audiolab/audio_lab.dart';
import 'package:byte/audiolab/mpv_filters.dart';
import 'package:flutter_test/flutter_test.dart';

// 4.0 (Apu): Auris jaisa Spatial Audio — original implementation, koi copy
// nahi. Mid-side widening + Haas + halka room, limiter guard ke saath.
// Default halka Wide ON (clipping guard: compensation + limiter), web par
// sirf explicit on par graph route hota hai (iPhone lock-screen plain rahe),
// Windows/iPhone par caps false + sach note, dummy nahi.
void main() {
  test('default halka Wide ON, purani setting migrate (koi key nahi = Wide)', () {
    final lab = AudioLab()..openForTest({});
    expect(lab.spatialMode, SpatialMode.wide);
    expect(lab.spatialOn, isTrue);
    expect(lab.spatialExplicit, isFalse); // user ne abhi chhua nahi
    final p = lab.spatialParams;
    expect(p.width, greaterThan(1.15)); // asal widening
    expect(p.width, lessThan(1.6)); // halka hi hai
    expect(p.room, 0); // Wide = sirf width, room nahi
    // Clipping guard: compensation negative, limiter spatial par bhi on.
    expect(p.compDb, lessThan(0));
    expect(lab.nativeConfig()['limiterOn'], isTrue);
    expect(lab.nativeConfig()['spOn'], isTrue);
  });

  test('modes Off/Wide/Concert/3D + strength slider, params badhte hain', () {
    final lab = AudioLab()..openForTest({});
    lab.spatialMode = SpatialMode.off;
    expect(lab.spatialOn, isFalse);
    expect(lab.spatialParams.width, 1.0);
    expect(lab.nativeConfig()['spOn'], isFalse);
    lab.spatialMode = SpatialMode.concert;
    final concert = lab.spatialParams;
    expect(concert.room, greaterThan(0));
    expect(concert.haasMs, greaterThan(0));
    lab.spatialMode = SpatialMode.threeD;
    final d3 = lab.spatialParams;
    expect(d3.width, greaterThan(concert.width));
    expect(d3.room, greaterThan(concert.room));
    expect(d3.compDb, lessThan(concert.compDb)); // zyada width = zyada guard
    // Strength slider: kam strength = kam width, mode wahi.
    lab.spatialStrength = 0.2;
    expect(lab.spatialMode, SpatialMode.threeD);
    expect(lab.spatialParams.width, lessThan(d3.width));
    lab.spatialStrength = 5; // clamp
    expect(lab.spatialStrength, 1.0);
    // Save/migrate: explicit choice stored keys mein dikhe.
    expect(lab.debugAll['spMode'], SpatialMode.threeD.index);
    expect(lab.spatialExplicit, isTrue);
    // Galat purani value crash nahi kare.
    final bad = AudioLab()..openForTest({'spMode': 99, 'spStr': 'x'});
    expect(bad.spatialMode, SpatialMode.wide);
  });

  test('compensation power guard: width ke saath level surakshit', () {
    // k width par comp = -10*log10((1+k^2)/2) dB (uncorrelated power same).
    for (final s in [0.0, 0.4, 0.65, 1.0]) {
      final lab = AudioLab()..openForTest({});
      lab.spatialMode = SpatialMode.threeD;
      lab.spatialStrength = s;
      final p = lab.spatialParams;
      final want = -10 * math.log((1 + p.width * p.width) / 2) / math.ln10 - 1.0; // 4.0.3 extra -1dB margin
      expect(p.compDb, closeTo(want, 0.01));
    }
  });

  test('loudness/bass ke saath kaam kare, limiter ceiling wahi -3', () {
    final lab = AudioLab()..openForTest({});
    lab.spatialMode = SpatialMode.concert;
    final c = lab.nativeConfig();
    expect(c['mbcOn'], isTrue); // loudness default on
    expect(c['loudBassDb'], greaterThan(0));
    expect(c['limiterThreshold'], AudioLab.limiterCeilingDb);
    expect(c['spWidth'], lab.spatialParams.width);
    expect(c['spCompDb'], lab.spatialParams.compDb);
    // Loudness off ho tab bhi spatial + limiter guard rahe.
    lab.loudOn = false;
    lab.eqOn = false;
    expect(lab.nativeConfig()['limiterOn'], isTrue);
    expect(lab.nativeConfig()['spOn'], isTrue);
  });

  test('caps sach table: Android/web/Linux true, Windows/iPhone/Mac false', () {
    expect(SoundCaps.android.spatial, isTrue);
    expect(SoundCaps.web.spatial, isTrue);
    expect(SoundCaps.desktop.spatial, isTrue); // Linux mpv filters
    expect(SoundCaps.desktopPlain.spatial, isFalse); // Windows chain silent risk
    expect(SoundCaps.ios.spatial, isFalse);
    expect(SoundCaps.mac.spatial, isFalse);
    // Party lend mein spatial jaaye, guest platform na kar sake toh sach list.
    final lab = AudioLab()..openForTest({});
    lab.spatialMode = SpatialMode.concert;
    final sound = lab.partySound();
    expect(sound['spMode'], SpatialMode.concert.index);
    expect(SoundCaps.ios.skippedIn(sound), contains('spatial audio'));
    expect(SoundCaps.android.skippedIn(sound), isNot(contains('spatial audio')));
    final off = AudioLab()..openForTest({})..spatialMode = SpatialMode.off;
    expect(SoundCaps.ios.skippedIn(off.partySound()), isNot(contains('spatial audio')));
  });

  test('Linux mpv: mid-side pan matrix + haas + room, limiter aakhir mein', () {
    final lab = AudioLab()..openForTest({});
    lab.spatialMode = SpatialMode.concert;
    lab.loudOn = false;
    final g = mpvFilterGraph(lab);
    expect(g, contains('pan=stereo|c0='));
    expect(g, contains('adelay='));
    expect(g, contains('aecho='));
    expect(g, contains('alimiter=limit=0.71'));
    expect(g.indexOf('pan='), lessThan(g.indexOf('alimiter=')));
    // Mono par spatial rest kare (side hi nahi bachta), mono pan hi rahe.
    lab.mono = true;
    final gm = mpvFilterGraph(lab);
    expect(gm, contains('0.50*c0+0.50*c1'));
    // Off = koi spatial filter nahi.
    lab.mono = false;
    lab.spatialMode = SpatialMode.off;
    expect(mpvFilterGraph(lab), isNot(contains('adelay=')));
  });

  test('web: default Wide graph route NAHI kare, explicit on kare', () {
    final lab = AudioLab()..openForTest({});
    lab.loudOn = false; // loudOnExplicit bhi false (key hai par false)
    final web = WebSoundBackend();
    // Default wide (explicit nahi): web graph plain rahe (lock screen).
    expect(WebSoundBackend.spatialFor(lab), isNull);
    lab.spatialMode = SpatialMode.wide; // user ne khud chuna
    expect(WebSoundBackend.spatialFor(lab), isNotNull);
    expect(WebSoundBackend.spatialFor(lab)!.width, greaterThan(1));
    lab.spatialMode = SpatialMode.off;
    expect(WebSoundBackend.spatialFor(lab), isNull);
    expect(web.caps.spatial, isTrue);
  });

  test('wiring: Android PCM stage, web graph, UI + 3 dots, sach note', () {
    final core = File('packages/just_audio/android/src/main/java/com/ryanheise/just_audio/ByteFxCore.java').readAsStringSync();
    expect(core, contains('spatialWidth'));
    expect(core, contains('spatialRoom'));
    final kt = File('android/app/src/main/kotlin/com/apurbalaskar/byteapp/ByteAudioLab.kt').readAsStringSync();
    expect(kt, contains('spWidth'));
    final html = File('web/index.html').readAsStringSync();
    expect(html, contains('createChannelSplitter'));
    expect(html, contains('spatial'));
    final screen = File('lib/ui/screens/audio_lab_screen.dart').readAsStringSync();
    expect(screen, contains('Spatial audio'));
    expect(screen, contains('SpatialMode'));
    final parts = File('lib/ui/player_parts.dart').readAsStringSync();
    expect(parts, contains('Spatial audio'));
    expect(parts, contains('spatialMode'));
  });
}
