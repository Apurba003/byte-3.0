import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Byte 4.0 ka central motion system (Apurba Laskar): poori UI ki
/// animation yahi se chalti hai — spring physics har jagah, alpha+scale
/// content change, halka overshoot jahan haath lagta hai (press, tab).
///
/// Sirf transform/opacity animate hota hai, blur kabhi nahi badhta, taaki
/// web lite rahe aur 60fps bane. Reduce animation (Settings) app level par
/// [MediaQueryData.disableAnimations] mein fold hoti hai (app.dart), isliye
/// [ByteMotion.reduced] ek hi jagah se sab ko instant kar deta hai.
class ByteMotion {
  ByteMotion._();

  // ── Spring curves ──────────────────────────────────────────────────────
  /// Bina overshoot ke naram settle: pages, sheets, badi surfaces.
  static const gentle = SpringCurve(zeta: 0.92, omega: 9);

  /// Tez settle, ~2% overshoot: tab pill, player khulna, segmented.
  static const snappy = SpringCurve(zeta: 0.78, omega: 11);

  /// ~12% overshoot wala spring: press-release, icon pop, dialog.
  static const bouncy = SpringCurve(zeta: 0.55, omega: 10);

  /// Opacity ke liye (overshoot opacity ko 1 se upar le jata, isliye fade
  /// hamesha is clamped-feel curve se).
  static const fade = Curves.easeOutCubic;
  static const fadeIn = Curves.easeInCubic;

  // ── Durations ──────────────────────────────────────────────────────────
  static const press = Duration(milliseconds: 180);
  static const content = Duration(milliseconds: 340);
  static const tab = Duration(milliseconds: 380);
  static const page = Duration(milliseconds: 420);
  static const pageReverse = Duration(milliseconds: 320);
  static const player = Duration(milliseconds: 480);
  static const playerReverse = Duration(milliseconds: 360);
  static const sheet = Duration(milliseconds: 460);
  static const sheetReverse = Duration(milliseconds: 340);
  static const dialog = Duration(milliseconds: 360);
  static const art = Duration(milliseconds: 520);

  /// Song rows ka stagger: sirf pehle [staggerCap] rows, har row
  /// [staggerStep] peeche — scroll mein aane wale rows instant (jank nahi).
  static const staggerStep = Duration(milliseconds: 36);
  static const staggerRow = Duration(milliseconds: 380);
  static const staggerCap = 12;

  /// Reduce animation ON hai kya (setting ya system dono).
  static bool reduced(BuildContext context) => MediaQuery.maybeOf(context)?.disableAnimations ?? false;

  /// [d], ya reduce ON ho toh zero (instant).
  static Duration dur(BuildContext context, Duration d) => reduced(context) ? Duration.zero : d;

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
            scale: AlwaysStoppedAnimation((0.98 + 0.02 * spring) * (1 - 0.02 * back)),
            child: SlideTransition(position: AlwaysStoppedAnimation(Offset(0.045 * (1 - spring) - 0.03 * back, 0)), child: child),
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
            scale: AlwaysStoppedAnimation(0.92 + 0.08 * spring),
            alignment: Alignment.bottomCenter,
            child: SlideTransition(position: AlwaysStoppedAnimation(Offset(0, 0.14 * (1 - spring))), child: child),
          ),
        );
      },
    );
  }

  /// AnimatedSwitcher ke liye alpha+scale content change (0.98→1).
  static Widget contentSwitch(Widget child, Animation<double> animation) {
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final t = animation.value.clamp(0.0, 1.0);
        return Opacity(
          opacity: fade.transform(t).clamp(0.0, 1.0),
          child: Transform.scale(scale: 0.98 + 0.02 * gentle.transform(t), child: child),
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
  late final AnimationController _c = AnimationController(vsync: this, duration: ByteMotion.tab, value: 1);

  @override
  void didUpdateWidget(covariant TabTransition old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) {
      if (ByteMotion.reduced(context)) {
        _c.value = 1;
      } else {
        _c.forward(from: 0);
      }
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
        if (_c.value >= 1) return child!;
        final t = _c.value.clamp(0.0, 1.0);
        final spring = ByteMotion.gentle.transform(t);
        return Opacity(
          opacity: ByteMotion.fade.transform(t).clamp(0.0, 1.0),
          child: Transform.scale(
            scale: 0.98 + 0.02 * spring,
            child: FractionalTranslation(translation: Offset(0.035 * widget.direction * (1 - spring), 0), child: child),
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
  bool _done = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c != null || _done) return;
    if (widget.index >= ByteMotion.staggerCap || ByteMotion.reduced(context)) {
      _done = true;
      return;
    }
    final delay = ByteMotion.staggerStep * widget.index;
    _c = AnimationController(vsync: this, duration: ByteMotion.staggerRow + delay)
      ..addStatusListener((s) {
        if (s == AnimationStatus.completed && mounted) {
          setState(() {
            _done = true;
            _c?.dispose();
            _c = null;
          });
        }
      })
      ..forward();
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    if (_done || c == null) return widget.child;
    final delay = ByteMotion.staggerStep * widget.index;
    final total = ByteMotion.staggerRow + delay;
    final begin = delay.inMilliseconds / total.inMilliseconds;
    return AnimatedBuilder(
      animation: c,
      child: RepaintBoundary(child: widget.child),
      builder: (context, child) {
        final raw = ((c.value - begin) / (1 - begin)).clamp(0.0, 1.0);
        final spring = ByteMotion.gentle.transform(raw);
        return Opacity(
          opacity: ByteMotion.fade.transform(raw).clamp(0.0, 1.0),
          child: Transform.translate(offset: Offset(0, 14 * (1 - spring)), child: child),
        );
      },
    );
  }
}

/// Dialog ka spring entrance: fade + scale (0.94→1, halka overshoot) +
/// chhota slide-up. Dialog route ke apne fade ke upar ye naram pop deta
/// hai; reduce ON par instant.
class DialogEntrance extends StatelessWidget {
  final Widget child;
  const DialogEntrance({super.key, required this.child});
  @override
  Widget build(BuildContext context) {
    if (ByteMotion.reduced(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: ByteMotion.dialog,
      curve: ByteMotion.bouncy,
      child: child,
      builder: (context, t, child) => Opacity(
        opacity: t.clamp(0.0, 1.0),
        child: Transform.translate(
          offset: Offset(0, 12 * (1 - t)),
          child: Transform.scale(scale: 0.94 + 0.06 * t, child: child),
        ),
      ),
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
  @override
  Widget build(BuildContext context) {
    final reduce = ByteMotion.reduced(context);
    return Listener(
      onPointerDown: (_) => setState(() => _down = true),
      onPointerUp: (_) => setState(() => _down = false),
      onPointerCancel: (_) => setState(() => _down = false),
      child: AnimatedScale(
        scale: _down && !reduce ? widget.scale : 1,
        duration: reduce ? Duration.zero : ByteMotion.press,
        curve: ByteMotion.bouncy,
        child: widget.child,
      ),
    );
  }
}
