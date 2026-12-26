// © 2026 Apurba Laskar
// 5.0 DEV team A (Apu: teeno app jaisi features exact, original
// implementation, credit Apurba Laskar; Audio Lab kaam kare, loud
// bass boost alag feature, rukna/fatna nahi, sach label fake nahi).
import 'dart:io';

import 'package:byte/audiolab/audio_lab.dart';
import 'package:byte/audiolab/mpv_filters.dart';
import 'package:byte/brand.dart';
import 'package:byte/core/quality_info.dart';
import 'package:byte/core/streams.dart';
import 'package:byte/player/crossfade.dart' show automixBufferHealthy;
import 'package:flutter_test/flutter_test.dart';

String src(String p) => File(p).readAsStringSync().replaceAll('\r\n', '\n');

AudioStream stream(String mime, int bitrate) => AudioStream(
  itag: 1,
  url: 'https://example.invalid/a',
  mime: mime,
  bitrate: bitrate,
  expiresAt: DateTime.now().add(const Duration(hours: 1)),
  client: 'TEST',
);

void main() {
  test(
    '5.0.0+500, credit Apurba Laskar, base-href /byte-5.0/, logo same files',
    () {
      expect(Brand.version, '5.0.0');
      expect(Brand.owner, 'Apurba Laskar');
      expect(Brand.copyright, contains('Apurba Laskar'));
      expect(src('pubspec.yaml'), contains('version: 5.0.0+500'));
      expect(src('pubspec.yaml'), contains('Apurba Laskar'));
      expect(
        src('.github/workflows/pages.yml'),
        contains('--base-href /byte-5.0/'),
      );
      expect(src('README.md'), contains('# Byte 5.0'));
      expect(src('README.md'), contains('apurba003.github.io/byte-5.0/'));
      expect(src('README.md'), contains('Credit: Apurba Laskar'));
      // Logo same rakha: drawn logo + web icons base tree se aaye hain.
      expect(File('lib/ui/logo.dart').existsSync(), isTrue);
      expect(File('web/favicon.png').lengthSync(), greaterThan(0));
      expect(File('web/icons/Icon-192.png').lengthSync(), greaterThan(0));
      expect(src('web/index.html'), contains('Apurba Laskar'));
    },
  );

  group('loud bass boost alag feature (Audio Lab + web graph)', () {
    test(
      'Boost slider ghumaya = explicit, web graph route karega (dummy nahi)',
      () {
        final lab = AudioLab()..openForTest({});
        expect(lab.loudOn, isTrue, reason: 'default on');
        expect(lab.loudOnExplicit, isFalse);
        expect(
          WebSoundBackend.ownsGraph(lab),
          isFalse,
          reason: 'default graph route nahi (lock-screen plain)',
        );
        lab.loudBoost = 7;
        expect(
          lab.loudOnExplicit,
          isTrue,
          reason: 'slider = user ka explicit action',
        );
        expect(WebSoundBackend.ownsGraph(lab), isTrue);
        expect(
          WebSoundBackend.gainsFor(lab).first,
          greaterThan(0),
          reason: 'bass shelf band gain mein asal hai',
        );
      },
    );

    test('Bass slider alag: boost se independent, mode par auto wapas', () {
      final lab = AudioLab()..openForTest({});
      lab.loudBoost = 2;
      lab.loudBassManualDb = 3.5;
      expect(lab.loudBassDb, 3.5);
      lab.loudBoost = 9;
      expect(
        lab.loudBassDb,
        3.5,
        reason: 'manual bass boost badhne se nahi badla',
      );
      expect(lab.loudOnExplicit, isTrue);
      lab.loudMode = LoudMode.gentle; // boost 2, bass auto
      expect(lab.loudBassManualDb, isNull);
      expect(lab.loudBassDb, closeTo(2 * AudioLab.loudBassRatio, 0.001));
      // Bass shelf (correction wala) bhi alag feature hai.
      lab.bassShelfDb = 6;
      expect(lab.correctionOn, isTrue);
      expect(WebSoundBackend.ownsGraph(lab), isTrue);
    });

    test('loudness off ho toh slider setter khud on nahi karta', () {
      final lab = AudioLab()..openForTest({'ldOn': false});
      lab.loudBoost = 8;
      lab.loudBassManualDb = 3;
      expect(lab.loudOn, isFalse);
      expect(lab.loudOnExplicit, isFalse);
      expect(lab.loudBassDb, 0);
    });

    test('party/host sound mein manual bass bhi jaata hai, restore exact', () {
      expect(AudioLab.partyKeys, contains('ldBass'));
      final guest = AudioLab()..openForTest({'ldBass': 1.0, 'ldOn': true});
      guest.borrow({'ldOn': true, 'ldBoost': 7.0, 'ldBass': 3.5});
      expect(guest.loudBassDb, 3.5, reason: 'host ka manual bass guest par');
      guest.restoreOwn();
      expect(guest.loudBassManualDb, 1.0, reason: 'apna bass wapas exact');
    });

    test(
      'Windows/Mac dummy slider nahi: caps gate + sach note source mein',
      () {
        final screen = src('lib/ui/screens/audio_lab_screen.dart');
        expect(
          screen,
          contains('enabled: lab.loudOn && caps.loudness && caps.eq'),
        );
        expect(screen, contains('bass shelf/compression not available'));
        final pp = src('lib/ui/player_parts.dart');
        expect(
          pp,
          contains('caps.eq ? (v) => lab.loudBassManualDb = v : null'),
        );
        expect(
          pp,
          contains('on && caps.eq ? (v) => lab.loudBassManualDb = v : null'),
        );
      },
    );
  });

  group('fatna nahi: limiter ceiling guard har jagah', () {
    test(
      '-3 dB ceiling, max stacking par bhi net peak hard ceiling ke andar',
      () {
        expect(AudioLab.limiterCeilingDb, -3.0);
        expect(AudioLab.limiterCeilingLinear, closeTo(0.708, 0.001));
        final lab = AudioLab()..openForTest({});
        lab.loudMode = LoudMode.max;
        lab.loudBoost = 9;
        lab.loudBassManualDb = AudioLab.loudBassMaxDb;
        lab.bassShelfDb = AudioLab.shelfMaxDb;
        lab.tiltDb = AudioLab.tiltMaxDb;
        final cfg = lab.nativeConfig();
        expect(cfg['limiterOn'], isTrue);
        expect(cfg['limiterThreshold'], -3.0);
        final net = (cfg['inputGain'] as num).toDouble() + lab.stackedPeakDb();
        expect(net, lessThanOrEqualTo(AudioLab.stackedHardCeilingDb + 0.001));
        // Linux mpv chain limiter par khatam hoti hai.
        final graph = mpvFilterGraph(lab);
        expect(graph, contains('alimiter=limit=0.71'));
        expect(
          graph.indexOf('alimiter'),
          greaterThan(graph.indexOf('lowshelf')),
        );
      },
    );

    test('spatial/reverb akele on hon tab bhi limiter on', () {
      final lab = AudioLab()
        ..openForTest({'ldOn': false, 'spMode': SpatialMode.threeD.index});
      expect(lab.nativeConfig()['limiterOn'], isTrue);
      final lab2 = AudioLab()
        ..openForTest({'ldOn': false, 'spMode': 0, 'rvOn': true});
      expect(lab2.nativeConfig()['limiterOn'], isTrue);
    });
  });

  group('sach label: lossless/Atmos/spatial fake nahi', () {
    test('AAC 320 lossless nahi, FLAC lossless, plain E-AC-3 Atmos nahi', () {
      expect(stream('audio/mp4; codecs="mp4a.40.2"', 320000).lossless, isFalse);
      expect(
        stream('audio/mp4; codecs="mp4a.40.2"', 320000).qualityLabel,
        'AAC · 320 kbps',
      );
      expect(
        stream('audio/flac', 1411000).qualityLabel,
        contains('Lossless · FLAC'),
      );
      expect(stream('audio/mp4; codecs="ec-3"', 384000).atmos, isFalse);
      expect(
        stream('audio/mp4; codecs="ec-3"', 384000).qualityLabel,
        isNot(contains('Atmos')),
      );
      expect(stream('audio/mp4; codecs="ec-3 joc"', 768000).atmos, isTrue);
      expect(
        qualityBadgeLabel(codec: 'aac', lossless: false, bitrate: 320000),
        'AAC 320',
      );
      expect(
        nerdStatsLine(codec: 'aac', lossless: false, bitrate: 320000),
        isNot(contains('Lossless')),
      );
    });
  });

  group('rukna nahi + Mix/output side features wiring', () {
    test('Mix overlap buffer gate: buffer kam = overlap skip', () {
      expect(
        automixBufferHealthy(streaming: true, bufferedMs: 5000, endMs: 20000),
        isFalse,
      );
      expect(
        automixBufferHealthy(streaming: true, bufferedMs: 19500, endMs: 20000),
        isTrue,
      );
      expect(
        automixBufferHealthy(streaming: false, bufferedMs: 0, endMs: 20000),
        isTrue,
      );
    });

    test('output sheet + Mix controls + Audio Lab 3-dots mein hain', () {
      final pp = src('lib/ui/player_parts.dart');
      expect(pp, contains("'Audio output & quality'"));
      expect(pp, contains('const MixControls(),'));
      expect(pp, contains("ValueKey('output-bass')"));
      expect(pp, contains("ValueKey('output-boost')"));
      expect(pp, contains("ValueKey('output-atmos')"));
    });
  });

  group('normal sound saaf + sound/bass/loudness alag option', () {
    test(
      'default normal chain: limiter on, net peak ceiling ke andar, gain cap',
      () {
        final lab = AudioLab()..openForTest({});
        final cfg = lab.nativeConfig();
        expect(cfg['limiterOn'], isTrue);
        expect(cfg['limiterThreshold'], -3.0);
        final net = (cfg['inputGain'] as num).toDouble() + lab.stackedPeakDb();
        expect(net, lessThanOrEqualTo(AudioLab.stackedHardCeilingDb + 0.001));
        for (final g in (cfg['gains'] as List).cast<num>()) {
          expect(g.abs(), lessThanOrEqualTo(AudioLab.stackedBandCapDb));
        }
      },
    );

    test(
      'Preamp (sound level) EQ off par bhi asal, limiter guard ke saath',
      () {
        final lab = AudioLab()..openForTest({'ldOn': false, 'spMode': 0});
        expect(lab.eqOn, isFalse);
        expect(
          lab.effectivePreamp,
          0,
          reason: 'auto preamp EQ off par level nahi ghataata',
        );
        lab.autoPreamp = false;
        lab.preamp = 6;
        expect(lab.manualPreampOn, isTrue);
        expect(lab.effectivePreamp, 6);
        expect(
          lab.nativeConfig()['inputGain'],
          greaterThan(0),
          reason: 'sound level asal badha',
        );
        expect(
          lab.nativeConfig()['limiterOn'],
          isTrue,
          reason: 'fatna nahi: ceiling guard on',
        );
        expect(
          WebSoundBackend.ownsGraph(lab),
          isTrue,
          reason: 'web par bhi dummy nahi',
        );
        // Bass aur loudness isse alag hain: preamp badalne se woh nahi badle.
        expect(lab.loudBassDb, 0);
        lab.loudOn = true;
        lab.loudBoost = 4;
        lab.loudBassManualDb = 3;
        expect(lab.effectivePreamp, 6, reason: 'sound level alag raha');
        expect(lab.loudBoost, 4);
        expect(lab.loudBassDb, 3);
      },
    );
  });
}
