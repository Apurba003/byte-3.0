// © 2026 Apurba Laskar
// 4.0.4 DEV team (Apu: BitChord jaisi audio quality + gaane ke
// side audio-output features): quality upgrade, stats-for-nerds /
// quality badge sach label, per-network quality, prefer-lossless,
// strict matching, output sheet controls. Code copy nahi, sirf
// feature feel, original implementation.
import 'dart:io';

import 'package:byte/audiolab/audio_lab.dart';
import 'package:byte/brand.dart';
import 'package:byte/core/models.dart';
import 'package:byte/core/quality_info.dart';
import 'package:byte/core/streams.dart';
import 'package:byte/core/web_stream_fallback.dart';
import 'package:byte/data/addons.dart';
import 'package:byte/data/settings.dart';
import 'package:byte/services.dart';
import 'package:byte/ui/player_parts.dart' show showOutputSheet;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

String src(String p) => File(p).readAsStringSync().replaceAll('\r\n', '\n');

AudioQuality? decide({
  bool enabled = true,
  AudioQuality ceiling = AudioQuality.lossless,
  AudioQuality? earnedCap = AudioQuality.high,
  int currentBitrate = 160000,
  bool currentLossless = false,
  bool streamed = true,
  bool playing = true,
  bool buffering = false,
  int playedMs = 45000,
  int bufferAheadMs = 95000,
  int? remainingMs = 180000,
  int rebufferEpisodes = 0,
  bool alreadyTried = false,
  bool cooldown = false,
}) => QualityUpgradePolicy.decide(
  enabled: enabled,
  ceiling: ceiling,
  earnedCap: earnedCap,
  currentBitrate: currentBitrate,
  currentLossless: currentLossless,
  streamed: streamed,
  playing: playing,
  buffering: buffering,
  playedMs: playedMs,
  bufferAheadMs: bufferAheadMs,
  remainingMs: remainingMs,
  rebufferEpisodes: rebufferEpisodes,
  alreadyTried: alreadyTried,
  cooldown: cooldown,
);

