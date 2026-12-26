// © 2026 Apurba Laskar
// 3.0.3 (Apu: speaker par kuch gaane phat ke aate hain; AudioLab gaane
// ke 3 dots mein add karo): limiter ceiling -3 dB strong sab platform,
// player ⋯ menu mein Audio Lab row.
import 'dart:io';

import 'package:byte/audiolab/audio_lab.dart';
import 'package:byte/audiolab/mpv_filters.dart';
import 'package:byte_desktop_audio/byte_desktop_audio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('limiter strong: ceiling -3 dB, ratio 20, config mein', () {
    final lab = AudioLab()..openForTest({});
    final c = lab.nativeConfig();
    expect(c['limiterOn'], isTrue);
    expect(c['limiterThreshold'], -3.0, reason: 'speaker phatna band, -1 kaafi nahi tha');
    expect(c['limiterRatio'], 20.0);
    expect(AudioLab.limiterCeilingLinear, closeTo(0.708, 0.001));
  });

  test('Linux mpv alimiter limit 0.71 (-3 dB)', () {
    final lab = AudioLab()..openForTest({});
    expect(mpvFilterGraph(lab), contains('alimiter=limit=0.71'));
  });

  test('web JS limiter threshold -3, attack tez', () {
    final html = File('web/index.html').readAsStringSync();
    expect(html, contains('lim.threshold.value = -3'));
    expect(html, contains('lim.attack.value = 0.0003')); // 4.0.3 attack 0.3ms
  });

  test('Android limiter config se threshold/ratio leta hai', () {
    final kt = File('android/app/src/main/kotlin/com/apurbalaskar/byteapp/ByteAudioLab.kt').readAsStringSync();
    expect(kt, contains('d("limiterThreshold", -3.0)'));
    expect(kt, contains('d("limiterRatio", 20.0)'));
  });

  test('Windows boost ceiling: volume 84.1 se upar nahi (4.0.3)', () {
    expect(ByteDesktopAudio.boostedVolume(1, 4), closeTo(84.1, 0.5), reason: 'no limiter Windows par, ceiling 84.1 hi guard hai');
    expect(ByteDesktopAudio.boostedVolume(1, 12), closeTo(84.1, 0.5));
    expect(ByteDesktopAudio.boostedVolume(0.5, 4), closeTo(79.2, 0.5), reason: 'headroom par poora boost');
    expect(ByteDesktopAudio.boostedVolume(1, 0), 100, reason: 'boost off = untouched, ceiling sirf boost on par');
  });

  test('player 3 dots menu mein Audio Lab row hai', () {
    final src = File('lib/ui/player_parts.dart').readAsStringSync();
    expect(src, contains("'Audio Lab'"));
    expect(src, contains('AudioLabScreen'));
  });
}
