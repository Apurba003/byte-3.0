import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive.dart';

import '../player/crossfade.dart' show MixStyle;
import 'sound_backend.dart';

export '../player/crossfade.dart' show MixStyle;

export 'sound_backend.dart';

// Byte © 2026 Apurba Laskar.
//
// Audio Lab: Byte's own sound tools, all real processing on the song as it
// plays (Android): a graph equalizer (any number of shelf/peak points, drawn
// exactly as the sound is shaped), reverb, loudness with a limiter that never
// clips, crossfeed for headphones, mono, balance, speed/pitch, and how songs
// hand over to each other.

enum EqNodeType { lowShelf, peak, highShelf }

class EqNode {
  final EqNodeType type;
  final double f; // Hz
  final double g; // dB
  final double q;
  const EqNode(this.type, this.f, this.g, [this.q = 1.0]);
  EqNode copyWith({EqNodeType? type, double? f, double? g, double? q}) => EqNode(type ?? this.type, f ?? this.f, g ?? this.g, q ?? this.q);
  Map<String, Object> toJson() => {'t': type.index, 'f': f, 'g': g, 'q': q};
  static EqNode fromJson(Map m) => EqNode(
    EqNodeType.values[(m['t'] as num).toInt().clamp(0, 2)],
    (m['f'] as num).toDouble(),
    (m['g'] as num).toDouble(),
    (m['q'] as num?)?.toDouble() ?? 1.0,
  );
  @override
  bool operator ==(Object other) => other is EqNode && other.type == type && other.f == f && other.g == g && other.q == q;
  @override
  int get hashCode => Object.hash(type, f, g, q);
}

/// Exact frequency response of the equalizer (standard audio-cookbook biquads).
class EqMath {
  static const sampleRate = 48000.0;
  static const minF = 20.0, maxF = 20000.0;

  /// Gain in dB of one point at frequency [f].
  static double nodeDb(EqNode n, double f) {
    if (n.g.abs() < 1e-6) return 0;
    final a = math.pow(10, n.g / 40).toDouble();
    final w0 = 2 * math.pi * n.f.clamp(minF, maxF) / sampleRate;
    final cw = math.cos(w0), sw = math.sin(w0);
    final q = n.q.clamp(0.1, 18.0);
    final alpha = sw / (2 * q);
    double b0, b1, b2, a0, a1, a2;
    switch (n.type) {
      case EqNodeType.peak:
        b0 = 1 + alpha * a;
        b1 = -2 * cw;
        b2 = 1 - alpha * a;
        a0 = 1 + alpha / a;
        a1 = -2 * cw;
        a2 = 1 - alpha / a;
      case EqNodeType.lowShelf:
        final s = 2 * math.sqrt(a) * alpha;
        b0 = a * ((a + 1) - (a - 1) * cw + s);
        b1 = 2 * a * ((a - 1) - (a + 1) * cw);
        b2 = a * ((a + 1) - (a - 1) * cw - s);
        a0 = (a + 1) + (a - 1) * cw + s;
        a1 = -2 * ((a - 1) + (a + 1) * cw);
        a2 = (a + 1) + (a - 1) * cw - s;
      case EqNodeType.highShelf:
        final s = 2 * math.sqrt(a) * alpha;
        b0 = a * ((a + 1) + (a - 1) * cw + s);
        b1 = -2 * a * ((a - 1) + (a + 1) * cw);
        b2 = a * ((a + 1) + (a - 1) * cw - s);
        a0 = (a + 1) - (a - 1) * cw + s;
        a1 = 2 * ((a - 1) - (a + 1) * cw);
        a2 = (a + 1) - (a - 1) * cw - s;
    }
    final w = 2 * math.pi * f / sampleRate;
    // |H(e^jw)|
    final c1 = math.cos(w), s1 = math.sin(w), c2 = math.cos(2 * w), s2 = math.sin(2 * w);
    final nr = b0 + b1 * c1 + b2 * c2, ni = -(b1 * s1 + b2 * s2);
    final dr = a0 + a1 * c1 + a2 * c2, di = -(a1 * s1 + a2 * s2);
    final mag = math.sqrt((nr * nr + ni * ni) / (dr * dr + di * di));
    return 20 * math.log(mag) / math.ln10;
  }

  static double curveDb(List<EqNode> nodes, double f) {
    var s = 0.0;
    for (final n in nodes) {
      s += nodeDb(n, f);
    }
    return s;
  }

  /// [n] frequencies spread evenly on a log scale from 20 Hz to 20 kHz.
  static List<double> logFreqs(int n) => [for (var i = 0; i < n; i++) minF * math.pow(maxF / minF, i / (n - 1)).toDouble()];

  /// The curve as the phone's band processor takes it: each band's top edge
  /// and the gain at its middle.
  static ({List<double> cutoffs, List<double> gains}) bands(List<EqNode> nodes, {int count = 32}) {
    final edges = logFreqs(count + 1);
    final cut = <double>[], g = <double>[];
    for (var i = 0; i < count; i++) {
      final mid = math.sqrt(edges[i] * edges[i + 1]);
      cut.add(edges[i + 1]);
      g.add(double.parse(curveDb(nodes, mid).toStringAsFixed(2)));
    }
    return (cutoffs: cut, gains: g);
  }

  /// "Auto preamp": lowers the level by the curve's highest boost, so a boost
  /// never pushes the song into clipping.
  static double autoPreamp(List<EqNode> nodes) {
    var mx = 0.0;
    for (final f in logFreqs(200)) {
      mx = math.max(mx, curveDb(nodes, f));
    }
    return -double.parse(mx.toStringAsFixed(1));
  }
}

const eqBandFreqs = [31.0, 62.0, 125.0, 250.0, 500.0, 1000.0, 2000.0, 4000.0, 8000.0, 16000.0];

List<EqNode> nodesFromBands(List<double> g) => [
  for (var i = 0; i < eqBandFreqs.length; i++)
    EqNode(
      i == 0 ? EqNodeType.lowShelf : (i == eqBandFreqs.length - 1 ? EqNodeType.highShelf : EqNodeType.peak),
      eqBandFreqs[i],
      g[i],
      i == 0 || i == eqBandFreqs.length - 1 ? 0.71 : 1.41,
    ),
];

