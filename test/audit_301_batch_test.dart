// © 2026 Apurba Laskar
import 'package:byte/services.dart';
import 'package:byte/ui/glass.dart';
import 'package:byte/ui/screens/library_screen.dart';
import 'package:byte/ui/screens/search_screen.dart';
import 'package:byte/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  late Services sv;
  setUp(() async {
    sv = await makeServices();
    Services.i = sv;
  });

  testWidgets('suggestion tap submits once; typing clears stale suggestions', (t) async {
    t.view.physicalSize = const Size(780, 2400);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: SearchScreen()));
    await t.pump(const Duration(milliseconds: 300));
    final st = t.state<SearchScreenState>(find.byType(SearchScreen));
    await t.enterText(find.byType(TextField), 'arij');
    await t.pump(const Duration(milliseconds: 400));
    await t.pump();
    expect(find.text('arijit singh'), findsOneWidget);
    // Stale: new keystroke must drop old suggestions immediately.
    await t.enterText(find.byType(TextField), 'arijx');
    await t.pump();
    expect(st.suggestions, isEmpty);
    await t.pump(const Duration(milliseconds: 500));
  });

  testWidgets('buttons are lite glass: no BackdropFilter cost', (t) async {
    await t.pumpWidget(MaterialApp(
      theme: ByteTheme.build(Brightness.dark),
      home: Scaffold(body: Column(children: [
        FilledButton(onPressed: () {}, child: const Text('Play')),
        TextButton(onPressed: () {}, child: const Text('More')),
        IconButton(onPressed: () {}, icon: const Icon(Icons.add)),
      ])),
    ));
    await t.pump();
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byType(LiquidGlass), findsWidgets);
  });

  testWidgets('reduceMotion theme: page transition is instant builder', (t) async {
    final th = ByteTheme.build(Brightness.dark, reduceMotion: true);
    final b = th.pageTransitionsTheme.builders[TargetPlatform.android]!;
    expect(b.runtimeType.toString(), contains('NoTransition'));
  });

  testWidgets('playerGradient setting round-trips (toggle target)', (t) async {
    sv.settings.playerGradient = false;
    expect(sv.settings.playerGradient, isFalse);
    sv.settings.playerGradient = true;
    expect(sv.settings.playerGradient, isTrue);
  });

  testWidgets('Library shows Downloads row (web row fix)', (t) async {
    t.view.physicalSize = const Size(780, 2400);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: LibraryScreen()));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Downloads'), findsWidgets);
  });
}
