// © 2026 Apurba Laskar
// 3.0.1 (Apu: Windows/Android songs too quiet, add loudness boost):
// normalisation at full reference (web parity, gain never > 1), Audio Lab
// Loudness ON by default (Punchy +4 dB, limiter on Android/Linux), and on
// Windows — where filter chains silence the song — the boost is the
// player's own volume above 100%, capped +6 dB / 200.
import 'package:byte/audiolab/audio_lab.dart';
import 'package:byte/audiolab/desktop_sound_backend.dart';
import 'package:byte/automix/planner.dart';
import 'package:byte/player/crossfade.dart';
import 'package:byte_desktop_audio/byte_desktop_audio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('normalisation: web-loud reference, never above 1 (no clipping)', () {
    expect(normalisationGain(null), 1.0);
    expect(normalisationGain(0), 1.0);
    expect(normalisationGain(-6), 1.0, reason: 'quiet boosted, capped');
    expect(normalisationGain(6), closeTo(0.501, 0.001));
    expect(loudnessGain(-14), 1.0);
    expect(loudnessGain(-20), 1.0);
  });

  test('Audio Lab Loudness is ON by default, Punchy, limiter in config', () {
    final lab = AudioLab()..openForTest({});
    expect(lab.loudOn, isTrue);
    expect(lab.loudMode, LoudMode.punchy);
    expect(lab.loudBoost, 6); // 3.0.7 Android loudness
    final c = lab.nativeConfig();
    expect(c['mbcOn'], isTrue);
    expect(c['limiterOn'], isTrue, reason: 'boost never clips on Android');
    expect(c['inputGain'], 6, reason: 'Android input gain carries the boost');
    lab.loudOn = false;
    expect(lab.nativeConfig()['inputGain'], 0);
  });

  group('Windows (no sound filters)', () {
    setUp(() {
      ByteDesktopAudio.available = true;
      ByteDesktopAudio.filtersSupported = false;
      ByteDesktopAudio.effects = '';
      ByteDesktopAudio.loudnessBoostDb = 0;
    });
    tearDown(() {
      ByteDesktopAudio.filtersSupported = ByteDesktopAudio.defaultFiltersSupported();
      ByteDesktopAudio.effects = '';
      ByteDesktopAudio.loudnessBoostDb = 0;
    });

    test('loudness cap on, EQ still off, no filter chain sent', () async {
      final caps = const DesktopSoundBackend().caps;
      expect(caps.loudness, isTrue);
      expect(caps.eq, isFalse);
      final lab = AudioLab()..openForTest({});
      await const DesktopSoundBackend().apply(lab, lab.nativeConfig());
      expect(ByteDesktopAudio.usableEffects, '', reason: 'chain would silence Windows');
      expect(ByteDesktopAudio.loudnessBoostDb, 6);
      lab.loudOn = false;
      await const DesktopSoundBackend().apply(lab, lab.nativeConfig());
      expect(ByteDesktopAudio.loudnessBoostDb, 0);
    });

    test('boosted volume: volume ceiling 141, headroom par poora boost (4.0)', () {
      expect(ByteDesktopAudio.boostedVolume(1, 0), 100);
      expect(ByteDesktopAudio.boostedVolume(1, 4), closeTo(112.2, 0.5)); // 4.0.2: ceiling +1 dB, bina limiter hard clip nahi
      expect(ByteDesktopAudio.boostedVolume(0.5, 4), closeTo(79.2, 0.5), reason: '4.0 headroom-aware: loud gaane ko poora boost, ceiling 112');
      expect(ByteDesktopAudio.boostedVolume(1, 12), closeTo(112.2, 0.5), reason: 'slider 12 dB capped to effective +1 on Windows (4.0.2 noise fix)');
      expect(ByteDesktopAudio.boostedVolume(0, 6), 0);
    });
  });
}
