import 'dart:math' as math;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

/// Byte 4.0 ka central motion system (Apurba Laskar): poori UI ki
/// animation yahi se chalti hai — spring physics har jagah, alpha+scale
/// content change, halka overshoot jahan haath lagta hai (press, tab).
///
/// Sirf transform/opacity animate hota hai, blur kabhi nahi badhta, taaki
/// web lite rahe aur 60fps bane. Reduce animation (Settings) app level par
/// [MediaQueryData.disableAnimations] mein fold hoti hai (app.dart), isliye
/// [ByteMotion.reduced] ek hi jagah se sab ko instant kar deta hai.

/// Spring jo settle hote hi exact target deta hai (tolerance ke andar
/// 1.0006 jaisi value par nahi rukta).
class _SnapSpring extends SpringSimulation {
  final double _target;
  _SnapSpring(super.spring, super.start, super.end, super.velocity)
    : _target = end,
      super(tolerance: const Tolerance(distance: 0.001, velocity: 0.01));

  @override
  double x(double time) => isDone(time) ? _target : super.x(time);
}

class ByteMotion {
  ByteMotion._();

  // ── Spring curves ──────────────────────────────────────────────────────
  /// Bina overshoot ke naram settle: pages, sheets, badi surfaces.
  static const gentle = SpringCurve(zeta: 0.92, omega: 5.0); // 4.0.3 Auris feel: dheere, bhaari settle

  /// Tez settle, ~2% overshoot: tab pill, player khulna, segmented.
  static const snappy = SpringCurve(zeta: 0.78, omega: 5.9); // 4.0.3

  /// ~12% overshoot wala spring: press-release, icon pop, dialog.
  static const bouncy = SpringCurve(zeta: 0.55, omega: 7.0); // 4.0.3

  /// Opacity ke liye (overshoot opacity ko 1 se upar le jata, isliye fade
  /// hamesha is clamped-feel curve se).
  static const fade = Curves.easeOutCubic;
  static const fadeIn = Curves.easeInCubic;

  // ── Durations ──────────────────────────────────────────────────────────
  static const press = Duration(milliseconds: 160);
  static const content = Duration(milliseconds: 300);
  static const tab = Duration(milliseconds: 340);
  static const page = Duration(milliseconds: 380);
  static const pageReverse = Duration(milliseconds: 300);
  static const player = Duration(milliseconds: 440);
  static const playerReverse = Duration(milliseconds: 330);
  static const sheet = Duration(milliseconds: 420);
  static const sheetReverse = Duration(milliseconds: 310);
  static const dialog = Duration(milliseconds: 330);
  static const art = Duration(milliseconds: 460);

  /// Song rows ka stagger: sirf pehle [staggerCap] rows, har row
  /// [staggerStep] peeche — scroll mein aane wale rows instant (jank nahi).
  static const staggerStep = Duration(milliseconds: 30);
  static const staggerRow = Duration(milliseconds: 340);
  static const staggerCap = 8; // 4.0.3 cap 8

  /// Reduce animation ON hai kya (setting ya system dono).
  static bool reduced(BuildContext context) => MediaQuery.maybeOf(context)?.disableAnimations ?? false;

  /// [d], ya reduce ON ho toh zero (instant).
  static Duration dur(BuildContext context, Duration d) => reduced(context) ? Duration.zero : d;

  // ── Asli spring physics (4.0.1) ────────────────────────────────────────
  // Curve-based implicit animation har retarget par velocity zero kar deta
  // hai — tez tab tap / press-release / bar fold mein wahi ruk-ruk ke feel
  // aata tha jo Auris mein nahi hai. Physics spring controller ki current
  // velocity lekar aage badhta hai, isliye beech mein direction badle toh
  // bhi motion continuous rehta hai (interruptible, kabhi snap nahi).
  /// Badi surfaces: bina overshoot naram settle.
  static const springGentle = SpringDescription(mass: 1, stiffness: 170, damping: 24);

  /// Tab pill, bar fold, segmented: tez, halka sa overshoot.
  static const springSnappy = SpringDescription(mass: 1, stiffness: 280, damping: 26);

  /// Press-release, dialog pop: saaf overshoot wala spring.
  static const springBouncy = SpringDescription(mass: 1, stiffness: 340, damping: 21);

