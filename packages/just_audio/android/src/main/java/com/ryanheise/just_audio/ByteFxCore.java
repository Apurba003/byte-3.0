package com.ryanheise.just_audio;

/**
 * Byte © 2026 Apurba Laskar. Byte's own channel effects on the audio path:
 * balance, mono, and headphone crossfeed (a low-passed, slightly delayed copy
 * of each side mixed into the other, like hearing speakers in a room). Pure
 * Java so it can be tested off the phone. Parameter changes glide across one
 * buffer, so moving a slider never clicks.
 */
public final class ByteFxCore {
    /** What the person set (read by every player's processor). */
    public static final class Params {
        public final boolean mono;
        public final float balance;      // -1 left … +1 right
        public final boolean crossfeed;
        public final float crossfeedDb;  // level of the other side, e.g. -6 (dB)
        public final float cutoffHz;     // head-shadow low-pass, e.g. 700
        public final float amount;       // 0 … 1 wet
        public final float delayMs;      // 0.1 … 0.6
        // 4.0 Spatial Audio (Byte ki apni implementation): mid-side width
        // (1 = untouched), right side ka Haas delay, halka room wet mix,
        // aur width ke saath power compensation (clipping guard).
        public final float spatialWidth; // 1 … 1.8
        public final float spatialHaasMs;
        public final float spatialRoom;  // 0 … 0.34
        public final float spatialCompDb;
        // 4.0 8D rotation: slow L-R pan (Hz) aur depth 0..1.
        public final float rotateHz;
        public final float rotateDepth;
        public Params(boolean mono, float balance, boolean crossfeed, float crossfeedDb, float cutoffHz, float amount, float delayMs) {
            this(mono, balance, crossfeed, crossfeedDb, cutoffHz, amount, delayMs, 1f, 0f, 0f, 0f, 0f, 0f);
        }
        public Params(boolean mono, float balance, boolean crossfeed, float crossfeedDb, float cutoffHz, float amount, float delayMs,
                      float spatialWidth, float spatialHaasMs, float spatialRoom, float spatialCompDb) {
            this(mono, balance, crossfeed, crossfeedDb, cutoffHz, amount, delayMs,
                    spatialWidth, spatialHaasMs, spatialRoom, spatialCompDb, 0f, 0f);
        }
        public Params(boolean mono, float balance, boolean crossfeed, float crossfeedDb, float cutoffHz, float amount, float delayMs,
                      float spatialWidth, float spatialHaasMs, float spatialRoom, float spatialCompDb,
                      float rotateHz, float rotateDepth) {
            this.mono = mono; this.balance = balance; this.crossfeed = crossfeed; this.crossfeedDb = crossfeedDb;
            this.cutoffHz = cutoffHz; this.amount = amount; this.delayMs = delayMs;
            this.spatialWidth = spatialWidth; this.spatialHaasMs = spatialHaasMs;
            this.spatialRoom = spatialRoom; this.spatialCompDb = spatialCompDb;
            this.rotateHz = rotateHz; this.rotateDepth = rotateDepth;
        }
        public boolean spatialOn() { return spatialWidth > 1.001f || spatialRoom > 0.001f || rotateHz > 0.001f; }
        public boolean isNeutral() { return !mono && Math.abs(balance) < 1e-4f && (!crossfeed || amount <= 0f) && !spatialOn(); }
        public static final Params NEUTRAL = new Params(false, 0f, false, -6f, 700f, 0f, 0.3f);
    }

    public static volatile Params current = Params.NEUTRAL;
    /** 32-bit float output (Playback → Output precision); read when a player starts. */
    public static volatile boolean floatOutput = false;

    private final int sampleRate;
    // smoothed (applied) values
    private float gL = 1f, gR = 1f, monoMix = 0f, xf = 0f, spW = 1f, spRoom = 0f;
    // crossfeed state
    private float lpL = 0f, lpR = 0f;
    private final float[] dlL = new float[64], dlR = new float[64];
    private int dlPos = 0;
    // Spatial: Haas right-side delay (max ~1.3 ms @48k) aur halka room
    // (low-passed feedback delay, dono side alag tap = decorrelated tail).
    private final float[] haasR = new float[64];
    private int haasPos = 0;
    private final float[] roomBuf = new float[16384];
    private int roomPos = 0;
    private float roomLp = 0f;
    private double rotatePhase = 0.0; // 8D pan phase, har sample badhta hai

