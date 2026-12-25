// Byte © 2026 Apurba Laskar
import 'package:flutter/material.dart';

import '../glass.dart';
import '../motion.dart';
import '../style.dart';
import 'card_capture.dart';

/// Card dikhane wali glass sheet: card upar, neeche Share image /
/// Save PNG. Dono RepaintBoundary se PNG bana kar chalte hain.
Future<void> showCardSheet(
  BuildContext context, {
  required String title,
  required Widget card,
  required String fileName,
  String? shareText,
}) {
  return showByteSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (c) => _CardSheet(title: title, card: card, fileName: fileName, shareText: shareText),
  );
}

class _CardSheet extends StatefulWidget {
  final String title;
  final Widget card;
  final String fileName;
  final String? shareText;
  const _CardSheet({required this.title, required this.card, required this.fileName, this.shareText});
  @override
  State<_CardSheet> createState() => _CardSheetState();
}

class _CardSheetState extends State<_CardSheet> {
  final _boundaryKey = GlobalKey();
  bool _busy = false;

  void _note(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating, duration: const Duration(seconds: 3)));
  }

  Future<void> _run({required bool share}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      // Artwork asal mein load hone tak ruko (timeout ke saath),
      // taaki PNG mein placeholder/khaali jagah na aaye.
      await waitForCardArtwork(_boundaryKey);
      final bytes = await captureCardPng(_boundaryKey);
      if (bytes == null) {
        _note('Card image nahi ban payi — dobara try karo');
        return;
      }
      if (share) {
        final ok = await shareCardPng(bytes, widget.fileName, text: widget.shareText);
        if (!ok) _note('Yahan share nahi ho paya — Save PNG se card save/download kar lo');
      } else {
        final ok = await saveCardPng(bytes, widget.fileName);
        _note(ok ? 'Card PNG save ho gaya' : 'Save cancel ho gaya');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = BytePalette.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.title, style: BT.title3.copyWith(color: p.label)),
              const SizedBox(height: 14),
              // Card spring se aata hai; reduce animation par instant.
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: ByteMotion.dur(context, ByteMotion.content),
                curve: ByteMotion.gentle,
                builder: (context, t, child) => Opacity(
                  opacity: t.clamp(0.0, 1.0),
                  child: Transform.scale(scale: 0.96 + 0.04 * t, child: child),
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 460),
                    child: RepaintBoundary(key: _boundaryKey, child: widget.card),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      key: const ValueKey('card-share'),
                      onPressed: _busy ? null : () => _run(share: true),
                      icon: const Icon(Icons.ios_share_rounded),
                      label: const Text('Share image'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      key: const ValueKey('card-save'),
                      onPressed: _busy ? null : () => _run(share: false),
                      icon: const Icon(Icons.download_rounded),
                      label: const Text('Save PNG'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'Share yahan na ho to Save PNG card ko image file ki tarah save/download kar dega.',
                style: BT.caption.copyWith(color: p.secondary),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
