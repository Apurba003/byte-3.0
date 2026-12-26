import 'dart:math' as math;

import 'audio_lab.dart';

// Byte © 2026 Apurba Laskar.
//
// 1.4.5: the Audio Lab on a computer (Windows / Linux). The desktop player
// runs every song through a chain of standard audio filters; this builds that
// chain from the Audio Lab settings, so the computer hears the same curve as
// the phone: preamp → equalizer (each point as its own shelf / peak, exactly
// as drawn) → reverb (a short room) → crossfeed → mono / balance →
// loudness (compressor) → limiter. Empty = nothing to do.

String _n(double v) => v.toStringAsFixed(2);

/// The filter graph (inside lavfi=[…]) for [lab], or '' when the sound is
/// untouched.
String mpvFilterGraph(AudioLab lab) {
  final c = lab.nativeConfig();
  final f = <String>[];
  final gain = (c['inputGain'] as num).toDouble();
  if (gain.abs() > 0.01) f.add('volume=${_n(gain)}dB');
  // 4.0.2 (noise): 25 Hz highpass sabse pehle — subsonic rumble
  // bass shelf/compressor/limiter ko drive karke pumping aur
  // speaker distortion deta tha, sunaai nahi deta.
  if (lab.loudOn || lab.eqOn || lab.correctionOn) f.add('highpass=f=25:t=q:w=0.71');
  if (lab.eqOn) {
    for (final n in lab.nodes) {
      if (n.g.abs() < 0.05) continue;
      final kind = switch (n.type) {
        EqNodeType.lowShelf => 'lowshelf',
        EqNodeType.peak => 'equalizer',
        EqNodeType.highShelf => 'highshelf',
      };
      f.add('$kind=f=${n.f.round()}:t=q:w=${_n(n.q.clamp(0.1, 10.0))}:g=${_n(n.g.clamp(-12.0, 12.0))}'); // 4.0.3 node cap 12
    }
  }
  // 4.0 Headphone correction + tilt: har node apna biquad, EQ ke upar,
  // limiter se pehle (correctionPreamp inputGain mein pehle hi hai).
  for (final n in lab.correctionNodes) {
    if (n.g.abs() < 0.05) continue;
    final kind = switch (n.type) {
      EqNodeType.lowShelf => 'lowshelf',
      EqNodeType.peak => 'equalizer',
      EqNodeType.highShelf => 'highshelf',
    };
    f.add('$kind=f=${n.f.round()}:t=q:w=${_n(n.q.clamp(0.1, 10.0))}:g=${_n(n.g)}');
  }
  // Loudness bass: proportional low shelf, before the loudness
  // compressor/limiter below so the extra low end can never clip.
  if (lab.loudBassDb > 0.01) {
    f.add('lowshelf=f=${AudioLab.loudBassFreq.round()}:t=q:w=0.71:g=${_n(lab.loudBassDb)}');
  }
  if (lab.reverbOn) {
    final size = lab.rv('size'), damp = lab.rv('damping');
    final wet = (lab.rv('mix') * lab.rv('wet')).clamp(0.0, 1.0);
    final dry = lab.rv('dry').clamp(0.05, 1.0);
    final pre = lab.rv('preDelay').clamp(0.0, 100.0);
    final delays = [
      for (final k in [1.0, 1.7, 2.6, 3.9]) (pre + 18 + size * 70 * k).round(),
    ];
    var decays = [for (var i = 0; i < 4; i++) (wet * (0.55 - damp * 0.25) * math.pow(0.72, i)).clamp(0.01, 0.9)];
    // 4.0.3: decay sum cap 0.35, aecho out 0.7 — wet tail dry ke
    // upar judkar peak/noise na badhaye.
    final dSum = decays.fold(0.0, (a, x) => a + x);
    if (dSum > 0.35) decays = [for (final x in decays) x * 0.35 / dSum];
    f.add('aecho=${_n(dry)}:0.7:${delays.join('|')}:${decays.map(_n).join('|')}');
  }
  if (c['crossfeed'] == true && lab.crossfeedAmount > 0) {
    final strength = (lab.crossfeedAmount * (0.15 + (lab.crossfeedDb + 15) / 14 * 0.6)).clamp(0.05, 1.0);
    final range = ((lab.crossfeedHz - 300) / 1700 * 0.6 + 0.2).clamp(0.0, 1.0);
    f.add('crossfeed=strength=${_n(strength)}:range=${_n(range)}:level_out=0.85'); // 4.0.3 sum headroom
  }
  final bal = lab.balance;
  final gl = bal > 0 ? 1 - bal : 1.0, gr = bal < 0 ? 1 + bal : 1.0;
  // 4.0 Spatial Audio (Linux mpv): mid-side pan matrix (a = comp*(1+k)/2,
  // b = comp*(1-k)/2, balance usi matrix mein), phir Haas adelay aur
  // Concert/3D par halka aecho room — sab limiter se pehle. Mono par
  // spatial rest karta hai (side signal hi nahi bachta). Windows par yeh
  // chain chalta hi nahi (silent risk), waha caps.spatial false hai.
  final sp = lab.spatialOn && !lab.mono ? lab.spatialParams : null;
  final needsStereo = c['crossfeed'] == true && lab.crossfeedAmount > 0 || lab.mono || bal.abs() > 0.009 || sp != null;
  // A mono song is made two-channel first, so these always find a right side.
  if (needsStereo) f.insert(0, 'aformat=channel_layouts=stereo');
  if (lab.mono) {
    f.add('pan=stereo|c0=${_n(gl * 0.5)}*c0+${_n(gl * 0.5)}*c1|c1=${_n(gr * 0.5)}*c0+${_n(gr * 0.5)}*c1');
  } else if (sp != null) {
    final comp = math.pow(10, sp.compDb / 20).toDouble();
    final a = comp * (1 + sp.width) / 2, b = comp * (1 - sp.width) / 2;
    f.add('pan=stereo|c0=${_n(gl * a)}*c0+${_n(gl * b)}*c1|c1=${_n(gr * b)}*c0+${_n(gr * a)}*c1');
    // Haas delay samples mein (48 kHz par gin kar; 44.1 par bhi utna hi
    // chhota) — fractional ms har ffmpeg build mein parse nahi hota.
    if (sp.haasMs > 0.01) f.add('adelay=delays=0|${(sp.haasMs * 48).round()}S');
    if (sp.room > 0.01) {
      final wet = (sp.room * 0.45).clamp(0.01, 0.9);
      // 4.0.3: room dry = 1-room, aecho out 0.7 (sum <= 1 ke paas).
      f.add('aecho=${_n(1 - sp.room)}:0.7:73|131:${_n(wet)}|${_n(wet * 0.6)}');
    }
  } else if (bal.abs() > 0.009) {
    f.add('pan=stereo|c0=${_n(gl)}*c0|c1=${_n(gr)}*c1');
  }
  // 4.0 8D rotation (Linux): slow stereo pulsator, limiter se pehle.
  if (sp != null && sp.rotateHz > 0) {
    f.add('apulsator=hz=${sp.rotateHz.toStringAsFixed(3)}:amount=${_n(sp.rotateDepth.clamp(0.0, 1.0))}');
  }
  if (c['mbcOn'] == true) {
    final th = math.pow(10, (c['threshold'] as num).toDouble() / 20).toDouble().clamp(0.001, 1.0);
    final ratio = (c['ratio'] as num).toDouble().clamp(1.0, 20.0);
    f.add('acompressor=threshold=${th.toStringAsFixed(4)}:ratio=${_n(ratio)}:attack=20:release=250:knee=12'); // 4.0.3 knee 12
  }
  // 3.0.3: -3 dB ceiling (0.71), speaker clipping guard.
  if (c['limiterOn'] == true) f.add('alimiter=limit=${AudioLab.limiterCeilingLinear.toStringAsFixed(2)}:attack=2:release=200'); // 4.0.3 attack 2ms
  return f.join(',');
}

/// The whole `af` value for one player: [tempo] is the player's own
/// scaletempo filter (speed / pitch), kept first.
String mpvAf(AudioLab lab, {String tempo = ''}) {
  final g = mpvFilterGraph(lab);
  return [if (tempo.isNotEmpty) tempo, if (g.isNotEmpty) 'lavfi=[$g]'].join(',');
}
