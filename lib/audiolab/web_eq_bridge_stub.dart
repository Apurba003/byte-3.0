// Byte © 2026 Apurba Laskar
// Non-web: no WebAudio graph, the platform backend does the EQ.
class WebEqBridge {
  WebEqBridge._();
  static void setEq({required bool enabled, required List<double> freqs, required List<double> gains, double preampDb = 0}) {}
  static void poke() {}
}
