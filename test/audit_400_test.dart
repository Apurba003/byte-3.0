import 'dart:io';

import 'package:byte/brand.dart';
import 'package:byte/ui/motion.dart';
import 'package:byte/ui/style.dart' show Pressable;
import 'package:byte/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// 4.0.0 (Apu): Auris jaisi smooth spring animation — original code se,
// ek central motion system jo poori UI use kare.
void main() {
  test('version 4.0.3 hai, pubspec 4.0.3+403', () {
    expect(Brand.version, '4.0.3');
    expect(Brand.owner, 'Apurba Laskar');
    expect(File('pubspec.yaml').readAsStringSync(), contains('version: 4.0.3+403'));
  });

  test('spring curves asli spring jaise hain: bouncy overshoot, gentle nahi', () {
    for (final c in [ByteMotion.gentle, ByteMotion.snappy, ByteMotion.bouncy]) {
      expect(c.transform(0), 0);
      expect(c.transform(1), 1);
    }
    double peak(Curve c) => [for (var i = 0; i <= 100; i++) c.transform(i / 100)].reduce((a, b) => a > b ? a : b);
    // Bouncy halka overshoot kare (spring feel), gentle kabhi upar na jaye.
    expect(peak(ByteMotion.bouncy), greaterThan(1.02));
    expect(peak(ByteMotion.gentle), lessThanOrEqualTo(1.001));
    // Snappy gentle se jaldi settle ki taraf badhe.
    expect(ByteMotion.snappy.transform(0.4), greaterThan(ByteMotion.gentle.transform(0.4)));
    // Durations ka order sane hai.
    expect(ByteMotion.press < ByteMotion.tab, isTrue);
    expect(ByteMotion.tab <= ByteMotion.page, isTrue);
    expect(ByteMotion.sheet.inMilliseconds, inInclusiveRange(300, 600));
  });

  testWidgets('page transition: fade + 0.98 scale + slide, spring curve', (t) async {
    final theme = ByteTheme.build(Brightness.light);
    final builder = theme.pageTransitionsTheme.builders[TargetPlatform.android];
    expect(builder, isA<BytePageTransitionsBuilder>());
    await t.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Builder(
          builder: (c) => TextButton(
            onPressed: () => Navigator.push(c, MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('dusra page')))),
            child: const Text('kholo'),
          ),
        ),
      ),
    );
    await t.tap(find.text('kholo'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 90));
    // Beech animation mein teeno layers hain aur scale 1 se kam hai.
    expect(find.byType(FadeTransition), findsWidgets);
    expect(find.byType(ScaleTransition), findsWidgets);
    expect(find.byType(SlideTransition), findsWidgets);
    final scales = t.widgetList<ScaleTransition>(find.byType(ScaleTransition)).map((s) => s.scale.value);
    expect(scales.any((v) => v > 0.97 && v < 1.0), isTrue, reason: 'scale 0.98 se 1 ki taraf: $scales');
    await t.pumpAndSettle();
    expect(find.text('dusra page'), findsOneWidget);
  });

  testWidgets('reduce animation: page transition instant, koi scale/fade nahi', (t) async {
    final theme = ByteTheme.build(Brightness.light, reduceMotion: true);
    await t.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Builder(
          builder: (c) => TextButton(
            onPressed: () => Navigator.push(c, MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('turant')))),
            child: const Text('kholo'),
          ),
        ),
      ),
    );
    await t.tap(find.text('kholo'));
    await t.pump();
    expect(find.text('turant'), findsOneWidget);
    final scales = t
        .widgetList<ScaleTransition>(find.ancestor(of: find.text('turant'), matching: find.byType(ScaleTransition)))
        .map((s) => s.scale.value);
    expect(scales.every((v) => v == 1.0), isTrue, reason: 'reduce mein page par scale nahi: $scales');
  });

  testWidgets('stagger entrance: sirf shuru ke rows, baad wale aur reduce instant', (t) async {
    Widget wrap(Widget child, {bool reduce = false}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduce),
        child: Scaffold(body: child),
      ),
    );
    // Index 2: pehle frame par halka neeche + fade, phir pura dikhe.
    await t.pumpWidget(wrap(const StaggerEntrance(index: 2, child: Text('row'))));
    final op0 = t.widget<Opacity>(find.ancestor(of: find.text('row'), matching: find.byType(Opacity)).first).opacity;
    expect(op0, lessThan(1.0));
    await t.pumpAndSettle();
    expect(find.text('row'), findsOneWidget);
    expect(
      find.ancestor(of: find.text('row'), matching: find.byType(Opacity)),
      findsNothing,
      reason: 'settle ke baad layer hat jaye (lite)',
    );
    // Scroll mein aane wale late rows (bada index) bilkul instant.
    await t.pumpWidget(wrap(const StaggerEntrance(index: 40, child: Text('late row'))));
    expect(find.ancestor(of: find.text('late row'), matching: find.byType(Opacity)), findsNothing);
    // Reduce animation ON: pehla row bhi instant.
    await t.pumpWidget(wrap(const StaggerEntrance(index: 0, child: Text('calm row')), reduce: true));
    expect(find.ancestor(of: find.text('calm row'), matching: find.byType(Opacity)), findsNothing);
  });

  testWidgets('press par halka scale-down, chhodne par spring wapas; reduce mein nahi', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Pressable(
              onTap: () {},
              child: const SizedBox(width: 100, height: 60, child: Text('dabao')),
            ),
          ),
        ),
      ),
    );
    // 4.0.1: press physics spring (SpringScale) hai, implicit AnimatedScale nahi.
    double scale() => t.widget<Transform>(find.descendant(of: find.byType(SpringScale), matching: find.byType(Transform))).transform.storage[0];
    expect(scale(), 1.0);
    final g = await t.startGesture(t.getCenter(find.text('dabao')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 120));
    expect(scale(), lessThan(1.0));
    await g.up();
    await t.pumpAndSettle();
    expect(scale(), closeTo(1.0, 0.01));
    // Reduce: press par bhi scale 1 hi rahe.
    await t.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Scaffold(
            body: Center(
              child: Pressable(
                onTap: () {},
                child: const SizedBox(width: 100, height: 60, child: Text('dabao')),
              ),
            ),
          ),
        ),
      ),
    );
    final g2 = await t.startGesture(t.getCenter(find.text('dabao')));
    await t.pump(const Duration(milliseconds: 120));
    // Reduce: koi Transform scale layer hi nahi.
    expect(find.descendant(of: find.byType(SpringScale), matching: find.byType(Transform)), findsNothing);
    await g2.up();
  });

  test('wiring: shell/player/sheet/dialog/art sab central motion use karein', () {
    String read(String p) => File(p).readAsStringSync();
    final shell = read('lib/ui/shell.dart');
    // Tab pill spring slide + icon pop + tab content transition + mini switcher.
    expect(shell, contains('ByteMotion'));
    expect(shell, contains('TabTransition'));
    expect(shell, contains('AnimatedScale'));
    final np = read('lib/ui/now_playing.dart');
    // Mini se full player: spring scale/fade/slide, band hona reverse.
    expect(np, contains('ByteMotion.playerTransition'));
    expect(np, contains('ByteMotion.artSwitch'));
    expect(np, contains('RepaintBoundary'));
    final glass = read('lib/ui/glass.dart');
    // Sheets spring slide-up (sheetAnimationStyle) + dialogs spring entrance.
    expect(glass, contains('sheetAnimationStyle'));
    expect(glass, contains('ByteMotion'));
    // Dialog spring entrance ab showByteDialog helper se aata hai
    // (audit_404: 12 direct showDialog wahi se khulte hain).
    expect(glass, contains('showByteDialog'));
    expect(read('lib/ui/motion.dart'), contains('DialogEntrance(child: builder(ctx))'));
    final artBg = read('lib/ui/art_background.dart');
    // Background blur crossfade central motion se, RepaintBoundary ke saath.
    expect(artBg, contains('ByteMotion'));
    expect(artBg, contains('RepaintBoundary'));
    final widgets = read('lib/ui/widgets.dart');
    // Song rows stagger entrance (entranceIndex).
    expect(widgets, contains('StaggerEntrance'));
    expect(widgets, contains('entranceIndex'));
    // Reduce setting app level par disableAnimations mein fold hoti hai.
    expect(read('lib/app.dart'), contains('disableAnimations'));
    // Web lite: motion file mein koi blur nahi badha.
    expect(read('lib/ui/motion.dart'), isNot(contains('BackdropFilter')));
  });
}
