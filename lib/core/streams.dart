import 'dart:async';

import 'innertube.dart';
import 'innertube_parse.dart';

/// Quality tiers. [lossless] sabse upar hai (4.0, Apu: lossless
/// provide karo): jaha source asal lossless de (local file, addon,
/// apna server — FLAC/ALAC/WAV) waha wahi bajta hai; online
/// catalogue/YouTube lossy hi dete hain, waha lossless tier ka matlab
/// hai sabse high lossy stream (catalogue 320 AAC, YouTube best
/// Opus/AAC) — label hamesha asal codec/bitrate dikhata hai, fake
/// "Lossless" kabhi nahi. Stutter balance adaptive cap se hai:
/// shuruaat normal/high, stable play par ek-ek notch earn karke
/// high, phir lossless tier tak (byte_handler._adaptive).
enum AudioQuality { low, normal, high, lossless }

class AudioStream {
  final int itag;
  final String url;
  final String mime; // e.g. audio/webm; codecs="opus"
  final int bitrate;
  final int? contentLength;
  final int? durationMs;
  final double? loudnessDb;

  /// Asal sample rate jab source bataye (YouTube audioSampleRate);
  /// pata na ho toh null — stats mein andaza kabhi nahi (4.0.4).
  final int? sampleRate;
  final DateTime expiresAt;
  final String client;
  final String? userAgent;
  const AudioStream({
    required this.itag,
    required this.url,
    required this.mime,
    required this.bitrate,
    this.contentLength,
    this.durationMs,
    this.loudnessDb,
    this.sampleRate,
    required this.expiresAt,
    required this.client,
    this.userAgent,
  });
  bool get isOpus => mime.contains('opus');
  bool get isMp4 => mime.startsWith('audio/mp4');

  /// Asal lossless codec hai kya — sirf mime/codec se, bitrate se
  /// kabhi nahi (320 AAC lossless nahi hota, label sach rahe).
  bool get lossless {
    final m = mime.toLowerCase();
    return m.contains('flac') ||
        m.contains('alac') ||
        m.contains('audio/wav') ||
        m.contains('audio/x-wav') ||
        m.contains('aiff') ||
        m.contains('pcm');
  }

  /// Asal Dolby Atmos sirf jab codec khud bole (E-AC-3 JOC /
  /// AC-4). Plain ec-3/ac-3 surround hai, Atmos nahi — label
  /// sach rahega (4.0.4).
  bool get atmos {
    final m = mime.toLowerCase();
    return m.contains('joc') || m.contains('ac-4') || m.contains('ac4');
  }

  String get codecLabel {
    final m = mime.toLowerCase();
    if (m.contains('flac')) return 'FLAC';
    if (m.contains('alac')) return 'ALAC';
    if (m.contains('wav')) return 'WAV';
    if (m.contains('aiff')) return 'AIFF';
    if (m.contains('ec-3') || m.contains('eac3')) return atmos ? 'E-AC-3 JOC' : 'E-AC-3';
    if (m.contains('ac-4') || m.contains('ac4')) return 'AC-4';
    if (m.contains('ac-3') || m.contains('ac3')) return 'AC-3';
    if (isOpus) return 'Opus';
    if (isMp4) return 'AAC';
    return mime.split(';').first.replaceFirst('audio/', '').toUpperCase();
  }

  /// Sach quality label: "Lossless · FLAC · 1411 kbps" sirf asal
  /// lossless par; lossy par "AAC · 320 kbps" (Lossless shabd nahi).
  String get qualityLabel =>
      '${atmos ? 'Dolby Atmos · ' : lossless ? 'Lossless · ' : ''}$codecLabel · ${(bitrate / 1000).round()} kbps';

  String get extension => lossless
      ? (mime.toLowerCase().contains('flac')
            ? 'flac'
            : mime.toLowerCase().contains('wav')
            ? 'wav'
            : 'm4a')
      : (isMp4 ? 'm4a' : 'webm');
  bool get expired => DateTime.now().isAfter(expiresAt.subtract(const Duration(minutes: 10)));
  @override
  String toString() => 'AudioStream(itag $itag, $mime, ${bitrate ~/ 1000} kbps, $client)';
}

