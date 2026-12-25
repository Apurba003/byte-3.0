import 'dart:math';

/// When and how two tracks overlap. Pure maths, unit-tested.
class CrossfadePlan {
  /// Seconds of overlap requested by the user (0 = gapless hand-off).
  final double seconds;
  const CrossfadePlan(this.seconds);

  /// Overlap actually used for a track of [trackMs]: never more than a third
  /// of the track, so short songs still get heard.
  int effectiveMs(int trackMs) {
    if (seconds <= 0 || trackMs <= 0) return 0;
    return min((seconds * 1000).round(), trackMs ~/ 3);
  }

  /// Position (ms into the current track) at which the next one starts.
  int startNextAt(int trackMs) => trackMs - effectiveMs(trackMs);

  /// When to begin preparing (resolving + buffering) the next track.
  int prepareAt(int trackMs) => max(0, startNextAt(trackMs) - 20000);

  /// Equal-power volumes (outgoing, incoming) at [t] 0..1 through the fade.
  /// Audio Lab → Transition → Blend style "Straight": a linear fade.
  static bool linear = false;

  static (double, double) volumes(double t) {
    final x = t.clamp(0.0, 1.0);
    if (linear) return (1 - x, x);
    return (cos(x * pi / 2), sin(x * pi / 2));
  }
}

/// Sleep timer fade: full volume until the last [fadeMs], then down to zero.
double sleepFadeVolume(int remainingMs, {int fadeMs = 10000}) {
  if (remainingMs <= 0) return 0;
  if (remainingMs >= fadeMs) return 1;
  return remainingMs / fadeMs;
}

/// Loudness normalisation gain from YouTube's per-track loudness (dB above
/// its reference), no headroom shaved off: a reference-level song plays at
/// full 1.0 (web loudness), a quiet song is boosted back to 1.0, and a
/// loud song is turned down. (3.0.1: Apu — Windows/Android songs sounded
/// quiet; the old 1 dB headroom is gone. Same formula everywhere, gain
/// never above 1.0 so nothing clips; extra loudness is the Audio Lab
/// Loudness boost, which runs through a limiter on Android/Linux and a
/// capped player-volume boost on Windows.) Unknown loudness is treated
/// as reference level.
double normalisationGain(double? loudnessDb) {
  final db = loudnessDb ?? 0;
  return pow(10, (-db) / 20).toDouble().clamp(0.18, 1.0);
}

/// 4.0 MixIt transition styles (Byte © 2026 Apurba Laskar; feature feel
/// Mochy jaisa, math apni): outgoing/incoming volume, low-cut aur speed
/// har style ke liye. byte_handler ka fade tick yahi use karta hai, isliye
/// manual crossfade aur Automix dono par style asal mein sunai deta hai.
enum MixStyle { crossfade, lowPass, echoTail, tapeStop, stutterGate, loFi }

class MixStyleMath {
  /// (outgoing, incoming) volume 0..1 par [t] 0..1.
  static (double, double) volumes(MixStyle style, double t) {
    final x = t.clamp(0.0, 1.0).toDouble();
    final (o, i) = CrossfadePlan.volumes(x);
    return switch (style) {
      MixStyle.crossfade || MixStyle.lowPass || MixStyle.tapeStop || MixStyle.loFi => (o, i),
      // Echo tail: outgoing teen ghate hue echo bumps mein khatam ho,
      // incoming normal crossfade se aaye.
      MixStyle.echoTail => ((1 - x) * (0.72 + 0.28 * cos(x * pi * 6)) * (1 - x * x * 0.35), i),
      // Stutter gate: outgoing beat par kat-kat ke band ho (8 gate),
      // aakhri gate ke baad saaf khatam.
      MixStyle.stutterGate => ((x >= 0.92 || (x * 8) % 1 > 0.55) ? 0.0 : o, i),
    };
  }

  /// (outgoing, incoming) low-cut amount 0..1 (deck EQ se muffle).
  /// Sirf low-pass style mein; baaki mein bass swap apna kaam kare.
  static (double, double) lowCut(MixStyle style, double t) {
    final x = t.clamp(0.0, 1.0).toDouble();
    return switch (style) {
      MixStyle.lowPass => (x, 1 - x),
      // Lo-fi: purana gaana tez muffle (radio jaisa), naya saaf khule.
      MixStyle.loFi => (0.9 * x, 0.9 * (1 - x)),
      _ => (0.0, 0.0),
    };
  }

  /// Outgoing speed factor: tape stop mein gaana rukne jaisa girta hai
  /// (speed ke saath pitch bhi, handler dono lagata hai).
  static double outSpeed(MixStyle style, double t) {
    final x = t.clamp(0.0, 1.0).toDouble();
    return switch (style) {
      MixStyle.tapeStop => max(0.25, 1 - 0.75 * x * x),
      // Lo-fi: halki speed/pitch girawat, tape-stop jitni tez nahi.
      MixStyle.loFi => 1 - 0.08 * x,
      _ => 1.0,
    };
  }
}
