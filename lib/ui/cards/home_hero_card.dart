// Byte © 2026 Apurba Laskar
import 'dart:math';

import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../services.dart';
import '../glass.dart';
import '../motion.dart';
import '../style.dart';
import 'card_artwork.dart';
import 'card_data.dart';

/// Home hero card (Byte 4.0, Apu): home par bada glass card jo repeat /
/// picked gaana dikhata hai. Tap = play, dice button = gacha (pool se
/// random gaana). Animation ByteMotion se, reduce par instant.
class HomeHeroCard extends StatelessWidget {
  final Item song;

  /// "On repeat · 12 plays" / "Picked for you" / "Gacha pick".
  final String label;
  final VoidCallback onPlay;
  final VoidCallback? onGacha;
  const HomeHeroCard({super.key, required this.song, required this.label, required this.onPlay, this.onGacha});

  @override
  Widget build(BuildContext context) {
    final p = BytePalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: Pressable(
        onTap: onPlay,
        scale: 0.985,
        child: LiquidGlass(
          key: const ValueKey('home-hero-card'),
          radius: BorderRadius.circular(24),
          strong: true,
          shadow: true,
          tint: ByteColors.deep.withValues(alpha: 0.18),
          child: Stack(
            children: [
              const Positioned.fill(child: CardBackdrop()),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                child: AnimatedSwitcher(
                  duration: ByteMotion.dur(context, ByteMotion.content),
                  switchInCurve: ByteMotion.gentle,
                  switchOutCurve: ByteMotion.fadeIn,
                  transitionBuilder: ByteMotion.contentSwitch,
                  child: Row(
                    key: ValueKey('hero-${song.id}'),
                    children: [
                      Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.28), blurRadius: 18, offset: const Offset(0, 8))],
                        ),
                        child: CardArtwork(url: song.thumbAt(544), size: 92, radius: 16),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              children: [
                                Icon(Icons.repeat_rounded, size: 15, color: p.accent),
                                const SizedBox(width: 5),
                                Flexible(
                                  child: Text(
                                    label.toUpperCase(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: p.accent, fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 0.9),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              song.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: BT.title3.copyWith(color: p.label, height: 1.15),
                            ),
                            if (song.artistLine.isNotEmpty) ...[
                              const SizedBox(height: 3),
                              Text(
                                song.artistLine,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: BT.sub.copyWith(color: p.secondary),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Play: poora card bhi tap hota hai, ye saaf nishan hai.
                          Semantics(
                            button: true,
                            label: 'Play ${song.title}',
                            child: GestureDetector(
                              key: const ValueKey('hero-play'),
                              onTap: onPlay,
                              child: Container(
                                width: 52,
                                height: 52,
                                decoration: const BoxDecoration(gradient: ByteColors.logoGradient, shape: BoxShape.circle),
                                child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 30),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          // Gacha: random gaana lao, play apne aap nahi hota.
                          Tooltip(
                            message: 'Gacha — random song',
                            child: Semantics(
                              button: true,
                              label: 'Gacha random song',
                              child: GestureDetector(
                                key: const ValueKey('hero-gacha'),
                                onTap: onGacha,
                                child: LiquidGlass(
                                  radius: BorderRadius.circular(19),
                                  lite: true,
                                  child: SizedBox(
                                    width: 38,
                                    height: 38,
                                    child: Icon(Icons.casino_rounded, size: 20, color: onGacha == null ? p.tertiary : p.label),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Home par lagne wala hissa: repeat gaana sabse pehle, phir home feed
/// ke picked, history aur liked. Pool khaali ho to kuch nahi dikhta
/// (naya user, koi jhootha card nahi).
class HomeHeroSection extends StatefulWidget {
  /// Home feed se aaye picked gaane (quick picks).
  final List<Item> picked;
  const HomeHeroSection({super.key, this.picked = const []});
  @override
  State<HomeHeroSection> createState() => _HomeHeroSectionState();
}

class _HomeHeroSectionState extends State<HomeHeroSection> {
  Item? _current;
  bool _gacha = false;
  final _random = Random();

  (List<Item>, (Item, int)?) _pool() {
    final s = Services.i;
    (Item, int)? repeat;
    try {
      repeat = repeatSong(s.stats.thisYear);
    } catch (_) {}
    List<Item> history = const [], liked = const [];
    try {
      history = s.library.history.map((e) => e.item).where((i) => i.kind != ItemKind.episode).take(24).toList();
      liked = s.library.likes;
    } catch (_) {}
    return (heroPool(repeat: [if (repeat != null) repeat.$1], picked: widget.picked, history: history, liked: liked), repeat);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Services.i.library,
      builder: (context, _) {
        final (pool, repeat) = _pool();
        if (pool.isEmpty) return const SizedBox.shrink();
        final current = _current != null && pool.any((e) => e.id == _current!.id) ? _current! : pickHeroSong(pool)!;
        final isRepeat = repeat != null && current.id == repeat.$1.id && !_gacha;
        final label = _gacha
            ? 'Gacha pick'
            : isRepeat
            ? 'On repeat · ${repeat.$2} plays'
            : 'Picked for you';
        return HomeHeroCard(
          song: current,
          label: label,
          onPlay: () => Services.i.player.playSong(current),
          onGacha: pool.length > 1
              ? () {
                  final next = gachaPick(pool, random: _random, avoidId: current.id);
                  if (next == null) return;
                  setState(() {
                    _current = next;
                    _gacha = true;
                  });
                }
              : null,
        );
      },
    );
  }
}