/// Picks the audio stream for a quality. [preferMp4] is required on iOS/Safari
/// (no WebM/Opus there); Android plays both.
AudioStream? pickAudioStream(Map<String, dynamic> player, AudioQuality q, {bool preferMp4 = false, bool preferAtmos = false}) {
  final fmts = (dig(player, ['streamingData', 'adaptiveFormats']) as List? ?? const [])
      .whereType<Map>()
      .where((f) => (f['mimeType'] as String? ?? '').startsWith('audio/') && f['url'] is String)
      .toList();
  if (fmts.isEmpty) return null;
  var pool = fmts;
  if (preferMp4) {
    final mp4 = fmts.where((f) => (f['mimeType'] as String).startsWith('audio/mp4')).toList();
    // 2.0.29: no MP4 on this client = no stream from this client.
    // Handing iOS an Opus link (old fallback) only gives a song that
    // sits at 0:00 forever; the next client may have a real MP4.
    if (mp4.isEmpty) return null;
    pool = mp4;
  }
  // drop DRC / dubbed duplicates when an original exists
  final originals = pool.where((f) => f['isDrc'] != true && !(f['audioTrack'] is Map && (f['audioTrack'] as Map)['audioIsDefault'] == false)).toList();
  if (originals.isNotEmpty) pool = originals;
  pool.sort((a, b) => (a['bitrate'] as num? ?? 0).compareTo(b['bitrate'] as num? ?? 0));
  final Map f = switch (q) {
    AudioQuality.low => pool.first,
    // Lossless tier: source jo sabse high de wahi (YouTube par asal
    // lossless hota hi nahi — best lossy, label sach).
    AudioQuality.high || AudioQuality.lossless => bestAudioFormat(pool, preferAtmos: preferAtmos),
    AudioQuality.normal => pool.lastWhere((f) => (f['bitrate'] as num? ?? 0) <= 140000, orElse: () => pool.first),
  };
  final url = f['url'] as String;
  final exp = int.tryParse(Uri.parse(url).queryParameters['expire'] ?? '');
  final client = player['_client'] as String? ?? '';
  return AudioStream(
    itag: (f['itag'] as num).toInt(),
    url: url,
    mime: f['mimeType'] as String,
    bitrate: (f['bitrate'] as num? ?? 0).toInt(),
    contentLength: int.tryParse('${f['contentLength'] ?? ''}'),
    durationMs: int.tryParse('${f['approxDurationMs'] ?? ''}'),
    loudnessDb: (f['loudnessDb'] as num?)?.toDouble(),
    sampleRate: int.tryParse('${f['audioSampleRate'] ?? ''}'),
    expiresAt: exp != null ? DateTime.fromMillisecondsSinceEpoch(exp * 1000) : DateTime.now().add(const Duration(hours: 5)),
    client: client,
    userAgent: switch (client) {
      'IOS' => iosClient.userAgent,
      'ANDROID_VR' => androidVr.userAgent,
      'ANDROID_MUSIC' => androidMusic.userAgent,
      'WEB_REMIX' => webRemix.userAgent,
      _ => visionOs.userAgent,
    },
  );
}

/// Best audio: the highest-quality audio-only stream the source offers
/// (2.0.28, Apu: sabse high quality). Ranked by bitrate with a small Opus
/// bonus (Opus sounds better than AAC at the same bitrate, so Opus 160
/// beats AAC 160, but a real 256/320 stream always wins over 160).
Map bestAudioFormat(List<Map> pool, {bool preferAtmos = false}) {
  double score(Map f) {
    final b = (f['bitrate'] as num? ?? 0).toDouble();
    final mime = (f['mimeType'] as String? ?? '').toLowerCase();
    final opus = mime.contains('opus');
    // Asal lossless format mile toh wahi sabse upar (bitrate jo bhi ho).
    final lossless =
        mime.contains('flac') || mime.contains('alac') || mime.contains('wav') || mime.contains('aiff');
    // 4.0.4 legal fetch: source asal Atmos (JOC/AC-4) ya surround
    // (ec-3) de aur user ne Atmos on kiya ho toh wahi fetch karo;
    // label codec se sach banta hai, plain ec-3 Atmos nahi kehlata.
    final atmosDeclared = mime.contains('joc') || mime.contains('ac-4') || mime.contains('ac4');
    final surround = atmosDeclared || mime.contains('ec-3') || mime.contains('eac3');
    // Sample rate tie-break: 48 kHz wala 44.1 se aage, bitrate ke
    // andar hi (chhota bonus, asli bitrate farak ko nahi kaatta).
    final rate = double.tryParse('${f['audioSampleRate'] ?? ''}') ?? 44100;
    final rateBonus = (rate / 44100).clamp(1.0, 1.09);
    return (preferAtmos && atmosDeclared ? 20000000 : lossless ? 10000000 : preferAtmos && surround ? 5000000 : 0) +
        b * (opus ? 1.15 : 1.0) * rateBonus;
  }

  Map best = pool.first;
  for (final f in pool) {
    if (score(f) > score(best)) best = f;
  }
  return best;
}

