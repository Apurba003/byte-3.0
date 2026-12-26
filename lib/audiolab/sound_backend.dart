import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'audio_lab.dart';
import 'web_eq_bridge.dart';

// Byte © 2026 Apurba Laskar.
//
// 1.4.5: where the Audio Lab's sound is made. One backend per platform takes
// the same settings (AudioLab.nativeConfig) and applies them to whatever
// player plays right now:
//   Android         the phone's band processor + room reverb on every player
//                   session (a new session per song/deck is followed), Byte's
//                   own balance / mono / crossfeed stage in the player
//   iPhone          Byte's own audio tap: the equalizer (10 points of the
//                   Audio Lab curve), balance and mono
//   Windows, Linux  the computer player's audio filters (desktop branch:
//                   lib/audiolab/mpv_filters.dart builds them)
//   Web             Byte's own WebAudio biquad graph (3.0): the
//                   equalizer curve as 10 shelf/peak bands + preamp
//   Mac             speed only (the player there has no sound hook)
// What a platform can't do is greyed out on the Audio Lab with a short note.

/// Which Audio Lab controls this device's player really applies.
@immutable
class SoundCaps {
  final bool eq, preamp, reverb, loudness, crossfeed, mono, balance, pitch, keepPitch, surround, spatial;

  /// "on this phone", "in the browser", … (for "Not available …").
  final String place;
  const SoundCaps({
    this.eq = false,
    this.preamp = false,
    this.reverb = false,
    this.loudness = false,
    this.crossfeed = false,
    this.mono = false,
    this.balance = false,
    this.pitch = false,
    this.keepPitch = false,
    this.surround = false,
    this.spatial = false,
    this.place = 'on this device',
  });

  static const android = SoundCaps(
    eq: true,
    preamp: true,
    reverb: true,
    loudness: true,
    crossfeed: true,
    mono: true,
    balance: true,
    pitch: true,
    keepPitch: true,
    surround: true,
    spatial: true,
    place: 'on this phone',
  );
  // 4.0: iPhone tap par loudness bhi asal hai (boost + proportional
  // bass + -3 dB envelope limiter, ios/Runner/ByteEQ.m) — pehle
  // loudness iPhone par dummy/grey tha, gaana dheema lagta tha.
  static const ios = SoundCaps(eq: true, loudness: true, mono: true, balance: true, place: 'on iPhone');
  static const web = SoundCaps(eq: true, preamp: true, loudness: true, crossfeed: true, spatial: true, place: 'in the browser');
  static const mac = SoundCaps(place: 'on this Mac');

  /// Windows / Linux with the desktop player's audio filters.
  static const desktop = SoundCaps(
    eq: true,
    preamp: true,
    reverb: true,
    loudness: true,
    crossfeed: true,
    mono: true,
    balance: true,
    pitch: true,
    keepPitch: true,
    spatial: true,
    place: 'on this computer',
  );

  /// A computer whose player has no sound hook.
  static const desktopPlain = SoundCaps(place: 'on this computer');

  SoundCaps copyWith({
    bool? eq,
    bool? preamp,
    bool? reverb,
    bool? loudness,
    bool? crossfeed,
    bool? mono,
    bool? balance,
    bool? pitch,
    bool? keepPitch,
    bool? surround,
    bool? spatial,
  }) => SoundCaps(
    eq: eq ?? this.eq,
    preamp: preamp ?? this.preamp,
    reverb: reverb ?? this.reverb,
    loudness: loudness ?? this.loudness,
    crossfeed: crossfeed ?? this.crossfeed,
    mono: mono ?? this.mono,
    balance: balance ?? this.balance,
    pitch: pitch ?? this.pitch,
    keepPitch: keepPitch ?? this.keepPitch,
    surround: surround ?? this.surround,
    spatial: spatial ?? this.spatial,
    place: place,
  );

  /// "Not available on this computer".
  String get note => 'Not available $place';

