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
    this.chunk = 1 << 20, // 4.0.2: 1 MB piece — fail hua hissa jaldi dobara, buffer slack waisa hi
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
  /// 4.0.3 (ruk-ruk): producer consumer se ek piece aage tak prefetch
  /// karta hai (buffered bytes > chunk ho toh rukta hai), taaki piece
  /// boundary par player ko network ka wait na karna pade. Sirf 206
  /// accepted hai — 200 (range ignore) matlab server poori file bhej
  /// raha hai, use skip/drain karne mein bandwidth aur samay dono
  /// barbaad; refusal par fresh link / plain fallback aata hai.
  Stream<List<int>> pieces(int from, int to) {
    final http = clientFactory()..connectionTimeout = const Duration(seconds: 7);
    var cancelled = false;
    var buffered = 0;
    late StreamController<List<int>> ctl;
    Future<void> produce() async {
      try {
        var at = from;
        while (at < to && !cancelled) {
          // Ek piece se zyada aage mat bhago (memory/bandwidth), par
          // agla piece pehle se laakar rakho — boundary par gap nahi.
          while (buffered > chunk && !cancelled) {
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
          if (cancelled) return;
          final last = (at + chunk).clamp(at, to) - 1;
          var attempt = 0;
          while (true) {
            attempt++;
            var got = 0;
            try {
              final req = await http.getUrl(url);
              if (userAgent != null) req.headers.set(HttpHeaders.userAgentHeader, userAgent!);
              req.headers.set(HttpHeaders.rangeHeader, 'bytes=$at-$last');
              final res = await req.close().timeout(const Duration(seconds: 8));
              if (res.statusCode != 206) {
                // 200 samet har non-206 refusal: drain NAHI (poori file
                // kheenchna ruk-ruk ki jad tha), connection band karo.
                unawaited(res.listen((_) {}, onError: (_) {}).cancel());
                throw StreamRefused(res.statusCode);
              }
              await for (final data in res.timeout(const Duration(seconds: 7))) {
                if (cancelled) return;
                var d = data;
                final room = last + 1 - (at + got);
                if (room <= 0) break;
                if (d.length > room) d = d.sublist(0, room);
                got += d.length;
                buffered += d.length;
                ctl.add(d);
              }
              at += got;
              if (got == 0) throw const SocketException('empty piece');
              break;
            } on StreamRefused {
              rethrow;
            } catch (_) {
              at += got; // keep what arrived
              if (cancelled) return;
              if (attempt >= tries) rethrow;
              await Future<void>.delayed(Duration(milliseconds: 300 * attempt));
            }
          }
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