/// Under this a "Best" stream counts as a low fallback (worth one more try on the main client).
const lowBitrate = 100000;

/// 4.0.4 source race (Apu: fast stable source pehle, slow par atke
/// mat raho): [preferred] (catalogue CDN — stable) aur [other]
/// (YouTube backup) parallel chalte hain. Preferred pehle aaye toh
/// wahi; other pehle aaye toh preferred ko [grace] ka mauka, phir
/// other hi bajega — gaana slow source ke intezaar mein nahi rukta.
/// Ek fail/null ho toh dusra; dono fail toh null (caller fallback).
/// [onDecide] winner pakka hote hi bulaata hai taaki haarne wala
/// late source apne side-effect (stats note) na kare.
Future<T?> racePreferred<T>(
  Future<T?> preferred,
  Future<T?> other, {
  Duration grace = const Duration(milliseconds: 1200),
  void Function()? onDecide,
}) async {
  T? prefVal;
  T? otherVal;
  var prefDone = false;
  final prefF = preferred.then((v) {
    prefVal = v;
    prefDone = true;
    return 'pref';
  }, onError: (_) {
    prefDone = true;
    return 'pref';
  });
  final otherF = other.then((v) {
    otherVal = v;
    return 'other';
  }, onError: (_) {
    return 'other';
  });
  final first = await Future.any([prefF, otherF]);
  if (first == 'pref') {
    if (prefVal != null) {
      onDecide?.call();
      return prefVal;
    }
    await otherF;
    onDecide?.call();
    return otherVal;
  }
  if (otherVal == null) {
    await prefF;
    onDecide?.call();
    return prefVal;
  }
  // Other pehle: preferred ko grace do, phir other hi sahi.
  if (!prefDone) {
    await prefF.timeout(grace, onTimeout: () => 'pref');
  }
  onDecide?.call();
  return prefDone && prefVal != null ? prefVal : otherVal;
}

class StreamResolver {
  final InnerTube yt;

  /// Settings Dolby Atmos on + output capable (services wire karta
  /// hai): source asal Atmos/surround de toh wahi fetch karo.
  bool Function() preferAtmos = () => false;
  final Map<String, (AudioQuality, bool, AudioStream)> _cache = {};
  final Duration retryPause;

  /// One client that never answers must not hold the song hostage
  /// (2.0.29: pehla source hang = gaana 0:00 par atka). Tests shorten.
  Duration clientTimeout = const Duration(seconds: 6);

  /// Cap on the highest-quality sweep across clients. Whatever better
  /// stream arrived inside the cap is kept; the sweep never blocks
  /// play past it. Tests shorten. (3.0: 4s -> 2.5s — catalogue pehla
  /// source hai, YouTube backup hai; backup mein start speed marginal
  /// quality se zyada zaroori hai.)
  Duration sweepTimeout = const Duration(milliseconds: 2500);

  /// Overall cap for one resolve (all clients/attempts/probes):
  /// gaana loading par atka na rahe (2.0.30; 3.0 mein 18s -> 12s,
  /// recovery ka dusra service jaldi mile). Tests shorten.
  Duration resolveDeadline = const Duration(seconds: 12);
  StreamResolver(this.yt, {this.retryPause = const Duration(milliseconds: 300)});

