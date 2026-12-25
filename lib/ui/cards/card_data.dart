// Byte © 2026 Apurba Laskar
import 'dart:math';
import 'dart:typed_data';

import '../../core/models.dart';
import '../../data/stats.dart';

/// Byte 4.0 card feature (Apu) ka data hisaab: Profile ID card ke stats,
/// Home hero ke liye repeat/picked gaana, aur gacha (random) pick.
/// Sab kuch Byte ka apna original code hai; data wahi hai jo app pehle
/// se rakhta hai (ListeningStats, history, liked) — kuch naya collect
/// nahi hota.

/// Profile ID card par dikhne wala data.
class ProfileCardData {
  final String name;
  final String? handle;

  /// Account ki photo (network) ya Apu ki chuni profile photo ke bytes.
  /// Bytes pehle jeette hain.
  final String? photoUrl;
  final Uint8List? photoBytes;
  final int totalMs;
  final int plays;
  final int likedCount;
  final String? topSongTitle;
  final String? topArtist;

  const ProfileCardData({
    required this.name,
    this.handle,
    this.photoUrl,
    this.photoBytes,
    this.totalMs = 0,
    this.plays = 0,
    this.likedCount = 0,
    this.topSongTitle,
    this.topArtist,
  });

  String get listeningLabel => formatListeningTime(totalMs);
  String get initial => name.trim().isEmpty ? 'B' : String.fromCharCode(name.trim().runes.first).toUpperCase();
}

/// Sab saal mila kar listening ka jod.
class ListeningAggregate {
  final int totalMs;
  final int plays;
  final Item? topSong;
  final int topSongPlays;
  final String? topArtist;
  const ListeningAggregate({this.totalMs = 0, this.plays = 0, this.topSong, this.topSongPlays = 0, this.topArtist});
}

/// Har saal ke [YearStats] ko jod kar total time, total plays, sabse
/// zyada suna gaana (plays se, barabar ho to time se) aur top artist
/// (time se) nikalo.
ListeningAggregate aggregateListening(List<YearStats> years) {
  final bySong = <String, SongStat>{};
  final byArtist = <String, (String, int)>{}; // key -> (display name, ms)
  var totalMs = 0, plays = 0;
  for (final y in years) {
    for (final s in y.songs) {
      totalMs += s.ms;
      plays += s.plays;
      final cur = bySong[s.item.id];
      if (cur == null) {
        bySong[s.item.id] = SongStat(s.item, s.ms, s.plays);
      } else {
        cur.ms += s.ms;
        cur.plays += s.plays;
      }
      for (final a in s.item.artists.take(3)) {
        final name = a.name.trim();
        if (name.isEmpty) continue;
        final k = name.toLowerCase();
        final o = byArtist[k];
        byArtist[k] = (o?.$1 ?? name, (o?.$2 ?? 0) + s.ms);
      }
    }
  }
  SongStat? top;
  for (final s in bySong.values) {
    if (top == null || s.plays > top.plays || (s.plays == top.plays && s.ms > top.ms)) top = s;
  }
  String? topArtist;
  var bestMs = -1;
  for (final e in byArtist.values) {
    if (e.$2 > bestMs) {
      bestMs = e.$2;
      topArtist = e.$1;
    }
  }
  return ListeningAggregate(totalMs: totalMs, plays: plays, topSong: top?.item, topSongPlays: top?.plays ?? 0, topArtist: topArtist);
}

/// "45 min", "2 hr 15 min", "1 din 2 hr" — ID card ke liye chhota label.
String formatListeningTime(int ms) {
  final minutes = ms ~/ 60000;
  if (minutes < 60) return '$minutes min';
  final hours = minutes ~/ 60;
  if (hours < 24) {
    final r = minutes % 60;
    return r == 0 ? '$hours hr' : '$hours hr $r min';
  }
  final days = hours ~/ 24, r = hours % 24;
  return r == 0 ? '$days din' : '$days din $r hr';
}

/// Card image ka file naam: "byte-song-tum-hi-ho.png" jaisa saaf naam.
String cardFileName(String prefix, String title) {
  final slug = title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
  return slug.isEmpty ? '$prefix.png' : '$prefix-$slug.png';
}

/// Home hero ke ummeedvaar, order mein: repeat (sabse zyada suna),
/// picked (home feed ke quick picks), history, liked. Sirf bajne wale
/// gaane, duplicate ek hi baar.
List<Item> heroPool({List<Item> repeat = const [], List<Item> picked = const [], List<Item> history = const [], List<Item> liked = const []}) {
  final seen = <String>{};
  final out = <Item>[];
  for (final list in [repeat, picked, history, liked]) {
    for (final it in list) {
      if (!it.isPlayable) continue;
      if (!seen.add(it.id)) continue;
      out.add(it);
    }
  }
  return out;
}

/// Hero par pehle dikhne wala gaana: pool ka pehla (repeat sabse upar).
Item? pickHeroSong(List<Item> pool) => pool.firstOrNull;

/// Gacha: pool se random gaana. Ek se zyada ho to abhi wala ([avoidId])
/// dobara nahi aata, taaki har tap par kuch naya mile.
Item? gachaPick(List<Item> pool, {Random? random, String? avoidId}) {
  if (pool.isEmpty) return null;
  final options = pool.length > 1 ? pool.where((e) => e.id != avoidId).toList() : pool;
  final list = options.isEmpty ? pool : options;
  return list[(random ?? Random()).nextInt(list.length)];
}

/// Is saal ka repeat gaana: sabse zyada plays wala, kam se kam 2 plays.
/// Nahi hai to null (hero phir picked/history par girta hai).
(Item, int)? repeatSong(YearStats year) {
  SongStat? best;
  for (final s in year.songs) {
    if (best == null || s.plays > best.plays) best = s;
  }
  if (best == null || best.plays < 2) return null;
  return (best.item, best.plays);
}