  /// The effects switched on in a party [sound] (AudioLab.partySound) that
  /// this device can't play, in plain words ("reverb", "pitch").
  List<String> skippedIn(Map sound) {
    bool on(String k) => sound[k] == true;
    final semis = (sound['semis'] as num?)?.toDouble() ?? 0;
    final bal = (sound['bal'] as num?)?.toDouble() ?? 0;
    return [
      if ((on('eqOn') ||
              sound['autoEq'] != null ||
              ((sound['tilt'] as num?)?.toDouble() ?? 0).abs() > 0.01 ||
              ((sound['bassShelf'] as num?)?.toDouble() ?? 0).abs() > 0.01 ||
              ((sound['trebleShelf'] as num?)?.toDouble() ?? 0).abs() > 0.01) &&
          !eq)
        'equalizer/headphone correction',
      if (on('rvOn') && !reverb) 'reverb',
      if (on('ldOn') && !loudness) 'loudness',
      if (on('xfOn') && !crossfeed) 'crossfeed',
      if (sound['spMode'] is num && (sound['spMode'] as num).toInt() != 0 && !spatial) 'spatial audio',
      if (on('mono') && !mono) 'mono',
      if (bal.abs() > 0.009 && !balance) 'balance',
      if (semis != 0 && !pitch) 'pitch',
    ];
  }

  @override
  bool operator ==(Object other) =>
      other is SoundCaps &&
      other.eq == eq &&
      other.preamp == preamp &&
      other.reverb == reverb &&
      other.loudness == loudness &&
      other.crossfeed == crossfeed &&
      other.mono == mono &&
      other.balance == balance &&
      other.pitch == pitch &&
      other.keepPitch == keepPitch &&
      other.surround == surround &&
      other.spatial == spatial &&
      other.place == place;
  @override
  int get hashCode => Object.hash(eq, preamp, reverb, loudness, crossfeed, mono, balance, pitch, keepPitch, surround, spatial, place);
}

/// One platform's sound processor.
abstract class SoundBackend {
  const SoundBackend();
  SoundCaps get caps;

  /// Read what the device can do (may change [caps]).
  Future<void> start() async {}

  /// A player (Android audio session) started / is gone.
  Future<void> attach(int session) async {}
  Future<void> detach(int session) async {}

  /// Apply [config] (AudioLab.nativeConfig) to every player.
  Future<void> apply(AudioLab lab, Map<String, Object?> config);

  /// Set by a platform build (the desktop branch) or a test: replaces the
  /// built-in choice below.
  static SoundBackend Function()? override;

  static SoundBackend forPlatform() {
    final o = override;
    if (o != null) return o();
    if (kIsWeb) return WebSoundBackend();
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => AndroidSoundBackend(),
      TargetPlatform.iOS => IosSoundBackend(),
      TargetPlatform.macOS => const PlainSoundBackend(SoundCaps.mac),
      _ => const PlainSoundBackend(SoundCaps.desktopPlain),
    };
  }
}

/// A player with no sound hook: only speed (the player's own).
class PlainSoundBackend extends SoundBackend {
  @override
  final SoundCaps caps;
  const PlainSoundBackend(this.caps);
  @override
  Future<void> apply(AudioLab lab, Map<String, Object?> config) async {}
}

/// Android: android/app/src/main/kotlin/.../ByteAudioLab.kt.
class AndroidSoundBackend extends SoundBackend {
  static const _ch = MethodChannel('byte/audiolab');
  @override
  SoundCaps caps = SoundCaps.android;

  @override
  Future<void> start() async {
    try {
      final c = await _ch.invokeMethod<Map>('caps');
      if (c != null) {
        final band = c['bandProcessor'] != false;
        final stage = c['channelStage'] != false;
        caps = SoundCaps.android.copyWith(
          eq: band,
          preamp: band,
          loudness: band,
          reverb: c['reverb'] != false,
          mono: stage,
          balance: stage,
          crossfeed: stage,
          spatial: stage,
        );
      }
    } catch (_) {}
  }

  @override
  Future<void> attach(int session) async {
    try {
      await _ch.invokeMethod('attach', {'session': session});
    } catch (_) {}
  }

  @override
  Future<void> detach(int session) async {
    try {
      await _ch.invokeMethod('detach', {'session': session});
    } catch (_) {}
  }

  @override
  Future<void> apply(AudioLab lab, Map<String, Object?> config) async {
    try {
      await _ch.invokeMethod('config', {...config, 'reverb': AudioLab.reverbNative(config)});
    } catch (_) {}
  }
}

/// iPhone: ios/Runner/ByteEQ.m (the tap every song gets). The Audio Lab
/// curve is sent as 10 points; while it's on, the classic equalizer (which
/// shares the tap) is off — the Audio Lab switches it off.
class IosSoundBackend extends SoundBackend {
  static const _ch = MethodChannel('byte/eq');
  static const bands = [32.0, 64.0, 125.0, 250.0, 500.0, 1000.0, 2000.0, 4000.0, 8000.0, 16000.0];
  @override
  SoundCaps get caps => SoundCaps.ios;

