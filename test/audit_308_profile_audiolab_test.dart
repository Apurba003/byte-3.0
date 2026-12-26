import 'dart:io';

import 'package:byte/audiolab/audio_lab.dart';
import 'package:flutter_test/flutter_test.dart';

// 3.0.8 (Apu): profile pic select option + gaane ke 3 dots mein Audio Lab
// pura option — loudness aur bass wahi se aasani se select ho.
void main() {
  test('bass alag se select hota hai, cap +3.5, loudness off = 0', () {
    final lab = AudioLab()..openForTest({});
    // Default: bass boost ke proportional (Punchy +6 -> bass +4.5).
    expect(lab.loudBassManualDb, isNull);
    expect(lab.loudBassDb, closeTo(2.475, 0.001));
    // User bass khud select kare toh wahi lage, boost badalne par bhi.
    lab.loudBassManualDb = 2.0;
    expect(lab.loudBassDb, 2.0);
    lab.loudBoost = 10;
    expect(lab.loudBassDb, 2.0);
    expect(lab.nativeConfig()['loudBassDb'], 2.0);
    // Cap se upar nahi, negative nahi.
    lab.loudBassManualDb = 99;
    expect(lab.loudBassDb, AudioLab.loudBassMaxDb);
    lab.loudBassManualDb = -3;
    expect(lab.loudBassDb, 0);
    // Loudness off = bass bhi 0 (limiter guard wala purana rule).
    lab.loudBassManualDb = 5;
    lab.loudOn = false;
    expect(lab.loudBassDb, 0);
    // Slider ke liye selected value off mein bhi dikhe.
    expect(lab.loudBassSelectDb, 3.5, reason: 'select bhi cap 3.5 mein');
  });

  test('mode select karne par bass wapas proportional (auto)', () {
    final lab = AudioLab()..openForTest({});
    lab.loudBassManualDb = 1.0;
    lab.loudMode = LoudMode.max; // boost +7 -> bass cap +3.5
    expect(lab.loudBassManualDb, isNull);
    expect(lab.loudBassDb, 3.5);
    lab.loudBassManualDb = null; // auto reset
    expect(lab.loudBassDb, 3.5);
  });

  test('profile pic select option + 3 dots Audio Lab inline wiring', () {
    final accountUi = File('lib/ui/account_ui.dart').readAsStringSync();
    final settings = File('lib/data/settings.dart').readAsStringSync();
    final playerParts = File('lib/ui/player_parts.dart').readAsStringSync();
    final labScreen = File('lib/ui/screens/audio_lab_screen.dart').readAsStringSync();
    // Profile pic: picker + persist + avatar mein dikhe.
    expect(settings, contains('profilePhoto'));
    expect(accountUi, contains('Profile photo'));
    expect(accountUi, contains('FileType.image'));
    expect(accountUi, contains('profilePhoto'));
    // 3 dots: inline loudness toggle/mode/boost/bass + pura Audio Lab.
    expect(playerParts, contains('player-audiolab'));
    expect(playerParts, contains('loudBassManualDb'));
    expect(playerParts, contains('Open full Audio Lab'));
    // Audio Lab screen mein bhi bass select.
    expect(labScreen, contains("'Bass'"));
    expect(labScreen, contains('loudBassManualDb'));
  });
}