  /// Resolves a playable audio stream. Each candidate client's stream is
  /// probed past its first megabyte (where YouTube cuts off streams that
  /// need tokens Byte can't make), so the player only ever gets one that
  /// will play to the end.
  ///
  /// [avoid] names clients whose stream just failed mid-song: they're tried last.
  Future<AudioStream> resolve(String videoId, AudioQuality q, {bool preferMp4 = false, bool probe = true, Set<String> avoid = const {}}) async {
    final c = _cache[videoId];
    // (an Opus stream cached for Android must not be handed to an iPhone player)
    // A cached low fallback (itag 139, 50 kbps) is never served again
    // for a Best request: re-resolve, another client may answer now.
    // 3.0 adaptive: cap neeche gaya (stall) toh cached stream tab bhi
    // chalega jab uska bitrate naye cap ke andar ho — quality badalne
    // par poora re-resolve gaane ki shuruaat dheemi karta tha. Cap se
    // upar wala cached stream nahi chalega (wahi stall repeat hoga).
    final capBitrate = switch (q) {
      AudioQuality.low => 100000,
      AudioQuality.normal => 170000,
      AudioQuality.high || AudioQuality.lossless => 1 << 30,
    };
    if (avoid.isEmpty &&
        c != null &&
        c.$3.bitrate <= capBitrate &&
        (c.$2 == preferMp4 || c.$3.isMp4) &&
        !c.$3.expired &&
        // 50 kbps wala last-resort normal/high par cache se na baje:
        // behtar client ab jawab de sakta hai, re-resolve karo.
        !(q != AudioQuality.low && c.$3.bitrate < lowBitrate) &&
        // 4.0: adaptive start ka cached normal stream high/lossless
        // earn hone ke baad na chipke — behtar stream ke liye
        // re-resolve (sweep) karo jab cached 200 kbps se neeche ho.
        !(q.index >= AudioQuality.high.index &&
            c.$1.index < q.index &&
            c.$3.bitrate < 200000 &&
            !c.$3.lossless)) return c.$3;
    Object? lastError;
    final deadlineAt =
        DateTime.now().millisecondsSinceEpoch + resolveDeadline.inMilliseconds;
    Duration remaining() => Duration(
        milliseconds:
            deadlineAt - DateTime.now().millisecondsSinceEpoch);
    Duration capped(Duration d) {
      final r = remaining();
      return r < d ? (r.isNegative ? Duration.zero : r) : d;
    }

    final order = [...playerClients.where((c) => !avoid.contains(c.name)), ...playerClients.where((c) => avoid.contains(c.name))];
    for (final client in order) {
      if (remaining() <= Duration.zero) {
        throw TimeoutException('stream resolve deadline', resolveDeadline);
      }
      // A network hiccup on the good client must not push playback onto a
      // client whose streams stop after 1 MB: each client gets a second try.
      for (var attempt = 0; attempt < 2; attempt++) {
        try {
          final p = await yt.player(videoId, clients: [client]).timeout(capped(clientTimeout));
          final s = pickAudioStream(p, q, preferMp4: preferMp4, preferAtmos: preferAtmos());
          if (s == null) break;
          if (probe) {
            final whole = await _servesWholeFile(s, budget: remaining());
            if (whole == false) {
              lastError = StateError('stream from ${client.name} stops after the first part');
              break;
            }
            // whole == null ("couldn't tell", e.g. range requests
            // answered oddly through the web proxy) must not veto
            // the stream: retrying every client the same way ended
            // with no song at all (2.0.29). Only a proven cut-off
            // (false, above) rejects; load recovery covers the rest.
          }
          // 2.0.28 highest quality: the first client answering used to
          // win even at 128-160 kbps while another client had 256.
          // Below 200 kbps, quickly ask the other clients and keep the
          // best (deadline-capped so a slow network still starts fast
          // on the stream already in hand).
          if (q.index >= AudioQuality.high.index && s.bitrate < 200000 && !s.lossless) {
            var best = s;
            // Ask the other clients in parallel, not one by one: most
            // songs top out at 160, so a sequential sweep would delay
            // every song start hunting for a 256 that may not exist.
            // 2.0.29: collect answers as they land and keep whatever
            // arrived by the deadline — the old Future.wait timeout
            // threw away a good itag 140 because one other client
            // hung, leaving iPhone with the 50 kbps itag 139. And a
            // probe that merely "couldn't tell" (null, e.g. the web
            // proxy answering range requests oddly) no longer vetoes
            // a clearly better stream; only a proven cut-off does.
            final others = order.where((c) => c != client && !avoid.contains(c.name)).toList();
            var pending = others.length;
            var sweepLive = true;
            final done = Completer<void>();
            for (final other in others) {
              () async {
                try {
                  // Late sweep answers must not keep eating bandwidth
                  // after the cap: their request timeout IS the cap.
                  final p2 = await yt
                      .player(videoId, clients: [other])
                      .timeout(capped(sweepTimeout));
                  if (!sweepLive) return;
                  final s2 = pickAudioStream(p2, q, preferMp4: preferMp4, preferAtmos: preferAtmos());
                  if (s2 != null &&
                      s2.bitrate > best.bitrate &&
                      (!probe ||
                          await _servesWholeFile(s2, budget: remaining()) !=
                              false) &&
                      sweepLive &&
                      s2.bitrate > best.bitrate) {
                    best = s2;
                  }
                } catch (_) {}
                if (--pending == 0 && !done.isCompleted) done.complete();
              }();
            }
            if (pending > 0) {
              await done.future.timeout(capped(sweepTimeout),
                  onTimeout: () {});
            }
            sweepLive = false;
            // The 50 kbps last resort is played, never cached: the
            // next tap/retry re-resolves instead of replaying it.
            if (best.bitrate >= lowBitrate) {
              _cache[videoId] = (q, preferMp4, best);
              if (_cache.length > 200) _cache.remove(_cache.keys.first);
            }
            return best;
          }
          _cache[videoId] = (q, preferMp4, s);
          if (_cache.length > 200) _cache.remove(_cache.keys.first);
          return s;
        } catch (e) {
          lastError = e;
          await Future<void>.delayed(capped(retryPause));
        }
      }
    }
    throw lastError ?? StateError('No audio stream for $videoId');
  }