  /// True while the Audio Lab equalizer owns the tap (the classic one then
  /// leaves it alone, see ByteEqualizer.apply).
  static bool labOwnsEq = false;

  /// The classic equalizer puts its own setting back (main.dart wires it).
  static VoidCallback? restoreClassic;

  /// What was last sent (tests).
  Map<String, Object?>? lastEq, lastChannels;

  /// Sirf loudness-bass shelf ke band gains — classic EQ tap chalaye
  /// tab bhi bass uske gains ke upar judta hai (ByteEqualizer merge
  /// karta hai), warna classic EQ on karte hi bass gayab ho jata.
  static List<double> loudBassGains = List<double>.filled(bands.length, 0);

  /// Tap par jaane wala boost (limiter guard ke saath max-safe cap).
  static double boostFor(AudioLab lab) => lab.loudOn ? lab.loudBoost.clamp(0.0, AudioLab.guardedBoostCapDb).toDouble() : 0;

  static List<double> gainsFor(AudioLab lab) => [
    for (final f in bands)
      AudioLab.taperedGain(
        ((lab.eqOn ? EqMath.curveDb(lab.nodes, f) : 0) +
                EqMath.curveDb(lab.correctionNodes, f) +
                (lab.loudBassDb > 0 ? EqMath.nodeDb(lab.loudBassNode, f) : 0))
            .clamp(-AudioLab.cascadeBandCapDb, AudioLab.cascadeBandCapDb) // 4.0.3 band cap +-9
            .toDouble(),
        f,
      ),
  ];

  /// Lab ka aakhri bheja preamp (classic EQ tap chalaye tab uske
  /// upar sirf classic ka extra boost kate, lab loudness na kate).
  static double labPreampDb = 0;

  @override
  Future<void> apply(AudioLab lab, Map<String, Object?> config) async {
    // AutoEQ/tilt bhi isi tap se jaate hain (EQ off ho tab bhi).
    // 4.0 loudness bhi: default-on boost+bass tap par, -3 dB limiter
    // guard ke saath (native envelope limiter).
    loudBassGains = [
      for (final f in bands) lab.loudBassDb > 0 ? AudioLab.taperedGain(EqMath.nodeDb(lab.loudBassNode, f), f) : 0.0,
    ];
    final on = lab.eqOn || lab.correctionOn || lab.loudOn || lab.manualPreampOn; // 5.0 sound-level akele bhi tap par
    if (!on) labPreampDb = 0;
    final was = labOwnsEq;
    labOwnsEq = on;
    if (on) {
      // preampDb explicit: tap ka purana auto-preamp (-maxGain) bass
      // shelf ko hi kaat deta tha.
      // 4.0.2 (noise): pehle guard boost ke bina gina jata tha aur
      // boostDb uske upar alag judta tha — manual preamp/EQ stacking
      // par net peak ceiling se boost jitna upar ja sakta tha
      // (double-count). Ab guard total (boost samet) hai, preamp
      // usi mein se boost ghata kar bheja jata hai.
      labPreampDb = lab.guardedInputGainDb(boostDb: boostFor(lab), cascadeMarginDb: AudioLab.cascadeMarginDb) - boostFor(lab); // 4.0.3 cascade margin -1.5
      lastEq = {
        'enabled': true,
        'freqs': bands,
        'gains': gainsFor(lab),
        'boostDb': boostFor(lab),
        'preampDb': labPreampDb,
      };
      try {
        await _ch.invokeMethod('set', lastEq);
      } catch (_) {}
    } else if (was) {
      lastEq = {'enabled': false, 'freqs': bands, 'gains': List<double>.filled(bands.length, 0), 'boostDb': 0.0};
      try {
        await _ch.invokeMethod('set', lastEq);
      } catch (_) {}
      restoreClassic?.call();
    }
    lastChannels = {'mono': lab.mono, 'balance': lab.balance};
    try {
      await _ch.invokeMethod('channels', lastChannels);
    } catch (_) {}
  }
}

/// Web (iPhone Safari included): Byte's own WebAudio biquad graph in
/// web/index.html (window.__byteEq). The Audio Lab curve is sent as 10
/// bands + preamp, exactly like the iPhone tap; while it's on, the
/// classic equalizer (which shares the graph) leaves it alone.
/// Loudness rides the same graph (boost as preamp, capped +8 dB, plus
/// the proportional bass shelf in the band gains; a limiter compressor
/// in the graph guards clipping) — but only when the user switched it
/// on himself: default-on loudness must not route the graph, or iPhone
/// lock-screen playback would leave the plain element path.
class WebSoundBackend extends SoundBackend {
  static const bands = IosSoundBackend.bands;
  @override
  SoundCaps get caps => SoundCaps.web;

