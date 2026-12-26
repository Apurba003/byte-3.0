import 'dart:io';
import 'dart:ui' as ui;

import 'package:byte/brand.dart';
import 'package:byte/ui/glass.dart';
import 'package:byte/ui/motion.dart';
import 'package:byte/ui/style.dart' show SegmentedPill;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// 4.0.1 DEV team 1 (animation, Apurba Laskar): Apu ke video par —
// animation Auris jaisa smooth nahi tha. Asli spring physics (velocity
// continuity), glass blur budget (hilti surface par live blur nahi),
// seek har frame interpolate, har cheez animated, reduce-motion respect.
void main() {
  test('version 4.0.2 hai, pubspec 4.0.2+402, credit Apurba Laskar', () {
    expect(Brand.version, '4.0.2');
    expect(Brand.owner, 'Apurba Laskar');
    expect(File('pubspec.yaml').readAsStringSync(), contains('version: 4.0.2+402'));
  });

  testWidgets('spring physics: overshoot, settle, velocity continuity, reduce instant', (t) async {
    final c = AnimationController.unbounded(vsync: const TestVSync(), value: 0);
    addTearDown(c.dispose);
    // Bouncy spring target se aage jaakar wapas aaye (asli spring feel).
    ByteMotion.springTo(c, 1, spring: ByteMotion.springBouncy);
    var peak = 0.0;
    for (var i = 0; i < 60; i++) {
      await t.pump(const Duration(milliseconds: 16));
      if (c.value > peak) peak = c.value;
    }
    expect(peak, greaterThan(1.02), reason: 'bouncy overshoot: $peak');
    expect(c.value, closeTo(1, 0.01), reason: 'settle ho jaye');
    expect(c.isAnimating, isFalse);

    // Gentle spring kabhi overshoot na kare.
    c.value = 0;
    ByteMotion.springTo(c, 1, spring: ByteMotion.springGentle);
    peak = 0;
    for (var i = 0; i < 60; i++) {
      await t.pump(const Duration(milliseconds: 16));
      if (c.value > peak) peak = c.value;
    }
    expect(peak, lessThanOrEqualTo(1.01), reason: 'gentle overshoot nahi: $peak');

    // Velocity continuity: beech flight mein target ulta karo toh
    // velocity ekdum zero na ho (curve animation yahi rukta tha).
    c.value = 0;
    ByteMotion.springTo(c, 1, spring: ByteMotion.springSnappy);
    await t.pump();
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 16));
    }
    final vBefore = c.velocity;
    expect(vBefore, greaterThan(1), reason: 'flight mein velocity hai');
    ByteMotion.springTo(c, 0, spring: ByteMotion.springSnappy);
    expect(c.velocity, closeTo(vBefore, 0.5), reason: 'retarget par velocity bani rahe');
    await t.pumpAndSettle();
    expect(c.value, closeTo(0, 0.01));

    // Reduce: turant target par, koi animation nahi.
    ByteMotion.springTo(c, 1, reduce: true);
    expect(c.value, 1);
    expect(c.isAnimating, isFalse);
  });

  test('seek smoother: drag-release snap-back nahi, bada jump snap, frame interpolation', () {
    final sm = SeekSmoother();
    // Drag chhoda 60s par, asal clock 59.7s par hai: displayed peeche
    // kudne ki jagah naram tareeke se clock ki taraf settle ho.
    sm.dragTo(60000);
    var shown = sm.step(targetMs: 59700, dtMs: 16, playing: true);
    expect(shown, lessThan(60000));
    expect(shown, greaterThan(59900), reason: 'ek frame mein snap-back nahi: $shown');
    for (var i = 0; i < 60; i++) {
      shown = sm.step(targetMs: 59700 + i * 16, dtMs: 16, playing: true);
    }
    expect((shown - (59700 + 59 * 16)).abs(), lessThan(60), reason: 'clock par settle: $shown');

    // Naya gaana / bada seek: turant snap.
    expect(sm.step(targetMs: 2000, dtMs: 16, playing: true), 2000);

    // Bajti position har frame aage badhe, 250ms ke steps nahi.
    final sm2 = SeekSmoother()..dragTo(10000);
    var prev = 10000.0;
    for (var i = 1; i <= 10; i++) {
      final v = sm2.step(targetMs: 10000 + i * 16, dtMs: 16, playing: true);
      expect(v, greaterThan(prev), reason: 'har frame aage: $v <= $prev');
      expect(v - prev, lessThan(40), reason: 'frame step chhota: ${v - prev}');
      prev = v;
    }
  });

  test('glass blur budget: sigma cap aur header sigma', () {
    expect(GlassBudget.cap(30), GlassBudget.maxSigma);
    expect(GlassBudget.cap(12), 12);
    expect(GlassBudget.cap(-5), 0);
    expect(GlassBudget.headerSigma, lessThan(GlassBudget.maxSigma));
  });

  testWidgets('hilti/lite glass par live blur nahi, static par cap ke andar', (t) async {
    Widget wrap(Widget child) => MaterialApp(home: Scaffold(body: child));
    double sigma() {
      final f = t.widget<BackdropFilter>(find.byType(BackdropFilter)).filter as ui.ImageFilter;
      return double.parse(RegExp(r'blur\(([\d.]+)').firstMatch(f.toString())!.group(1)!);
    }

    // Static glass: blur hai lekin budget cap se zyada nahi.
    await t.pumpWidget(wrap(LiquidGlass(radius: BorderRadius.circular(20), blur: 40, child: const SizedBox(width: 100, height: 60))));
    expect(find.byType(BackdropFilter), findsOneWidget);
    expect(sigma(), lessThanOrEqualTo(GlassBudget.maxSigma));

    // Hilti surface (bar fold / sheet slide): live blur bilkul band.
    await t.pumpWidget(wrap(LiquidGlass(radius: BorderRadius.circular(20), moving: true, child: const SizedBox(width: 100, height: 60))));
    expect(find.byType(BackdropFilter), findsNothing, reason: 'moving surface par BackdropFilter nahi');

    // Chhoti surface lite: blur nahi, tint/edge wahi.
    await t.pumpWidget(wrap(LiquidGlass(radius: BorderRadius.circular(20), lite: true, child: const SizedBox(width: 40, height: 40))));
    expect(find.byType(BackdropFilter), findsNothing);
  });

  testWidgets('blur sigma girna turant, badhna naram ease-in', (t) async {
    Widget wrap(double sigma) => MaterialApp(home: Scaffold(body: AnimatedGlassBlur(sigma: sigma, child: const SizedBox(width: 80, height: 80))));
    await t.pumpWidget(wrap(16));
    expect(find.byType(BackdropFilter), findsOneWidget);
    // Girna (surface hilna shuru): ek frame mein filter gayab.
    await t.pumpWidget(wrap(0));
    expect(find.byType(BackdropFilter), findsNothing, reason: 'sigma drop instant ho');
    // Badhna (settle): beech mein halka blur, phir pura.
    await t.pumpWidget(wrap(16));
    await t.pump(const Duration(milliseconds: 60));
    final f = t.widget<BackdropFilter>(find.byType(BackdropFilter)).filter.toString();
    final mid = double.parse(RegExp(r'blur\(([\d.]+)').firstMatch(f)!.group(1)!);
    expect(mid, inInclusiveRange(0.1, 15.9), reason: 'blur ease-in beech mein: $mid');
    await t.pumpAndSettle();
  });

  testWidgets('FadeInOut: 0 par child tree se bahar (chhupa blur kharcha nahi)', (t) async {
    Widget wrap(bool v) => MaterialApp(home: Scaffold(body: FadeInOut(visible: v, child: const Text('glass bar'))));
    await t.pumpWidget(wrap(false));
    expect(find.text('glass bar'), findsNothing);
    await t.pumpWidget(wrap(true));
    await t.pumpAndSettle();
    expect(find.text('glass bar'), findsOneWidget);
    await t.pumpWidget(wrap(false));
    await t.pumpAndSettle();
    expect(find.text('glass bar'), findsNothing, reason: 'fade-out ke baad tree se bahar');
  });

  testWidgets('press spring: dabane par scale-down, chhodne par overshoot pop; reduce mein nahi', (t) async {
    Widget wrap({bool reduce = false}) => MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduce),
            child: Scaffold(body: Center(child: PressScale(scale: 0.9, child: Container(width: 100, height: 60, color: Colors.red, child: const Text('dabao'))))),
          ),
        );
    double scale() => t.widget<Transform>(find.descendant(of: find.byType(SpringScale), matching: find.byType(Transform))).transform.storage[0];
    await t.pumpWidget(wrap());
    expect(scale(), 1.0);
    final g = await t.startGesture(t.getCenter(find.text('dabao')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 150));
    expect(scale(), lessThan(0.97), reason: 'dabane par scale-down');
    await g.up();
    var peak = 0.0;
    for (var i = 0; i < 40; i++) {
      await t.pump(const Duration(milliseconds: 16));
      if (scale() > peak) peak = scale();
    }
    expect(peak, greaterThan(1.005), reason: 'chhodne par halka overshoot pop: $peak');
    expect(scale(), closeTo(1, 0.01));

    await t.pumpWidget(wrap(reduce: true));
    final g2 = await t.startGesture(t.getCenter(find.text('dabao')));
    await t.pump(const Duration(milliseconds: 150));
    expect(find.descendant(of: find.byType(SpringScale), matching: find.byType(Transform)), findsNothing, reason: 'reduce mein press scale nahi');
    await g2.up();
  });

  testWidgets('segmented pill lens spring se slide, reduce mein instant', (t) async {
    Widget wrap(int i, {bool reduce = false}) => MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduce),
            child: Scaffold(body: SizedBox(width: 300, child: SegmentedPill(labels: const ['A', 'B', 'C'], index: i, onChanged: (_) {}))),
          ),
        );
    double lensLeft() => t.widget<Positioned>(find.descendant(of: find.byType(SegmentedPill), matching: find.byType(Positioned))).left!;
    await t.pumpWidget(wrap(0));
    final start = lensLeft();
    await t.pumpWidget(wrap(2));
    await t.pump(const Duration(milliseconds: 60));
    final mid = lensLeft();
    expect(mid, greaterThan(start), reason: 'lens chalna shuru');
    expect(mid, lessThan(start + 190), reason: 'lens turant nahi kuda: $mid');
    await t.pumpAndSettle();
    expect(lensLeft(), closeTo(start + 200, 2), reason: 'lens sahi jagah settle');
    // Reduce: seedha nayi jagah.
    await t.pumpWidget(wrap(0, reduce: true));
    expect(lensLeft(), closeTo(start, 2));
  });

  testWidgets('dialog/tab/stagger spring entrance, reduce instant', (t) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: DialogEntrance(child: const Text('dialog')))));
    await t.pump(const Duration(milliseconds: 60));
    expect(find.text('dialog'), findsOneWidget);
    await t.pumpAndSettle();
    final op = t.widget<Opacity>(find.ancestor(of: find.text('dialog'), matching: find.byType(Opacity)).first).opacity;
    expect(op, 1.0);

    await t.pumpWidget(const MaterialApp(home: MediaQuery(data: MediaQueryData(disableAnimations: true), child: Scaffold(body: DialogEntrance(child: Text('turant'))))));
    expect(find.text('turant'), findsOneWidget);
    expect(find.ancestor(of: find.text('turant'), matching: find.byType(Opacity)), findsNothing, reason: 'reduce dialog instant');
  });

  test('wiring: har surface spring/budget/seek interpolation use kare', () {
    String read(String p) => File(p).readAsStringSync().replaceAll('\r\n', '\n'); // Windows CRLF checkout
    final shell = read('lib/ui/shell.dart');
    expect(shell, contains('ByteMotion.springTo(bar'), reason: 'bar fold physics spring');
    expect(shell, contains('moving: moving'), reason: 'hilta bar blur band');
    expect(shell, contains('SeekSmoother'), reason: 'mini progress interpolate');
    expect(shell, contains('createRectTween: ByteMotion.heroRect'));
    final np = read('lib/ui/now_playing.dart');
    expect(np, contains('createTicker'), reason: 'seek har frame');
    expect(np, contains('SeekSmoother'));
    expect(np, isNot(contains('Timer.periodic(const Duration(milliseconds: 250), (_) {\n      if (mounted && _drag == null)')), reason: 'purana 4x/s seek timer gaya');
    expect(np, contains('lite: true'), reason: 'player chhote buttons lite glass');
    final glass = read('lib/ui/glass.dart');
    expect(glass, contains('GlassBudget'));
    expect(glass, contains('routeMoving(context)'), reason: 'sheet/dialog slide par blur band');
    final page = read('lib/ui/page.dart');
    expect(page, contains('FadeInOut'), reason: 'header glass 0 par tree se bahar');
    final account = read('lib/ui/account_ui.dart');
    expect(account, isNot(contains('6 * a.value')), reason: 'animated full-screen backdrop blur gaya');
    final lyrics = read('lib/ui/lyrics_view.dart');
    expect(lyrics, contains('d >= 4 ? 0.0'), reason: 'lyrics blur budget');
    final widgets = read('lib/ui/widgets.dart');
    expect(widgets, isNot(contains('kIsWeb ? 0 : 280')), reason: 'artwork web par bhi fade');
    expect(widgets, contains('PressScale(\n          scale: 0.985'), reason: 'song row press spring');
    final style = read('lib/ui/style.dart');
    expect(style, contains('SpringScale(pressed: down'), reason: 'Pressable physics spring');
    expect(style, contains('GlassBudget.headerSigma'), reason: 'header blur budget');
    final motion = read('lib/ui/motion.dart');
    expect(motion, contains('SpringSimulation'), reason: 'asli spring physics');
    expect(motion, isNot(contains('BackdropFilter')), reason: 'motion mein blur nahi badha');
  });
}