    public ByteFxCore(int sampleRate) { this.sampleRate = Math.max(8000, sampleRate); }

    static float targetGainL(Params p) { return p.balance > 0 ? 1f - p.balance : 1f; }

    /**
     * 4.0.2 (Apu: kuch gaano mein bohot noise): spatial width/room/8D
     * peaks ko 1.0 ke upar le ja sakte hain, aur 16-bit path par woh
     * DynamicsProcessing limiter se PEHLE hard clip ho jata tha —
     * limiter phate hue signal ko saaf nahi kar sakta. Yeh soft
     * ceiling (knee 0.85, asymptote 0.99) sirf spatial stage ke
     * peaks ko naram rakhta hai; neutral/mono/balance path untouched.
     */
    static float softCeil(float x) {
        // 4.0.3: knee 0.85->0.92, asymptote 0.97 — pehle normal peaks
        // bhi soft-clip hokar harmonic noise banate the; ab sirf asal
        // overshoot naram hota hai, 1.0 se neeche pakka.
        float a = Math.abs(x);
        if (a <= 0.92f) return x;
        float y = 0.92f + 0.05f * (float) Math.tanh((a - 0.92f) / 0.05f);
        return x < 0 ? -y : y;
    }
    static float targetGainR(Params p) { return p.balance < 0 ? 1f + p.balance : 1f; }