  /// true = plays to the end, false = cut off partway, null = couldn't tell.
  /// Probes just past 1 MB (where token-less streams get cut), the middle
  /// and the tail — a tail-only probe passed streams that died mid-song.
  Future<bool?> _servesWholeFile(AudioStream s, {Duration? budget}) async {
    final len = s.contentLength;
    if (len == null) return true;
    // 2.0.29: small files used to skip the probe entirely — the dead
    // 1.2 MB itag 139 link passed unchecked and sat at 0:00. Probe
    // the tail at least; a refused tail means the link is dead.
    final spots = (len < 1500000
            ? <int>{len - 2048}
            : <int>{1 << 20, len ~/ 2, len - 2048})
        .where((o) => o > 0 && o < len - 1024)
        .toList()
      ..sort();
    if (spots.isEmpty) return true;
    final probeDeadline = budget == null
        ? null
        : DateTime.now().millisecondsSinceEpoch + budget.inMilliseconds;
    var probeTimeout = const Duration(seconds: 5);
    if (probeDeadline != null) {
      final left = probeDeadline - DateTime.now().millisecondsSinceEpoch;
      if (left <= 0) return null;
      if (left < probeTimeout.inMilliseconds) {
        probeTimeout = Duration(milliseconds: left);
      }
    }
    // 3.0: teeno spots parallel — sequential probe backup service ki
    // shuruaat mein seconds jodta tha. Verdict waisa hi: koi proven
    // cut-off (403/404/410) = false, koi inconclusive = null, sab
    // theek = true.
    final verdicts = await Future.wait([
      for (final start in spots)
        () async {
          try {
            final r = await yt.net.get(
              Uri.parse('${s.url}&range=$start-${start + 2047}'),
              headers:
                  s.userAgent == null ? const {} : {'User-Agent': s.userAgent!},
              timeout: probeTimeout,
            );
            if (r.status == 403 || r.status == 404 || r.status == 410)
              return false;
            if (r.status != 200 && r.status != 206) return null;
            return true;
          } catch (_) {
            return null;
          }
        }(),
    ]);
    if (verdicts.contains(false)) return false;
    if (verdicts.contains(null)) return null;
    return true;
  }

  void forget(String videoId) => _cache.remove(videoId);

  /// The stream already resolved for [videoId], if any.
  AudioStream? cached(String videoId) => _cache[videoId]?.$3;
}