/// Ready-made sounds (10 points each).
const eqPresets = <String, List<double>>{
  'Flat': [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
  'Acoustic': [4, 4, 3, 1, 1.5, 1.5, 3, 3.5, 3, 2],
  'Bass Booster': [5.5, 4.5, 3.5, 2, 1, 0, 0, 0, 0, 0],
  'Bass Reducer': [-5.5, -4.5, -3.5, -2, -1, 0, 0, 0, 0, 0],
  'Classical': [4.5, 3.5, 3, 2.5, -1.5, -1.5, 0, 2, 3, 3.5],
  'Dance': [3.5, 6, 5, 0, 2, 3.5, 5, 4.5, 3.5, 0],
  'Deep': [4.5, 3.5, 1.5, 0.5, 3, 2.5, 1.5, -2, -3.5, -4.5],
  'Electronic': [4, 3.5, 1, 0, -2, 2, 1, 1, 4, 4.5],
  'Hip-Hop': [5, 4, 1.5, 3, -1, -1, 1.5, -0.5, 2, 3],
  'Jazz': [4, 3, 1.5, 2, -1.5, -1.5, 0, 1.5, 3, 3.5],
  'Latin': [4.5, 3, 0, 0, -1.5, -1.5, -1.5, 0, 3, 4.5],
  'Loudness': [6, 4, 0, 0, -2, 0, -1, -5, 5, 1],
  'Lounge': [-3, -1.5, -0.5, 1.5, 4, 2.5, 0, -1.5, 2, 1],
  'Piano': [3, 2, 0, 2.5, 3, 1.5, 3.5, 4.5, 3, 3.5],
  'Pop': [-1.5, -1, 0, 2, 4, 4, 2, 0, -1, -1.5],
  'R&B': [2.5, 7, 5.5, 1.5, -2.5, -1.5, 2, 2.5, 3, 3.5],
  'Rock': [5, 4, 3, 1.5, -0.5, -1, 0.5, 2.5, 3.5, 4.5],
  'Small Speakers': [5.5, 4, 3.5, 2.5, 1, 0, -1, -2.5, -3.5, -4.5],
  'Spoken Word': [-3.5, -0.5, 0, 0.5, 3.5, 4.5, 5, 4, 2.5, 0],
  'Treble Booster': [0, 0, 0, 0, 0, 1, 2.5, 4, 4.5, 5.5],
  'Treble Reducer': [0, 0, 0, 0, 0, -1, -2.5, -4, -4.5, -5.5],
  'Vocal Booster': [-1.5, -3, -3, 1.5, 4, 4, 3, 1.5, 0, -1.5],
};

enum ReverbPreset { room, studio, bathroom, plate }

const reverbPresets = <ReverbPreset, Map<String, double>>{
  ReverbPreset.room: {'mix': 0.25, 'size': 0.35, 'damping': 0.5, 'wet': 0.6, 'dry': 1.0, 'width': 0.8, 'preDelay': 12},
  ReverbPreset.studio: {'mix': 0.18, 'size': 0.25, 'damping': 0.65, 'wet': 0.5, 'dry': 1.0, 'width': 0.7, 'preDelay': 8},
  ReverbPreset.bathroom: {'mix': 0.35, 'size': 0.3, 'damping': 0.15, 'wet': 0.8, 'dry': 0.9, 'width': 0.6, 'preDelay': 4},
  ReverbPreset.plate: {'mix': 0.3, 'size': 0.6, 'damping': 0.3, 'wet': 0.7, 'dry': 1.0, 'width': 1.0, 'preDelay': 20},
};

enum LoudMode { gentle, punchy, night, max }

// 4.0.3 (Apu: awaaz fat fat, koi noise nahi): default hotness kam —
// pehle Punchy +6/bass+4.5 net 10.5 limiter/MBC ko har peak par
// phadta tha. Ab Punchy net ~7, baaki mode bhi naram; loud chahiye
// toh Max/manual slider hai, limiter -3 guard waisa hi.
const loudModes = <LoudMode, ({double boost, double comp})>{
  LoudMode.gentle: (boost: 2, comp: 0.15),
  LoudMode.punchy: (boost: 4.5, comp: 0.3),
  LoudMode.night: (boost: 4, comp: 0.6),
  // 4.0 (Apu: loud bhi kam): Max asal max-safe — MBC comp zyada +
  // -3 dB limiter guard ke saath +9 dB. Web/iPhone tap par boost
  // [AudioLab.guardedBoostCapDb] par rukta hai, Windows par volume
  // ceiling guard hai (limiter nahi waha).
  LoudMode.max: (boost: 7, comp: 0.45),
};

/// 4.0 Spatial Audio (Apu: Auris jaisa spatial feature; implementation
/// Byte ki apni, koi copy nahi): mid-side stereo widening (side signal
/// badha kar gaana chauda lage), halka Haas delay (ek side kuch
/// micro-second peeche, depth feel) aur Concert/3D mein halka room.
/// Har platform par asal processing jaha mumkin hai; jaha nahi (Windows
/// filter chain silent risk, iPhone tap, Mac) waha caps false + sach note.
enum SpatialMode { off, wide, concert, threeD, eightD }

/// Mode ke default strength (slider se badal sakte ho).
const spatialModeStrength = <SpatialMode, double>{
  SpatialMode.off: 0,
  SpatialMode.wide: 0.4,
  SpatialMode.concert: 0.65,
  SpatialMode.threeD: 1.0,
  SpatialMode.eightD: 0.8,
};

/// Ek mode+strength se bane asal DSP numbers — har backend yahi use karta
/// hai, taaki Android/web/Linux par ek jaisa spatial lage.
typedef SpatialParams = ({double width, double haasMs, double room, double compDb, double rotateHz, double rotateDepth});

enum CrossfeedStrength { light, natural, strong }

const crossfeedPresets = <CrossfeedStrength, ({double db, double hz})>{
  CrossfeedStrength.light: (db: -9.5, hz: 650),
  CrossfeedStrength.natural: (db: -6, hz: 700),
  CrossfeedStrength.strong: (db: -4.5, hz: 800),
};

enum FadeCurve { equalPower, linear, filterSweep }

/// 4.0 Headphone correction (AutoEQ jaisa feature): generic naam,
/// approximate curves Byte ki apni banayi hui — kisi brand/model ka
/// measured data copy nahi hai. Har preset correction nodes hai jo EQ
/// curve ke upar judte hain, auto preamp + limiter guard ke saath.
const autoEqPresets = <String, List<EqNode>>{
  'Studio Over-Ear': [
    EqNode(EqNodeType.lowShelf, 60, 1.5, 0.71),
    EqNode(EqNodeType.peak, 250, -1.5, 1.2),
    EqNode(EqNodeType.peak, 1000, 0.5, 1.0),
    EqNode(EqNodeType.peak, 3000, 2.0, 1.4),
    EqNode(EqNodeType.peak, 6500, -2.0, 2.0),
    EqNode(EqNodeType.highShelf, 10000, 1.0, 0.71),
  ],
  'Bass-Heavy Over-Ear': [
    EqNode(EqNodeType.lowShelf, 70, -3.5, 0.71),
    EqNode(EqNodeType.peak, 180, -2.0, 1.0),
    EqNode(EqNodeType.peak, 500, 0.5, 1.0),
    EqNode(EqNodeType.peak, 2800, 2.5, 1.4),
    EqNode(EqNodeType.highShelf, 9000, 1.5, 0.71),
  ],
  'Bright On-Ear': [
    EqNode(EqNodeType.lowShelf, 80, 2.5, 0.71),
    EqNode(EqNodeType.peak, 400, 0.5, 1.0),
    EqNode(EqNodeType.peak, 6000, -3.0, 1.8),
    EqNode(EqNodeType.highShelf, 11000, -2.0, 0.71),
  ],
  'Warm In-Ear': [
    EqNode(EqNodeType.lowShelf, 60, -1.5, 0.71),
    EqNode(EqNodeType.peak, 300, -1.0, 1.0),
    EqNode(EqNodeType.peak, 2500, 2.0, 1.2),
    EqNode(EqNodeType.peak, 8000, 1.5, 1.6),
    EqNode(EqNodeType.highShelf, 12000, 1.0, 0.71),
  ],
  'Flat Studio In-Ear': [
    EqNode(EqNodeType.lowShelf, 50, 1.0, 0.71),
    EqNode(EqNodeType.peak, 1500, -0.5, 1.0),
    EqNode(EqNodeType.peak, 4000, 1.0, 1.4),
    EqNode(EqNodeType.highShelf, 10000, 0.5, 0.71),
  ],
  'V-Shape Wireless': [
    EqNode(EqNodeType.lowShelf, 70, -2.5, 0.71),
    EqNode(EqNodeType.peak, 250, 1.0, 1.0),
    EqNode(EqNodeType.peak, 1000, 2.0, 1.0),
    EqNode(EqNodeType.peak, 3500, 1.0, 1.2),
    EqNode(EqNodeType.highShelf, 9000, -2.0, 0.71),
  ],
};

/// 4.0 VU/level meter (lite): Dart ke paas asal PCM tap nahi hai
/// (Android Visualizer ko mic permission chahiye, woh nahi lenge), isliye
/// level gaane ki loudness + player gain + position envelope se estimate
/// hai — UI mein sach label ke saath. Limiter ceiling se upar kabhi nahi.
class VuMath {
  static const floorDb = -48.0;
  static double levelDb({required bool playing, required double? loudnessDb, required double gainDb, required double tSec}) {
    if (!playing) return floorDb;
    // Gaane ka integrated level (LUFS jaisa), na mile toh reference -14.
    final base = (loudnessDb ?? -14).clamp(-30.0, -4.0).toDouble();
    // Position se deterministic envelope: beat jaisi harkat, har frame
    // alag par smooth — random jitter nahi.
    final env =
        3.2 * math.sin(tSec * 2 * math.pi * 1.9) +
        2.1 * math.sin(tSec * 2 * math.pi * 0.73 + 1.3) +
        1.2 * math.sin(tSec * 2 * math.pi * 4.7 + 0.5);
    final v = base + 7 + gainDb + env;
    return v.clamp(floorDb, AudioLab.limiterCeilingDb).toDouble();
  }

  static double fraction(double db) => ((db - floorDb) / -floorDb).clamp(0.0, 1.0).toDouble();
}

class AudioLab extends ChangeNotifier {
  Box? _b;
  Map<String, Object?> _m = {};

  Future<void> open() async {
    _b = await Hive.openBox('audiolab');
    try {
      _m = Map<String, Object?>.from(jsonDecode((_b?.get('v') as String?) ?? '{}') as Map);
    } catch (_) {
      _m = {};
    }
    _migrateLoudness307();
    _migrateLoudness403();
  }

  @visibleForTesting
  void openForTest([Map<String, Object?>? m]) {
    _m = {...?m};
    _migrateLoudness307();
    _migrateLoudness403();
  }

  /// 3.0.7: purana Punchy default (+4 dB / comp 0.35) stored ho toh ek
  /// baar naye default (+6 / 0.5) par le jao — Android loudness kam thi.
  /// User ne khud slider ghumaya ho (value default se alag) toh nahi chheda.
  void _migrateLoudness307() {
    if (_m['ld307'] == true) return;
    _m['ld307'] = true;
    final mode = _m['ldMode'];
    final boost = _m['ldBoost'];
    final comp = _m['ldComp'];
    if ((mode == null || mode == 1) && boost is num && boost == 4 && comp is num && comp == 0.35) {
      _m['ldBoost'] = 6.0;
      _m['ldComp'] = 0.5;
    }
  }

  /// 4.0.3: stored purana Punchy default (+6 / comp 0.5) ek baar naye
  /// safe default (+4.5 / 0.3) par — awaaz fat-fat band. User ne khud
  /// slider ghumaya ho (value purane default se alag) toh custom
  /// bilkul untouched.
  void _migrateLoudness403() {
    if (_m['ld403'] == true) return;
    _m['ld403'] = true;
    final mode = _m['ldMode'];
    final boost = _m['ldBoost'];
    final comp = _m['ldComp'];
    if ((mode == null || mode == 1) && boost is num && boost == 6 && comp is num && comp == 0.5) {
      _m['ldBoost'] = 4.5;
      _m['ldComp'] = 0.3;
    }
  }

  T _g<T>(String k, T d) {
    final v = _m[k];
    if (v is T) return v;
    if (d is double && v is num) return v.toDouble() as T;
    return d;
  }

  void _s(String k, Object? v) {
    _m[k] = v;
    _keepOwn();
    unawaited(_b?.put('v', jsonEncode(_own ?? _m)));
    notifyListeners();
  }

  // ── Listen together: the host's sound (1.4.2) ──
  //
  // What a party host can lend his guests: everything that shapes the sound.
  // Not lent: playback speed and "pitch follows speed" (the "slowed" way) —
  // they change the tempo, and the party keeps phones together by the clock
  // at normal speed; song transitions (they change when songs hand over);
  // 32-bit output (a property of each phone); the guest's saved EQ presets.
  static const partyKeys = <String>{
    'eqOn', 'nodes', 'preset', 'preamp', 'autoPre', //
    'rvOn',
    'rvPreset',
    'rv_mix',
    'rv_size',
    'rv_damping',
    'rv_wet',
    'rv_dry',
    'rv_width',
    'rv_preDelay', //
    'ldOn', 'ldMode', 'ldBoost', 'ldComp', 'ldBass', // 5.0: manual bass bhi host ka sound hai
    'xfOn', 'xfSpk', 'xfStr', 'xfDb', 'xfHz', 'xfAmt', //
    'spMode',
    'spStr',
    'autoEq',
    'autoEqAmt',
    'autoEqCustom',
    'tilt',
    'bassShelf',
    'trebleShelf', //
    'mono', 'bal', 'semis',
  };

  /// The guest's own settings while he uses the host's sound (null = his own).
  Map<String, Object?>? _own;
  bool get borrowing => _own != null;

  static Map<String, Object?> _copy(Map m) => Map<String, Object?>.from(jsonDecode(jsonEncode(m)) as Map);

  /// Every saved Audio Lab value (tests).
  @visibleForTesting
  Map<String, Object?> get debugAll => _copy(_m);

  /// This phone's sound, ready to send to a party (only [partyKeys]).
  Map<String, Object?> partySound() => _copy({
    for (final e in _m.entries)
      if (partyKeys.contains(e.key)) e.key: e.value,
  });

  /// Use [host]'s sound for now. The first call keeps an exact copy of this
  /// phone's own settings, which stays on disk the whole time, so even a
  /// crash comes back to the guest's own sound.
  void borrow(Map host) {
    _own ??= _copy(_m);
    final next = _copy(_own!)..removeWhere((k, _) => partyKeys.contains(k));
    // Host ne spatial kabhi chhua hi nahi (spMode key nahi) toh guest ka
    // apna spatial (Off bhi) waisa hi rahe — default Wide usey na badle.
    if (!host.containsKey('spMode')) {
      for (final k in const ['spMode', 'spStr']) {
        if (_own!.containsKey(k)) next[k] = _own![k];
      }
    }
    for (final e in _copy(host).entries) {
      if (partyKeys.contains(e.key)) next[e.key] = e.value;
    }
    _m = next;
    notifyListeners();
  }

  /// Back to exactly the guest's own settings.
  void restoreOwn() {
    final o = _own;
    if (o == null) return;
    _keepOwn();
    _m = _copy(_own!);
    _own = null;
    unawaited(_b?.put('v', jsonEncode(_m)));
    notifyListeners();
  }

  /// While borrowing, his own changes to anything not lent (transitions,
  /// saved presets…) still go to his own settings.
  void _keepOwn() {
    final o = _own;
    if (o == null) return;
    for (final e in _copy(_m).entries) {
      if (!partyKeys.contains(e.key)) o[e.key] = e.value;
    }
  }

  /// Listen together (1.4.5): use the host's sound without being asked
  /// (off by default). His own setting, never lent.
  bool get autoAcceptPartySound => _g('partyAuto', false);
  set autoAcceptPartySound(bool v) => _s('partyAuto', v);

  // ── Equalizer ──
  bool get eqOn => _g('eqOn', false);
  set eqOn(bool v) => _s('eqOn', v);
  List<EqNode> get nodes {
    final l = _m['nodes'];
    if (l is List && l.isNotEmpty) return [for (final x in l.whereType<Map>()) EqNode.fromJson(x)];
    return nodesFromBands(eqPresets['Flat']!);
  }

  set nodes(List<EqNode> n) {
    final s = [...n]..sort((a, b) => a.f.compareTo(b.f));
    _m['preset'] = null;
    _s('nodes', [for (final x in s) x.toJson()]);
  }

  String? get preset => _m['preset'] as String?;
  void applyPreset(String name) {
    final g = eqPresets[name];
    if (g == null) return;
    _m['nodes'] = [for (final x in nodesFromBands(g)) x.toJson()];
    _s('preset', name);
  }

  Map<String, List<EqNode>> get customPresets {
    final c = _m['custom'];
    if (c is! Map) return {};
    return {
      for (final e in c.entries) '${e.key}': [for (final x in (e.value as List).whereType<Map>()) EqNode.fromJson(x)],
    };
  }

  void saveCustom(String name) {
    final c = Map<String, Object?>.from((_m['custom'] as Map?) ?? {});
    c[name] = [for (final x in nodes) x.toJson()];
    _m['custom'] = c;
    _s('preset', name);
  }

  void applyCustom(String name) {
    final n = customPresets[name];
    if (n == null) return;
    _m['nodes'] = [for (final x in n) x.toJson()];
    _s('preset', name);
  }

  void resetEq() => applyPreset('Flat');

  void setNode(int i, EqNode n) {
    final l = nodes;
    if (i < 0 || i >= l.length) return;
    l[i] = n.copyWith(f: n.f.clamp(EqMath.minF, EqMath.maxF), g: n.g.clamp(-12.0, 12.0), q: n.q.clamp(0.1, 18.0));
    nodes = l;
  }

  void addNode(double f) {
    nodes = [...nodes, EqNode(EqNodeType.peak, f.clamp(EqMath.minF, EqMath.maxF), 0, 1.41)];
  }

  void removeNode(int i) {
    final l = nodes;
    if (l.length <= 1 || i < 0 || i >= l.length) return;
    l.removeAt(i);
    nodes = l;
  }

  double get preamp => _g('preamp', 0.0);
  set preamp(double v) => _s('preamp', v.clamp(-15.0, 6.0));
  bool get autoPreamp => _g('autoPre', true);
  set autoPreamp(bool v) => _s('autoPre', v);
  /// 5.0: manual Preamp = sound level badhane ka alag option — EQ off
  /// ho tab bhi asal lage (pehle EQ off par slider dummy tha). Auto
  /// preamp sirf EQ curve ke saath level ghataata hai, EQ off par 0.
  bool get manualPreampOn => !autoPreamp && preamp.abs() > 0.01;
  double get effectivePreamp => autoPreamp ? (eqOn ? EqMath.autoPreamp(nodes) : 0) : preamp;

  // ── Reverb ──
  bool get reverbOn => _g('rvOn', false);
  set reverbOn(bool v) => _s('rvOn', v);
  ReverbPreset? get reverbPreset {
    final i = _m['rvPreset'];
    return i is int ? ReverbPreset.values[i] : ReverbPreset.room;
  }

  void applyReverbPreset(ReverbPreset p) {
    final v = reverbPresets[p]!;
    for (final e in v.entries) {
      _m['rv_${e.key}'] = e.value;
    }
    _s('rvPreset', p.index);
  }

  double rv(String k) => _g('rv_$k', reverbPresets[ReverbPreset.room]![k]!);
  void setRv(String k, double v) {
    _m['rvPreset'] = null;
    _s('rv_$k', v);
  }

  // ── Loudness ──
  bool get loudOn => _g('ldOn', true); // 3.0.1: on by default (Apu: songs too quiet on Windows/Android)
  set loudOn(bool v) => _s('ldOn', v);
  LoudMode get loudMode => LoudMode.values[_g('ldMode', 1)]; // default Punchy (+4.5 dB, 4.0.3 safe)
  /// 5.0: Boost/Bass/mode slider ghumana user ka explicit action hai
  /// (spatialStrength wala rule) — loudness on (default bhi) ho toh
  /// explicit mark karo, warna web par slider ghumane se graph route
  /// hi nahi karta tha aur loud/bass dummy lagta tha. Off ho toh
  /// on nahi karte (slider waha disabled hai).
  void _markLoudExplicit() {
    if (loudOn) _m['ldOn'] = true;
  }

  set loudMode(LoudMode m) {
    _markLoudExplicit();
    _m['ldBoost'] = loudModes[m]!.boost;
    _m['ldComp'] = loudModes[m]!.comp;
    _m['ldBass'] = null; // mode select = bass wapas proportional (auto)
    _s('ldMode', m.index);
  }

  double get loudBoost => _g('ldBoost', loudModes[loudMode]!.boost);
  set loudBoost(double v) { _markLoudExplicit(); _s('ldBoost', v.clamp(0.0, 9.0)); } // 4.0.3 cap 9
  double get loudComp => _g('ldComp', loudModes[loudMode]!.comp);
  set loudComp(double v) { _markLoudExplicit(); _s('ldComp', v.clamp(0.0, 1.0)); }

  /// True when the user switched Loudness himself (not just the default).
  /// Web uses this: default-on loudness must not route the WebAudio graph
  /// (iPhone lock-screen playback stays plain); an explicit on does.
  bool get loudOnExplicit => _m['ldOn'] == true;

  // 3.0.2 (Apu: loudness ke saath bass bhi lagatar badhe): the loudness
  // boost carries a proportional low-shelf bass — 75% of the boost in
  // dB, capped +6 dB, shelf at 100 Hz — so turning Loudness up keeps
  // raising the bass with it. The limiter that already guards the boost
  // (Android/Linux/web) guards the bass too; off = no bass.
  // 3.0.3 (Apu: speaker par kuch gaane phat ke aate hain): limiter
  // ceiling -1 dB speaker par kaafi nahi tha (boost +4, bass +3).
  // Strong limiter: -3 dB ceiling, ratio 20, tez attack — sab platform
  // (Android native, Linux mpv, web WebAudio) yahi ceiling use karte
  // hain; Windows par limiter nahi hai, waha boost volume cap guard hai.
  static const limiterCeilingDb = -3.0;
  static const limiterRatio = 20.0;

  /// 4.0: jin platform par limiter ek compressor/tap-envelope hai
  /// (web WebAudio, iPhone tap) waha boost ka max-safe cap. Android/
  /// Linux par asal DynamicsProcessing/alimiter + MBC hai, waha
  /// slider ka poora boost (Max +9) limiter guard se jaata hai.
  /// Bass har jagah boost ke proportional (75%, cap +6) rehta hai.
  static const guardedBoostCapDb = 6.0; // 4.0.3: 8->6
  static double get limiterCeilingLinear => math.pow(10, limiterCeilingDb / 20).toDouble();
  static const loudBassRatio = 0.55; // 4.0.3: 0.75->0.55
  static const loudBassMaxDb = 3.5; // 4.0.3: cap 6->3.5
  static const loudBassFreq = 100.0;

  /// 3.0.8 (Apu): bass alag se select karne ka option — null = auto
  /// (boost ke proportional, upar wala rule), value = user ka chuna bass.
  double? get loudBassManualDb {
    final v = _m['ldBass'];
    return v is num ? v.toDouble().clamp(0.0, loudBassMaxDb).toDouble() : null;
  }

  set loudBassManualDb(double? v) { _markLoudExplicit(); _s('ldBass', v?.clamp(0.0, loudBassMaxDb).toDouble()); }

  /// Slider par dikhne wali bass value (loudness off ho tab bhi selected).
  double get loudBassSelectDb => loudBassManualDb ?? (loudBoost * loudBassRatio).clamp(0.0, loudBassMaxDb).toDouble();
  double get loudBassDb => loudOn ? loudBassSelectDb : 0;
  EqNode get loudBassNode => EqNode(EqNodeType.lowShelf, loudBassFreq, loudBassDb, 0.71);

  // ── Crossfeed ("spatial" for headphones) ──
  bool get crossfeedOn => _g('xfOn', false);
  set crossfeedOn(bool v) => _s('xfOn', v);
  bool get crossfeedSpeakers => _g('xfSpk', false);
  set crossfeedSpeakers(bool v) => _s('xfSpk', v);
  CrossfeedStrength get crossfeedStrength => CrossfeedStrength.values[_g('xfStr', 1)];
  set crossfeedStrength(CrossfeedStrength s) {
    _m['xfDb'] = crossfeedPresets[s]!.db;
    _m['xfHz'] = crossfeedPresets[s]!.hz;
    _s('xfStr', s.index);
  }

  double get crossfeedDb => _g('xfDb', -6.0);
  set crossfeedDb(double v) => _s('xfDb', v.clamp(-15.0, -1.0));
  double get crossfeedHz => _g('xfHz', 700.0);
  set crossfeedHz(double v) => _s('xfHz', v.clamp(300.0, 2000.0));
  double get crossfeedAmount => _g('xfAmt', 1.0);
  set crossfeedAmount(double v) => _s('xfAmt', v.clamp(0.0, 1.0));

  /// Ek slider wala crossfeed (4.0): ghumaya toh on (headphones),
  /// zero par off. Preset/Hz/dB neeche wale controls se fine-tune hota hai.
  void setCrossfeedSimple(double v) {
    final a = v.clamp(0.0, 1.0).toDouble();
    _m['xfAmt'] = a;
    _m['xfSpk'] = false;
    _s('xfOn', a > 0.02);
  }

  // ── Headphone correction (AutoEQ jaisa, 4.0) + Tilt ──
  static const customAutoEqName = 'My headphone (custom)';
  String? get autoEqName => _m['autoEq'] as String?;
  set autoEqName(String? v) => _s('autoEq', v);
  bool get autoEqOn => autoEqName != null && correctionBaseNodes.isNotEmpty;
  double get autoEqAmount => _g('autoEqAmt', 1.0).clamp(0.0, 1.0).toDouble();
  set autoEqAmount(double v) => _s('autoEqAmt', v.clamp(0.0, 1.0).toDouble());

  List<EqNode> get correctionBaseNodes {
    final name = autoEqName;
    if (name == null) return const [];
    if (name == customAutoEqName) {
      final l = _m['autoEqCustom'];
      if (l is List) return [for (final x in l.whereType<Map>()) EqNode.fromJson(x)];
      return const [];
    }
    return autoEqPresets[name] ?? const [];
  }

  /// Abhi ke EQ nodes ko apni headphone correction bana lo (custom).
  void saveCustomAutoEq() {
    _m['autoEqCustom'] = [for (final x in nodes) x.toJson()];
    _s('autoEq', customAutoEqName);
  }

  /// Tilt slider: + = warm (bass up, treble down), - = bright (ulta).
  static const tiltMaxDb = 4.5; // 4.0.3
  double get tiltDb => _g('tilt', 0.0).clamp(-tiltMaxDb, tiltMaxDb).toDouble();
  set tiltDb(double v) => _s('tilt', v.clamp(-tiltMaxDb, tiltMaxDb).toDouble());
  List<EqNode> get tiltNodes =>
      tiltDb.abs() < 0.01 ? const [] : [EqNode(EqNodeType.lowShelf, 250, tiltDb, 0.71), EqNode(EqNodeType.highShelf, 4000, -tiltDb, 0.71)];

  /// Bass/Treble shelf slider (4.0): EQ graph khole bina neeche/upar
  /// wala hissa seedha ghumao. Correction curve mein judta hai, isliye
  /// Android/web/iPhone/Linux sab par asal lagta hai, limiter guard ke
  /// saath; Windows caps false + note (dummy nahi).
  static const shelfMaxDb = 9.0; // 4.0.3
  double get bassShelfDb => _g('bassShelf', 0.0).clamp(-shelfMaxDb, shelfMaxDb).toDouble();
  set bassShelfDb(double v) => _s('bassShelf', v.clamp(-shelfMaxDb, shelfMaxDb).toDouble());
  double get trebleShelfDb => _g('trebleShelf', 0.0).clamp(-shelfMaxDb, shelfMaxDb).toDouble();
  set trebleShelfDb(double v) => _s('trebleShelf', v.clamp(-shelfMaxDb, shelfMaxDb).toDouble());
  List<EqNode> get shelfNodes => [
    if (bassShelfDb.abs() > 0.01) EqNode(EqNodeType.lowShelf, 100, bassShelfDb, 0.71),
    if (trebleShelfDb.abs() > 0.01) EqNode(EqNodeType.highShelf, 8000, trebleShelfDb, 0.71),
  ];

  /// Correction + tilt + shelf nodes (amount scaled) — har backend yahi
  /// curve EQ ke upar jodta hai, limiter guard ke saath.
  List<EqNode> get correctionNodes => [for (final n in correctionBaseNodes) n.copyWith(g: n.g * autoEqAmount), ...tiltNodes, ...shelfNodes];

  bool get correctionOn => correctionNodes.any((n) => n.g.abs() > 0.01);

  /// Correction ke sabse bade boost jitna level pehle ghata do (auto
  /// preamp jaisa), taaki correction kabhi clip na kare.
  double get correctionPreampDb => correctionOn ? EqMath.autoPreamp(correctionNodes) : 0;

  // ── Stacked gain guard (4.0 test-team risk) ──
  // AutoEQ + Tilt + Bass/Treble shelf + EQ + loudness bass sab ek hi
  // band par jud sakte hain. Do suraksha: (1) har band gain cap
  // [stackedBandCapDb] (pehle native par koi cap nahi tha, web/iOS
  // par 15), (2) input gain aisa ki combined curve ka net peak
  // ceiling se upar na jaye. Ceiling normal loudness ko nahi kaatti:
  // Punchy (+6 boost, +4.5 bass = 10.5 net) waisi hi rahe.
  // 4.0.2 (Apu: kuch gaano mein bohot noise): allowance boost+bass
  // ke saath badhti thi, isliye Max/manual boost par net peak
  // +15..+18 dB tak limiter/MBC mein ghusta tha — wahi pumping aur
  // distortion wala noise tha. Ab hard ceiling [stackedHardCeilingDb]:
  // usse upar ka boost input gain se kat jata hai (bass proportional
  // waisa hi), -3 dB limiter aakhri suraksha waisa hi on rehta hai.
  static const stackedBandCapDb = 12.0;
  static const stackedNetCeilingDb = 7.0; // 4.0.3: 10.5->7
  static const stackedHardCeilingDb = 8.0; // 4.0.3: 12->8
  /// 4.0.3: iOS/web cascade (10 biquad ek ke baad ek) ka band cap
  /// aur extra guard margin — cascade overlap asal peak band gain
  /// se upar le jaata tha.
  static const cascadeBandCapDb = 9.0;
  static const cascadeMarginDb = 1.5;

  /// 4.0.2 subsonic taper: bass shelf DC tak boost karta tha — 25 Hz
  /// ke neeche ka rumble/noise phone speaker par sirf excursion
  /// distortion (phatna) aur MBC/limiter pumping deta hai, sunaai
  /// nahi deta. Positive band gain 36 Hz ke neeche dheere-dheere
  /// ghatao (18 Hz par zero), cut waisa hi rahe.
  static double subsonicTaper(double f) {
    if (f >= 36) return 1;
    if (f <= 18) return 0;
    return math.log(f / 18) / math.ln2; // 18->0, 36->1 (ek octave)
  }

  static double taperedGain(double gainDb, double f) => gainDb > 0 ? gainDb * subsonicTaper(f) : gainDb;

  /// EQ (on ho toh) + correction + loudness bass, teeno ki mili curve
  /// ka sabse bada boost (dB, kam se kam 0).
  double stackedPeakDb({bool includeBass = true}) {
    final nodes = <EqNode>[if (eqOn) ...this.nodes, ...correctionNodes, if (includeBass && loudBassDb > 0) loudBassNode];
    if (nodes.isEmpty) return 0;
    var mx = 0.0;
    for (final f in EqMath.logFreqs(200)) {
      mx = math.max(mx, EqMath.curveDb(nodes, f));
    }
    return mx;
  }

  /// Input gain (preamp + correction preamp + loudness [boostDb]),
  /// stacked guard ke saath. [includeBass] web par sirf explicit
  /// loudness par true hai (bass shelf wahi band gains mein jaata hai).
  double guardedInputGainDb({double boostDb = 0, bool includeBass = true, double cascadeMarginDb = 0}) {
    final base = effectivePreamp + correctionPreampDb + boostDb;
    final ceiling = math.min(
      math.max(stackedNetCeilingDb, boostDb + (includeBass ? loudBassDb : 0.0)),
      stackedHardCeilingDb,
    );
    return math.min(base, ceiling - cascadeMarginDb - stackedPeakDb(includeBass: includeBass));
  }

  // ── Spatial Audio (4.0) ──
  // Default halka Wide ON: purani setting (koi spMode key nahi) migrate
  // hokar Wide par aati hai. Clipping guard pakka hai — width ke saath
  // power compensation (compDb) aur -3 dB limiter spatial par bhi on
  // rehta hai, loudness/bass ke saath bhi. Web par default Wide graph
  // route nahi karta (iPhone lock-screen plain rahe, loudness wala rule);
  // waha user ke khud chune (explicit) mode par hi spatial lagta hai.
  SpatialMode get spatialMode {
    final i = _m['spMode'];
    return i is int && i >= 0 && i < SpatialMode.values.length ? SpatialMode.values[i] : SpatialMode.wide;
  }

  set spatialMode(SpatialMode m) {
    // Strength reset NAHI: user ne slider ghumaya hai (spStr stored) toh
    // mode badalne par wahi strength rahe; kabhi na ghumaya ho toh
    // getter naye mode ka default deta hai.
    _s('spMode', m.index);
  }

  bool get spatialOn => spatialMode != SpatialMode.off;

  /// User ne khud mode chuna hai ya default Wide chal raha hai (web rule).
  bool get spatialExplicit => _m['spMode'] is int;

  double get spatialStrength => _g('spStr', spatialModeStrength[spatialMode]!).clamp(0.0, 1.0).toDouble();
  set spatialStrength(double v) {
    // Slider ghumana user ka explicit action hai: default Wide par bhi
    // mode ko explicit mark karo, taaki web graph route kare (warna
    // slider ghumane se kuch nahi hota tha — dummy-feel). Lock-screen
    // plain rule waisa hi: bina chhue default graph route nahi karta.
    // Off par slider strength yaad rakhe, mode on nahi kare.
    if (spatialOn) _m['spMode'] ??= spatialMode.index;
    _s('spStr', v.clamp(0.0, 1.0).toDouble());
  }

  /// Mode+strength se asal numbers: width = side gain (1 = untouched),
  /// haasMs = right side ka chhota delay, room = halke room ka wet mix,
  /// compDb = width badhne par power wapas barabar karne wala guard
  /// (-10*log10((1+k^2)/2)), taaki chauda gaana phate nahi.
  SpatialParams get spatialParams {
    if (!spatialOn) return (width: 1.0, haasMs: 0.0, room: 0.0, compDb: 0.0, rotateHz: 0.0, rotateDepth: 0.0);
    final s = spatialStrength;
    // 4.0.2 (noise): side signal mein hi hiss aur codec artifacts
    // sabse zyada hote hain — width 0.8->0.65 coefficient (default
    // Wide 1.32->1.26), Haas aadha (comb-filter notch upar khisak
    // gaya, speaker par phasiness kam), room wet kam (dry ke upar
    // judta tha, peaks aur noise tail dono badhte the), 8D depth
    // 0.95->0.8 (ek side ka peak boost kam).
    final width = 1 + 0.45 * s; // 4.0.3: 0.65->0.45, side hiss/peak kam
    final haasMs = switch (spatialMode) {
      SpatialMode.wide => 0.1 * s,
      SpatialMode.concert => 0.25 * s,
      SpatialMode.threeD => 0.35 * s,
      SpatialMode.eightD => 0.25 * s,
      SpatialMode.off => 0.0,
    };
    final room = switch (spatialMode) {
      SpatialMode.concert => 0.15 * s,
      SpatialMode.threeD => 0.24 * s,
      SpatialMode.eightD => 0.12 * s,
      _ => 0.0,
    };
    final compDb = -10 * math.log((1 + width * width) / 2) / math.ln10 - 1.0; // 4.0.3 extra -1 dB margin
    // 8D: slow L-R rotation (ek chakkar ~12 second), depth strength se.
    // Strength 0 = rotation bilkul band (hz/depth dono 0).
    final rotateHz = spatialMode == SpatialMode.eightD && s > 0 ? 0.08 : 0.0;
    final rotateDepth = spatialMode == SpatialMode.eightD ? 0.65 * s : 0.0; // 4.0.3 depth 0.8->0.65
    return (width: width, haasMs: haasMs, room: room, compDb: compDb, rotateHz: rotateHz, rotateDepth: rotateDepth);
  }

  // ── Mono, balance ──
  bool get mono => _g('mono', false);
  set mono(bool v) => _s('mono', v);
  double get balance => _g('bal', 0.0);
  set balance(double v) => _s('bal', v.clamp(-1.0, 1.0));

  // ── Speed & pitch ──
  bool get preservePitch => _g('keepPitch', true);
  set preservePitch(bool v) => _s('keepPitch', v);
  double get pitchSemis => _g('semis', 0.0);
  set pitchSemis(double v) => _s('semis', v.clamp(-12.0, 12.0).roundToDouble());

  /// The pitch factor for a playback [speed]: kept (1.0 × semitones) or
  /// following the speed, the "slowed" way.
  double pitchFor(double speed) => (preservePitch ? 1.0 : speed) * math.pow(2, pitchSemis / 12).toDouble();

  // ── Transition ──
  // 1.4.5: off unless turned on by hand, so album tracks get the short
  // silence between songs like everything else.
  bool get gapless => _g('gapless', false);
  set gapless(bool v) => _s('gapless', v);
  bool get fadeOnPause => _g('fadePause', true);
  set fadeOnPause(bool v) => _s('fadePause', v);
  int get fadeMs => _g('fadeMs', 300);
  set fadeMs(int v) => _s('fadeMs', v.clamp(50, 2000));
  FadeCurve get fadeCurve => FadeCurve.values[_g('curve', 0)];
  set fadeCurve(FadeCurve c) => _s('curve', c.index);

  /// MixIt transition style (4.0). Party mein lend nahi hota
  /// (transition host ka nahi, har phone ka apna hai).
  MixStyle get mixStyle {
    final i = _m['mixStyle'];
    return i is int && i >= 0 && i < MixStyle.values.length ? MixStyle.values[i] : MixStyle.crossfade;
  }

  set mixStyle(MixStyle m) => _s('mixStyle', m.index);

  // ── Audio Lab profiles (4.0): puri setting naam deke save/load ──
  /// Profile mein jaane wali keys (profiles/custom khud nahi ghuste).
  static const profileKeys = <String>{
    'eqOn', 'nodes', 'preset', 'preamp', 'autoPre', //
    'rvOn',
    'rvPreset',
    'rv_mix',
    'rv_size',
    'rv_damping',
    'rv_wet',
    'rv_dry',
    'rv_width',
    'rv_preDelay', //
    'ldOn', 'ldMode', 'ldBoost', 'ldComp', 'ldBass', //
    'xfOn', 'xfSpk', 'xfStr', 'xfDb', 'xfHz', 'xfAmt', //
    'spMode',
    'spStr',
    'autoEq',
    'autoEqAmt',
    'autoEqCustom',
    'tilt',
    'bassShelf',
    'trebleShelf', //
    'mono', 'bal', 'semis', 'keepPitch', //
    'gapless', 'fadePause', 'fadeMs', 'curve', 'mixStyle',
  };

  Map<String, Object?> get _profiles {
    final p = _m['profiles'];
    return p is Map ? Map<String, Object?>.from(p) : {};
  }

  List<String> get profileNames => _profiles.keys.toList()..sort();
  String? get activeProfile => _m['activeProfile'] as String?;

  /// Active profile load/save ke baad koi setting badli hai kya —
  /// UI tab 'Active' ki jagah 'Modified' dikhaye (stale label nahi).
  bool get activeProfileModified {
    final name = activeProfile;
    if (name == null) return false;
    final snap = _profiles[name];
    if (snap is! Map) return true;
    bool eq(Object? a, Object? b) {
      if (a is num && b is num) return (a - b).abs() < 1e-9;
      if (a is List && b is List) {
        return a.length == b.length && [for (var i = 0; i < a.length; i++) eq(a[i], b[i])].every((x) => x);
      }
      if (a is Map && b is Map) {
        return a.length == b.length && a.entries.every((e) => b.containsKey(e.key) && eq(e.value, b[e.key]));
      }
      return a == b;
    }

    for (final k in profileKeys) {
      if (!eq(_m[k], snap[k])) return true;
    }
    return false;
  }

  void saveProfile(String name) {
    final n = name.trim();
    if (n.isEmpty) return;
    final all = _profiles;
    all[n] = _copy({
      for (final e in _m.entries)
        if (profileKeys.contains(e.key)) e.key: e.value,
    });
    _m['profiles'] = all;
    _s('activeProfile', n);
  }

  bool loadProfile(String name) {
    final snap = _profiles[name];
    if (snap is! Map) return false;
    if (borrowing) restoreOwn(); // host ka sound chhod kar apna profile
    final next = _copy(_m)..removeWhere((k, _) => profileKeys.contains(k));
    for (final e in _copy(snap).entries) {
      if (profileKeys.contains(e.key)) next[e.key] = e.value;
    }
    next['activeProfile'] = name;
    _m = next;
    unawaited(_b?.put('v', jsonEncode(_m)));
    notifyListeners();
    return true;
  }

  void deleteProfile(String name) {
    final all = _profiles..remove(name);
    _m['profiles'] = all;
    if (activeProfile == name) _m['activeProfile'] = null;
    _s('profiles', all);
  }

  /// 32-bit float output (Playback → Output precision).
  bool get float32 => _g('f32', false);
  set float32(bool v) => _s('f32', v);

  /// Two songs from the same album play back to back with no blend.
  bool keepTogether(String? albumA, String? albumB) => gapless && albumA != null && albumA.isNotEmpty && albumA == albumB;

  /// Everything the phone's sound processor needs.
  Map<String, Object?> nativeConfig() {
    final b = EqMath.bands(nodes);
    final ld = loudOn;
    final xfOn = crossfeedOn && !crossfeedSpeakers;
    // Loudness bass rides the same band gains (Android's processor runs
    // them whenever loudness/limiter is on, EQ or not), shelf curve
    // sampled at each band's middle like the EQ curve.
    final bass = loudBassNode;
    final corr = correctionNodes;
    final gains = [
      for (var i = 0; i < b.gains.length; i++)
        double.parse(
          taperedGain(
            ((eqOn ? b.gains[i] : 0) +
                    (bass.g > 0 ? EqMath.nodeDb(bass, math.sqrt((i == 0 ? EqMath.minF : b.cutoffs[i - 1]) * b.cutoffs[i])) : 0) +
                    (corr.isEmpty ? 0 : EqMath.curveDb(corr, math.sqrt((i == 0 ? EqMath.minF : b.cutoffs[i - 1]) * b.cutoffs[i]))))
                .clamp(-stackedBandCapDb, stackedBandCapDb)
                .toDouble(),
            math.sqrt((i == 0 ? EqMath.minF : b.cutoffs[i - 1]) * b.cutoffs[i]),
          ).toStringAsFixed(2),
        ),
    ];
    return {
      'eqOn': eqOn,
      'cutoffs': b.cutoffs,
      'gains': gains,
      'loudBassDb': loudBassDb,
      'inputGain': guardedInputGainDb(boostDb: ld ? loudBoost : 0),
      'mbcOn': ld,
      // 4.0.2 (noise): pehle threshold Punchy par -18 dB / ratio 3.5
      // tha — input boost ke baad poora gaana threshold ke upar rehta
      // tha, MBC har kick par poori mix ko duck karta tha (pumping,
      // hiss upar-neeche, bass waveform distortion). Ab threshold
      // upar (-10 Punchy) aur ratio halka (2.5): MBC sirf peaks
      // taame, loudness boost+limiter se waisi hi mile. Makeup gain
      // kahin nahi hai (postGain 0), isliye quiet hisse boost se
      // zyada nahi uthte.
      'ratio': 1 + loudComp * 2, // 4.0.3 halka
      'threshold': -4 - loudComp * 8, // 4.0.3 upar
      'knee': 12.0, // 4.0.3 knee 6->12, naram ghusna
      // Spatial widening peaks badha sakta hai, isliye limiter guard
      // spatial on hone par bhi hamesha on (compDb ke upar dusri suraksha).
      // 4.0.2: reverb/crossfeed akele on hon tab bhi limiter on —
      // wet/mix peaks bina guard ke clip kar sakte the.
      'limiterOn': eqOn || ld || correctionOn || (spatialOn && !mono) || reverbOn || xfOn || manualPreampOn, // 5.0 manual sound-level par bhi ceiling guard
      'spOn': spatialOn,
      'spWidth': spatialParams.width,
      'spHaasMs': spatialParams.haasMs,
      'spRoom': spatialParams.room,
      'spCompDb': spatialParams.compDb,
      'spRotateHz': spatialParams.rotateHz,
      'spRotateDepth': spatialParams.rotateDepth,
      'tiltDb': tiltDb,
      'autoEqOn': autoEqOn,
      'limiterThreshold': limiterCeilingDb,
      'limiterRatio': limiterRatio,
      'rvOn': reverbOn,
      'rvMix': rv('mix'),
      'rvSize': rv('size'),
      'rvDamping': rv('damping'),
      'rvWet': rv('wet'),
      'rvDry': rv('dry'),
      'rvWidth': rv('width'),
      'rvPreDelay': rv('preDelay'),
      'mono': mono,
      'balance': balance,
      'crossfeed': xfOn,
      'xfDb': crossfeedDb,
      'xfHz': crossfeedHz,
      'xfAmount': crossfeedAmount,
      'float32': float32,
    };
  }

  /// Reverb in the phone's units (millibels / milliseconds / per-mille).
  static Map<String, int> reverbNative(Map<String, Object?> c) {
    double d(String k) => (c[k] as num).toDouble();
    final wetMix = (d('rvMix') * d('rvWet')).clamp(0.0001, 1.0);
    final dry = d('rvDry').clamp(0.0001, 1.0);
    int mb(double lin) => (2000 * math.log(lin) / math.ln10).round();
    // 4.0.3: wet -12 dB se upar kabhi nahi, reflections -18 dB cap,
    // limiter on ho toh dry -3 dB headroom (wet+dry sum clip na kare).
    final limiterOn = c['limiterOn'] == true;
    return {
      'roomLevel': (mb(dry) - (limiterOn ? 300 : 0)).clamp(-9000, 0),
      // 4.0.2: wet level kabhi 0 mB se upar nahi — pehle slider max
      // par +20 dB tak ja sakta tha, limiter ke baad bhi phat sakta tha.
      'reverbLevel': mb(wetMix * 2).clamp(-9000, -1200),
      'reflectionsLevel': mb(wetMix).clamp(-9000, -1800),
      'decayTime': (300 + d('rvSize') * 5700).round().clamp(100, 20000),
      'decayHFRatio': (1500 - d('rvDamping') * 1300).round().clamp(100, 2000),
      'reflectionsDelay': d('rvPreDelay').round().clamp(0, 300),
      'reverbDelay': (d('rvPreDelay') / 2 + 10).round().clamp(0, 100),
      'diffusion': (d('rvWidth') * 1000).round().clamp(0, 1000),
      'density': (500 + d('rvSize') * 500).round().clamp(0, 1000),
    };
  }
}

/// Sends the Audio Lab to this device's sound processor for every player.
///
/// 1.4.5: on Android each song can play on a new player session (a deck that
/// is stopped and loaded again gets a fresh one), so the engine follows each
/// deck's session: the new one gets the effects at once and the old one's are
/// released. Before, old sessions were never released, so after a while the
/// phone refused to make effects for new ones and later songs played dry.
class AudioLabEngine {
  final AudioLab lab;
  final SoundBackend backend;
  final Set<int> _sessions = {};
  final Map<int, int?> _deckSession = {};
  Timer? _debounce;
  AudioLabEngine(this.lab, {SoundBackend? backend}) : backend = backend ?? SoundBackend.forPlatform() {
    lab.addListener(_changed);
  }

  /// What this device can do (filled on start).
  SoundCaps get caps => backend.caps;

  /// The device's sound processor, for screens that only read caps.
  static SoundCaps? current;

  Future<void> start() async {
    await backend.start();
    current = caps;
    await push();
  }

  /// Follow each player's session ([decks] = each deck's session stream).
  List<StreamSubscription<int?>> watch(List<Stream<int?>> decks) => [
    for (var i = 0; i < decks.length; i++) decks[i].listen((s) => unawaited(deckSession(i, s))),
  ];

  /// Deck [deck] now plays on [session] (Android audio session id).
  Future<void> deckSession(int deck, int? session) async {
    if (session == null || session <= 0) return;
    final old = _deckSession[deck];
    _deckSession[deck] = session;
    if (old == session) return;
    await attach(session);
    if (old != null && !_deckSession.values.contains(old)) await _detach(old);
  }

  Future<void> attach(int? session) async {
    if (session == null || session <= 0 || !_sessions.add(session)) return;
    await backend.attach(session);
    await push();
  }

  Future<void> _detach(int session) async {
    if (!_sessions.remove(session)) return;
    await backend.detach(session);
  }

  /// Sessions with effects right now (tests).
  Set<int> get sessions => {..._sessions};

  void _changed() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 30), push);
  }

  Future<void> push() => backend.apply(lab, lab.nativeConfig());
}
