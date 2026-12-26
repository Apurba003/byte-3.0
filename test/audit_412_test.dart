// © 2026 Apurba Laskar
// 4.0.2 DEV team (Apu 26 Dec: kuch gaano mein bohot noise + abhi bhi
// gana ruk ruk lag raha, hassle free gana sun sake): noise/clipping
// chain fix + stutter fix, ek saath. Loudness Punchy waisi hi,
// bass proportional waisa hi, limiter -3 guard waisa hi — sirf
// stacked gain, MBC/limiter timing, spatial side/room, subsonic,
// Windows ceiling aur buffer/adaptive/catalogue/preload sudhre.
import 'dart:io';

import 'package:byte/audiolab/audio_lab.dart';
import 'package:byte/audiolab/mpv_filters.dart';
import 'package:byte/brand.dart';
import 'package:byte/core/models.dart';
import 'package:byte/core/streams.dart';
import 'package:byte/player/chunked_source.dart';
import 'package:byte_desktop_audio/byte_desktop_audio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

String src(String p) => File(p).readAsStringSync().replaceAll('\r\n', '\n');

void main() {
  test('version 5.0.0 hai, pubspec 5.0.0+500, credit Apurba Laskar', () {
    expect(Brand.version, '5.0.0');
    expect(Brand.owner, 'Apurba Laskar');
    expect(src('pubspec.yaml'), contains('version: 5.0.0+500'));
  });

  group('noise: stacked gain hard ceiling', () {
    test('Punchy default naram (4.0.3): boost +4.5, bass +2.475, input 4.5', () {
      final lab = AudioLab()..openForTest({});
      expect(lab.loudBoost, 4.5);
      expect(lab.loudBassDb, closeTo(2.475, 0.001));
      expect(lab.nativeConfig()['inputGain'], 4.5);
      expect(lab.nativeConfig()['limiterThreshold'], -3.0);
      expect(lab.nativeConfig()['limiterRatio'], 20.0);
    });

    test('Max/manual boost par net peak +8 se upar nahi (4.0.3)', () {
      final lab = AudioLab()..openForTest({})..loudMode = LoudMode.max;
      final c = lab.nativeConfig();
      expect(c['inputGain'], closeTo(4.5, 0.05), reason: 'boost7+bass3.5, hard ceiling 8');
      expect((c['inputGain'] as num) + lab.stackedPeakDb(),
          lessThanOrEqualTo(AudioLab.stackedHardCeilingDb + 0.01));
      lab.loudBoost = 12;
      final c2 = lab.nativeConfig();
      expect((c2['inputGain'] as num) + lab.stackedPeakDb(),
          lessThanOrEqualTo(AudioLab.stackedHardCeilingDb + 0.01),
          reason: 'slider max par bhi net ceiling');
      expect(lab.loudBassDb, 3.5, reason: 'bass cap 3.5, slider cap 9');
    });

    test('MBC halka: Punchy ratio 1.6 threshold -6.4 knee 12 (4.0.3)', () {
      final lab = AudioLab()..openForTest({});
      final c = lab.nativeConfig();
      expect(c['ratio'], closeTo(1.6, 0.001));
      expect(c['threshold'], closeTo( -6.4, 0.001));
      expect(c['knee'], 12.0);
      lab.loudMode = LoudMode.max;
      expect(lab.nativeConfig()['ratio'], closeTo(1.9, 0.01));
      expect(lab.nativeConfig()['threshold'], closeTo(-7.6, 0.01));
    });

    test('subsonic taper: 18Hz zero, 36Hz poora, cut untouched', () {
      expect(AudioLab.subsonicTaper(18), 0);
      expect(AudioLab.subsonicTaper(36), 1);
      expect(AudioLab.subsonicTaper(100), 1);
      expect(AudioLab.taperedGain(6, 20), lessThan(1.5));
      expect(AudioLab.taperedGain(-6, 20), -6, reason: 'cut waisa hi');
      final lab = AudioLab()..openForTest({});
      final gains = (lab.nativeConfig()['gains'] as List).cast<num>();
      // Sabse neeche band taper, 100Hz ke aas-paas bass poora.
      expect(gains.first, lessThan(2.5));
      expect(gains.reduce((a, b) => a > b ? a : b), greaterThan(2.0));
    });

    test('spatial gentler: default Wide width/haas/room/8D sab kam', () {
      final lab = AudioLab()..openForTest({});
      final p = lab.spatialParams;
      expect(p.width, closeTo(1.18, 0.01), reason: '4.0.3 coeff 0.45, side hiss kam');
      expect(p.haasMs, closeTo(0.04, 0.001), reason: 'comb notch upar');
      expect(p.room, 0);
      lab.spatialMode = SpatialMode.concert;
      expect(lab.spatialParams.room, lessThan(0.11), reason: 'pehle 0.143');
      lab.spatialMode = SpatialMode.eightD;
      expect(lab.spatialParams.rotateDepth, closeTo(0.52, 0.01),
          reason: 'pehle 0.76, ek side peak kam');
    });

    test('reverb wet -12dB, reflections -18dB se upar kabhi nahi (4.0.3)', () {
      final lab = AudioLab()..openForTest({});
      lab.reverbOn = true;
      lab.setRv('mix', 1);
      lab.setRv('wet', 1);
      final r = AudioLab.reverbNative(lab.nativeConfig());
      expect(r['reverbLevel']!, lessThanOrEqualTo(-1200));
      expect(r['reflectionsLevel']!, lessThanOrEqualTo(-1800));
      expect(lab.nativeConfig()['limiterOn'], isTrue,
          reason: 'reverb akele par bhi limiter guard');
    });
  });

  group('noise: platform chain', () {
    test('iPhone preamp total guard: boost double-count nahi', () async {
      final lab = AudioLab()..openForTest({})..loudMode = LoudMode.max;
      final b = IosSoundBackend();
      await b.apply(lab, lab.nativeConfig());
      expect(b.lastEq?['boostDb'], 6);
      expect(b.lastEq?['preampDb'], closeTo(-3.0, 0.05),
          reason: 'guard total 3 = preamp -3 + boost 6, net bass samet 6.5 (cascade margin)');
      // Manual preamp +6 Punchy: pehle preamp 6 + boost 6 + bass 4.5
      // = net 16.5; ab preamp 0, net 10.5.
      final lab2 = AudioLab()..openForTest({});
      lab2.eqOn = true;
      lab2.autoPreamp = false;
      lab2.preamp = 6;
      final b2 = IosSoundBackend();
      await b2.apply(lab2, lab2.nativeConfig());
      expect(b2.lastEq?['preampDb'], closeTo(-1.475, 0.05));
      expect(b2.lastEq?['boostDb'], 4.5);
    });

    test('web Max preamp 3, Punchy preamp ~3.03 (cascade margin)', () async {
      final lab = AudioLab()..openForTest({})..loudMode = LoudMode.max;
      lab.loudOn = true;
      final backend = WebSoundBackend();
      await backend.apply(lab, lab.nativeConfig());
      expect(backend.lastEq?['preampDb'], closeTo(3, 0.05));
      final lab2 = AudioLab()..openForTest({});
      lab2.loudOn = true;
      await backend.apply(lab2, lab2.nativeConfig());
      expect(backend.lastEq?['preampDb'], closeTo(3.025, 0.05), reason: 'Punchy net 7 - margin 1.5 - bass 2.475');
    });

    test('Windows ceiling 84.1 (4.0.3 -1.5dB)', () {
      expect(ByteDesktopAudio.volumeCeiling, 84.1);
      expect(ByteDesktopAudio.boostedVolume(1, 6), closeTo(84.1, 0.5),
          reason: 'pehle 141 (+3dB) bina limiter hard clip karta tha');
      expect(ByteDesktopAudio.boostedVolume(0.5, 6), closeTo(84.1, 0.5),
          reason: 'loud gaana poora boost, reference level');
      // 4.0.3 fix: ceiling sirf boost>0 par; loudness OFF par poora 100.
      expect(ByteDesktopAudio.boostedVolume(1, 0), 100);
    });

    test('Linux mpv: highpass pehle, compressor/limiter timing naram', () {
      final lab = AudioLab()..openForTest({});
      final g = mpvFilterGraph(lab);
      expect(g, contains('highpass=f=25'));
      expect(g.indexOf('highpass'), lessThan(g.indexOf('lowshelf')));
      expect(g, contains('lowshelf=f=100'));
      expect(g, contains('g=2.48'), reason: 'bass 55% proportional');
      expect(g, contains('acompressor='));
      expect(g, contains('attack=20:release=250'));
      expect(g, contains('alimiter=limit=0.71:attack=2:release=200'));
      expect(g.indexOf('lowshelf'), lessThan(g.indexOf('alimiter')));
    });

    test('native wiring: soft ceiling, MBC/limiter timing, web/iOS guard', () {
      final core = src(
          'packages/just_audio/android/src/main/java/com/ryanheise/just_audio/ByteFxCore.java');
      expect(core, contains('softCeil'),
          reason: 'spatial peaks 16-bit hard clip se pehle naram');
      expect(core, contains('0.18f * fb'), reason: 'room feedback 0.18');
      expect(core, contains('norm = 1.0f'), reason: '8D norm 1.0');
      final kt = src(
          'android/app/src/main/kotlin/com/apurbalaskar/byteapp/ByteAudioLab.kt');
      expect(kt, contains('20f, 250f'), reason: 'MBC attack/release naram');
      expect(kt, contains('0.5f, 200f'), reason: 'limiter release lamba');
      final html = src('web/index.html');
      expect(html, contains("hp.type = 'highpass'"));
      expect(html, contains('1.41'), reason: 'biquad overlap kam');
      expect(html, contains('lim.release.value = 0.2'));
      expect(html, contains('roomFb.gain.value = 0.18'));
      final m = src('ios/Runner/ByteEQ.m');
      expect(m, contains('softClipf'), reason: 'hard clamp nahi');
      expect(m, contains('int limOn = eqRun;'),
          reason: 'limiter EQ ke saath hamesha');
      final eq = src('lib/player/equalizer.dart');
      expect(eq, contains('preampDb'),
          reason: 'classic EQ auto headroom web/iPhone par');
    });
  });

  group('stutter: buffer/adaptive/catalogue/preload', () {
    test('buffer bada + Darwin forward buffer wiring', () {
      final h = src('lib/player/byte_handler.dart');
      expect(h, contains('minBufferDuration: Duration(seconds: 120)'));
      expect(h, contains('maxBufferDuration: Duration(minutes: 5)'));
      expect(h,
          contains('bufferForPlaybackAfterRebufferDuration: Duration(seconds: 12)'));
      expect(h, contains('targetBufferBytes: 48 * 1024 * 1024'));
      expect(h, contains('preferredForwardBufferDuration: Duration(seconds: 120)'));
      expect(h, contains('automaticallyWaitsToMinimizeStalling: true'));
    });

    test('adaptive normal start sab platform, earn high/lossless', () {
      final h = src('lib/player/byte_handler.dart');
      expect(h, contains('_cap ??= AudioQuality.normal'),
          reason: 'Windows/iPhone bhi seedha high nahi');
      expect(h, contains('cap.index < ceiling.index'),
          reason: 'stable par earn');
      expect(h, contains('_noteStable()'), reason: 'clean end par bhi credit');
    });

    test('current song downgrade on rebuffer wiring', () {
      final h = src('lib/player/byte_handler.dart');
      expect(h, contains("StateError('rebuffer downgrade')"));
      expect(h, contains('downgrade: true'));
      expect(h, contains('_downgradedToken'), reason: 'loop guard');
      expect(h, contains('bitrate > capBitrate * 1.1'),
          reason: 'bajti quality cap se upar ho tabhi reload');
    });

    test('catalogue chunked/range + preload gate + background cap', () {
      final h = src('lib/player/byte_handler.dart');
      expect(h, contains('catalogueLengthProbe'));
      expect(h, contains('_bufferAheadMs >= 45000'),
          reason: 'link/cover preload 45s buffer ke baad');
      expect(h, contains('_bufferAheadMs >= 30000'),
          reason: 'deck preload gate waisa hi');
      final main = src('lib/main.dart');
      // 4.0.4 stutter-first: cap downloads.dart mein, buffer
      // <60s paused, upar sirf 16KB/s (64 gaya).
      expect(main, contains('backgroundFetchCap('));
      expect(src('lib/data/downloads.dart'), contains('16 * 1024'));
      final desk = src('packages/byte_desktop_audio/lib/byte_desktop_audio.dart');
      expect(desk, contains("'cache-secs': '120'"), reason: 'Windows mpv cache');
      expect(desk, contains("'demuxer-max-bytes': '64MiB'"));
      expect(desk, contains("'cache-pause-initial': 'no'"),
          reason: 'start par wait nahi');
    });

    test('probeContentLength range probe se asal length laata hai', () async {
      final data = List<int>.filled(5000, 3);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final sub = server.listen((req) async {
        final range = req.headers.value(HttpHeaders.rangeHeader);
        if (range == 'bytes=0-0') {
          req.response.statusCode = 206;
          req.response.headers
              .set(HttpHeaders.contentRangeHeader, 'bytes 0-0/${data.length}');
          req.response.add([data.first]);
        } else {
          req.response.add(data);
        }
        await req.response.close();
      });
      addTearDown(() async {
        await sub.cancel();
        await server.close(force: true);
      });
      final len = await HttpOverrides.runWithHttpOverrides(
        () => probeContentLength(Uri.parse('http://127.0.0.1:${server.port}/s_160.mp4')),
        _RealHttpOverrides(),
      );
      expect(len, data.length);
      final dead = await HttpOverrides.runWithHttpOverrides(
        () => probeContentLength(Uri.parse('http://127.0.0.1:1/nope')),
        _RealHttpOverrides(),
      );
      expect(dead, isNull, reason: 'probe fail = plain URI fallback');
      expect(
          ChunkedHttpSource(Uri.parse('https://x/s'), length: 10, mime: 'audio/mp4')
              .chunk,
          1 << 18,
          reason: '256KB piece, pipeline mein pehla byte jaldi');
    });

    test('behavioural: pehla gaana normal cap se shuru', () async {
      final sv = await makeServices();
      sv.settings.autoplay = false;
      sv.settings.crossfadeSeconds = 0;
      sv.settings.preloadNext = false;
      fakeAudio.durationFor = (_) => const Duration(seconds: 200);
      final p = sv.player;
      addTearDown(() async => p.stop());
      await p.playItems([
        Item(kind: ItemKind.song, id: 'noise412a01', title: 'A', artists: const [ArtistRef('A')], durationSec: 200),
      ]);
      final end = DateTime.now().add(const Duration(seconds: 10));
      while (!(p.currentStream.value != null && p.position.inMilliseconds > 0)) {
        if (DateTime.now().isAfter(end)) fail('gaana shuru nahi hua');
        await Future<void>.delayed(const Duration(milliseconds: 40));
      }
      expect(p.qualityCapForTest, AudioQuality.normal,
          reason: 'seedha high/lossless nahi, earn hoga');
      expect(p.currentStream.value!.bitrate, lessThanOrEqualTo(170000),
          reason: 'pehla gaana normal bitrate par, ruk-ruk kam');
    });
  });
}

class _RealHttpOverrides extends HttpOverrides {}
