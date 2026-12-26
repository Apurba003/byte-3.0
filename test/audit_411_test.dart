// © 2026 Apurba Laskar
// 4.0 DEV team 2 audio (Apu: loud bhi, gana ruk ruk chal raha):
// Loudness sab platform max-safe limiter guard ke saath, bass boost ke
// proportional; stutter: adaptive quality rebuffer episodes par bhi
// girta hai, mid-song stall recovery bina skip (load-cap expire bug
// fix), background fetch cap aggregate, next preload competition kam.
// Add (Apu): quality zyada lossless — sabse high fetch, lossless jaha
// source de, sach label jaha nahi; adaptive start, phir high/lossless
// earn (stutter balance).
import 'dart:io';

import 'package:byte/audiolab/audio_lab.dart';
import 'package:byte/audiolab/mpv_filters.dart';
import 'package:byte/core/models.dart';
import 'package:byte/core/streams.dart';
import 'package:byte/core/web_stream_fallback.dart';
import 'package:byte/data/addons.dart';
import 'package:byte/data/downloads.dart';
import 'package:byte/data/settings.dart';
import 'package:byte/ui/screens/settings_screen.dart' show qualityDetail, qualityLabel;
import 'package:byte/player/byte_handler.dart';
import 'package:byte/services.dart';
import 'package:byte_desktop_audio/byte_desktop_audio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

Item s(String id, {int sec = 30}) =>
    Item(kind: ItemKind.song, id: id, title: 'Song $id', artists: const [ArtistRef('A')], durationSec: sec);

class _RealHttpOverrides extends HttpOverrides {}

