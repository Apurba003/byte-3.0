// © 2026 Apurba Laskar
// 3.0.7 (Apu: Android loudness utna nahi, gaana thoda ruk ruk ke):
// default Punchy boost zyada + comp zyada, limiter -3 dB guard barkarar;
// Android adaptive quality normal se shuru, stable par high earn;
// ExoPlayer buffer playback se pehle zyada slack.
import 'dart:io';

import 'package:byte/audiolab/audio_lab.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Android loudness: default Punchy +6 dB, comp strong, limiter guard', () {
    final lab = AudioLab()..openForTest({});
    expect(lab.loudOn, isTrue);
    expect(lab.loudBoost, 6, reason: 'Android par +4 kam pad raha tha');
    expect(lab.loudComp, 0.5);
    final c = lab.nativeConfig();
    expect(c['inputGain'], 6);
    expect(c['limiterOn'], isTrue);
    expect(c['limiterThreshold'], -3.0, reason: 'speaker phatna guard wahi strong');
    expect(c['limiterRatio'], 20.0);
    expect(c['ratio'], 3.5);
    expect(c['threshold'], -18.0);
    expect(lab.loudBassDb, 4.5, reason: 'bass loudness ke saath proportional');
  });

  test('purana stored Punchy default (+4) ek baar upgrade, custom nahi chheda', () {
    final old = AudioLab()..openForTest({'ldMode': 1, 'ldBoost': 4.0, 'ldComp': 0.35});
    expect(old.loudBoost, 6);
    expect(old.loudComp, 0.5);
    final custom = AudioLab()..openForTest({'ldMode': 1, 'ldBoost': 3.0, 'ldComp': 0.35});
    expect(custom.loudBoost, 3.0, reason: 'user ki apni setting nahi badli');
  });

  test('Android stutter: adaptive normal se shuru, buffer slack zyada', () {
    final src = File('lib/player/byte_handler.dart').readAsStringSync();
    expect(src, contains('TargetPlatform.android'),
        reason: 'Android bhi 160 se shuru, stable par 320 earn kare');
    expect(src, contains('minBufferDuration: Duration(seconds: 90)'));
    expect(src, contains('bufferForPlaybackDuration: Duration(seconds: 3)'));
    expect(src, contains('bufferForPlaybackAfterRebufferDuration: Duration(seconds: 10)')); // 4.0 rebuffer slack zyada
  });
}
