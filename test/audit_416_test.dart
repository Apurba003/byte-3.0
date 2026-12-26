// © 2026 Apurba Laskar
// 4.0.4 stutter-first (Apu video: 4.0.3 par bhi ruk-ruk) +
// source ranking speed/stability pehle:
// - earn cycle toota: 2 stable gaane = ek notch, ceiling se upar
//   nahi; downgrade seedha normal + 30 min earn band.
// - mid-song upgrade sirf 90 s buffer / poora buffer par.
// - background fetch: buffer <60 s paused, upar sirf 16 KB/s;
//   link/cover/loudness sirf buffer >=45 s ya poora buffer.
// - chunked 2-piece pipeline, 256 KB piece, boundary gap nahi.
// - source race: catalogue CDN vs YouTube parallel, catalogue ko
//   1.2 s grace, slow source par atke nahi; downloaded/local pehle.
import 'dart:io';
import 'dart:typed_data';

import 'package:byte/core/quality_info.dart' show QualityUpgradePolicy;
import 'package:byte/core/streams.dart' show AudioQuality, racePreferred;
import 'package:byte/data/downloads.dart' show backgroundFetchCap;
import 'package:byte/player/chunked_source.dart';
import 'package:flutter_test/flutter_test.dart';

String src(String p) => File(p).readAsStringSync().replaceAll('\r\n', '\n');

