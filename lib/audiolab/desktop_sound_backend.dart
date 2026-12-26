import 'dart:io' show Platform;

import 'package:byte_desktop_audio/byte_desktop_audio.dart';
import 'package:flutter/foundation.dart';

import 'audio_lab.dart';
import 'mpv_filters.dart';

// Byte © 2026 Apurba Laskar.
//
// 1.4.5: the Audio Lab on Windows and Linux. The computer player runs every
// song through the Audio Lab's filter chain (lib/audiolab/mpv_filters.dart):
// equalizer, preamp, balance, mono, loudness, a short room reverb and
// crossfeed. Speed and pitch are the player's own.
class DesktopSoundBackend extends SoundBackend {
  const DesktopSoundBackend();

  /// 1.4.5.1: the Windows player has no sound filters (any Audio Lab chain
  /// silenced the song there), so on Windows EQ/reverb/etc. show as not
  /// available; speed and pitch still work (the player's own).
  /// 3.0.1: Loudness works on Windows too — not through filters, through
  /// the player's own volume above 100% (boost capped +6 dB, aur boost
  /// on ho toh asal volume par 84.1 (-1.5 dB) ceiling guard, boost 0
  /// par poora 100 — package ka boostedVolume), so
  /// the song can never go silent from a rejected filter chain.
  @override
  SoundCaps get caps => !ByteDesktopAudio.available
      ? SoundCaps.desktopPlain
      : ByteDesktopAudio.filtersSupported
      ? SoundCaps.desktop
      : SoundCaps.desktopPlain.copyWith(pitch: true, keepPitch: true, loudness: true);

  @override
  Future<void> apply(AudioLab lab, Map<String, Object?> config) async {
    // Windows (no filters): loudness boost via player volume. Linux runs
    // the boost inside the filter graph (volume + compressor + limiter),
    // so no extra volume there — that would double-boost.
    await ByteDesktopAudio.setLoudnessBoostDb(
      !ByteDesktopAudio.filtersSupported && lab.loudOn ? lab.loudBoost.clamp(0.0, AudioLab.guardedBoostCapDb) : 0,
    );
    // Bass proportional to the boost: in the filter chain where filters
    // run (Linux, mpv lowshelf before the limiter); on Windows kept with
    // the volume boost (no shelf filter in the bundled player).
    ByteDesktopAudio.setLoudnessBassDb(lab.loudBassDb);
    await ByteDesktopAudio.setEffects(caps.eq ? mpvFilterGraph(lab) : '');
  }

  /// Windows / Linux use this backend (macOS keeps its own player).
  static void register() {
    if (kIsWeb) return;
    if (Platform.isWindows || Platform.isLinux) SoundBackend.override = () => const DesktopSoundBackend();
  }
}
