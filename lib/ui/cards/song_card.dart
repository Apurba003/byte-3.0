// Byte © 2026 Apurba Laskar
import 'package:flutter/material.dart';

import '../../brand.dart';
import '../../core/models.dart';
import '../../services.dart';
import '../glass.dart';
import '../style.dart';
import 'card_artwork.dart';
import 'card_data.dart';
import 'card_sheet.dart';

/// Song card (Byte 4.0, Apu): gaane ki artwork, title, artist aur
/// Byte credit wala share karne layak card. Design Byte ka apna hai.
class SongCard extends StatelessWidget {
  final Item item;

  /// Is gaane ko kitni baar suna (stats ho to); 0 = line nahi dikhti.
  final int plays;
  const SongCard({super.key, required this.item, this.plays = 0});

  String get _duration {
    final sec = item.durationSec;
    if (sec == null || sec <= 0) return '';
    final m = sec ~/ 60, r = sec % 60;
    return '$m:${r.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return LiquidGlass(
      key: const ValueKey('song-card'),
      radius: BorderRadius.circular(24),
      dark: true,
      strong: true,
      shadow: true,
      tint: ByteColors.deep.withValues(alpha: 0.45),
      child: Stack(
        children: [
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFF241016), Color(0xFF3A1020), Color(0xFF1C1C20)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
            ),
          ),
          const Positioned.fill(child: CardBackdrop()),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text(
                      'Byte',
                      style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -0.4),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.25), width: 0.6),
                      ),
                      child: const Text(
                        'SONG CARD',
                        style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 1.2),
                      ),
                    ),
                    const Spacer(),
                    Icon(Icons.graphic_eq_rounded, size: 20, color: Colors.white.withValues(alpha: 0.8)),
                  ],
                ),
                const SizedBox(height: 16),
                Center(
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: 24, offset: const Offset(0, 10))],
                    ),
                    child: CardArtwork(url: item.thumbAt(544), size: 216, radius: 18),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  item.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 23, fontWeight: FontWeight.w800, letterSpacing: -0.4, height: 1.15),
                ),
                if (item.artistLine.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    item.artistLine,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.82), fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  children: [
                    if (item.album != null && item.album!.isNotEmpty)
                      Expanded(
                        child: Text(
                          item.album!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: Colors.white.withValues(alpha: 0.65), fontSize: 13),
                        ),
                      ),
                    if (_duration.isNotEmpty) ...[
                      const SizedBox(width: 10),
                      Text(_duration, style: TextStyle(color: Colors.white.withValues(alpha: 0.65), fontSize: 13)),
                    ],
                    if (plays > 0) ...[
                      const SizedBox(width: 10),
                      Text(
                        plays == 1 ? '1 play' : '$plays plays',
                        style: const TextStyle(color: ByteColors.brandOnDark, fontSize: 13, fontWeight: FontWeight.w700),
                      ),
                    ],
                    if (item.album == null || item.album!.isEmpty) const Spacer(),
                    const SizedBox(width: 10),
                    Text('Byte · ${Brand.owner}', style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 11.5)),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Gaane ke 3-dots menu se Song card sheet kholo.
Future<void> showSongCard(BuildContext context, Item item) {
  var plays = 0;
  try {
    plays = Services.i.stats.song(item.id).$1;
  } catch (_) {}
  return showCardSheet(
    context,
    title: 'Song card',
    card: SongCard(item: item, plays: plays),
    fileName: cardFileName('byte-song-card', item.title),
    shareText: '${item.title} — ${item.artistLine}\nByte by ${Brand.owner}',
  );
}
