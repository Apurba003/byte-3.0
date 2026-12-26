import 'dart:io';

import 'package:byte/audiolab/audio_lab.dart';
import 'package:byte/data/settings.dart';
import 'package:byte/player/equalizer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

// Byte 3.0 web EQ: iPhone web par equalizer greyed tha. Ab WebAudio
// biquad graph hai — caps on, classic presets/manual bands graph ko
// jaate hain, Audio Lab curve bhi, aur JS sirf CORS-safe host route
// karta hai taaki gaana kabhi band na ho.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    Hive.init((await Directory.systemTemp.createTemp('byte_web_eq')).path);
  });

  test('web caps: EQ + preamp on, greyed nahi', () {
    expect(SoundCaps.web.eq, isTrue);
    expect(SoundCaps.web.preamp, isTrue);
    expect(SoundCaps.web.skippedIn({'eqOn': true}), isNot(contains('equalizer')));
  });

  test('classic EQ web: 10 bands, preset + manual band graph ko', () async {
    final st = Settings();
    await st.open();
    final eq = ByteEqualizer(st, web: true);
    expect(eq.bands.length, 10);
    await eq.setEnabled(true);
    await eq.setPreset('Bass boost');
    expect(eq.lastWebCall?['enabled'], true);
    final g = (eq.lastWebCall?['gains'] as List).cast<double>();
    expect(g.length, 10);
    expect(g.first, closeTo(6, 0.01));
    expect(g.last, closeTo(0, 0.01));
    await eq.setBand(9, 5);
    expect(st.eqPreset, 'Manual');
    expect(((eq.lastWebCall?['gains'] as List).cast<double>()).last, 5.0);
    await eq.setEnabled(false);
    expect(eq.lastWebCall?['enabled'], false);
  });

  test('Audio Lab web backend: curve 10 band + preamp, off par classic wapas', () async {
    final lab = AudioLab();
    lab.eqOn = true;
    final backend = WebSoundBackend();
    var restored = 0;
    WebSoundBackend.restoreClassic = () => restored++;
    await backend.apply(lab, lab.nativeConfig());
    expect(WebSoundBackend.labOwnsEq, isTrue);
    expect(backend.lastEq?['enabled'], true);
    expect((backend.lastEq?['gains'] as List).length, 10);
    lab.eqOn = false;
    await backend.apply(lab, lab.nativeConfig());
    expect(WebSoundBackend.labOwnsEq, isFalse);
    expect(backend.lastEq?['enabled'], false);
    expect(restored, 1);
    WebSoundBackend.restoreClassic = null;
  });

  test('JS graph: biquad chain, CORS-safe host hi route, crossOrigin set', () {
    final html = File('web/index.html').readAsStringSync();
    expect(html, contains('createMediaElementSource'));
    expect(html, contains('createBiquadFilter'));
    expect(html, contains("'lowshelf'"));
    expect(html, contains("'peaking'"));
    expect(html, contains("'highshelf'"));
    expect(html, contains('saavncdn'));
    expect(html, contains("el.crossOrigin = 'anonymous'"));
    // EQ off par graph flat hota hai, element route nahi hota pehle se.
    expect(html, contains('state.enabled ? g : 0')); // 4.0.2 gain clamp ke baad
  });
}