  /// [c] ko [target] tak spring se le jao, current velocity ke saath.
  /// Controller unbounded hona chahiye (overshoot bounds par na ruke).
  /// Reduce ON ho toh turant target par.
  static TickerFuture springTo(AnimationController c, double target, {SpringDescription spring = springSnappy, bool reduce = false}) {
    if (reduce) {
      c.stop();
      c.value = target;
      return TickerFuture.complete();
    }
    // Tolerance ke andar rukna exact target nahi hota (bar 1.0006 par atka
    // reh gaya tha): simulation done hote hi exact target, taaki rect
    // lerp/opacity hamesha saaf 0/1 par khatm ho.
    return c.animateWith(_SnapSpring(spring, c.value, target, c.velocity));
  }

  /// Bottom sheet ka spring slide-up style; reduce par no-animation.
  static AnimationStyle sheetStyle(BuildContext context, {bool? reduce}) => (reduce ?? reduced(context))
      ? AnimationStyle.noAnimation
      : const AnimationStyle(curve: gentle, duration: sheet, reverseCurve: fadeIn, reverseDuration: sheetReverse);

  /// Page/tab transition: fade + halka scale (0.98→1) + side slide,
  /// gentle spring se. Neeche wala page halka peeche hatta hai
  /// (scale 1→0.98, fade) taaki depth feel ho. Reverse apne aap ulta.
  static Widget pageTransition(Animation<double> animation, Animation<double> secondary, Widget child) {
    return AnimatedBuilder(
      animation: Listenable.merge([animation, secondary]),
      child: RepaintBoundary(child: child),
      builder: (context, child) {
        final t = animation.value.clamp(0.0, 1.0);
        final s = secondary.value.clamp(0.0, 1.0);
        final spring = gentle.transform(t);
        final back = fade.transform(s);
        return FadeTransition(
          opacity: AlwaysStoppedAnimation((fade.transform(t) * (1 - 0.35 * back)).clamp(0.0, 1.0)),
          child: ScaleTransition(
            // 4.0.3: slide 0.045->0.09, scale 0.965 se — page asal mein
            // aata hua lage, sirf fade nahi (transform/opacity hi).
            scale: AlwaysStoppedAnimation((0.965 + 0.035 * spring) * (1 - 0.035 * back)),
            child: SlideTransition(position: AlwaysStoppedAnimation(Offset(0.09 * (1 - spring) - 0.045 * back, 0)), child: child),
          ),
        );
      },
    );
  }

  /// Mini-player se full player: neeche se spring slide-up + scale
  /// (0.92→1) + fade — artwork ka Hero iske saath udta hai, isliye
  /// shared-element jaisa feel. Band hona iska exact reverse hai.
  static Widget playerTransition(Animation<double> animation, Widget child) {
    return AnimatedBuilder(
      animation: animation,
      child: RepaintBoundary(child: child),
      builder: (context, child) {
        final t = animation.value.clamp(0.0, 1.0);
        final spring = snappy.transform(t);
        return FadeTransition(
          opacity: AlwaysStoppedAnimation(fade.transform(t).clamp(0.0, 1.0)),
          child: ScaleTransition(
            // 4.0.3: slide 0.20, scale 0.94 se — mini se full player
            // bada hokar khule (Auris jaisa), transform/opacity hi.
            scale: AlwaysStoppedAnimation(0.94 + 0.06 * spring),
            alignment: Alignment.bottomCenter,
            child: SlideTransition(position: AlwaysStoppedAnimation(Offset(0, 0.20 * (1 - spring))), child: child),
          ),
        );
      },
    );
  }

  /// Hero artwork ki flight: seedhi line ki jagah halki arc, taaki cover
  /// mini-player se bade player tak udta hua lage, kheenchta hua nahi.
  static RectTween heroRect(Rect? begin, Rect? end) => MaterialRectCenterArcTween(begin: begin, end: end);

