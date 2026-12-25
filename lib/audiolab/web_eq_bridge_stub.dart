// Byte © 2026 Apurba Laskar
// Non-web: no WebAudio graph, the platform backend does the EQ.
class WebEqBridge {
  WebEqBridge._();
  static void setEq({required bool enabled, required List<double> freqs, required List<double> gains, double preampDb = 0}) {}
  static void setSpatial({
    required double width,
    required double haasMs,
    required double room,
    required double compDb,
    double rotateHz = 0,
    double rotateDepth = 0,
  }) {}
  static void setCrossfeed({required double amount, required double db, required double hz}) {}
  static void poke() {}
}
