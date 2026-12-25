// Byte © 2026 Apurba Laskar
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../../core/models.dart' show resizeThumb;
import '../style.dart' show ByteColors;

/// Cardon ke liye artwork: network, device file, ya photo bytes.
/// Widgets wale [Artwork] se alag rakha hai taaki card files ka
/// widgets.dart se circular import na bane (song card wahi se khulta hai).
class CardArtwork extends StatelessWidget {
  final String? url;
  final Uint8List? bytes;
  final double size;
  final double radius;
  final bool circle;
  final IconData icon;
  const CardArtwork({super.key, this.url, this.bytes, required this.size, this.radius = 14, this.circle = false, this.icon = Icons.music_note_rounded});

  ImageProvider? get _provider {
    if (bytes != null && bytes!.isNotEmpty) return MemoryImage(bytes!);
    final u = resizeThumb(url, 544);
    if (u == null || u.isEmpty) return null;
    if (u.startsWith('http://') || u.startsWith('https://')) return NetworkImage(u);
    if (kIsWeb) return null; // device file web par nahi khulti; placeholder sach hai
    if (u.startsWith('file:')) return FileImage(File(Uri.parse(u).toFilePath()));
    if (u.startsWith('/')) return FileImage(File(u));
    return NetworkImage(u);
  }

  @override
  Widget build(BuildContext context) {
    final placeholder = Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(
        gradient: LinearGradient(colors: [ByteColors.deep, ByteColors.pink], begin: Alignment.topLeft, end: Alignment.bottomRight),
      ),
      child: Icon(icon, size: size * 0.42, color: Colors.white.withValues(alpha: 0.85)),
    );
    final provider = _provider;
    final Widget child = provider == null
        ? placeholder
        : Image(
            image: provider,
            width: size,
            height: size,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            filterQuality: FilterQuality.medium,
            errorBuilder: (_, _, _) => placeholder,
            frameBuilder: (context, child, frame, sync) => sync || frame != null ? child : placeholder,
          );
    return SizedBox(
      width: size,
      height: size,
      child: circle ? ClipOval(child: child) : ClipRRect(borderRadius: BorderRadius.circular(radius), child: child),
    );
  }
}

/// Cardon ke peeche ki sajawat: halke ghare + equalizer jaisi patti.
/// Byte ki apni drawing hai, kisi aur app se copy nahi.
class CardBackdrop extends StatelessWidget {
  const CardBackdrop({super.key});
  @override
  Widget build(BuildContext context) {
    return CustomPaint(painter: _BackdropPainter(), size: Size.infinite);
  }
}

class _BackdropPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = Colors.white.withValues(alpha: 0.14);
    canvas.drawCircle(Offset(size.width * 0.92, size.height * 0.08), size.height * 0.55, ring);
    canvas.drawCircle(Offset(size.width * 0.92, size.height * 0.08), size.height * 0.38, ring);
    canvas.drawCircle(Offset(size.width * 0.04, size.height * 1.02), size.height * 0.42, ring);
    // Equalizer patti, neeche-daaein kone mein halki si.
    final bar = Paint()..color = Colors.white.withValues(alpha: 0.16);
    const heights = [0.32, 0.58, 0.44, 0.78, 0.52, 0.66, 0.36];
    final bw = size.width * 0.016;
    var x = size.width * 0.80;
    for (final h in heights) {
      final bh = size.height * 0.30 * h;
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, size.height * 0.94 - bh, bw, bh), Radius.circular(bw / 2)), bar);
      x += bw * 2.1;
    }
  }

  @override
  bool shouldRepaint(_BackdropPainter old) => false;
}