  /// AnimatedSwitcher ke liye alpha+scale content change (0.98→1).
  static Widget contentSwitch(Widget child, Animation<double> animation) {
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final t = animation.value.clamp(0.0, 1.0);
        // 4.0.3: scale 0.96 + slide 6px — content badalna dikhai de.
        return Opacity(
          opacity: fade.transform(t).clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, 6 * (1 - gentle.transform(t))),
            child: Transform.scale(scale: 0.96 + 0.04 * gentle.transform(t), child: child),
          ),
        );
      },
    );
  }

  /// Title/artist song change: slide + fade (4.0.3).
  static Widget titleSwitch(Widget child, Animation<double> animation) {
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final t = animation.value.clamp(0.0, 1.0);
        return Opacity(
          opacity: fade.transform(t).clamp(0.0, 1.0),
          child: Transform.translate(offset: Offset(14 * (1 - gentle.transform(t)), 0), child: child),
        );
      },
    );
  }

  /// Player artwork song change: crossfade + halka zoom settle (1.04→1).
  /// RepaintBoundary taaki badi cover ki repaint baaki player ko na chhue.
  static Widget artSwitch(Widget child, Animation<double> animation) {
    return AnimatedBuilder(
      animation: animation,
      child: RepaintBoundary(child: child),
      builder: (context, child) {
        final t = animation.value.clamp(0.0, 1.0);
        return Opacity(
          opacity: fade.transform(t).clamp(0.0, 1.0),
          child: Transform.scale(scale: 1.04 - 0.04 * gentle.transform(t), child: child),
        );
      },
    );
  }
}

/// Asli damped-spring step response ko Curve banaya gaya hai:
/// 1 − e^(−ζωt)·(cos ωd·t + ζ/√(1−ζ²)·sin ωd·t), jahan ωd = ω√(1−ζ²).
/// ζ (zeta) chhota = zyada bounce, ω (omega) bada = tez settle.
class SpringCurve extends Curve {
  final double zeta;
  final double omega;
  const SpringCurve({required this.zeta, required this.omega});

  @override
  double transformInternal(double t) {
    if (t <= 0) return 0;
    if (t >= 1) return 1;
    final wd = omega * math.sqrt(1 - zeta * zeta);
    final decay = math.exp(-zeta * omega * t);
    return 1 - decay * (math.cos(wd * t) + (zeta / math.sqrt(1 - zeta * zeta)) * math.sin(wd * t));
  }
}

/// Har page ke liye wahi spring transition (theme mein lagta hai).
class BytePageTransitionsBuilder extends PageTransitionsBuilder {
  const BytePageTransitionsBuilder();
  @override
  Widget buildTransitions<T>(
    Route<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (ByteMotion.reduced(context)) return child;
    return ByteMotion.pageTransition(animation, secondaryAnimation, child);
  }

  @override
  Duration get transitionDuration => ByteMotion.page;

  @override
  Duration get reverseTransitionDuration => ByteMotion.pageReverse;
}

/// Tab badalne par content ka fade + scale (0.98→1) + disha wala slide.
/// IndexedStack ke andar har tab apna controller rakhta hai; sirf naya
/// active tab animate hota hai, baaki chhupe rehte hain.
class TabTransition extends StatefulWidget {
  final bool active;

  /// Slide ki disha: +1 aage wale tab se, −1 peeche wale se.
  final double direction;
  final Widget child;
  const TabTransition({super.key, required this.active, this.direction = 1, required this.child});
  @override
  State<TabTransition> createState() => _TabTransitionState();
}

class _TabTransitionState extends State<TabTransition> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(vsync: this, value: 0);

  @override
  void initState() {
    super.initState();
    // Lazy tab pehli baar active hi banta hai — wahi se spring in,
    // warna pehli visit par pop aata tha jabki purana fade out hota.
    if (widget.active) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.active) {
          ByteMotion.springTo(_c, 1, spring: ByteMotion.springGentle, reduce: ByteMotion.reduced(context));
        }
      });
    }
  }

  @override
  void didUpdateWidget(covariant TabTransition old) {
    super.didUpdateWidget(old);
    if (widget.active != old.active) {
      // 4.0.3 tab crossfade: aane wala fade/scale/slide in, jaane
      // wala bhi fade/scale/slide out (Stack mein dono dikhte hain
      // jab tak settle na ho). Velocity bani rehti hai.
      ByteMotion.springTo(_c, widget.active ? 1 : 0, spring: ByteMotion.springGentle, reduce: ByteMotion.reduced(context));
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) {
        final t = _c.value.clamp(0.0, 1.0);
        if (!widget.active && t <= 0.001 && !_c.isAnimating) {
          // Settle ho gaya: tree mein rakho (state/keep-alive) par
          // paint/hit-test band.
          return Offstage(offstage: true, child: child);
        }
        if (widget.active && t >= 1 && !_c.isAnimating) return child!;
        final dir = widget.active ? widget.direction : -widget.direction;
        return IgnorePointer(
          ignoring: !widget.active,
          child: Opacity(
            opacity: ByteMotion.fade.transform(t).clamp(0.0, 1.0),
            child: Transform.scale(
              scale: 0.965 + 0.035 * t,
              child: FractionalTranslation(translation: Offset(0.045 * dir * (1 - t), 0), child: child),
            ),
          ),
        );
      },
    );
  }
}

