// Byte © 2026 Apurba Laskar
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:share_plus/share_plus.dart';

/// Card ko image banane ke raaste (Byte 4.0, Apu):
/// RepaintBoundary se PNG capture, phir Share (share sheet) ya
/// Save (file dialog / web par browser download).
///
/// Sach wala fallback: jahan share sheet nahi hai (kuch browser,
/// Windows ke kuch setup), Share fail ho sakta hai — tab Save PNG
/// hamesha kaam karta hai kyunki woh seedha file dialog/download hai.
/// Web par share_plus khud bhi file download kar deta hai jab browser
/// ke paas share sheet na ho.

/// [key] wale RepaintBoundary ki PNG bytes, 3x saaf (share ke layak).
/// Boundary paint na hua ho to ek frame ruk kar phir try karta hai.
/// Network artwork CORS se band ho (kuch web case) to null milta hai —
/// caller sach wala message dikhata hai, jhoothi success nahi.
Future<Uint8List?> captureCardPng(GlobalKey key, {double pixelRatio = 3}) async {
  try {
    final ctx = key.currentContext;
    if (ctx == null) return null;
    final boundary = ctx.findRenderObject();
    if (boundary is! RenderRepaintBoundary) return null;
    if (boundary.debugNeedsPaint) {
      await WidgetsBinding.instance.endOfFrame;
    }
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data?.buffer.asUint8List();
  } catch (_) {
    return null;
  }
}

/// Capture se pehle card ke andar ki saari artwork asal mein load
/// hone tak ruko (pehle sirf 60ms ki andhi wait thi — slow network
/// par PNG mein placeholder/khaali jagah aa jati thi). Har [Image]
/// ka provider precache hota hai; [timeout] ke baad jo hai wahi
/// capture hoga, hang kabhi nahi. Galat URL par bhi wapas aa jata
/// hai (placeholder sach hai).
Future<void> waitForCardArtwork(GlobalKey key, {Duration timeout = const Duration(seconds: 4)}) async {
  final ctx = key.currentContext;
  if (ctx == null) return;
  final providers = <ImageProvider>{};
  void visit(Element e) {
    final w = e.widget;
    if (w is Image) providers.add(w.image);
    e.visitChildren(visit);
  }

  ctx.visitChildElements(visit);
  if (providers.isNotEmpty) {
    try {
      await Future.wait([for (final provider in providers) precacheImage(provider, ctx, onError: (_, _) {}).catchError((_) {})])
          .timeout(timeout);
    } catch (_) {
      // Timeout/error: placeholder ke saath aage badho, atko mat.
    }
  }
  // Load hui artwork paint ho jaye, phir capture. Frame schedule
  // karna zaroori hai, warna endOfFrame kabhi pura na ho.
  WidgetsBinding.instance.scheduleFrame();
  try {
    await WidgetsBinding.instance.endOfFrame.timeout(const Duration(milliseconds: 250));
  } catch (_) {
    // Frame na bhi aaye toh capture aage badhe, hang kabhi nahi.
  }
}

/// PNG ko share sheet se bhejo. Bytes seedha diye jate hain, isliye
/// web par bhi chalta hai (temp file ki zaroorat nahi).
/// Share sheet na mile / user band kar de to false.
Future<bool> shareCardPng(Uint8List bytes, String fileName, {String? text}) async {
  try {
    final result = await SharePlus.instance.share(
      ShareParams(
        files: [XFile.fromData(bytes, name: fileName, mimeType: 'image/png')],
        text: text,
        subject: 'Byte card',
      ),
    );
    return result.status != ShareResultStatus.dismissed;
  } catch (_) {
    return false;
  }
}

/// PNG ko file mein save karo: Android/Windows par save dialog,
/// web par browser download. User cancel kare to false.
Future<bool> saveCardPng(Uint8List bytes, String fileName) async {
  try {
    final uri = await FilePicker.saveFile(fileName: fileName, bytes: bytes, mimeType: 'image/png', dialogTitle: 'Save Byte card');
    return uri != null;
  } catch (_) {
    return false;
  }
}
