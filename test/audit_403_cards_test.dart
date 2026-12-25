import 'dart:io';
import 'dart:math';

import 'package:byte/core/models.dart';
import 'package:byte/data/stats.dart';
import 'package:byte/ui/cards/card_capture.dart';
import 'package:byte/ui/cards/card_data.dart';
import 'package:byte/ui/cards/home_hero_card.dart';
import 'package:byte/ui/cards/profile_id_card.dart';
import 'package:byte/ui/cards/song_card.dart';
import 'package:byte/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// Byte 4.0 (Apu): Mochy jaisa card feature, Byte ke apne original
// implementation se — Profile ID card, Song card, Home hero/gacha card.
Item song(String id, String title, {String artist = 'Artist', ItemKind kind = ItemKind.song}) =>
    Item(kind: kind, id: id, title: title, artists: [ArtistRef(artist)], durationSec: 214);

Widget wrap(Widget child, {bool reduce = false}) => MaterialApp(
  theme: ByteTheme.build(Brightness.dark),
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: reduce, size: const Size(420, 900)),
    child: Scaffold(body: SingleChildScrollView(child: child)),
  ),
);

void main() {
  test('listening time aur card file naam saaf banta hai', () {
    expect(formatListeningTime(0), '0 min');
    expect(formatListeningTime(45 * 60000), '45 min');
    expect(formatListeningTime((2 * 60 + 15) * 60000), '2 hr 15 min');
    expect(formatListeningTime(26 * 60 * 60000), '1 din 2 hr');
    expect(cardFileName('byte-song', 'Tum Hi Ho / Arijit?'), 'byte-song-tum-hi-ho-arijit.png');
    expect(cardFileName('byte-id', '   '), 'byte-id.png');
  });

  test('stats aggregate: total, top song, top artist sab saal mila kar', () {
    final a = song('a', 'Pehla', artist: 'Singer One');
    final b = song('b', 'Dusra', artist: 'Singer Two');
    final y1 = YearStats(2025, [SongStat(a, 600000, 3), SongStat(b, 300000, 5)], const [], const []);
    final y2 = YearStats(2026, [SongStat(a, 600000, 4)], const [], const []);
    final agg = aggregateListening([y1, y2]);
    expect(agg.totalMs, 1500000);
    expect(agg.plays, 12);
    expect(agg.topSong?.id, 'a', reason: 'plays sabse zyada (7)');
    expect(agg.topSongPlays, 7);
    expect(agg.topArtist, 'Singer One');
    expect(aggregateListening(const []).topSong, isNull);
  });

  test('hero pool: repeat pehle, duplicate/non-song bahar; gacha current ko chhode', () {
    final r = song('r', 'Repeat Wala');
    final p = song('p', 'Picked');
    final album = song('al', 'Album', kind: ItemKind.album);
    final pool = heroPool(repeat: [r], picked: [p, r, album], history: [song('h', 'History')], liked: [p]);
    expect(pool.map((e) => e.id), ['r', 'p', 'h']);
    expect(pickHeroSong(pool)?.id, 'r');
    expect(pickHeroSong(const []), isNull);
    // Gacha: ek se zyada ho to wahi gaana dobara nahi aaye.
    for (var seed = 0; seed < 20; seed++) {
      expect(gachaPick(pool, random: Random(seed), avoidId: 'r')?.id, isNot('r'));
    }
    expect(
      gachaPick([r], random: Random(1), avoidId: 'r')?.id,
      'r',
      reason: 'ek hi gaana ho to wahi',
    );
    expect(gachaPick(const [], random: Random(1)), isNull);
  });

  testWidgets('Profile ID card: photo jagah, naam, stats, top song/artist, Byte credit', (t) async {
    await t.pumpWidget(
      wrap(
        const ProfileIdCard(
          data: ProfileCardData(
            name: 'Apu',
            handle: '@apu',
            totalMs: 135 * 60000,
            plays: 42,
            likedCount: 17,
            topSongTitle: 'Tum Hi Ho',
            topArtist: 'Arijit Singh',
          ),
        ),
      ),
    );
    expect(find.byKey(const ValueKey('profile-id-card')), findsOneWidget);
    expect(find.text('Apu'), findsOneWidget);
    expect(find.textContaining('2 hr 15 min'), findsWidgets);
    expect(find.textContaining('42'), findsWidgets);
    expect(find.textContaining('17'), findsWidgets);
    expect(find.textContaining('Tum Hi Ho'), findsOneWidget);
    expect(find.textContaining('Arijit Singh'), findsOneWidget);
    expect(find.textContaining('Apurba Laskar'), findsOneWidget);
  });

  testWidgets('Song card: artwork jagah, title, artist, Byte credit', (t) async {
    await t.pumpWidget(wrap(SongCard(item: song('x', 'Kesariya', artist: 'Arijit Singh'), plays: 9)));
    expect(find.byKey(const ValueKey('song-card')), findsOneWidget);
    expect(find.text('Kesariya'), findsOneWidget);
    expect(find.textContaining('Arijit Singh'), findsOneWidget);
    expect(find.textContaining('9 plays'), findsOneWidget);
    expect(find.textContaining('Apurba Laskar'), findsOneWidget);
  });

  testWidgets('Home hero card: tap par play, gacha button alag; reduce mein switch instant', (t) async {
    var played = 0, gacha = 0;
    await t.pumpWidget(wrap(HomeHeroCard(song: song('r', 'Repeat Wala'), label: 'On repeat', onPlay: () => played++, onGacha: () => gacha++), reduce: true));
    expect(find.byKey(const ValueKey('home-hero-card')), findsOneWidget);
    expect(find.text('Repeat Wala'), findsOneWidget);
    expect(find.textContaining('ON REPEAT'), findsOneWidget);
    final sw = t.widget<AnimatedSwitcher>(find.byType(AnimatedSwitcher).first);
    expect(sw.duration, Duration.zero, reason: 'reduce animation par hero switch instant');
    await t.tap(find.byKey(const ValueKey('hero-play')));
    expect(played, 1);
    await t.tap(find.byKey(const ValueKey('hero-gacha')));
    expect(gacha, 1);
    expect(played, 1, reason: 'gacha tap se play nahi hona chahiye');
  });

  testWidgets('card capture: RepaintBoundary se asli PNG bytes bante hain', (t) async {
    final key = GlobalKey();
    await t.pumpWidget(
      wrap(
        RepaintBoundary(
          key: key,
          child: const SizedBox(
            width: 200,
            height: 120,
            child: ColoredBox(color: Colors.red, child: Text('Byte card')),
          ),
        ),
      ),
    );
    await t.pump();
    final bytes = await t.runAsync(() => captureCardPng(key));
    expect(bytes, isNotNull);
    expect(bytes!.length, greaterThan(100));
    expect(bytes.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47], reason: 'PNG magic bytes');
  });

  test('wiring: profile menu, gaane ke menu aur home par card feature laga hai', () {
    expect(File('lib/ui/account_ui.dart').readAsStringSync(), contains('acct-id-card'));
    expect(File('lib/ui/widgets.dart').readAsStringSync(), contains("'Song card'"));
    expect(File('lib/ui/screens/home_screen.dart').readAsStringSync(), contains('HomeHeroSection'));
    // Share/save dono raaste code mein hain (share na ho to save fallback).
    final capture = File('lib/ui/cards/card_capture.dart').readAsStringSync();
    expect(capture, contains('SharePlus'));
    expect(capture, contains('saveFile'));
    expect(capture, contains('RepaintBoundary'));
  });
}