/// Song list row ka pehli-baar entrance: fade + slide-up, index ke hisaab
/// se stagger. [ByteMotion.staggerCap] ke baad ke rows (scroll mein aane
/// wale) aur reduce-ON par bilkul instant — koi layer, koi jank nahi.
/// Settle hote hi animation layer hat jata hai.
class StaggerEntrance extends StatefulWidget {
  final int index;
  final Widget child;
  const StaggerEntrance({super.key, required this.index, required this.child});
  @override
  State<StaggerEntrance> createState() => _StaggerEntranceState();
}

class _StaggerEntranceState extends State<StaggerEntrance> with SingleTickerProviderStateMixin {
  AnimationController? _c;
  Timer? _delay;
  bool _done = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c != null || _done) return;
    if (widget.index >= ByteMotion.staggerCap || ByteMotion.reduced(context)) {
      _done = true;
      return;
    }
    final c = AnimationController.unbounded(vsync: this, value: 0);
    _c = c;
    c.addStatusListener((st) {
      if (st == AnimationStatus.completed && mounted) {
        setState(() {
          _done = true;
          _c?.dispose();
          _c = null;
        });
      }
    });
    // Index ke hisaab se chhota delay, phir asli spring (curve nahi):
    // har row apni velocity se settle hota hai, kata-kata nahi lagta.
    _delay = Timer(ByteMotion.staggerStep * widget.index, () {
      if (mounted && _c == c) ByteMotion.springTo(c, 1, spring: ByteMotion.springGentle);
    });
  }

  @override
  void dispose() {
    _delay?.cancel();
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    if (_done || c == null) return widget.child;
    return AnimatedBuilder(
      animation: c,
      child: RepaintBoundary(child: widget.child),
      builder: (context, child) {
        final t = c.value;
        return Opacity(
          opacity: ByteMotion.fade.transform(t.clamp(0.0, 1.0)).clamp(0.0, 1.0),
          child: Transform.translate(offset: Offset(0, 14 * (1 - t)), child: child),
        );
      },
    );
  }
}

/// Dialog ka spring entrance: fade + scale (0.94→1, halka overshoot) +
/// chhota slide-up. Dialog route ke apne fade ke upar ye naram pop deta
/// hai; reduce ON par instant.
class DialogEntrance extends StatefulWidget {
  final Widget child;
  const DialogEntrance({super.key, required this.child});
  @override
  State<DialogEntrance> createState() => _DialogEntranceState();
}

class _DialogEntranceState extends State<DialogEntrance> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(vsync: this, value: 0);
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (ByteMotion.reduced(context)) {
      _c.value = 1;
    } else {
      ByteMotion.springTo(_c, 1, spring: ByteMotion.springBouncy);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (ByteMotion.reduced(context)) return widget.child;
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) {
        final t = _c.value;
        return Opacity(
          opacity: t.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, 12 * (1 - t)),
            child: Transform.scale(scale: 0.94 + 0.06 * t, child: child),
          ),
        );
      },
    );
  }
}

/// Har dialog yahi se khule: spring pop ([DialogEntrance]) pakka mile,
/// reduce animation par instant. Direct showDialog kahin aur nahi —
/// pehle 12 jagah seedha showDialog tha, pop glass ke andar chhupa tha.
Future<T?> showByteDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  bool useRootNavigator = true,
}) => showDialog<T>(
  context: context,
  barrierDismissible: barrierDismissible,
  useRootNavigator: useRootNavigator,
  builder: (ctx) => DialogEntrance(child: builder(ctx)),
);

/// [pressed] ke hisaab se physics spring scale: dabane par [scale] tak,
/// chhodne par halke overshoot ke saath 1 par wapas. Beech mein dobara
/// dabao toh velocity wahi se aage badhti hai — implicit AnimatedScale
/// har baar zero velocity se shuru karke rukta hua lagta tha.
class SpringScale extends StatefulWidget {
  final bool pressed;
  final double scale;
  final Widget child;
  const SpringScale({super.key, required this.pressed, this.scale = 0.97, required this.child});
  @override
  State<SpringScale> createState() => _SpringScaleState();
}

