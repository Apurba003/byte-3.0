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

  /// 4.0.3 (noise): overlap mein dono deck ka sum 1 se upar na jaye —
  /// equal-power beech mein 0.707+0.707=1.414 (+3 dB) limiter ko
  /// phadta tha. Scale 1/max(1, out+in): kinare waisi hi, beech
  /// mein dono aadhe, sum hamesha <= 1.
  static (double, double) normalized(double outV, double inV) {
    final s = 1 / max(1.0, outV + inV);
    return (outV * s, inV * s);
  }

  static (double, double) volumes(double t) {
    final x = t.clamp(0.0, 1.0);
    if (linear) return normalized(1 - x, x);
    return normalized(cos(x * pi / 2), sin(x * pi / 2));
  }
}

/// 4.0.4 Mix ruk-ruk guard: overlap tabhi shuru ho jab bajte
/// (streamed) gaane ka outro hissa buffer mein aa chuka ho — warna
/// dusra deck wahi bandwidth kheench kar pehle ko atka deta hai.
/// Local/downloaded gaane par competition hi nahi. Gate fail ho toh
/// caller overlap skip karke purana silence-trim + gap fallback leta
/// hai, gaana rukta nahi.
bool automixBufferHealthy({required bool streaming, required int bufferedMs, required int endMs}) => !streaming || bufferedMs >= endMs - 1500;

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
  // 4.0.3: loudness pata na ho toh reference maan kar full 1.0 nahi —
  // asal mein loud gaana boost+bass ke saath phat-ta tha. Unknown =
  // 0.71 (-3 dB), figure aate hi asal gain ramp se lagta hai.
  if (loudnessDb == null) return 0.71;
  return pow(10, (-loudnessDb) / 20).toDouble().clamp(0.18, 1.0);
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
    final (outV, inV) = switch (style) {
      MixStyle.crossfade || MixStyle.lowPass || MixStyle.tapeStop || MixStyle.loFi => (o, i),
      // Echo tail: outgoing teen ghate hue echo bumps mein khatam ho,
      // incoming normal crossfade se aaye.
      MixStyle.echoTail => ((1 - x) * (0.72 + 0.28 * cos(x * pi * 6)) * (1 - x * x * 0.35), i),
      // Stutter gate (4.0.3): hard katne ki jagah raised-cosine kinare
      // — achanak 0/1 volume click/pop deta tha. Gate khula hisa
      // 0..0.55, kinare 0.12 chaade naram.
      MixStyle.stutterGate => (o * _gate(x), i),
    };
    return CrossfadePlan.normalized(outV, inV);
  }

  static double _gate(double x) {
    if (x >= 0.92) return 0;
    final p = (x * 8) % 1;
    double rc(double u) => 0.5 - 0.5 * cos(pi * u.clamp(0.0, 1.0));
    if (p < 0.12) return rc(p / 0.12);
    if (p <= 0.43) return 1;
    if (p < 0.55) return 1 - rc((p - 0.43) / 0.12);
    return 0;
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