  /// True while the Audio Lab equalizer/loudness owns the graph.
  static bool labOwnsEq = false;

  /// The classic equalizer puts its own setting back (main.dart wires it).
  static VoidCallback? restoreClassic;

  /// What was last sent (tests).
  Map<String, Object?>? lastEq;

  /// 4.0 Spatial Audio on web: asal WebAudio mid-side matrix + Haas
  /// delay + halka room (web/index.html). Default Wide graph route
  /// NAHI karta (iPhone lock-screen plain rahe, loudness wala rule) —
  /// sirf user ka khud chuna (explicit) mode graph par lagta hai.
  static SpatialParams? spatialFor(AudioLab lab) => lab.spatialExplicit && lab.spatialOn ? lab.spatialParams : null;

  /// Band gains: EQ curve (when on) + loudness bass shelf (when loudness
  /// is explicitly on), each clamped like the iPhone tap.
  static List<double> gainsFor(AudioLab lab) => [
    for (final f in bands)
      AudioLab.taperedGain(
        ((lab.eqOn ? EqMath.curveDb(lab.nodes, f) : 0) +
                EqMath.curveDb(lab.correctionNodes, f) +
                (lab.loudOnExplicit ? EqMath.nodeDb(lab.loudBassNode, f) : 0))
            .clamp(-AudioLab.cascadeBandCapDb, AudioLab.cascadeBandCapDb) // 4.0.3 band cap +-9
            .toDouble(),
        f,
      ),
  ];

  /// Graph kab route ho: EQ, explicit loudness/spatial, ya user ka khud
  /// chuna AutoEQ/tilt/crossfeed (yeh teeno explicit hi hote hain).
  /// Default Wide/loudness graph route NAHI karte (lock-screen plain).
  static bool ownsGraph(AudioLab lab) =>
      lab.eqOn || lab.loudOnExplicit || spatialFor(lab) != null || lab.correctionOn || lab.manualPreampOn || (lab.crossfeedOn && !lab.crossfeedSpeakers);

  @override
  Future<void> apply(AudioLab lab, Map<String, Object?> config) async {
    final loud = lab.loudOnExplicit;
    final sp = spatialFor(lab);
    final on = ownsGraph(lab);
    final was = labOwnsEq;
    labOwnsEq = on;
    // Spatial hamesha bhejo (off = neutral matrix), taaki classic EQ
    // graph chala raha ho tab bhi spatial bana rahe / saaf band ho.
    WebEqBridge.setSpatial(
      width: sp?.width ?? 1,
      haasMs: sp?.haasMs ?? 0,
      room: sp?.room ?? 0,
      compDb: sp?.compDb ?? 0,
      rotateHz: sp?.rotateHz ?? 0,
      rotateDepth: sp?.rotateDepth ?? 0,
    );
    WebEqBridge.setCrossfeed(
      amount: lab.crossfeedOn && !lab.crossfeedSpeakers ? lab.crossfeedAmount : 0,
      db: lab.crossfeedDb,
      hz: lab.crossfeedHz,
    );
    if (on) {
      final gains = gainsFor(lab);
      // 4.0: web boost cap +6 se max-safe +8 (Max mode web par bhi
      // poora), -3 dB limiter compressor guard waisa hi.
      final preamp = lab.guardedInputGainDb(
        boostDb: loud ? lab.loudBoost.clamp(0.0, AudioLab.guardedBoostCapDb).toDouble() : 0,
        includeBass: loud,
        cascadeMarginDb: AudioLab.cascadeMarginDb, // 4.0.3 -1.5 dB
      );
      lastEq = {'enabled': true, 'freqs': bands, 'gains': gains, 'preampDb': preamp, 'spWidth': sp?.width ?? 1};
      WebEqBridge.setEq(enabled: true, freqs: bands, gains: gains, preampDb: preamp);
    } else if (was) {
      lastEq = {'enabled': false, 'freqs': bands, 'gains': List<double>.filled(bands.length, 0), 'preampDb': 0.0};
      WebEqBridge.setEq(enabled: false, freqs: bands, gains: List<double>.filled(bands.length, 0));
      restoreClassic?.call();
    }
  }
}