void main() {
  group('loudness max-safe, bass proportional, limiter guard sab platform', () {
    test('Max mode +7 dB, comp 0.45, bass cap +3.5, limiter -3/20', () {
      final lab = AudioLab()..openForTest({});
      expect(lab.loudBoost, 4.5, reason: '4.0.3 default Punchy naram');
      expect(lab.loudBassDb, closeTo(2.475, 0.001), reason: 'bass boost ke 55% proportional');
      lab.loudMode = LoudMode.max;
      expect(lab.loudBoost, 7);
      expect(lab.loudComp, 0.45);
      expect(lab.loudBassDb, 3.5, reason: 'bass proportional, cap +3.5');
      final c = lab.nativeConfig();
      expect(c['inputGain'], closeTo(4.5, 0.05), reason: '4.0.3 hard ceiling +8: Max boost7+bass3.5, input 4.5');
      expect(c['limiterOn'], isTrue);
      expect(c['limiterThreshold'], -3.0);
      expect(c['limiterRatio'], 20.0);
      lab.loudBoost = 4;
      expect(lab.loudBassDb, closeTo(2.2, 0.001), reason: 'boost 4 -> bass 55% = 2.2');
    });

    test('Linux mpv: bass shelf compressor/limiter se pehle, limit 0.71', () {
      final lab = AudioLab()..openForTest({})..loudMode = LoudMode.max;
      final g = mpvFilterGraph(lab);
      expect(g, contains('lowshelf=f=100'));
      expect(g, contains('g=3.50'));
      expect(g.indexOf('lowshelf'), lessThan(g.indexOf('alimiter')));
      expect(g, contains('alimiter=limit=0.71'));
    });

    test('web: boost cap +6, bass gains mein, limiter JS mein', () async {
      final lab = AudioLab()..openForTest({})..loudMode = LoudMode.max;
      lab.loudOn = true; // explicit: web graph route kare
      final backend = WebSoundBackend();
      await backend.apply(lab, lab.nativeConfig());
      expect(backend.lastEq?['preampDb'], closeTo(3, 0.05),
          reason: '4.0.3 hard ceiling +8 - cascade 1.5: web boost6+bass3.5, preamp 3');
      final gains = (backend.lastEq?['gains'] as List).cast<double>();
      expect(gains.first, greaterThan(1.5), reason: 'bass shelf low band par');
      final html = File('web/index.html').readAsStringSync().replaceAll('\r\n', '\n');
      expect(html, contains('lim.threshold.value = -3'));
      expect(html, contains('lim.ratio.value = 20'));
    });

    test('iPhone: loudness caps on, tap ko boost+bass+preamp, native limiter', () async {
      expect(SoundCaps.ios.loudness, isTrue, reason: 'iPhone loudness dummy nahi');
      expect(SoundCaps.ios.skippedIn({'ldOn': true}), isNot(contains('loudness')));
      final lab = AudioLab()..openForTest({})..loudMode = LoudMode.max;
      expect(IosSoundBackend.boostFor(lab), 6, reason: 'tap boost cap +6');
      final gains = IosSoundBackend.gainsFor(lab);
      expect(gains.first, greaterThan(1.5), reason: 'proportional bass tap gains mein');
      final b = IosSoundBackend();
      await b.apply(lab, lab.nativeConfig());
      expect(b.lastEq?['enabled'], isTrue);
      expect(b.lastEq?['boostDb'], 6);
      expect(b.lastEq?['preampDb'], isNotNull, reason: 'explicit preamp, bass auto-preamp se na kate');
      lab.loudOn = false;
      lab.eqOn = false;
      await b.apply(lab, lab.nativeConfig());
      expect(b.lastEq?['enabled'], isFalse);
      IosSoundBackend.labOwnsEq = false;
      IosSoundBackend.loudBassGains = List<double>.filled(IosSoundBackend.bands.length, 0);
      final m = File('ios/Runner/ByteEQ.m').readAsStringSync().replaceAll('\r\n', '\n');
      expect(m, contains('limiterGainFor'), reason: 'native envelope limiter');
      expect(m, contains('0.7079f'), reason: '-3 dB ceiling');
      expect(m, contains('boostGain'));
    });

    test('Windows: ceiling 84.1 kabhi paar nahi (4.0.3 -1.5dB)', () {
      expect(ByteDesktopAudio.boostedVolume(1, 9), closeTo(84.1, 0.5),
          reason: 'reference gaana ceiling par, limiter nahi toh yahi guard');
      expect(ByteDesktopAudio.boostedVolume(0.5, 6), closeTo(84.1, 0.5),
          reason: 'loud gaana +6 boost bhi ceiling 84.1 se upar nahi');
      expect(ByteDesktopAudio.boostedVolume(0.25, 8), closeTo(49.9, 0.5),
        reason: 'boost cap +6: 0.25*100*2 = 50');
      // 4.0.3 fix: ceiling sirf boost>0 par; loudness OFF par poora 100.
      expect(ByteDesktopAudio.boostedVolume(1, 0), 100);
      expect(ByteDesktopAudio.boostedVolume(0, 8), 0);
    });
  });

  group('lossless quality: sabse high fetch, sach label', () {
    Map<String, Object> fmt(int itag, String mime, int bitrate, {String rate = '44100'}) => {
          'itag': itag,
          'mimeType': mime,
          'bitrate': bitrate,
          'audioSampleRate': rate,
          'url': 'https://media.example/x/$itag?expire=9999999999',
        };
    Map<String, dynamic> player(List<Map> fmts) => {
          '_client': 'VISIONOS',
          'streamingData': {'adaptiveFormats': fmts},
        };

    test('lossless tier YouTube par sabse high stream leta hai, label sach', () {
      final pool = [
        fmt(140, 'audio/mp4; codecs="mp4a.40.2"', 130000),
        fmt(251, 'audio/webm; codecs="opus"', 150000, rate: '48000'),
        fmt(141, 'audio/mp4; codecs="mp4a.40.2"', 256000),
      ];
      final s = pickAudioStream(player(pool), AudioQuality.lossless)!;
      expect(s.itag, 141, reason: 'sabse high bitrate stream');
      expect(s.lossless, isFalse, reason: 'AAC 256 lossless nahi hai');
      expect(s.qualityLabel, 'AAC · 256 kbps', reason: 'fake lossless label nahi');
      // Asal lossless format mile toh wahi jeete, label Lossless.
      final flac = pickAudioStream(
          player([...pool, fmt(999, 'audio/flac', 900000, rate: '48000')]),
          AudioQuality.lossless)!;
      expect(flac.itag, 999);
      expect(flac.lossless, isTrue);
      expect(flac.qualityLabel, contains('Lossless · FLAC'));
      expect(flac.extension, 'flac');
    });

    test('catalogue lossless tier par 320 link, label mein lossless nahi', () {
      final links = {
        'low': 'https://cdn.example/song_96.mp4',
        'normal': 'https://cdn.example/song_160.mp4',
        'high': 'https://cdn.example/song_320.mp4',
      };
      expect(WebStreamFallback.pickLink(links, AudioQuality.lossless),
          'https://cdn.example/song_320.mp4',
          reason: 'catalogue ka sabse high (320 AAC lossy)');
      expect(WebStreamFallback.pickLink({'normal': links['normal']!}, AudioQuality.lossless),
          links['normal'],
          reason: '320 na mile toh jo sabse high hai wahi, rukna nahi');
      final st = AudioStream(
        itag: 0,
        url: 'https://cdn.example/song_320.mp4',
        mime: 'audio/mp4; codecs="mp4a.40.2"',
        bitrate: 320000,
        expiresAt: DateTime(2100),
        client: 'Web',
      );
      expect(st.qualityLabel, 'AAC · 320 kbps', reason: '320 AAC ko lossless nahi kaha');
    });

    test('addon streams mein hi-res lossless sabse upar, lossy label sach', () {
      final best = Addons.bestStreamOf([
        {'url': 'a.mp3', 'codec': 'mp3', 'bitrate': 320000},
        {'url': 'b.flac', 'codec': 'flac', 'bitDepth': 16, 'sampleRate': 44100, 'bitrate': 900000},
        {'url': 'c.flac', 'codec': 'flac', 'bitDepth': 24, 'sampleRate': 96000, 'bitrate': 2000000},
      ]);
      expect(best['url'], 'c.flac', reason: 'hi-res lossless sabse high');
      expect(SourceFormat.fromJson(best).label, contains('Hi-Res Lossless'));
      final lossy = Addons.bestStreamOf([
        {'url': 'a.mp3', 'codec': 'mp3', 'bitrate': 128000},
        {'url': 'b.m4a', 'codec': 'aac', 'bitrate': 320000},
      ]);
      expect(lossy['url'], 'b.m4a');
      expect(SourceFormat.fromJson(lossy).label, isNull, reason: 'lossy par lossless badge nahi');
    });

    test('settings default lossless tier, label sach likha hai', () {
      final st = Settings();
      expect(st.wifiQuality, AudioQuality.lossless);
      expect(st.mobileQuality, AudioQuality.lossless);
      expect(st.downloadQuality, AudioQuality.lossless);
      expect(qualityLabel(AudioQuality.lossless), 'Lossless');
      final d = qualityDetail(AudioQuality.lossless);
      expect(d, contains('Real lossless'));
      expect(d, contains('lossy'), reason: 'online lossy hai, saaf likha');
      expect(d, contains('earns up'), reason: 'adaptive start, stutter balance');
    });

    test('adaptive earn wiring: cap lossless tak, stall par notch neeche', () {
      final src = File('lib/player/byte_handler.dart').readAsStringSync().replaceAll('\r\n', '\n');
      expect(src, contains('cap.index < AudioQuality.lossless.index'),
          reason: 'stable play par lossless tier earn');
      expect(src, contains('_cap ??= AudioQuality.normal'),
          reason: '4.0.2: sab platform normal start, seedha high/lossless nahi');
      final addons = File('lib/data/addons.dart').readAsStringSync().replaceAll('\r\n', '\n');
      expect(addons, contains("'lossless'"), reason: 'addon se lossless maanga jata hai');
    });
  });

  group('stutter', () {
    test('background fetch cap aggregate: 2 fetch milke cap se upar nahi', () async {
      BackgroundFetchBudget.resetForTest();
      final data = List<int>.filled(128 * 1024, 7);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final sub = server.listen((req) async {
        final range = req.headers.value(HttpHeaders.rangeHeader);
        var start = 0;
        if (range != null) {
          start = int.parse(range.split('=')[1].split('-')[0]);
          req.response.statusCode = 206;
        }
        // Pieces mein bhejo, jaise asal network: ek hi bada chunk
        // aaye toh throttle ke paas rokne ko agla read hi nahi hota.
        for (var i = start; i < data.length; i += 16 * 1024) {
          req.response.add(data.sublist(i, i + 16 * 1024 > data.length ? data.length : i + 16 * 1024));
          await req.response.flush();
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        await req.response.close();
      });
      addTearDown(() async {
        await sub.cancel();
        await server.close(force: true);
        BackgroundFetchBudget.resetForTest();
      });
      final stamp = DateTime.now().microsecondsSinceEpoch;
      final outs = [for (var i = 0; i < 2; i++) File('${Directory.systemTemp.path}/byte411_${stamp}_$i.bin')];
      addTearDown(() async {
        for (final f in outs) {
          await f.delete().catchError((_) => f);
        }
      });
      final sw = Stopwatch()..start();
      await HttpOverrides.runWithHttpOverrides(
        () => Future.wait([
          for (final out in outs)
            fetchToFile(Uri.parse('http://127.0.0.1:${server.port}/song'), out, data.length, null, (_) {},
                rateCap: () => 64 * 1024),
        ]),
        _RealHttpOverrides(),
      );
      sw.stop();
      for (final out in outs) {
        expect(await out.length(), data.length, reason: 'file pura aaya');
      }
      // Kul 256 KB, aggregate cap 64 KB/s: per-call cap hota toh dono
      // parallel ~2s mein khatam ho jate; aggregate mein ~4s ke paas.
      expect(sw.elapsedMilliseconds, greaterThanOrEqualTo(2800),
          reason: 'aggregate cap laga hi nahi: ${sw.elapsedMilliseconds}ms');
    });

    test('buffer/preload/adaptive wiring source mein hai', () {
      final src = File('lib/player/byte_handler.dart').readAsStringSync().replaceAll('\r\n', '\n');
      expect(src, contains('bufferForPlaybackAfterRebufferDuration: Duration(seconds: 12)'),
          reason: 'rebuffer ke baad zyada slack, ruk-ruk kam');
      expect(src, contains('_rebufferEpisodes'), reason: 'chhote rebuffer bhi cap girayein');
      expect(src, contains('_preloadHealthy'), reason: 'next preload current buffer se compete na kare');
      expect(src, contains('_bufferAheadMs >= 15000'), reason: 'deck preload gate');
      final dl = File('lib/data/downloads.dart').readAsStringSync().replaceAll('\r\n', '\n');
      expect(dl, contains('BackgroundFetchBudget.throttle'), reason: 'aggregate background cap');
    });
  });

  group('stall recovery bina skip', () {
    late Services sv;
    late ByteAudioHandler p;
    setUp(() async {
      sv = await makeServices();
      p = sv.player;
      sv.settings.autoplay = false;
      sv.settings.normalizeVolume = false;
      sv.settings.crossfadeSeconds = 0;
      sv.settings.preloadNext = false;
      p.retryBackoff = (n) => Duration(milliseconds: n <= 1 ? 0 : 100);
      p.stallTimeout = const Duration(milliseconds: 900);
      fakeAudio.durationFor = (_) => const Duration(seconds: 60);
    });
    tearDown(() async => p.stop());

    Future<void> until(bool Function() ok, {String what = ''}) async {
      final end = DateTime.now().add(const Duration(seconds: 10));
      while (!ok()) {
        if (DateTime.now().isAfter(end)) fail('timed out: $what');
        await Future<void>.delayed(const Duration(milliseconds: 40));
      }
    }

    bool isPlaying(String id) =>
        fakeAudio.players.values.any((x) => x.playing && (x.uri ?? '').contains(id));

    test('mid-song stall load-cap expire ke baad bhi recover, skip nahi', () async {
      await p.playItems([s('stall411a01', sec: 60), s('stall411b02', sec: 60)]);
      await until(() => isPlaying('stall411a01'), what: 'playing');
      await p.seek(const Duration(seconds: 20));
      await Future<void>.delayed(const Duration(milliseconds: 400));
      // Gaana 35s se zyada baj chuka simulate karo: load-total cap
      // expire. Pehle recovery loop chalta hi nahi tha, gaana skip.
      p.loadTotalCap = const Duration(milliseconds: 1);
      final deck = fakeAudio.players.values
          .firstWhere((x) => x.playing && (x.uri ?? '').contains('stall411a01'));
      deck.failNow('Response code: 403');
      await until(() => isPlaying('stall411a01') && p.error.value == null,
          what: 'wahi gaana wahi spot se recover');
      expect(p.current.value!.id, 'stall411a01');
      expect(p.position.inSeconds, greaterThanOrEqualTo(18),
          reason: 'spot se resume, shuru se nahi');
      await Future<void>.delayed(const Duration(milliseconds: 2200));
      expect(p.current.value!.id, 'stall411a01', reason: 'late skip nahi');
      expect(isPlaying('stall411a01'), isTrue);
    });
  });
}
