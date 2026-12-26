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
    expect(c['ratio'], 2.5); // 4.0.2: MBC halka, pumping/distortion kam
    expect(c['threshold'], -10.0); // 4.0.2: threshold upar, poori mix duck nahi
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
    expect(src, contains('_cap ??= AudioQuality.normal'),
        reason: '4.0.2: sab platform 160 se shuru, stable par 320 earn kare');
    expect(src, contains('minBufferDuration: Duration(seconds: 120)')); // 4.0.2 buffer bada
    expect(src, contains('bufferForPlaybackDuration: Duration(seconds: 3)'));
    expect(src, contains('bufferForPlaybackAfterRebufferDuration: Duration(seconds: 12)')); // 4.0.2 rebuffer slack zyada
  });
}