void main() {
  group('background fetch: buffer healthy bina kuch nahi', () {
    test('cap: <60 s paused, upar 16 KB/s, stream na ho toh free', () {
      expect(backgroundFetchCap(streaming: true, bufferAheadMs: 0), -1);
      expect(backgroundFetchCap(streaming: true, bufferAheadMs: 59999), -1);
      expect(backgroundFetchCap(streaming: true, bufferAheadMs: 60000), 16 * 1024);
      expect(backgroundFetchCap(streaming: true, bufferAheadMs: 300000), 16 * 1024,
          reason: 'kitna bhi buffer ho, background gaane se zyada nahi khayega');
      expect(backgroundFetchCap(streaming: false, bufferAheadMs: 0), 0);
      final main = src('lib/main.dart');
      expect(main, contains('backgroundFetchCap('));
      expect(main, isNot(contains('64 * 1024')), reason: 'purana 64 KB/s cap gaya');
    });

    test('link/cover/loudness gate 45 s, transition exception nahi', () {
      final h = src('lib/player/byte_handler.dart');
      expect(h, contains('if (_bufferAheadMs >= 45000) return true;'));
      expect(h, contains('_loudnessPending'), reason: 'loudness bhi buffer healthy par');
      expect(h, contains('automix?.fetchQuality'), reason: 'automix fetch adaptive cap par');
      final am = src('lib/automix/automix_service.dart');
      expect(am, contains('fetchQuality?.call() ?? settings.wifiQuality'));
    });
  });

  group('earn/downgrade cycle toota', () {
    test('2 stable credits = earn, ceiling tak hi, downgrade seedha normal + 30 min', () {
      final h = src('lib/player/byte_handler.dart');
      expect(h, contains('if (_stableCredits < 2) return;'));
      expect(h, contains('cap.index < ceiling.index'));
      expect(h, contains('? AudioQuality.normal'));
      expect(h, contains('Duration(minutes: 30)'));
      expect(h, isNot(contains('add(const Duration(minutes: 5))')), reason: '5 min cooldown gaya');
    });

    test('mid-song upgrade sirf asal tez net par', () {
      AudioQuality? decide({int buffer = 95000, int played = 45000, int? remaining = 180000}) =>
          QualityUpgradePolicy.decide(
            enabled: true,
            ceiling: AudioQuality.high,
            earnedCap: AudioQuality.high,
            currentBitrate: 160000,
            currentLossless: false,
            streamed: true,
            playing: true,
            buffering: false,
            playedMs: played,
            bufferAheadMs: buffer,
            remainingMs: remaining,
            rebufferEpisodes: 0,
            alreadyTried: false,
            cooldown: false,
          );
      expect(decide(), AudioQuality.high, reason: '90 s+ buffer par upgrade chalega');
      expect(decide(buffer: 60000), isNull, reason: '60 s buffer marginal hai, switch nahi');
      expect(decide(buffer: 57000, remaining: 60000), AudioQuality.high,
          reason: 'poora gaana buffer mein ho toh switch safe');
      expect(decide(played: 25000), isNull);
    });
  });

  group('source race: fast stable pehle, slow par atke nahi', () {
    Future<String?> delayed(String v, int ms) =>
        Future<String?>.delayed(Duration(milliseconds: ms), () => v);

    test('catalogue pehle aaye toh catalogue', () async {
      expect(await racePreferred(delayed('cat', 10), delayed('yt', 50)), 'cat');
    });

    test('youtube pehle par catalogue grace mein aa jaye toh catalogue (stable)', () async {
      expect(
        await racePreferred(delayed('cat', 60), delayed('yt', 10),
            grace: const Duration(milliseconds: 200)),
        'cat',
      );
    });

    test('catalogue slow ho toh grace ke baad youtube, intezaar nahi', () async {
      final sw = Stopwatch()..start();
      final winner = await racePreferred(delayed('cat', 500), delayed('yt', 10),
          grace: const Duration(milliseconds: 80));
      expect(winner, 'yt');
      expect(sw.elapsedMilliseconds, lessThan(300), reason: 'slow source hostage nahi banayega');
    });

    test('ek fail ho toh dusra, dono fail toh null', () async {
      expect(
        await racePreferred(Future<String?>.value(null), delayed('yt', 10)),
        'yt',
      );
      expect(
        await racePreferred(
          Future<String?>.error(StateError('x')),
          delayed('yt', 10),
        ),
        'yt',
      );
      expect(
        await racePreferred(
          Future<String?>.value(null),
          Future<String?>.error(StateError('y')),
        ),
        isNull,
      );
    });

    test('handler wiring: race + downloaded/local pehle + web 4 s catalogue', () {
      final h = src('lib/player/byte_handler.dart');
      expect(h, contains('racePreferred<(String, Object)>('));
      expect(h, contains('stillWanted: () => !decided'));
      // downloaded copy race se pehle (local file, zero net)
      expect(h.indexOf('hasDl && settings.preferDownloads'),
          lessThan(h.indexOf('racePreferred<(String, Object)>(')));
      expect(h, contains('timeout: const Duration(seconds: 4)'),
          reason: 'web catalogue slow ho toh proxy turant');
    });
  });

  group('chunked pipeline', () {
    test('agla piece peeche fetch hota hai, bytes order mein poore', () async {
      final body = Uint8List.fromList(List.generate(600000, (i) => (i * 17 + 3) & 0xff));
      var inFlight = 0;
      var maxInFlight = 0;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final sub = server.listen((req) async {
        inFlight++;
        if (inFlight > maxInFlight) maxInFlight = inFlight;
        final r = req.headers.value(HttpHeaders.rangeHeader) ?? '';
        final m = RegExp(r'bytes=(\d+)-(\d+)').firstMatch(r)!;
        final a = int.parse(m.group(1)!), b = int.parse(m.group(2)!);
        // Har piece dheere do: pipeline ho toh dusri request pehli
        // ke khatam hone se pehle shuru ho jayegi.
        await Future<void>.delayed(const Duration(milliseconds: 120));
        req.response.statusCode = 206;
        final part = body.sublist(a, b + 1);
        req.response.contentLength = part.length;
        req.response.add(part);
        await req.response.close();
        inFlight--;
      });
      addTearDown(() async {
        await sub.cancel();
        await server.close(force: true);
      });
      final url = Uri.parse('http://127.0.0.1:${server.port}/s.mp4');
      final chunked = ChunkedHttpSource(url, length: body.length, mime: 'audio/mp4');
      expect(chunked.chunk, 1 << 18);
      final got = BytesBuilder(copy: false);
      await for (final d in chunked.pieces(0, body.length)) {
        got.add(d);
      }
      expect(got.takeBytes(), body, reason: 'koi gap/repeat nahi');
      expect(maxInFlight, greaterThanOrEqualTo(2),
          reason: 'agla piece pipeline mein pehle se fetch ho raha tha');
    });
  });
}
