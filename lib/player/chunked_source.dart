// just_audio's stream source API is marked experimental; the version is pinned.
// ignore_for_file: experimental_member_use
import 'dart:async';
import 'dart:io';

import 'package:just_audio/just_audio.dart';

/// Plays a YouTube stream by fetching it in bounded pieces.
///
/// The server paces an open-ended download to about playback speed, so a
/// single long request has no slack: one hiccup on mobile data and the
/// player runs dry halfway through the song. Asking for the file a piece at a
/// time (each piece arrives at full speed) keeps a buffer ahead, and a piece
/// that fails on the network is simply asked for again. An HTTP refusal (403,
/// an expired link) is passed on so the player fetches a fresh link.
class ChunkedHttpSource extends StreamAudioSource {
  final Uri url;
  final int length;
  final String mime;
  final String? userAgent;

  /// Bytes per request.
  final int chunk;

  /// Tries per piece on network errors.
  final int tries;

  /// Opens connections (tests swap it).
  final HttpClient Function() clientFactory;

  ChunkedHttpSource(
    this.url, {
    required this.length,
    required this.mime,
    this.userAgent,
    this.chunk = 1 << 18, // 4.0.4: 256 KB piece — pipeline mein pehla byte jaldi, fail hissa bhi jaldi dobara
    this.tries = 6,
    HttpClient Function()? client,
    super.tag,
  }) : clientFactory = client ?? HttpClient.new;

  String get _contentType {
    final i = mime.indexOf(';');
    return (i < 0 ? mime : mime.substring(0, i)).trim();
  }

  @override
  Future<StreamAudioResponse> request([int? start, int? end]) async {
    final from = (start ?? 0).clamp(0, length);
    final to = (end ?? length).clamp(from, length);
    return StreamAudioResponse(
      rangeRequestsSupported: true,
      sourceLength: start != null || end != null ? length : null,
      contentLength: to - from,
      offset: start != null ? from : null,
      contentType: _contentType,
      stream: pieces(from, to),
    );
  }

