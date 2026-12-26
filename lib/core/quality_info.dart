// © 2026 Apurba Laskar
// 4.0.4: BitChord-feel quality features, original implementation
// (koi code copy nahi). Do kaam: (1) mid-song quality upgrade ka
// faisla — gaana fast start, buffer healthy ho aur behtar source
// mile toh wahi spot se upgrade; (2) stats-for-nerds / quality
// badge ka sach label — codec, bitrate, sample rate, bit depth,
// source, sirf jo asal mein pata hai. Fake lossless kabhi nahi:
// online catalogue max AAC 320, YouTube ~256, dono lossy hain.
import 'streams.dart' show AudioQuality;

/// Bajti stream kis tier ki hai, asal bitrate/codec se (maangi
/// quality se nahi). Catalogue 320 AAC = high tier; lossless tier
/// par bhi wahi 320 milta hai, isliye lossless sirf asal lossless
/// codec par hi banta hai.
AudioQuality tierForStream({required int bitrate, required bool lossless}) {
  if (lossless) return AudioQuality.lossless;
  if (bitrate >= 240000) return AudioQuality.high;
  if (bitrate >= 110000) return AudioQuality.normal;
  return AudioQuality.low;
}

/// Candidate asal mein behtar hai kya — switch tabhi, warna bajta
/// gaana chhedo hi mat (ruk-ruk ka risk bina fayde ke nahi).
/// Lossless candidate lossy current se hamesha behtar; lossy
/// candidate ko kam se kam ~25% zyada bitrate chahiye (160 -> 320
/// haan, 160 -> 170 nahi).
bool isBetterQuality({
  required int currentBitrate,
  required bool currentLossless,
  required int candidateBitrate,
  required bool candidateLossless,
}) {
  if (candidateLossless && !currentLossless) return true;
  if (currentLossless) return false;
  if (currentBitrate <= 0) return candidateBitrate > 0;
  return candidateBitrate >= currentBitrate * 1.25;
}

/// Mid-song upgrade ka gate. Sab shartein ek saath: user ceiling
/// (per-network) bajti quality se upar ho, adaptive cap earn ho
/// chuka ho (stable play ka saboot), buffer healthy ho, gaana
/// itna bacha ho ki switch ka fayda mile, is gaane mein pehle
/// upgrade try na hua ho, koi rebuffer episode na hua ho.
class QualityUpgradePolicy {
  // 4.0.4 stutter-first: mid-song switch khud ek chhota pause hai,
  // isliye sirf tab jab net asal mein tez saabit ho — 90 s buffer
  // aage ya poora gaana buffer mein. Marginal net par quality
  // agle gaane se badhegi, bajta gaana kabhi nahi rukega.
  static const minPlayedMs = 30000;
  static const minBufferAheadMs = 90000;
  static const minRemainingMs = 45000;

  /// Upgrade target tier, ya null = abhi nahi.
  static AudioQuality? decide({
    required bool enabled,
    required AudioQuality ceiling,
    required AudioQuality? earnedCap,
    required int currentBitrate,
    required bool currentLossless,
    required bool streamed,
    required bool playing,
    required bool buffering,
    required int playedMs,
    required int bufferAheadMs,
    required int? remainingMs,
    required int rebufferEpisodes,
    required bool alreadyTried,
    required bool cooldown,
  }) {
    if (!enabled || alreadyTried || cooldown) return null;
    if (!streamed || !playing || buffering) return null;
    if (rebufferEpisodes > 0) return null;
    if (playedMs < minPlayedMs) return null;
    if (remainingMs != null && remainingMs < minRemainingMs) return null;
    // Buffer healthy: 90 s aage, ya gaana poora buffer ho chuka
    // (remaining se zyada buffer = aakhir tak haath mein).
    final bufferedToEnd =
        remainingMs != null && bufferAheadMs >= remainingMs - 3000;
    if (bufferAheadMs < minBufferAheadMs && !bufferedToEnd) return null;
    final cap = earnedCap ?? AudioQuality.normal;
    final target = ceiling.index <= cap.index ? ceiling : cap;
    final currentTier = tierForStream(
      bitrate: currentBitrate,
      lossless: currentLossless,
    );
    if (target.index <= currentTier.index) return null;
    return target;
  }
}

String _khz(int hz) =>
    '${(hz / 1000).toStringAsFixed(hz % 1000 == 0 ? 0 : 1)} kHz';

/// Stats-for-nerds ek line: "AAC · 320 kbps · 44.1 kHz · Online"
/// ya asal lossless par "Lossless · FLAC · 24-bit/96 kHz ·
/// 1411 kbps · Addon". Jo field pata nahi, woh line mein hai hi
/// nahi — sample rate / bit depth kabhi andaze se nahi bharte.
/// "Lossless" shabd sirf [lossless] asal codec par.
String nerdStatsLine({
  required String? codec,
  required bool lossless,
  bool atmos = false,
  int? bitrate,
  int? sampleRate,
  int? bitDepth,
  String? source,
}) {
  final parts = <String>[
    // 4.0.4: "Dolby Atmos" sirf asal Atmos codec (E-AC-3 JOC /
    // AC-4 / TrueHD Atmos) par; plain E-AC-3 Atmos nahi hota.
    if (atmos) 'Dolby Atmos',
    if (lossless) 'Lossless',
    if (codec != null && codec.isNotEmpty) codec.toUpperCase(),
    if (bitDepth != null && sampleRate != null)
      '$bitDepth-bit/${_khz(sampleRate)}'
    else if (bitDepth != null)
      '$bitDepth-bit'
    else if (sampleRate != null)
      _khz(sampleRate),
    if (bitrate != null && bitrate > 0) '${(bitrate / 1000).round()} kbps',
    if (source != null && source.isNotEmpty) source,
  ];
  return parts.join(' · ');
}

/// Player ka chhota quality badge: asal codec + bitrate, lossless
/// sirf asal par. "AAC 320", "Opus 160", "FLAC Lossless".
String qualityBadgeLabel({
  required String? codec,
  required bool lossless,
  bool atmos = false,
  int? bitrate,
}) {
  if (atmos) return 'Dolby Atmos';
  final c = (codec == null || codec.isEmpty) ? null : codec.toUpperCase();
  if (lossless) return c == null ? 'Lossless' : '$c Lossless';
  if (c == null) return '';
  return bitrate != null && bitrate > 0 ? '$c ${(bitrate / 1000).round()}' : c;
}
