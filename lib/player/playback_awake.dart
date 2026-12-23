// Byte © 2026 Apurba Laskar
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Keeps a desktop computer awake while Byte is meant to be playing.
///
/// Windows implements this with a system power request
/// (SetThreadExecutionState ES_SYSTEM_REQUIRED | ES_AWAYMODE_REQUIRED):
/// the display may still turn off, but automatic sleep must not stop the
/// music after a couple of songs. Pause/stop releases the request, so the
/// laptop can sleep normally again. A manual sleep / lid close can still
/// suspend Windows; the runner then reports the resume and [onResume]
/// lets the player re-assert the request and restart a dropped deck.
///
/// Android/iOS already keep background audio alive through the media
/// session / background-audio mode, and web through the audio element, so
/// this only sends anything on desktop.
class PlaybackAwake {
  PlaybackAwake._();

  static const channel = MethodChannel('byte/display');
  static bool _on = false;
  static bool _handlerInstalled = false;

  /// Called when the OS reports it woke from sleep.
  static void Function()? onResume;

  static bool get isOn => _on;

  static bool get _desktop =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux ||
          defaultTargetPlatform == TargetPlatform.macOS);

  /// Test hook: pretend to be a desktop OS (tests run on the host).
  @visibleForTesting
  static bool? desktopOverride;

  static void set(bool on) {
    _installHandler();
    if (on == _on) return;
    _on = on;
    unawaited(_send(on));
  }

  /// Re-send the current state (after sleep/resume the OS request may
  /// have been dropped even though Dart still thinks it is held).
  static void reassert() {
    _installHandler();
    unawaited(_send(_on));
  }

  static Future<void> _send(bool on) async {
    if (!(desktopOverride ?? _desktop)) return;
    try {
      await channel.invokeMethod('keepSystemAwake', on);
    } catch (_) {
      // No native handler on this desktop yet: playback is unchanged.
    }
  }

  static void _installHandler() {
    if (_handlerInstalled) return;
    _handlerInstalled = true;
    channel.setMethodCallHandler((call) async {
      if (call.method == 'powerResume') {
        reassert();
        onResume?.call();
      }
      return null;
    });
  }

  @visibleForTesting
  static void resetForTest() {
    _on = false;
    onResume = null;
    desktopOverride = null;
  }
}
