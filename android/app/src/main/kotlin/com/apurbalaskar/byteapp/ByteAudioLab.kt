package com.apurbalaskar.byteapp

import android.media.audiofx.DynamicsProcessing
import android.media.audiofx.EnvironmentalReverb
import android.os.Build
import com.ryanheise.just_audio.ByteFxCore
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

// Byte © 2026 Apurba Laskar. Audio Lab on the phone: the graph equalizer,
// loudness and limiter (Android's band processor), reverb (Android's room
// reverb), and Byte's own balance / mono / crossfeed stage in the player.
class ByteAudioLab(messenger: BinaryMessenger) {
    private class Fx(val dp: DynamicsProcessing?, val rv: EnvironmentalReverb?)
    private val sessions = HashMap<Int, Fx>()
    private var cfg: Map<String, Any?> = emptyMap()
    private val bands = 32

    init {
        MethodChannel(messenger, "byte/audiolab").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "caps" -> result.success(mapOf(
                        "bandProcessor" to (Build.VERSION.SDK_INT >= 28),
                        "reverb" to true,
                        "channelStage" to true,
                        "spatializer" to (Build.VERSION.SDK_INT >= 32),
                    ))
                    "attach" -> {
                        val s = call.argument<Number>("session")?.toInt() ?: 0
                        // 1.4.5: an effect the phone refused earlier (too many at once)
                        // is made again; Dart now releases each song's old session.
                        val had = sessions[s]
                        if (s > 0 && (had == null || (had.dp == null && Build.VERSION.SDK_INT >= 28) || had.rv == null)) {
                            had?.let { release(it) }
                            sessions[s] = make(s)
                        }
                        apply()
                        result.success(true)
                    }
                    "detach" -> {
                        val s = call.argument<Number>("session")?.toInt() ?: 0
                        sessions.remove(s)?.let { release(it) }
                        result.success(true)
                    }
                    "config" -> {
                        @Suppress("UNCHECKED_CAST")
                        cfg = (call.arguments as? Map<String, Any?>) ?: emptyMap()
                        apply()
                        result.success(true)
                    }
                    "count" -> result.success(sessions.size)
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("audiolab", e.message, null)
            }
        }
    }

    private fun make(session: Int): Fx {
        var dp: DynamicsProcessing? = null
        if (Build.VERSION.SDK_INT >= 28) {
            try {
                val c = DynamicsProcessing.Config.Builder(
                    DynamicsProcessing.VARIANT_FAVOR_FREQUENCY_RESOLUTION, 2,
                    true, bands, true, 1, false, 0, true,
                ).build()
                dp = DynamicsProcessing(1, session, c)
            } catch (_: Exception) { dp = null }
        }
        var rv: EnvironmentalReverb? = null
        try { rv = EnvironmentalReverb(1, session) } catch (_: Exception) { rv = null }
        return Fx(dp, rv)
    }

    private fun release(f: Fx) {
        try { f.dp?.release() } catch (_: Exception) {}
        try { f.rv?.release() } catch (_: Exception) {}
    }

    private fun d(k: String, def: Double = 0.0): Double = (cfg[k] as? Number)?.toDouble() ?: def
    private fun b(k: String): Boolean = cfg[k] as? Boolean ?: false

    private fun apply() {
        ByteFxCore.floatOutput = b("float32")
        // Byte's own channel stage (all players read it).
        ByteFxCore.current = ByteFxCore.Params(
            b("mono"), d("balance").toFloat(), b("crossfeed"), d("xfDb", -6.0).toFloat(), d("xfHz", 700.0).toFloat(), d("xfAmount", 1.0).toFloat(), 0.3f,
            // 4.0 Spatial Audio: mid-side width + Haas + room PCM stage mein,
            // limiter (DynamicsProcessing, -3 dB) iske baad guard karta hai.
            if (b("spOn")) d("spWidth", 1.0).toFloat() else 1f,
            if (b("spOn")) d("spHaasMs").toFloat() else 0f,
            if (b("spOn")) d("spRoom").toFloat() else 0f,
            if (b("spOn")) d("spCompDb").toFloat() else 0f,
            // 4.0 8D rotation PCM stage mein (slow pan), limiter guard baad mein.
            if (b("spOn")) d("spRotateHz").toFloat() else 0f,
            if (b("spOn")) d("spRotateDepth").toFloat() else 0f,
        )
        @Suppress("UNCHECKED_CAST")
        val cut = (cfg["cutoffs"] as? List<Number>)?.map { it.toFloat() } ?: emptyList()
        @Suppress("UNCHECKED_CAST")
        val gains = (cfg["gains"] as? List<Number>)?.map { it.toFloat() } ?: emptyList()
        @Suppress("UNCHECKED_CAST")
        val rvc = (cfg["reverb"] as? Map<String, Number>) ?: emptyMap()
        val dpOn = b("eqOn") || b("mbcOn") || b("limiterOn") // limiterOn mein spatial guard bhi hai (Dart)
        // 2.0: an effect the phone refused when the session started (too many
        // effects at once) is retried on every config change, so Audio Lab
        // comes alive instead of staying silently dead for that song.
        for ((session, f) in sessions.toList()) {
            if ((f.dp == null && Build.VERSION.SDK_INT >= 28) || f.rv == null) {
                val made = make(session)
                sessions[session] = Fx(f.dp ?: made.dp, f.rv ?: made.rv)
                if (f.dp != null) try { made.dp?.release() } catch (_: Exception) {}
                if (f.rv != null) try { made.rv?.release() } catch (_: Exception) {}
            }
        }
        for ((_, f) in sessions) {
            val dp = f.dp
            if (dp != null && Build.VERSION.SDK_INT >= 28) {
                try {
                    dp.enabled = dpOn
                    for (i in 0 until minOf(bands, cut.size, gains.size)) {
                        // 4.0.2: band gain defence clamp (Dart guard ke upar dusri suraksha).
                        dp.setPreEqBandAllChannelsTo(i, DynamicsProcessing.EqBand(true, cut[i], gains[i].coerceIn(-9f, 9f))) // 4.0.3 band cap +-9
                    }
                    dp.setInputGainAllChannelsTo(d("inputGain").toFloat().coerceIn(-15f, 9f))
                    // 4.0.2 (noise): MBC attack 10->20 ms, release 200->250 ms —
                    // tez timing bass waveform ko modulate karke distortion aur
                    // pumping deti thi. Makeup/post gain 0 hi hai (quiet hisse
                    // boost se zyada nahi uthte), expander band hai (hiss gate
                    // pumping nahi). Threshold/ratio Dart se naram aata hai.
                    val mbc = DynamicsProcessing.MbcBand(b("mbcOn"), 20000f, 20f, 250f, d("ratio", 1.0).toFloat().coerceIn(1f, 8f), d("threshold", 0.0).toFloat().coerceIn(-30f, 0f), d("knee", 12.0).toFloat().coerceIn(0f, 24f), -90f, 1f, 0f, 0f) // 4.0.3 knee 12
                    dp.setMbcBandAllChannelsTo(0, mbc)
                    // Limiter: attack 0.5 ms peak guard waisa hi, release
                    // 120->200 ms (gain-riding distortion/pumping kam),
                    // ceiling -3 dB / ratio 20 / post gain 0 waisa hi.
                    dp.setLimiterAllChannelsTo(DynamicsProcessing.Limiter(true, b("limiterOn"), 0, 0.5f, 200f, d("limiterRatio", 20.0).toFloat().coerceIn(1f, 20f), d("limiterThreshold", -3.0).toFloat().coerceIn(-6f, -1f), 0f))
                    dp.enabled = dpOn
                } catch (_: Exception) {}
            }
            val rv = f.rv
            if (rv != null) {
                try {
                    if (b("rvOn")) {
                        rvc["roomLevel"]?.let { rv.roomLevel = it.toShort() }
                        rvc["decayTime"]?.let { rv.decayTime = it.toInt() }
                        rvc["decayHFRatio"]?.let { rv.decayHFRatio = it.toShort() }
                        rvc["reflectionsLevel"]?.let { rv.reflectionsLevel = it.toShort() }
                        rvc["reflectionsDelay"]?.let { rv.reflectionsDelay = it.toInt() }
                        rvc["reverbLevel"]?.let { rv.reverbLevel = it.toShort() }
                        rvc["reverbDelay"]?.let { rv.reverbDelay = it.toInt() }
                        rvc["diffusion"]?.let { rv.diffusion = it.toShort() }
                        rvc["density"]?.let { rv.density = it.toShort() }
                    }
                    rv.enabled = b("rvOn")
                } catch (_: Exception) {}
            }
        }
    }
}