class _SpringScaleState extends State<SpringScale> with SingleTickerProviderStateMixin {
  // 0 = chhoda hua (scale 1), 1 = pura daba hua (scale widget.scale);
  // spring overshoot par 0 se neeche jaakar halka pop deta hai.
  late final AnimationController _c = AnimationController.unbounded(vsync: this, value: widget.pressed ? 1 : 0);

  @override
  void didUpdateWidget(covariant SpringScale old) {
    super.didUpdateWidget(old);
    if (widget.pressed != old.pressed) {
      ByteMotion.springTo(_c, widget.pressed ? 1 : 0, spring: ByteMotion.springBouncy, reduce: ByteMotion.reduced(context));
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (ByteMotion.reduced(context)) return widget.child;
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) => Transform.scale(scale: 1 - (1 - widget.scale) * _c.value, child: child),
    );
  }
}

/// Card/button par ungli padte hi halka scale-down, chhodte hi spring
/// wapas — tap ko khata nahi (Listener hai, gesture nahi), isliye
/// InkWell ke upar bhi lag sakta hai.
class PressScale extends StatefulWidget {
  final Widget child;
  final double scale;
  const PressScale({super.key, required this.child, this.scale = 0.97});
  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _down = false;
  Offset? _downAt;
  void _set(bool v) {
    if (v != _down && mounted) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (e) {
        _downAt = e.position;
        _set(true);
      },
      // 4.0.3: ungli 18px se zyada khisak jaye (scroll shuru) toh
      // press cancel — card daba hua atka na rahe.
      onPointerMove: (e) {
        final at = _downAt;
        if (at != null && (e.position - at).distance > 18) _set(false);
      },
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: SpringScale(pressed: _down, scale: widget.scale, child: widget.child),
    );
  }
}

/// Fade in/out jo 0 par child ko tree se hi hata deta hai. Glass bar
/// AnimatedOpacity(0) mein bhi backdrop blur tree mein rakhta tha —
/// dikhai na dene wala blur bhi har scroll frame ka kharcha tha.
/// Reduce par instant (child turant aaye/jaye).
class FadeInOut extends StatelessWidget {
  final bool visible;
  final Widget child;
  final Duration? duration;
  const FadeInOut({super.key, required this.visible, required this.child, this.duration});
  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(end: visible ? 1.0 : 0.0),
      duration: duration ?? ByteMotion.dur(context, ByteMotion.content),
      curve: ByteMotion.fade,
      builder: (context, t, child) => t <= 0.001 ? const SizedBox.shrink() : Opacity(opacity: t.clamp(0.0, 1.0), child: child),
      child: child,
    );
  }
}

/// Seek bar ki displayed position ko har frame naram rakhta hai (4.0.1).
/// Player clock pehle se interpolate karta hai, lekin drag chhodne par
/// asal position kuch sau ms peeche hoti hai — bar wapas kudta tha.
/// Ye smoother displayed ko target ki taraf critically-damped tareeke se
/// kheenchta hai; bada farak (naya gaana / bada seek) turant snap hota hai.
class SeekSmoother {
  double _shown = 0;
  bool _has = false;

  double get shown => _shown;

  /// [targetMs] asal clock position, [dtMs] pichhle frame se samay.
  /// [playing] ho toh target khud aage badhta hai, isliye peeche rehna
  /// matlab lag — approach tez rakho; ruka ho toh naram settle.
  double step({required double targetMs, required double dtMs, required bool playing}) {
    if (!_has || (targetMs - _shown).abs() > 1500) {
      _shown = targetMs;
      _has = true;
      return _shown;
    }
    // Exponential approach: frame-rate se independent (dt par nirbhar).
    final rate = playing ? 18.0 : 10.0; // per second
    final k = 1 - math.exp(-rate * (dtMs / 1000));
    _shown += (targetMs - _shown) * k;
    if ((targetMs - _shown).abs() < 1) _shown = targetMs;
    return _shown;
  }

  /// Drag ke dauraan displayed = ungli ki jagah, bina lag ke.
  void dragTo(double ms) {
    _shown = ms;
    _has = true;
  }

  void reset() => _has = false;
}