  /// The bytes [from]..[to] (exclusive), fetched piece by piece.
  /// 4.0.4 (ruk-ruk): do piece pipeline — agla piece peeche se
  /// pehle hi fetch hota rehta hai jab current piece player ko
  /// ja raha hai, isliye piece boundary par request latency ka
  /// gap nahi aata (head-of-line). Sirf 206 accepted hai — 200
  /// (range ignore) matlab server poori file bhej raha hai, use
  /// skip/drain karne mein bandwidth aur samay dono barbaad;
  /// refusal par fresh link / plain fallback aata hai.
  Stream<List<int>> pieces(int from, int to) {
    final http = clientFactory()..connectionTimeout = const Duration(seconds: 7);
    var cancelled = false;
    var buffered = 0;
    late StreamController<List<int>> ctl;

    /// Ek piece [at]..[last] poora laakar do; network error par
    /// wahi se dobara jaha tak aa chuka hai. Refusal upar jata hai.
    Future<List<int>> fetchPiece(int at, int last) async {
      final out = <int>[];
      var attempt = 0;
      while (true) {
        attempt++;
        try {
          final req = await http.getUrl(url);
          if (userAgent != null) req.headers.set(HttpHeaders.userAgentHeader, userAgent!);
          req.headers.set(HttpHeaders.rangeHeader, 'bytes=${at + out.length}-$last');
          final res = await req.close().timeout(const Duration(seconds: 8));
          if (res.statusCode != 206) {
            unawaited(res.listen((_) {}, onError: (_) {}).cancel());
            throw StreamRefused(res.statusCode);
          }
          await for (final data in res.timeout(const Duration(seconds: 7))) {
            if (cancelled) return out;
            final room = last + 1 - (at + out.length);
            if (room <= 0) break;
            out.addAll(data.length > room ? data.sublist(0, room) : data);
          }
          if (out.isEmpty) throw const SocketException('empty piece');
          return out;
        } on StreamRefused {
          rethrow;
        } catch (_) {
          if (cancelled) return out;
          if (attempt >= tries) rethrow;
          await Future<void>.delayed(Duration(milliseconds: 300 * attempt));
        }
      }
    }

    Future<void> produce() async {
      try {
        var at = from;
        // Pipeline: do piece ek saath fetch — ek player ko ja raha
        // hai, dusra peeche aa raha hai. Boundary par request
        // latency ka gap kabhi nahi.
        final inFlight = <Future<List<int>>>[];
        var fetchAt = from;
        void topUp() {
          while (inFlight.length < 2 && fetchAt < to) {
            final last = (fetchAt + chunk).clamp(fetchAt, to) - 1;
            inFlight.add(fetchPiece(fetchAt, last));
            fetchAt = last + 1;
          }
        }

        topUp();
        while (at < to && !cancelled) {
          final bytes = await inFlight.removeAt(0);
          if (cancelled) return;
          if (bytes.isEmpty) throw const SocketException('empty piece');
          // Server ne chhota piece diya ho toh pipeline ki agli
          // range galat ho jayegi — wahi se dobara shuru karo.
          if (bytes.length < chunk && at + bytes.length < to) {
            inFlight.clear();
            fetchAt = at + bytes.length;
          }
          topUp();
          final nextAt = at + bytes.length;
          // Consumer se ek piece se zyada aage mat bhago
          // (memory/bandwidth), par pipeline peeche chalta rahe.
          while (buffered > chunk && !cancelled) {
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
          if (cancelled) return;
          buffered += bytes.length;
          ctl.add(bytes);
          at = nextAt;
        }
        if (!cancelled) await ctl.close();
      } catch (e, st) {
        if (!cancelled) ctl.addError(e, st);
        if (!cancelled) await ctl.close();
      } finally {
        http.close(force: true);
      }
    }

    ctl = StreamController<List<int>>(
      onListen: () => unawaited(produce()),
      onCancel: () {
        cancelled = true;
        http.close(force: true);
      },
    );
    // Consumer jitna padhe, buffered utna ghate — prefetch gate isi se.
    return ctl.stream.map((d) {
      buffered -= d.length;
      return d;
    });
  }
}

/// The server refused the link (403 / 410 …): it needs a fresh one.
class StreamRefused implements Exception {
  final int status;
  const StreamRefused(this.status);
  @override
  String toString() => 'Response code: $status';
}


/// 4.0.2: catalogue link ki asal length (range probe bytes=0-0) —
/// catalogue pehla source hai sab platform par, par pehle plain URI
/// bajta tha: ek lambi request, net hiccup = ruk-ruk, koi piece
/// retry nahi. Length mile toh wahi link ChunkedHttpSource se
/// bajta hai (YouTube backup jaisa). Fail ho toh null — plain URI
/// fallback, gaana kabhi probe ki wajah se nahi rukta.
Future<int?> probeContentLength(Uri url, {String? userAgent}) async {
  final http = HttpClient()..connectionTimeout = const Duration(seconds: 6);
  try {
    final req = await http.getUrl(url).timeout(const Duration(seconds: 6));
    if (userAgent != null) req.headers.set(HttpHeaders.userAgentHeader, userAgent);
    req.headers.set(HttpHeaders.rangeHeader, 'bytes=0-0');
    final res = await req.close().timeout(const Duration(seconds: 6));
    final cr = res.headers.value(HttpHeaders.contentRangeHeader);
    // 4.0.3: sirf 206 accepted. 200 aaye toh drain NAHI — poori file
    // kheench kar probe karna hi ruk-ruk tha; abort karke plain URI
    // fallback (finally mein force close).
    if (res.statusCode != 206) {
      unawaited(res.listen((_) {}, onError: (_) {}).cancel());
      return null;
    }
    unawaited(res.listen((_) {}, onError: (_) {}).cancel());
    if (cr != null) {
      final m = RegExp(r'/(\d+)$').firstMatch(cr.trim());
      if (m != null) return int.parse(m.group(1)!);
    }
    return null;
  } catch (_) {
    return null;
  } finally {
    http.close(force: true);
  }
}