    /** Processes interleaved stereo float samples in place. */
    public void process(float[] buf, int frames, Params p) {
        final float tL = targetGainL(p), tR = targetGainR(p);
        final float tMono = p.mono ? 1f : 0f;
        final float tXf = p.crossfeed ? Math.max(0f, Math.min(1f, p.amount)) : 0f;
        final float level = (float) Math.pow(10.0, Math.min(0f, p.crossfeedDb) / 20.0);
        final float a = (float) (1.0 - Math.exp(-2.0 * Math.PI * Math.max(100f, Math.min(4000f, p.cutoffHz)) / sampleRate));
        final int delay = Math.max(1, Math.min(63, Math.round(p.delayMs / 1000f * sampleRate)));
        final float tSpW = p.mono ? 1f : Math.max(1f, Math.min(2f, p.spatialWidth));
        final float tSpRoom = p.mono ? 0f : Math.max(0f, Math.min(0.5f, p.spatialRoom));
        final float spComp = (float) Math.pow(10.0, Math.min(0f, p.spatialCompDb) / 20.0);
        final int haasDelay = p.mono ? 0 : Math.max(0, Math.min(63, Math.round(p.spatialHaasMs / 1000f * sampleRate)));
        final int roomTapL = Math.min(16000, Math.round(0.073f * sampleRate));
        final int roomTapR = Math.min(16000, Math.round(0.131f * sampleRate));
        final float roomA = (float) (1.0 - Math.exp(-2.0 * Math.PI * 2800.0 / sampleRate)); // 4.0.2: room tail mein hiss kam
        final float sL0 = gL, sR0 = gR, sM0 = monoMix, sX0 = xf, sW0 = spW, sRoom0 = spRoom;
        for (int i = 0; i < frames; i++) {
            final float t = frames <= 1 ? 1f : (float) i / (frames - 1);
            final float cgL = sL0 + (tL - sL0) * t, cgR = sR0 + (tR - sR0) * t;
            final float cm = sM0 + (tMono - sM0) * t, cx = sX0 + (tXf - sX0) * t;
            final float cw = sW0 + (tSpW - sW0) * t, cRoom = sRoom0 + (tSpRoom - sRoom0) * t;
            float l = buf[2 * i], r = buf[2 * i + 1];
            // crossfeed: low-passed, delayed other side
            lpL += a * (l - lpL);
            lpR += a * (r - lpR);
            dlL[dlPos] = lpL;
            dlR[dlPos] = lpR;
            final int rd = (dlPos - delay + 64) & 63;
            dlPos = (dlPos + 1) & 63;
            if (cx > 0f) {
                final float norm = 1f / (1f + level * cx);
                final float nl = (l + cx * level * dlR[rd]) * norm;
                final float nr = (r + cx * level * dlL[rd]) * norm;
                l = nl; r = nr;
            }
            // Spatial Audio: mid-side widening + Haas + halka room.
            // Mono mein rest (tSpW=1, room=0 upar), compensation width
            // ke saath glide karta hai taaki slider ghumane par click na ho.
            if (cw > 1.001f || cRoom > 0.001f || haasDelay > 0) {
                final float comp = 1f + (spComp - 1f) * Math.min(1f, (cw - 1f) / Math.max(0.001f, tSpW - 1f));
                final float mid = 0.5f * (l + r), side = 0.5f * (l - r);
                float nl = comp * (mid + cw * side);
                float nr = comp * (mid - cw * side);
                haasR[haasPos] = nr;
                nr = haasR[(haasPos - haasDelay + 64) & 63];
                haasPos = (haasPos + 1) & 63;
                if (cRoom > 0.001f) {
                    roomLp += roomA * (mid - roomLp);
                    final float fb = roomBuf[(roomPos - roomTapR + 16384) & 16383];
                    // 4.0.2: feedback 0.32->0.24 (tail chhota, noise
                    // build-up kam) aur dry compensation — pehle wet
                    // dry ke upar bina ghataaye judta tha, peaks
                    // 1.0 paar karke hard clip hote the.
                    roomBuf[roomPos] = roomLp + 0.18f * fb; // 4.0.3 feedback 0.24->0.18
                    final float dry = 1f - cRoom; // 4.0.3 room dry = 1-room, sum <= 1
                    nl = nl * dry + cRoom * roomBuf[(roomPos - roomTapL + 16384) & 16383];
                    nr = nr * dry + cRoom * fb;
                    roomPos = (roomPos + 1) & 16383;
                }
                l = nl; r = nr;
            } else {
                haasR[haasPos] = r;
                haasPos = (haasPos + 1) & 63;
            }
            // 8D rotation: equal-power slow pan L<->R, mono mein rest.
            // Depth 1 par bhi dusri side poori band nahi hoti (0.15 floor),
            // taaki gaana ek kaan mein gayab na lage.
            if (p.rotateHz > 0.001f && !p.mono) {
                rotatePhase += 2.0 * Math.PI * p.rotateHz / sampleRate;
                if (rotatePhase > 2.0 * Math.PI) rotatePhase -= 2.0 * Math.PI;
                final float depth = Math.max(0f, Math.min(1f, p.rotateDepth));
                final float pan = (float) Math.sin(rotatePhase) * depth; // -1..1
                final float gl = (float) Math.sqrt(Math.max(0.02f, 0.5f * (1f - pan)));
                final float gr = (float) Math.sqrt(Math.max(0.02f, 0.5f * (1f + pan)));
                final float norm = 1.0f; // 4.0.3: 8D norm 1.26->1.0, ek side peak boost khatam
                l *= gl * norm;
                r *= gr * norm;
            }
            // mono
            if (cm > 0f) {
                final float m = 0.5f * (l + r);
                l = l + (m - l) * cm;
                r = r + (m - r) * cm;
            }
            // 4.0.2: soft ceiling sirf jab spatial/8D peaks badha
            // sakta ho; baaki path bilkul untouched (purity waisi).
            if (cw > 1.001f || cRoom > 0.001f || haasDelay > 0 || (p.rotateHz > 0.001f && !p.mono)) {
                l = softCeil(l);
                r = softCeil(r);
            }
            buf[2 * i] = l * cgL;
            buf[2 * i + 1] = r * cgR;
        }
        gL = tL; gR = tR; monoMix = tMono; xf = tXf; spW = tSpW; spRoom = tSpRoom;
    }

    /** True while the last change is still gliding (keep processing). */
    public boolean settled(Params p) {
        if (p.rotateHz > 0.001f && !p.mono) return false; // 8D hamesha ghumta hai
        return gL == targetGainL(p) && gR == targetGainR(p) && monoMix == (p.mono ? 1f : 0f) && xf == (p.crossfeed ? Math.max(0f, Math.min(1f, p.amount)) : 0f)
                && spW == (p.mono ? 1f : Math.max(1f, Math.min(2f, p.spatialWidth)))
                && spRoom == (p.mono ? 0f : Math.max(0f, Math.min(0.5f, p.spatialRoom)));
    }
}
