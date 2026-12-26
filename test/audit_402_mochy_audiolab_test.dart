import 'dart:io';

import 'package:byte/audiolab/audio_lab.dart';
import 'package:byte/audiolab/mpv_filters.dart';
import 'package:byte/player/crossfade.dart';
import 'package:flutter_test/flutter_test.dart';

// 4.0 (Apu): Mochy jaisa Audio Lab — feature feel, implementation Byte ki
// apni original (Mochy GPL hai, code copy NAHI). Pehle se tha: EQ graph
// (freq/Q editor), presets, reverb, loudness+bass+limiter, crossfeed,
// spatial Wide/Concert/3D, crossfade/automix, speed/pitch.
// Naya: AutoEQ headphone correction (generic naam, approximate apni
// curves) + custom, crossfeed ek slider, tilt slider, 8D rotation,
// VU/level meter (lite estimate, sach label), MixIt transition styles,
// Audio Lab profiles save/load/delete, parametric readout + ghost curve.
void main() {
  test('AutoEQ: generic presets, amount scaling, curve asal mein lage', () {
    final lab = AudioLab()..openForTest({});
    lab.loudOn = false;
    lab.spatialMode = SpatialMode.off;
    expect(lab.autoEqName, isNull);
    expect(autoEqPresets.length, greaterThanOrEqualTo(5));
    // Generic naam hi hain, koi brand model nahi.
    for (final name in autoEqPresets.keys) {
      expect(name.toLowerCase(), isNot(contains('sony')));
      expect(name.toLowerCase(), isNot(contains('airpods')));
    }
    lab.autoEqName = autoEqPresets.keys.first;
    expect(lab.autoEqOn, isTrue);
    final full = lab.correctionNodes;
    expect(full, isNotEmpty);
    // Correction curve kahin na kahin asal badlav kare.
    final gains = lab.nativeConfig()['gains'] as List;
    expect(gains.any((g) => (g as num).abs() > 0.3), isTrue);
    // Limiter guard correction par bhi on, auto preamp boost ko kaate.
    expect(lab.nativeConfig()['limiterOn'], isTrue);
    expect(lab.nativeConfig()['inputGain'], lessThanOrEqualTo(0.01));
    // Amount aadha = curve aadhi.
    lab.autoEqAmount = 0.5;
    final halfMax = lab.correctionNodes.map((n) => n.g.abs()).reduce((a, b) => a > b ? a : b);
    final fullMax = full.map((n) => n.g.abs()).reduce((a, b) => a > b ? a : b);
    expect(halfMax, closeTo(fullMax / 2, 0.01));
    lab.autoEqAmount = 5; // clamp
    expect(lab.autoEqAmount, 1.0);
    // Off karne par curve saaf.
    lab.autoEqName = null;
    expect(lab.correctionNodes, isEmpty);
    // Custom: abhi ke EQ nodes hi headphone correction ban jayein.
    lab.applyPreset('Bass Booster');
    lab.saveCustomAutoEq();
    expect(lab.autoEqName, AudioLab.customAutoEqName);
    expect(lab.correctionNodes.length, lab.nodes.length);
    // Party lend mein AutoEQ jaaye.
    expect(lab.partySound().containsKey('autoEq'), isTrue);
  });

  test('Tilt: ek slider, bass up toh treble down (aur ulta)', () {
    final lab = AudioLab()..openForTest({});
    lab.loudOn = false;
    lab.spatialMode = SpatialMode.off;
    expect(lab.tiltDb, 0);
    lab.tiltDb = 4;
    final nodes = lab.tiltNodes;
    expect(nodes.length, 2);
    expect(EqMath.curveDb(nodes, 60), greaterThan(2)); // bass badha
    expect(EqMath.curveDb(nodes, 12000), lessThan(-2)); // treble ghata
    expect(lab.correctionNodes, isNotEmpty);
    expect(lab.nativeConfig()['limiterOn'], isTrue);
    lab.tiltDb = -4;
    expect(EqMath.curveDb(lab.tiltNodes, 60), lessThan(-2));
    expect(EqMath.curveDb(lab.tiltNodes, 12000), greaterThan(2));
    lab.tiltDb = 99; // clamp
    expect(lab.tiltDb, AudioLab.tiltMaxDb);
    expect(lab.partySound()['tilt'], AudioLab.tiltMaxDb);
  });

  test('Crossfeed ek slider: ghumaya toh on, zero toh off', () {
    final lab = AudioLab()..openForTest({});
    expect(lab.crossfeedOn, isFalse);
    lab.setCrossfeedSimple(0.6);
    expect(lab.crossfeedOn, isTrue);
    expect(lab.crossfeedAmount, closeTo(0.6, 0.001));
    expect(lab.crossfeedSpeakers, isFalse);
    expect(lab.nativeConfig()['crossfeed'], isTrue);
    lab.setCrossfeedSimple(0);
    expect(lab.crossfeedOn, isFalse);
    expect(lab.nativeConfig()['crossfeed'], isFalse);
  });

  test('8D rotation spatial mode: slow pan params, purane mode safe', () {
    final lab = AudioLab()..openForTest({});
    // Purani stored value (3D = index 3) wahi rahe, 8D naya index.
    expect(SpatialMode.values[3], SpatialMode.threeD);
    lab.spatialMode = SpatialMode.eightD;
    final p = lab.spatialParams;
    expect(p.rotateHz, greaterThan(0));
    expect(p.rotateHz, lessThan(0.3)); // slow rotation
    expect(p.rotateDepth, greaterThan(0.3));
    expect(p.width, greaterThan(1));
    expect(lab.nativeConfig()['spRotateHz'], p.rotateHz);
    expect(lab.nativeConfig()['limiterOn'], isTrue);
    lab.spatialMode = SpatialMode.wide;
    expect(lab.spatialParams.rotateHz, 0);
    // Linux mpv par asal pulsator filter, limiter aakhir mein.
    lab.spatialMode = SpatialMode.eightD;
    lab.loudOn = false;
    final g = mpvFilterGraph(lab);
    expect(g, contains('apulsator='));
    expect(g.indexOf('apulsator='), lessThan(g.indexOf('alimiter=')));
  });

  test('VU meter math: playing par level, pause par floor, limiter ceiling', () {
    final quiet = VuMath.levelDb(playing: false, loudnessDb: -8, gainDb: 6, tSec: 10);
    expect(quiet, VuMath.floorDb);
    var peak = VuMath.floorDb;
    for (var t = 0.0; t < 8; t += 0.1) {
      final v = VuMath.levelDb(playing: true, loudnessDb: -8, gainDb: 6, tSec: t);
      expect(v, lessThanOrEqualTo(AudioLab.limiterCeilingDb + 0.01));
      if (v > peak) peak = v;
    }
    expect(peak, greaterThan(-20)); // asal harkat hai, flat line nahi
    // Volume/gain kam = level kam.
    final loud = VuMath.levelDb(playing: true, loudnessDb: -8, gainDb: 6, tSec: 3.3);
    final soft = VuMath.levelDb(playing: true, loudnessDb: -8, gainDb: -12, tSec: 3.3);
    expect(soft, lessThan(loud));
    expect(VuMath.fraction(VuMath.floorDb), 0);
    expect(VuMath.fraction(0), 1);
  });

  test('MixIt styles: low-pass, echo tail, tape stop, stutter gate math', () {
    expect(MixStyle.values.length, greaterThanOrEqualTo(5));
    // Crossfade purana equal-power hi rahe.
    final (o, i) = MixStyleMath.volumes(MixStyle.crossfade, 0.5);
    expect(o, closeTo(i, 0.01));
    // Low-pass: outgoing muffle badhe, incoming saaf hota jaye.
    expect(MixStyleMath.lowCut(MixStyle.lowPass, 0).$1, 0);
    expect(MixStyleMath.lowCut(MixStyle.lowPass, 1).$1, greaterThan(0.8));
    expect(MixStyleMath.lowCut(MixStyle.lowPass, 0).$2, greaterThan(0.8));
    expect(MixStyleMath.lowCut(MixStyle.lowPass, 1).$2, 0);
    // Echo tail: outgoing volume mein echo bumps (monotonic nahi).
    final e = [for (var t = 0.0; t <= 1.0; t += 0.05) MixStyleMath.volumes(MixStyle.echoTail, t).$1];
    var bumps = 0;
    for (var k = 1; k < e.length; k++) {
      if (e[k] > e[k - 1] + 0.01) bumps++;
    }
    expect(bumps, greaterThanOrEqualTo(2));
    expect(e.last, lessThan(0.05));
    // Tape stop: outgoing speed girti jaye, incoming normal.
    expect(MixStyleMath.outSpeed(MixStyle.tapeStop, 0), 1);
    expect(MixStyleMath.outSpeed(MixStyle.tapeStop, 1), lessThan(0.4));
    expect(MixStyleMath.outSpeed(MixStyle.crossfade, 1), 1);
    // Stutter gate: outgoing kabhi band kabhi khula.
    final s = [for (var t = 0.0; t <= 1.0; t += 0.02) MixStyleMath.volumes(MixStyle.stutterGate, t).$1];
    expect(s.any((v) => v < 0.05), isTrue);
    expect(s.any((v) => v > 0.5), isTrue);
    // Style save ho, galat value crash na kare.
    final lab = AudioLab()..openForTest({});
    lab.mixStyle = MixStyle.tapeStop;
    expect(lab.debugAll['mixStyle'], MixStyle.tapeStop.index);
    expect((AudioLab()..openForTest({'mixStyle': 99})).mixStyle, MixStyle.crossfade);
  });

  test('Profiles: naam deke save/load/delete, puri setting wapas', () {
    final lab = AudioLab()..openForTest({});
    lab.tiltDb = 3;
    lab.autoEqName = autoEqPresets.keys.first;
    lab.spatialMode = SpatialMode.eightD;
    lab.mixStyle = MixStyle.echoTail;
    lab.loudBoost = 9;
    lab.saveProfile('Mera Headphone');
    expect(lab.profileNames, contains('Mera Headphone'));
    expect(lab.activeProfile, 'Mera Headphone');
    // Sab badal do, phir load = purani setting exact wapas.
    lab.tiltDb = -2;
    lab.autoEqName = null;
    lab.spatialMode = SpatialMode.off;
    lab.mixStyle = MixStyle.crossfade;
    lab.loudBoost = 2;
    expect(lab.loadProfile('Mera Headphone'), isTrue);
    expect(lab.tiltDb, 3);
    expect(lab.autoEqName, autoEqPresets.keys.first);
    expect(lab.spatialMode, SpatialMode.eightD);
    expect(lab.mixStyle, MixStyle.echoTail);
    expect(lab.loudBoost, 9);
    expect(lab.loadProfile('nahi hai'), isFalse);
    lab.deleteProfile('Mera Headphone');
    expect(lab.profileNames, isNot(contains('Mera Headphone')));
    expect(lab.activeProfile, isNull);
    // Profile ke andar profile nahi ghusta (snapshot saaf).
    lab.saveProfile('A');
    lab.saveProfile('B');
    lab.loadProfile('A');
    expect(lab.profileNames, containsAll(['A', 'B']));
  });

  test('Bass/Treble shelf slider: alag control, har backend par asal', () {
    final lab = AudioLab()..openForTest({});
    lab.loudOn = false;
    lab.spatialMode = SpatialMode.off;
    expect(lab.bassShelfDb, 0);
    expect(lab.trebleShelfDb, 0);
    lab.bassShelfDb = 6;
    lab.trebleShelfDb = -4;
    // Shelf curve: bass neeche badhe, treble upar ghate, beech saaf.
    expect(EqMath.curveDb(lab.shelfNodes, 40), greaterThan(4));
    expect(EqMath.curveDb(lab.shelfNodes, 16000), lessThan(-3));
    expect(EqMath.curveDb(lab.shelfNodes, 1000).abs(), lessThan(1));
    // Correction curve mein judta hai = Android gains/web/iOS/mpv sab par.
    expect(lab.correctionOn, isTrue);
    final gains = lab.nativeConfig()['gains'] as List;
    // 4.0.2 subsonic taper: sabse neeche band ghata, bass band poora.
    expect((gains.first as num).toDouble(), lessThan(3));
    expect(gains.cast<num>().reduce((a, b) => a > b ? a : b), greaterThan(3));
    expect((gains.last as num).toDouble(), lessThan(-2));
    expect(lab.nativeConfig()['limiterOn'], isTrue);
    expect(WebSoundBackend.ownsGraph(lab), isTrue);
    expect(WebSoundBackend.gainsFor(lab).first, greaterThan(3));
    expect(mpvFilterGraph(lab), contains('lowshelf='));
    expect(mpvFilterGraph(lab), contains('highshelf='));
    // Clamp + party/profile mein jaaye.
    lab.bassShelfDb = 99;
    expect(lab.bassShelfDb, AudioLab.shelfMaxDb);
    expect(lab.partySound()['bassShelf'], AudioLab.shelfMaxDb);
    lab.saveProfile('Shelf');
    lab.bassShelfDb = 0;
    lab.trebleShelfDb = 0;
    expect(lab.loadProfile('Shelf'), isTrue);
    expect(lab.bassShelfDb, AudioLab.shelfMaxDb);
    expect(lab.trebleShelfDb, -4);
  });

  test('Lo-fi MixIt style: muffle + halki speed/pitch girawat', () {
    expect(MixStyle.values, contains(MixStyle.loFi));
    // Purane index na badlein (stored setting safe).
    expect(MixStyle.values[1], MixStyle.lowPass);
    expect(MixStyle.values[4], MixStyle.stutterGate);
    final (o, i) = MixStyleMath.volumes(MixStyle.loFi, 0.5);
    expect(o, closeTo(i, 0.01)); // blend normal
    expect(MixStyleMath.lowCut(MixStyle.loFi, 0).$1, 0);
    expect(MixStyleMath.lowCut(MixStyle.loFi, 1).$1, greaterThan(0.7));
    expect(MixStyleMath.lowCut(MixStyle.loFi, 1).$2, 0);
    expect(MixStyleMath.outSpeed(MixStyle.loFi, 0), 1);
    expect(MixStyleMath.outSpeed(MixStyle.loFi, 1), inInclusiveRange(0.85, 0.97));
    final lab = AudioLab()..openForTest({});
    lab.mixStyle = MixStyle.loFi;
    expect(lab.debugAll['mixStyle'], MixStyle.loFi.index);
    final screen = File('lib/ui/screens/audio_lab_screen.dart').readAsStringSync();
    expect(screen, contains('Lo-fi'));
    expect(screen, contains('Bass shelf'));
    expect(screen, contains('Treble shelf'));
    final handler = File('lib/player/byte_handler.dart').readAsStringSync();
    expect(handler, contains('MixStyle.loFi'));
  });

  test('caps sach: Android/web/Linux asal, Windows/iPhone dummy nahi', () {
    expect(SoundCaps.android.eq, isTrue);
    expect(SoundCaps.android.crossfeed, isTrue);
    expect(SoundCaps.android.spatial, isTrue);
    expect(SoundCaps.web.eq, isTrue);
    expect(SoundCaps.web.crossfeed, isTrue); // web graph crossfeed stage
    expect(SoundCaps.web.spatial, isTrue);
    expect(SoundCaps.desktop.eq, isTrue); // Linux mpv
    expect(SoundCaps.desktop.crossfeed, isTrue);
    expect(SoundCaps.desktopPlain.eq, isFalse); // Windows chain silent risk
    expect(SoundCaps.desktopPlain.crossfeed, isFalse);
    expect(SoundCaps.desktopPlain.spatial, isFalse);
    // copyWith spatial na giraye (Android caps isi se bante hain).
    expect(SoundCaps.android.copyWith(eq: false).spatial, isTrue);
    expect(SoundCaps.desktopPlain.copyWith(loudness: true).spatial, isFalse);
    expect(SoundCaps.ios.eq, isTrue); // AutoEQ/tilt tap se
    expect(SoundCaps.ios.crossfeed, isFalse);
    expect(SoundCaps.ios.spatial, isFalse);
    // Web: AutoEQ/tilt/crossfeed explicit hai, graph route kare.
    final lab = AudioLab()..openForTest({});
    lab.loudOn = false;
    lab.spatialMode = SpatialMode.off;
    expect(WebSoundBackend.ownsGraph(lab), isFalse);
    lab.tiltDb = 3;
    expect(WebSoundBackend.ownsGraph(lab), isTrue);
    expect(WebSoundBackend.gainsFor(lab).first, greaterThan(1)); // bass up
    expect(WebSoundBackend.gainsFor(lab).last, lessThan(-1)); // treble down
    lab.tiltDb = 0;
    lab.setCrossfeedSimple(0.5);
    expect(WebSoundBackend.ownsGraph(lab), isTrue);
    // iOS tap gains mein bhi correction dikhe.
    lab.setCrossfeedSimple(0);
    lab.autoEqName = autoEqPresets.keys.first;
    expect(IosSoundBackend.gainsFor(lab).any((g) => g.abs() > 0.3), isTrue);
    // Linux mpv: tilt shelves + autoeq biquads limiter se pehle.
    final g = mpvFilterGraph(lab);
    expect(g, contains('lowshelf='));
    expect(g.indexOf('lowshelf='), lessThan(g.indexOf('alimiter=')));
  });

  test('wiring: Android PCM 8D, web graph, UI, 3 dots, transition engine', () {
    final core = File('packages/just_audio/android/src/main/java/com/ryanheise/just_audio/ByteFxCore.java')
        .readAsStringSync();
    expect(core, contains('rotateHz'));
    final kt = File('android/app/src/main/kotlin/com/apurbalaskar/byteapp/ByteAudioLab.kt').readAsStringSync();
    expect(kt, contains('spRotateHz'));
    final html = File('web/index.html').readAsStringSync();
    expect(html, contains('createStereoPanner'));
    expect(html, contains('crossfeed'));
    final screen = File('lib/ui/screens/audio_lab_screen.dart').readAsStringSync();
    for (final s in ['Headphone correction', 'Tilt', '8D', 'Level meter', 'Mix style', 'Profiles', 'Q ']) {
      expect(screen, contains(s), reason: s);
    }
    final parts = File('lib/ui/player_parts.dart').readAsStringSync();
    expect(parts, contains('Tilt'));
    expect(parts, contains('Crossfeed'));
    expect(parts, contains('8D'));
    final handler = File('lib/player/byte_handler.dart').readAsStringSync();
    expect(handler, contains('MixStyleMath'));
    final main = File('lib/main.dart').readAsStringSync();
    expect(main, contains('mixStyle'));
  });
}
