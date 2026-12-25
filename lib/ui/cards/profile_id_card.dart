// Byte © 2026 Apurba Laskar
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../brand.dart';
import '../../services.dart';
import '../glass.dart';
import '../style.dart';
import 'card_artwork.dart';
import 'card_data.dart';
import 'card_sheet.dart';

/// Profile ID card (Byte 4.0, Apu): physical card jaisa profile card —
/// photo, naam, listening stats, top song/artist. Glass sheen Byte ke
/// style mein, drawing Byte ki apni hai.
class ProfileIdCard extends StatelessWidget {
  final ProfileCardData data;
  const ProfileIdCard({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      key: const ValueKey('profile-id-card'),
      aspectRatio: 1.586, // physical card ka anupaat
      child: LiquidGlass(
        radius: BorderRadius.circular(22),
        dark: true,
        strong: true,
        shadow: true,
        tint: ByteColors.deep.withValues(alpha: 0.55),
        child: Stack(
          fit: StackFit.expand,
          children: [
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: [Color(0xFF2A0E18), ByteColors.deep, Color(0xFF3A1020)], begin: Alignment.topLeft, end: Alignment.bottomRight),
              ),
            ),
            const CardBackdrop(),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
              child: LayoutBuilder(
                builder: (context, c) {
                  final compact = c.maxHeight < 210;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Text(
                            'Byte',
                            style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -0.4),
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
                              'ID CARD',
                              style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 1.2),
                            ),
                          ),
                          const Spacer(),
                          // Chip jaisi chhoti patti — physical card ki pehchan.
                          Container(
                            width: 34,
                            height: 24,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(colors: [Color(0xFFF6D48A), Color(0xFFD9A94A)]),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: const Icon(Icons.graphic_eq_rounded, size: 15, color: Color(0xFF6B4E12)),
                          ),
                        ],
                      ),
                      const Spacer(),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          _avatar(compact ? 52 : 64),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  data.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: Colors.white, fontSize: compact ? 20 : 24, fontWeight: FontWeight.w800, letterSpacing: -0.4),
                                ),
                                if (data.handle != null && data.handle!.isNotEmpty)
                                  Text(
                                    data.handle!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: Colors.white.withValues(alpha: 0.75), fontSize: 13),
                                  ),
                                if (data.topArtist != null)
                                  Text(
                                    'Top artist · ${data.topArtist}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 13, fontWeight: FontWeight.w600),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const Spacer(),
                      Row(
                        children: [
                          _stat('Listening', data.listeningLabel),
                          _stat('Plays', '${data.plays}'),
                          _stat('Liked', '${data.likedCount}'),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (data.topSongTitle != null)
                                  Text(
                                    'Top song · ${data.topSongTitle}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.end,
                                    style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600),
                                  ),
                                Text('Byte · ${Brand.owner}', style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 11)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _avatar(double size) {
    if (data.photoBytes == null && (data.photoUrl == null || data.photoUrl!.isEmpty)) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: ByteColors.logoGradient,
          border: Border.all(color: Colors.white.withValues(alpha: 0.5), width: 1.4),
        ),
        alignment: Alignment.center,
        child: Text(
          data.initial,
          style: TextStyle(color: Colors.white, fontSize: size * 0.42, fontWeight: FontWeight.w700),
        ),
      );
    }
    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white.withValues(alpha: 0.5), width: 1.4),
      ),
      child: CardArtwork(url: data.photoUrl, bytes: data.photoBytes, size: size, circle: true, icon: Icons.person_rounded),
    );
  }

  Widget _stat(String label, String value) => Padding(
    padding: const EdgeInsets.only(right: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800),
        ),
        Text(
          label.toUpperCase(),
          style: TextStyle(color: Colors.white.withValues(alpha: 0.65), fontSize: 9.5, fontWeight: FontWeight.w700, letterSpacing: 0.8),
        ),
      ],
    ),
  );
}

/// Abhi ke account + stats se ID card ka data banao. Naam na mile to
/// sach wala generic naam, stats na ho to zero — kuch banaya nahi jata.
ProfileCardData currentProfileCardData() {
  final s = Services.i;
  final acc = s.account.active;
  final cloudEmail = s.cloud.email;
  final name = (acc?.name.trim().isNotEmpty ?? false)
      ? acc!.name.trim()
      : (cloudEmail != null && cloudEmail.contains('@') ? cloudEmail.split('@').first : 'Byte Listener');
  final handle = acc?.handle ?? acc?.email ?? cloudEmail;
  List<int> years;
  try {
    years = s.stats.years;
  } catch (_) {
    years = const [];
  }
  final agg = aggregateListening([for (final y in years) s.stats.year(y)]);
  Uint8List? photoBytes;
  final custom = s.settings.profilePhoto;
  if (custom != null) {
    try {
      photoBytes = base64Decode(custom);
    } catch (_) {}
  }
  int liked = 0;
  try {
    liked = s.library.likes.length;
  } catch (_) {}
  return ProfileCardData(
    name: name,
    handle: handle,
    photoUrl: acc?.photo,
    photoBytes: photoBytes,
    totalMs: agg.totalMs,
    plays: agg.plays,
    likedCount: liked,
    topSongTitle: agg.topSong?.title,
    topArtist: agg.topArtist,
  );
}

/// Profile screen (account menu) se ID card sheet kholo.
Future<void> showProfileIdCard(BuildContext context) {
  final data = currentProfileCardData();
  return showCardSheet(
    context,
    title: 'My Byte ID card',
    card: ProfileIdCard(data: data),
    fileName: cardFileName('byte-id-card', data.name),
    shareText: 'Mera Byte ID card — ${data.listeningLabel} listening, ${data.plays} plays. Byte by ${Brand.owner}',
  );
}
