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
  test('version 4.0.2 hai, pubspec 4.0.2+402, credit Apurba Laskar', () {
    expect(Brand.version, '4.0.2');
    expect(Brand.owner, 'Apurba Laskar');
    expect(src('pubspec.yaml'), contains('version: 4.0.2+402'));
  });

  group('noise: stacked gain hard ceiling', () {
    test('Punchy default waisa hi: boost +6, bass +4.5 proportional, input 6', () {
      final lab = AudioLab()..openForTest({});
      expect(lab.loudBoost, 6);
      expect(lab.loudBassDb, 4.5);
      expect(lab.nativeConfig()['inputGain'], 6);
      expect(lab.nativeConfig()['limiterThreshold'], -3.0);
      expect(lab.nativeConfig()['limiterRatio'], 20.0);
    });

    test('Max/manual boost par net peak +12 se upar nahi (pehle +15..18)', () {
      final lab = AudioLab()..openForTest({})..loudMode = LoudMode.max;
      final c = lab.nativeConfig();
      expect(c['inputGain'], closeTo(6, 0.05), reason: 'boost9+bass6, hard ceiling 12');
      expect((c['inputGain'] as num) + lab.stackedPeakDb(),
          lessThanOrEqualTo(AudioLab.stackedHardCeilingDb + 0.01));
      lab.loudBoost = 12;
      final c2 = lab.nativeConfig();
      expect((c2['inputGain'] as num) + lab.stackedPeakDb(),
          lessThanOrEqualTo(AudioLab.stackedHardCeilingDb + 0.01),
          reason: 'slider max par bhi net ceiling');
      expect(lab.loudBassDb, 6, reason: 'bass proportional cap waisa hi');
    });

    test('MBC halka: Punchy ratio 2.5 threshold -10 (pehle 3.5/-18 pumping)', () {
      final lab = AudioLab()..openForTest({});
      final c = lab.nativeConfig();
      expect(c['ratio'], 2.5);
      expect(c['threshold'], -10.0);
      lab.loudMode = LoudMode.max;
      expect(lab.nativeConfig()['ratio'], closeTo(2.95, 0.01));
      expect(lab.nativeConfig()['threshold'], closeTo(-11.5, 0.01));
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
      expect(gains.reduce((a, b) => a > b ? a : b), greaterThan(4.0));
    });

    test('spatial gentler: default Wide width/haas/room/8D sab kam', () {
      final lab = AudioLab()..openForTest({});
      final p = lab.spatialParams;
      expect(p.width, closeTo(1.26, 0.01), reason: 'pehle 1.32, side hiss kam');
      expect(p.haasMs, closeTo(0.04, 0.001), reason: 'comb notch upar');
      expect(p.room, 0);
      lab.spatialMode = SpatialMode.concert;
      expect(lab.spatialParams.room, lessThan(0.11), reason: 'pehle 0.143');
      lab.spatialMode = SpatialMode.eightD;
      expect(lab.spatialParams.rotateDepth, closeTo(0.64, 0.01),
          reason: 'pehle 0.76, ek side peak kam');
    });

    test('reverb wet level 0 mB se upar kabhi nahi', () {
      final lab = AudioLab()..openForTest({});
      lab.reverbOn = true;
      lab.setRv('mix', 1);
      lab.setRv('wet', 1);
      final r = AudioLab.reverbNative(lab.nativeConfig());
      expect(r['reverbLevel']!, lessThanOrEqualTo(0));
      expect(r['reflectionsLevel']!, lessThanOrEqualTo(0));
      expect(lab.nativeConfig()['limiterOn'], isTrue,
          reason: 'reverb akele par bhi limiter guard');
    });
  });

  group('noise: platform chain', () {
    test('iPhone preamp total guard: boost double-count nahi', () async {
      final lab = AudioLab()..openForTest({})..loudMode = LoudMode.max;
      final b = IosSoundBackend();
      await b.apply(lab, lab.nativeConfig());
      expect(b.lastEq?['boostDb'], 8);
      expect(b.lastEq?['preampDb'], closeTo(-2.0, 0.05),
          reason: 'guard total 6 = preamp -2 + boost 8, net bass samet 12');
      // Manual preamp +6 Punchy: pehle preamp 6 + boost 6 + bass 4.5
      // = net 16.5; ab preamp 0, net 10.5.
      final lab2 = AudioLab()..openForTest({});
      lab2.eqOn = true;
      lab2.autoPreamp = false;
      lab2.preamp = 6;
      final b2 = IosSoundBackend();
      await b2.apply(lab2, lab2.nativeConfig());
      expect(b2.lastEq?['preampDb'], closeTo(0.0, 0.05));
      expect(b2.lastEq?['boostDb'], 6);
    });

    test('web Max preamp 6 (net 12), Punchy preamp 6 waisa hi', () async {
      final lab = AudioLab()..openForTest({})..loudMode = LoudMode.max;
      lab.loudOn = true;
      final backend = WebSoundBackend();
      await backend.apply(lab, lab.nativeConfig());
      expect(backend.lastEq?['preampDb'], closeTo(6, 0.05));
      final lab2 = AudioLab()..openForTest({});
      lab2.loudOn = true;
      await backend.apply(lab2, lab2.nativeConfig());
      expect(backend.lastEq?['preampDb'], closeTo(6, 0.05), reason: 'Punchy loudness waisi');
    });

    test('Windows ceiling +1 dB (112.2), headroom fill waisa hi', () {
      expect(ByteDesktopAudio.volumeCeiling, 112.2);
      expect(ByteDesktopAudio.boostedVolume(1, 6), closeTo(112.2, 0.5),
          reason: 'pehle 141 (+3dB) bina limiter hard clip karta tha');
      expect(ByteDesktopAudio.boostedVolume(0.5, 6), closeTo(99.8, 0.5),
          reason: 'loud gaana poora boost, reference level');
      expect(ByteDesktopAudio.boostedVolume(1, 0), 100);
    });

    test('Linux mpv: highpass pehle, compressor/limiter timing naram', () {
      final lab = AudioLab()..openForTest({});
      final g = mpvFilterGraph(lab);
      expect(g, contains('highpass=f=25'));
      expect(g.indexOf('highpass'), lessThan(g.indexOf('lowshelf')));
      expect(g, contains('lowshelf=f=100'));
      expect(g, contains('g=4.50'), reason: 'bass proportional waisa hi');
      expect(g, contains('acompressor='));
      expect(g, contains('attack=20:release=250'));
      expect(g, contains('alimiter=limit=0.71:attack=5:release=200'));
      expect(g.indexOf('lowshelf'), lessThan(g.indexOf('alimiter')));
    });

    test('native wiring: soft ceiling, MBC/limiter timing, web/iOS guard', () {
      final core = src(
          'packages/just_audio/android/src/main/java/com/ryanheise/just_audio/ByteFxCore.java');
      expect(core, contains('softCeil'),
          reason: 'spatial peaks 16-bit hard clip se pehle naram');
      expect(core, contains('0.24f * fb'), reason: 'room feedback kam');
      expect(core, contains('1.26f'), reason: '8D ek side peak kam');
      final kt = src(
          'android/app/src/main/kotlin/com/apurbalaskar/byteapp/ByteAudioLab.kt');
      expect(kt, contains('20f, 250f'), reason: 'MBC attack/release naram');
      expect(kt, contains('0.5f, 200f'), reason: 'limiter release lamba');
      final html = src('web/index.html');
      expect(html, contains("hp.type = 'highpass'"));
      expect(html, contains('1.41'), reason: 'biquad overlap kam');
      expect(html, contains('lim.release.value = 0.2'));
      expect(html, contains('roomFb.gain.value = 0.24'));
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
      expect(h, contains('cap.index < AudioQuality.lossless.index'),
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
      expect(h, contains('_bufferAheadMs >= 20000'),
          reason: 'link/cover preload 20s buffer ke baad');
      expect(h, contains('_bufferAheadMs >= 15000'),
          reason: 'deck preload gate waisa hi');
      final main = src('lib/main.dart');
      expect(main, contains('16 * 1024'), reason: 'buffering par background 16KB/s');
      expect(main, contains('64 * 1024'), reason: 'streaming par background 64KB/s');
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
          1 << 20,
          reason: '1MB piece, fail hissa jaldi dobara');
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