void main() {
  test('version 5.0.0 hai, pubspec 5.0.0+500, credit Apurba Laskar', () {
    expect(Brand.version, '5.0.0');
    expect(Brand.owner, 'Apurba Laskar');
    expect(src('pubspec.yaml'), contains('version: 5.0.0+500'));
  });

  group('quality upgrade policy', () {
    test('fast start 160, earn + healthy buffer = high upgrade', () {
      expect(decide(), AudioQuality.high);
    });

    test('earn nahi hua (cap normal) = upgrade nahi, ruk-ruk nahi', () {
      expect(decide(earnedCap: AudioQuality.normal), isNull);
      expect(decide(earnedCap: null), isNull);
    });

    test('buffer kamzor / buffering / rebuffer = upgrade nahi', () {
      expect(decide(bufferAheadMs: 10000), isNull);
      expect(decide(buffering: true), isNull);
      expect(decide(rebufferEpisodes: 1), isNull);
      expect(decide(cooldown: true), isNull);
    });

    test('buffered-to-end chhota gaana bhi upgrade ho sakta hai', () {
      expect(
        decide(bufferAheadMs: 57000, remainingMs: 60000),
        AudioQuality.high,
      );
    });

    test('ceiling normal (mobile data saver) = upgrade nahi', () {
      expect(decide(ceiling: AudioQuality.normal), isNull);
    });

    test('already 320 / lossless / tried / off / khatam hone wala = nahi', () {
      expect(
        decide(currentBitrate: 320000, earnedCap: AudioQuality.high),
        isNull,
      );
      expect(
        decide(
          currentBitrate: 900000,
          currentLossless: true,
          earnedCap: AudioQuality.lossless,
        ),
        isNull,
      );
      expect(decide(alreadyTried: true), isNull);
      expect(decide(enabled: false), isNull);
      expect(decide(remainingMs: 30000), isNull);
      expect(decide(playedMs: 5000), isNull);
      expect(decide(streamed: false), isNull);
      expect(decide(playing: false), isNull);
    });

    test(
      'candidate asal behtar tabhi switch (160->320 haan, 160->170 nahi)',
      () {
        expect(
          isBetterQuality(
            currentBitrate: 160000,
            currentLossless: false,
            candidateBitrate: 320000,
            candidateLossless: false,
          ),
          isTrue,
        );
        expect(
          isBetterQuality(
            currentBitrate: 160000,
            currentLossless: false,
            candidateBitrate: 170000,
            candidateLossless: false,
          ),
          isFalse,
        );
        expect(
          isBetterQuality(
            currentBitrate: 320000,
            currentLossless: false,
            candidateBitrate: 320000,
            candidateLossless: false,
          ),
          isFalse,
          reason: 'catalogue 320 hi max, same source par switch nahi',
        );
        expect(
          isBetterQuality(
            currentBitrate: 320000,
            currentLossless: false,
            candidateBitrate: 900000,
            candidateLossless: true,
          ),
          isTrue,
        );
        expect(
          isBetterQuality(
            currentBitrate: 900000,
            currentLossless: true,
            candidateBitrate: 320000,
            candidateLossless: false,
          ),
          isFalse,
          reason: 'lossless se neeche kabhi upgrade nahi',
        );
      },
    );

    test('tier asal bitrate se: 320 AAC high hai, lossless nahi', () {
      expect(
        tierForStream(bitrate: 320000, lossless: false),
        AudioQuality.high,
      );
      expect(
        tierForStream(bitrate: 160000, lossless: false),
        AudioQuality.normal,
      );
      expect(tierForStream(bitrate: 96000, lossless: false), AudioQuality.low);
      expect(
        tierForStream(bitrate: 900000, lossless: true),
        AudioQuality.lossless,
      );
    });

    test('handler wiring: earn ke baad try, abort par purana stream wapas', () {
      final h = src('lib/player/byte_handler.dart');
      expect(h, contains('unawaited(_maybeQualityUpgrade())'));
      expect(h, contains('QualityUpgradePolicy.decide'));
      expect(
        h,
        contains('_noteStream(it, old)'),
        reason: 'abort par stats sach',
      );
      expect(h, contains('Future<bool> switchQualityNow'));
      expect(h, contains('Future<bool> revertQuality'));
      // 4.0.3 limiter/adaptive chheda nahi: cap normal start waisa hi
      expect(h, contains('_cap ??= AudioQuality.normal'));
    });
  });

  group('stats-for-nerds / quality badge sach label', () {
    test('online AAC 320: lossless shabd nahi, fake sample rate nahi', () {
      final line = nerdStatsLine(
        codec: 'AAC',
        lossless: false,
        bitrate: 320000,
        source: 'Online catalogue',
      );
      expect(line, 'AAC · 320 kbps · Online catalogue');
      expect(line, isNot(contains('Lossless')));
      expect(line, isNot(contains('kHz')));
      expect(
        qualityBadgeLabel(codec: 'AAC', lossless: false, bitrate: 320000),
        'AAC 320',
      );
    });

    test('asal hi-res lossless: codec, bit depth, sample rate, source', () {
      final f = SourceFormat.fromJson({
        'codec': 'flac',
        'bitDepth': 24,
        'sampleRate': 96000,
        'bitrate': 2800000,
      });
      expect(
        f.statsLabel(source: 'Addon'),
        'Lossless · FLAC · 24-bit/96 kHz · 2800 kbps · Addon',
      );
      expect(
        qualityBadgeLabel(
          codec: f.codec,
          lossless: f.lossless,
          bitrate: f.bitrate,
        ),
        'FLAC Lossless',
      );
    });

    test('YouTube opus sample rate jab source bataye tabhi', () {
      final s = pickAudioStream({
        '_client': 'WEB_REMIX',
        'streamingData': {
          'adaptiveFormats': [
            {
              'itag': 251,
              'mimeType': 'audio/webm; codecs="opus"',
              'bitrate': 160000,
              'audioSampleRate': '48000',
              'url': 'https://x.example/a?expire=4102444800',
            },
          ],
        },
      }, AudioQuality.high);
      expect(s?.sampleRate, 48000);
      expect(
        nerdStatsLine(
          codec: s!.codecLabel,
          lossless: s.lossless,
          bitrate: s.bitrate,
          sampleRate: s.sampleRate,
          source: 'Online',
        ),
        'OPUS · 48 kHz · 160 kbps · Online',
      );
    });

    test('player badge + nerd stats wiring hai', () {
      final np = src('lib/ui/now_playing.dart');
      expect(np, contains("ValueKey('quality-badge')"));
      expect(np, contains('nerdStatsLine'));
      expect(np, contains('statsLabel'));
    });
  });

  group('per-network quality + prefer-lossless', () {
    test('defaults: wifi/mobile lossless, prefer-lossless ON, upgrade ON', () {
      final st = Settings();
      expect(st.wifiQuality, AudioQuality.lossless);
      expect(st.mobileQuality, AudioQuality.lossless);
      expect(st.preferLossless, isTrue);
      expect(st.qualityUpgrade, isTrue);
    });

    test('addon ceiling: mobile Normal par lossless data nahi khata', () {
      final streams = <Map>[
        {'url': 'a.m4a', 'codec': 'aac', 'bitrate': 160000},
        {
          'url': 'b.flac',
          'codec': 'flac',
          'bitDepth': 24,
          'sampleRate': 96000,
          'bitrate': 2800000,
        },
        {'url': 'c.m4a', 'codec': 'aac', 'bitrate': 320000},
      ];
      expect(
        Addons.bestStreamOf(streams, quality: AudioQuality.normal)['url'],
        'a.m4a',
        reason: 'cap ke andar sabse high',
      );
      expect(
        Addons.bestStreamOf(streams, quality: AudioQuality.lossless)['url'],
        'b.flac',
        reason: 'prefer-lossless default: hi-res sabse upar',
      );
      expect(
        Addons.bestStreamOf(
          streams,
          quality: AudioQuality.lossless,
          preferLossless: false,
        )['url'],
        'b.flac',
        reason: 'prefer off par bhi bitrate sabse zyada wahi hai',
      );
      final onlyBig = <Map>[
        {'url': 'b.flac', 'codec': 'flac', 'bitrate': 2800000},
        {'url': 'c.m4a', 'codec': 'aac', 'bitrate': 320000},
      ];
      expect(
        Addons.bestStreamOf(onlyBig, quality: AudioQuality.low)['url'],
        'c.m4a',
        reason: 'sab cap se upar hon toh sabse halka',
      );
    });

    test('addon quality per-network wiring (mobile par wifi quality nahi)', () {
      final sv = src('lib/services.dart');
      expect(
        sv,
        contains(
          'player.onWifi ? settings.wifiQuality : settings.mobileQuality',
        ),
      );
      expect(sv, contains('addons.preferLossless'));
    });

    test('settings UI mein dono network + dono toggle hain', () {
      final ss = src('lib/ui/screens/settings_screen.dart');
      expect(ss, contains("'On Wi-Fi'"));
      expect(ss, contains("'On mobile data'"));
      expect(ss, contains("'Prefer lossless'"));
      expect(ss, contains("'Auto quality upgrade'"));
    });
  });

  group('strict matching', () {
    Item song(String t, String a, int d) => Item(
      kind: ItemKind.song,
      id: 'x',
      title: t,
      artists: [ArtistRef(a)],
      durationSec: d,
    );
    Map cand(String n, String a, int d, String link) => {
      'name': n,
      'primaryArtists': a,
      'duration': '$d',
      'downloadUrl': [
        {'quality': '320kbps', 'link': link},
      ],
    };

    test('karaoke/cover same title+artist+duration par bhi nahi bajta', () {
      final it = song('Tum Hi Ho', 'Arijit Singh', 262);
      expect(
        WebStreamFallback.bestMatch(it, [
          cand(
            'Tum Hi Ho (Karaoke Version)',
            'Arijit Singh',
            262,
            'https://x/k_320.mp4',
          ),
        ]),
        isNull,
        reason: 'galat recording high quality ke naam par nahi',
      );
      expect(
        WebStreamFallback.bestMatch(it, [
          cand('Tum Hi Ho (Cover)', 'Arijit Singh', 262, 'https://x/c_320.mp4'),
          cand('Tum Hi Ho', 'Arijit Singh', 262, 'https://x/real_320.mp4'),
        ])?.links['high'],
        'https://x/real_320.mp4',
      );
    });

    test('user ne khud cover maanga ho toh cover chalega', () {
      final it = song('Tum Hi Ho Cover', 'Arijit Singh', 262);
      final m = WebStreamFallback.bestMatch(it, [
        cand('Tum Hi Ho Cover', 'Arijit Singh', 262, 'https://x/c_320.mp4'),
      ]);
      expect(m?.links['high'], 'https://x/c_320.mp4');
    });
  });

  group('Dolby Atmos sach label + loud noise guard', () {
    test('asal Atmos codec par hi Dolby Atmos label', () {
      final joc = SourceFormat.fromJson({
        'codec': 'eac3-joc',
        'bitrate': 768000,
        'sampleRate': 48000,
      });
      expect(joc.atmos, isTrue);
      expect(joc.badge, 'Dolby Atmos');
      expect(
        joc.statsLabel(source: 'Addon'),
        'Dolby Atmos · E-AC-3 JOC · 48 kHz · 768 kbps · Addon',
      );
      expect(
        qualityBadgeLabel(
          codec: joc.codecDisplay,
          lossless: false,
          atmos: joc.atmos,
        ),
        'Dolby Atmos',
      );
      // Plain E-AC-3 / .ec3 file Atmos nahi hai — label kabhi nahi.
      final plain = SourceFormat.fromJson({'codec': 'eac3', 'bitrate': 640000});
      expect(plain.atmos, isFalse);
      expect(plain.badge, isNull);
      expect(plain.statsLabel(), 'E-AC-3 · 640 kbps');
      expect(
        SourceFormat.fromPath('song.ec3')!.atmos,
        isFalse,
        reason: 'extension se Atmos claim nahi',
      );
      expect(SourceFormat.fromPath('song.flac')!.lossless, isTrue);
      expect(SourceFormat.fromPath('song.m4a')!.lossless, isFalse);
    });

    test(
      'Atmos prefer on = Atmos version sabse upar, off = lossless pehle',
      () {
        final streams = <Map>[
          {
            'url': 'a.flac',
            'codec': 'flac',
            'bitDepth': 24,
            'sampleRate': 96000,
            'bitrate': 2800000,
          },
          {'url': 'b.ec3', 'codec': 'eac3-joc', 'bitrate': 768000},
          {'url': 'c.m4a', 'codec': 'aac', 'bitrate': 320000},
        ];
        expect(Addons.bestStreamOf(streams, preferAtmos: true)['url'], 'b.ec3');
        expect(Addons.bestStreamOf(streams)['url'], 'a.flac');
        // Mobile Normal ceiling par Atmos (768k) data nahi khayega.
        expect(
          Addons.bestStreamOf(
            streams,
            quality: AudioQuality.normal,
            preferAtmos: true,
          )['url'],
          'c.m4a',
          reason: 'sab cap se upar hon toh sabse halka',
        );
      },
    );

    test('loud guard 4.0.3 wala hi: limiter -3, ceilings 7/8, boost cap 9', () {
      expect(AudioLab.limiterCeilingDb, -3.0);
      expect(AudioLab.stackedNetCeilingDb, 7.0);
      expect(AudioLab.stackedHardCeilingDb, 8.0);
      expect(AudioLab.guardedBoostCapDb, 6.0);
      final lab = AudioLab()..openForTest({});
      lab.loudBoost = 12;
      expect(lab.loudBoost, 9, reason: 'slider kitna bhi ghumao, cap 9');
      expect(lab.loudBassDb, lessThanOrEqualTo(AudioLab.loudBassMaxDb));
    });
  });

  group('legal source se fetch (fake nahi)', () {
    Map<String, dynamic> playerWith(List<Map> fmts) => {
      '_client': 'WEB_REMIX',
      'streamingData': {'adaptiveFormats': fmts},
    };
    Map fmt(int itag, String mime, int br) => {
      'itag': itag,
      'mimeType': mime,
      'bitrate': br,
      'audioSampleRate': '48000',
      'url': 'https://x.example/$itag?expire=4102444800',
    };

    test('YouTube asal FLAC de toh lossless fetch, label sach', () {
      final s = pickAudioStream(
        playerWith([
          fmt(251, 'audio/webm; codecs="opus"', 160000),
          fmt(999, 'audio/flac', 900000),
        ]),
        AudioQuality.lossless,
      );
      expect(s?.lossless, isTrue);
      expect(s?.qualityLabel, 'Lossless · FLAC · 900 kbps');
    });

    test('Atmos on + source JOC de toh Atmos fetch; plain ec-3 Atmos nahi', () {
      final joc = pickAudioStream(
        playerWith([
          fmt(251, 'audio/webm; codecs="opus"', 160000),
          fmt(328, 'audio/mp4; codecs="ec-3-joc"', 384000),
        ]),
        AudioQuality.lossless,
        preferAtmos: true,
      );
      expect(joc?.atmos, isTrue);
      expect(joc?.qualityLabel, 'Dolby Atmos · E-AC-3 JOC · 384 kbps');
      final plain = pickAudioStream(
        playerWith([
          fmt(251, 'audio/webm; codecs="opus"', 160000),
          fmt(327, 'audio/mp4; codecs="ec-3"', 384000),
        ]),
        AudioQuality.lossless,
        preferAtmos: true,
      );
      expect(
        plain?.codecLabel,
        'E-AC-3',
        reason: 'surround fetch hua, label sach',
      );
      expect(plain?.atmos, isFalse, reason: 'plain ec-3 ko Atmos nahi kaha');
      expect(plain?.qualityLabel, isNot(contains('Atmos')));
    });

    test('Atmos off ho toh lossless stereo Atmos se pehle', () {
      final s = pickAudioStream(
        playerWith([
          fmt(328, 'audio/mp4; codecs="ec-3-joc"', 384000),
          fmt(999, 'audio/flac', 900000),
        ]),
        AudioQuality.lossless,
      );
      expect(s?.codecLabel, 'FLAC');
    });

    test('resolver/addon prefer wiring services mein hai', () {
      final sv = src('lib/services.dart');
      expect(sv, contains('resolver.preferAtmos'));
      expect(sv, contains('addons.preferAtmos'));
      final pp = src('lib/ui/player_parts.dart');
      expect(pp, contains('No addon/server source is added yet'));
    });
  });

  group('audio output sheet (gaane ke side)', () {
    setUp(() async {
      Services.i = await makeServices();
      Services.i.lab.openForTest();
    });

    testWidgets(
      'quality, stats, toggles, bit-perfect, EQ, spatial sab real controls',
      (t) async {
        t.view.physicalSize = const Size(390 * 2, 3000 * 2);
        t.view.devicePixelRatio = 2;
        addTearDown(t.view.reset);
        await t.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (c) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => showOutputSheet(c),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        );
        await t.tap(find.text('open'));
        for (var i = 0; i < 8; i++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        expect(find.text('Audio output'), findsOneWidget);
        expect(find.byKey(const ValueKey('output-quality')), findsOneWidget);
        expect(find.byKey(const ValueKey('output-stats')), findsOneWidget);
        for (final q in AudioQuality.values) {
          expect(
            find.byKey(ValueKey('output-quality-${q.name}')),
            findsOneWidget,
            reason: q.name,
          );
        }
        expect(find.text('Wi-Fi · in use'), findsOneWidget);
        expect(find.text('Mobile data'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('output-prefer-lossless')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('output-auto-upgrade')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('output-bit-perfect')),
          findsOneWidget,
        );
        expect(find.text('Equalizer'), findsOneWidget);
        expect(find.text('Phone sound settings'), findsOneWidget);
        expect(find.byKey(const ValueKey('output-loudness')), findsOneWidget);
        expect(find.text('Spatial audio'), findsOneWidget);
        expect(find.byKey(const ValueKey('output-atmos')), findsOneWidget);
        expect(
          find.textContaining("can't play Dolby Atmos"),
          findsOneWidget,
          reason: 'capable na ho toh sach note, fake Atmos nahi',
        );
        // Loud option player side se: modes + sliders (loudness on default)
        expect(find.byKey(const ValueKey('output-loud-max')), findsOneWidget);
        expect(find.byKey(const ValueKey('output-boost')), findsOneWidget);
        expect(find.byKey(const ValueKey('output-bass')), findsOneWidget);
        expect(find.textContaining('Online is lossy'), findsOneWidget);

        // Mobile ceiling alag set hota hai, Wi-Fi waisa hi rehta hai.
        await t.ensureVisible(find.text('Mobile data'));
        await t.tap(find.text('Mobile data'));
        await t.pump();
        await t.ensureVisible(
          find.byKey(const ValueKey('output-quality-normal')),
        );
        await t.tap(find.byKey(const ValueKey('output-quality-normal')));
        await t.pump(const Duration(milliseconds: 300));
        expect(Services.i.settings.mobileQuality, AudioQuality.normal);
        expect(Services.i.settings.wifiQuality, AudioQuality.lossless);
        Navigator.of(t.element(find.text('Audio output'))).pop();
        for (var i = 0; i < 8; i++) {
          await t.pump(const Duration(milliseconds: 100));
        }
      },
    );

    test('3-dots mein Audio output & quality row hai', () {
      final pp = src('lib/ui/player_parts.dart');
      expect(pp, contains("'Audio output & quality'"));
      expect(pp, contains('showOutputSheet(context)'));
    });
  });
}
