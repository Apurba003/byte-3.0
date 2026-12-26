// Byte © 2026 Apurba Laskar
import 'dart:io';

import 'package:byte/player/playback_awake.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

// Apu (23 Dec): Windows par do gaane chalke band — laptop sleep mode mein
// gaya toh app gaana band kar deta tha. Playing ke time system power
// request hold hona chahiye, pause/stop par release, resume par re-assert.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final calls = <Object?>[];

  setUp(() {
    calls.clear();
    PlaybackAwake.resetForTest();
    PlaybackAwake.desktopOverride = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(PlaybackAwake.channel, (call) async {
      if (call.method == 'keepSystemAwake') calls.add(call.arguments);
      return true;
    });
  });

  test('playing holds awake, pause releases, no duplicate sends', () async {
    PlaybackAwake.set(true);
    PlaybackAwake.set(true);
    await Future<void>.delayed(Duration.zero);
    expect(calls, [true]);
    expect(PlaybackAwake.isOn, isTrue);
    PlaybackAwake.set(false);
    PlaybackAwake.set(false);
    await Future<void>.delayed(Duration.zero);
    expect(calls, [true, false]);
    expect(PlaybackAwake.isOn, isFalse);
  });

  test('powerResume re-asserts and notifies the player', () async {
    var resumed = 0;
    PlaybackAwake.onResume = () => resumed++;
    PlaybackAwake.set(true);
    await Future<void>.delayed(Duration.zero);
    expect(calls, [true]);
    // OS -> Dart resume message (Windows runner WM_POWERBROADCAST).
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
      'byte/display',
      const StandardMethodCodec().encodeMethodCall(
          const MethodCall('powerResume')),
      (_) {},
    );
    await Future<void>.delayed(Duration.zero);
    expect(resumed, 1);
    expect(calls, [true, true], reason: 'request re-asserted after sleep');
  });

  test('non-desktop sends nothing (phone/web background already covered)',
      () async {
    PlaybackAwake.desktopOverride = false;
    PlaybackAwake.set(true);
    await Future<void>.delayed(Duration.zero);
    expect(calls, isEmpty);
  });

  test('Windows runner: power request + resume broadcast wired', () {
    final cpp = File('windows/runner/flutter_window.cpp').readAsStringSync();
    expect(cpp, contains('keepSystemAwake'));
    expect(cpp, contains('ES_SYSTEM_REQUIRED'));
    expect(cpp, contains('ES_AWAYMODE_REQUIRED'));
    expect(cpp, contains('ES_CONTINUOUS'));
    expect(cpp, contains('WM_POWERBROADCAST'));
    expect(cpp, contains('powerResume'));
    // Display must be allowed to turn off: no ES_DISPLAY_REQUIRED.
    expect(cpp, isNot(contains('ES_DISPLAY_REQUIRED')));
  });

  test('handler drives it from playing intent', () {
    final dart = File('lib/player/byte_handler.dart').readAsStringSync();
    expect(dart, contains('PlaybackAwake.set(_wantPlaying'));
    expect(dart, contains('PlaybackAwake.onResume'));
  });
}
