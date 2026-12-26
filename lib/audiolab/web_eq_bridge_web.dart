// Byte © 2026 Apurba Laskar
// Web: the WebAudio biquad graph lives in web/index.html as
// window.__byteEq (MediaElementSource -> shelf/peak filters -> gain ->
// destination). It only routes an element once EQ is switched on and
// only for CORS-safe stream hosts, so a song never goes silent for EQ.
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

class WebEqBridge {
  WebEqBridge._();

  static JSObject? get _js {
    try {
      return globalContext.getProperty<JSObject?>('__byteEq'.toJS);
    } catch (_) {
      return null;
    }
  }

  static void setEq({required bool enabled, required List<double> freqs, required List<double> gains, double preampDb = 0}) {
    try {
      _js?.callMethodVarArgs<JSAny?>('set'.toJS, [
        enabled.toJS,
        [for (final f in freqs) f.toJS].toJS,
        [for (final g in gains) g.toJS].toJS,
        preampDb.toJS,
      ]);
    } catch (_) {}
  }

  /// 4.0 Spatial Audio: mid-side width + Haas + room (index.html graph).
  static void setSpatial({
    required double width,
    required double haasMs,
    required double room,
    required double compDb,
    double rotateHz = 0,
    double rotateDepth = 0,
  }) {
    try {
      _js?.callMethodVarArgs<JSAny?>('spatial'.toJS, [width.toJS, haasMs.toJS, room.toJS, compDb.toJS, rotateHz.toJS, rotateDepth.toJS]);
    } catch (_) {}
  }

  /// 4.0 Crossfeed web graph mein: low-passed dusri side halki mix.
  static void setCrossfeed({required double amount, required double db, required double hz}) {
    try {
      _js?.callMethodVarArgs<JSAny?>('crossfeed'.toJS, [amount.toJS, db.toJS, hz.toJS]);
    } catch (_) {}
  }

  /// A song started: route its element if EQ is on, resume the context.
  static void poke() {
    try {
      _js?.callMethod<JSAny?>('poke'.toJS);
    } catch (_) {}
  }
}
