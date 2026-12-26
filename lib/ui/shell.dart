import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/models.dart';
import '../core/update_check.dart';
import '../services.dart';
import 'logo.dart';
import 'links.dart';
import 'glyphs.dart';
import 'nav.dart';
import 'screens/listen_together_screen.dart';
import 'now_playing.dart';
import 'screens/explore_screen.dart';
import 'screens/home_screen.dart';
import 'screens/library_screen.dart';
import 'screens/search_screen.dart';
import 'style.dart';
import 'glass.dart';
import 'motion.dart';
import 'art_colors.dart';
import 'widgets.dart';

class _DepthObserver extends NavigatorObserver {
  final ValueNotifier<int> depth = ValueNotifier(0);
  @override
  void didPush(Route route, Route? previousRoute) {
    if (previousRoute != null) depth.value++;
  }

  @override
  void didPop(Route route, Route? previousRoute) => depth.value = (depth.value - 1).clamp(0, 999);
  @override
  void didRemove(Route route, Route? previousRoute) => depth.value = (depth.value - 1).clamp(0, 999);
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => ShellState();
}

/// Tabs: Home, Explore, Library (+ Search behind the round button).
class ShellState extends State<Shell> with SingleTickerProviderStateMixin {
  static ShellState? current;
  int index = 0;
  final Set<int> _visited = {0}; // 4.0.3 lazy tab build: sirf visited tab bane, keep-alive
  double _tabDir = 1; // tab slide ki disha (aage/peeche)
  final navKeys = List.generate(4, (_) => GlobalKey<NavigatorState>());
  final observers = List.generate(4, (_) => _DepthObserver());
  final scrolled = List.generate(4, (_) => false);
  final List<ScrollPosition?> positions = List.filled(4, null);
  final searchKey = GlobalKey<SearchScreenState>();
  late final AnimationController bar = AnimationController.unbounded(vsync: this, value: 0);

  static const tabs = [
    // filled glyphs in both states (grey when not selected), like the video
    (Icons.home_rounded, Icons.home_rounded, 'Home'),
    (Icons.grid_view_rounded, Icons.grid_view_rounded, 'Explore'),
    (Icons.library_music_rounded, Icons.library_music_rounded, 'Library'),
    (Icons.search_rounded, Icons.search_rounded, 'Search'),
    // No DJ tab: the DJ is a small feature inside the app (Home "DJ" pill,
    // player ⋯ → Start DJ, floating DJ button on the player while it's on).
  ];

  /// Tabs shown in the pill, in order.
  static const pillTabs = [0, 1, 2];

  @override
  void initState() {
    super.initState();
    current = this;
    Services.i.player.notice.addListener(_showNotice);
    UpdateCheck.start();
    UpdateCheck.ready.addListener(_showUpdatePill);
    openItemFromRoot = (context, item) => WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = navKeys[index].currentContext;
      if (ctx != null) openItem(ctx, item);
    });
    pushInCurrentTab = (page) => navKeys[index].currentState?.push(MaterialPageRoute(builder: (_) => page));
    for (final o in observers) {
      o.depth.addListener(_updateBar);
    }
    Services.i.player.current.addListener(_updateBar);
    Services.i.sync.remoteNow.addListener(_offerContinue);
    _notifTaps = notificationTaps().listen((clicked) {
      if (clicked) WidgetsBinding.instance.addPostFrameCallback((_) => _openPlayerFromNotification());
    });
    ByteLinks.listen((code) => WidgetsBinding.instance.addPostFrameCallback((_) => pushInCurrentTab?.call(ListenTogetherScreen(joinCode: code))));
  }

  /// Taps on the media notification / lock-screen player (tests swap it).
  static Stream<bool> Function() notificationTaps =
      () => kIsWeb ? const Stream<bool>.empty() : AudioService.notificationClicked;
  StreamSubscription<bool>? _notifTaps;

  /// The media notification was tapped: show the Now Playing screen (once).
  void _openPlayerFromNotification() {
    if (!mounted || Services.i.player.current.value == null) return;
    var open = false;
    void find(Element e) {
      if (open) return;
      if (e.widget is NowPlayingScreen) {
        open = true;
        return;
      }
      e.visitChildElements(find);
    }

    WidgetsBinding.instance.rootElement?.visitChildElements(find);
    if (!open) NowPlayingScreen.open(context);
  }

  /// Something was playing on another device signed in to the same Gmail:
  /// offer to carry on here (only when nothing is playing here).
  void _offerContinue() {
    final now = Services.i.sync.remoteNow.value;
    final it = now?.item;
    if (it == null || !mounted || Services.i.player.current.value != null || Services.i.sync.isController) return;
    final m = ScaffoldMessenger.maybeOf(context);
    m?.hideCurrentSnackBar();
    m?.showSnackBar(
      SnackBar(
        key: const ValueKey('continue-from-device'),
        content: GlassToast(
          'Continue "${it.title}" from ${now!.deviceName}?',
          action: 'Play',
          onAction: () async {
            m.hideCurrentSnackBar();
            Services.i.sync.clearRemoteNow();
            await Services.i.transferHere();
            await Services.i.player.playItems(now.items, start: now.index);
            await Services.i.player.seek(now.position);
          },
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
        padding: EdgeInsets.zero,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 8),
      ),
    );
  }

  /// Naya version live hai: refresh pill dikhao, gaana bajte reload nahi.
  void _showUpdatePill() {
    if (!mounted || !UpdateCheck.ready.value) return;
    final m = ScaffoldMessenger.maybeOf(context);
    m?.hideCurrentSnackBar();
    m?.showSnackBar(
      SnackBar(
        key: const ValueKey('update-ready'),
        content: GlassToast(
          'Byte ka naya version aa gaya hai',
          action: 'Refresh',
          onAction: () {
            if (Services.i.player.playing) {
              toast(context, 'Song rukne par refresh kar lena');
              return;
            }
            UpdateCheck.refresh();
          },
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
        padding: EdgeInsets.zero,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 12),
      ),
    );
  }

  void _showNotice() {
    final n = Services.i.player.notice.value;
    if (n == null || !mounted) return;
    Services.i.player.notice.value = null;
    toast(context, n);
  }

  @override
  @override
  void dispose() {
    _notifTaps?.cancel();
    Services.i.player.notice.removeListener(_showNotice);
    UpdateCheck.ready.removeListener(_showUpdatePill);
    Services.i.sync.remoteNow.removeListener(_offerContinue);
    if (current == this) current = null;
    Services.i.player.current.removeListener(_updateBar);
    bar.dispose();
    super.dispose();
  }

  // Only scrolling down folds the bar; opening a page keeps every tab in
  // sight (people thought Explore and Library had disappeared).
  bool get _wantCompact => Services.i.player.current.value != null && scrolled[index];

  double? _barTarget;

  void _updateBar() {
    if (!mounted) return;
    final target = _wantCompact ? 1.0 : 0.0;
    // Har scroll notification par wahi spring dobara shuru karne se settle
    // kabhi khatm hi nahi hota tha (bar 1.0006 par atka). Target wahi hai
    // toh chalta spring chalne do; badle tabhi retarget — velocity wahi
    // se ulta hoti hai, bar ruk ke dobara nahi chalta.
    if (_barTarget == target && (bar.isAnimating || bar.value == target)) return;
    _barTarget = target;
    ByteMotion.springTo(bar, target, spring: ByteMotion.springGentle, reduce: Services.i.settings.reduceMotion);
  }

  bool _onScroll(int tab, ScrollNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    final px = n.metrics.pixels;
    final ctx = n.context;
    if (ctx != null) positions[tab] = Scrollable.maybeOf(ctx)?.position;
    var s = scrolled[tab];
    if (n is ScrollUpdateNotification && (n.scrollDelta ?? 0) > 2 && px > 90) s = true;
    // scrolling back up brings the full bar (all tabs) back, like the reference
    if (n is ScrollUpdateNotification && (n.scrollDelta ?? 0) < -4) s = false;
    if (px < 40) s = false;
    if (s != scrolled[tab]) {
      scrolled[tab] = s;
      if (tab == index) _updateBar();
    }
    return false;
  }

  void select(int i) {
    HapticFeedback.selectionClick();
    if (i == index) {
      // tap the current tab again: back to its first page
      navKeys[i].currentState?.popUntil((r) => r.isFirst);
      if (i == 3) searchKey.currentState?.focusSearch();
      return;
    }
    _tabDir = i > index ? 1 : -1;
    setState(() {
      index = i;
      _visited.add(i);
    });
    _updateBar();
  }

  /// Compact bar's left button: unfold the bar (all tabs again), staying on the page.
  void tapCompactTab() {
    HapticFeedback.selectionClick();
    scrolled[index] = false;
    _updateBar();
  }

  Widget _tab(int i) {
    final Widget root = switch (i) {
      0 => const HomeScreen(),
      1 => const ExploreScreen(),
      2 => const LibraryScreen(),
      _ => SearchScreen(key: searchKey),
    };
    return NotificationListener<ScrollNotification>(
      onNotification: (n) => _onScroll(i, n),
      child: Navigator(
        key: navKeys[i],
        observers: [observers[i]],
        onGenerateRoute: (s) => MaterialPageRoute(builder: (_) => root, settings: s),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 820;
    // 4.0.3 tab crossfade + lazy build: visited tab hi bane (keep-
    // alive Stack mein), jaane wala fade/scale/slide out, aane wala
    // in — IndexedStack mein outgoing dikhta hi nahi tha.
    final stack = Stack(
      children: [
        for (var i = 0; i < 4; i++)
          if (_visited.contains(i))
            Positioned.fill(
              child: HeroMode(
                enabled: i == index,
                child: ExcludeSemantics(
                  excluding: i != index,
                  child: TabTransition(active: i == index, direction: _tabDir, child: _tab(i)),
                ),
              ),
            ),
      ],
    );
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final nav = navKeys[index].currentState;
        if (nav != null && nav.canPop()) {
          nav.pop();
        } else if (index != 0) {
          select(0);
        } else {
          SystemNavigator.pop();
        }
      },
      child: Scaffold(
        extendBody: true,
        body: wide
            ? Row(
                children: [
                  _SideBar(index: index, onSelect: select),
                  Expanded(
                    child: Stack(
                      children: [
                        Positioned.fill(child: stack),
                        Positioned(
                          left: 16,
                          right: 16,
                          bottom: 16 + MediaQuery.paddingOf(context).bottom,
                          child: const Center(
                            child: SizedBox(width: 560, height: 60, child: RepaintBoundary(child: MiniPlayer(compact: false))),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              )
            : Stack(
                children: [
                  Positioned.fill(child: stack),
                  // Out of the way while the keyboard is up (it sat on top of
                  // the keyboard and covered buttons like "Find songs").
                  if (MediaQuery.viewInsetsOf(context).bottom < 40)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: FloatingBar(state: this),
                    ),
                ],
              ),
      ),
    );
  }
}

/// The floating glass bar: mini player above a Home/Explore/Library pill and a
/// round search button. Scrolling down (or opening a page) folds it into one
/// slim row: current tab · mini player · search.
class FloatingBar extends StatelessWidget {
  final ShellState state;
  const FloatingBar({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final p = BytePalette.of(context);
    return ValueListenableBuilder<Item?>(
      valueListenable: Services.i.player.current,
      builder: (context, song, _) {
        final hasSong = song != null;
        final h = (hasSong ? 64 + 8 + 56 : 64) + 10 + bottom;
        // 4.0.3: mini aane par bar AnimatedSize se naram badhe.
        return AnimatedSize(
          duration: ByteMotion.dur(context, ByteMotion.content),
          curve: ByteMotion.gentle,
          alignment: Alignment.bottomCenter,
          child: SizedBox(
          height: h.toDouble(),
          child: LayoutBuilder(
            builder: (context, c) {
              final w = c.maxWidth;
              final base = c.maxHeight - bottom - 10; // bottom edge of the bars
              return AnimatedBuilder(
                animation: state.bar,
                builder: (context, _) {
                  final t = state.bar.value;
                  // Hilta hua bar: live blur band (budget), tint wahi.
                  final moving = state.bar.isAnimating;
                  final navE = Rect.fromLTWH(16, base - 64, w - 16 - 16 - 64 - 12, 64);
                  final navC = Rect.fromLTWH(16, base - 56, 56, 56);
                  final searchE = Rect.fromLTWH(w - 16 - 64, base - 64, 64, 64);
                  final searchC = Rect.fromLTWH(w - 16 - 56, base - 56, 56, 56);
                  final miniE = Rect.fromLTWH(16, base - 64 - 8 - 56, w - 32, 56);
                  final miniC = Rect.fromLTWH(16 + 56 + 10, base - 56, w - 2 * (16 + 56 + 10), 56);
                  final nav = Rect.lerp(navE, navC, t)!;
                  final search = Rect.lerp(searchE, searchC, t)!;
                  final mini = Rect.lerp(miniE, miniC, t)!;
                  return Stack(
                    clipBehavior: Clip.none,
                    children: [
                      // soft fade so content doesn't fight with the bars
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        height: bottom + 40,
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [p.bg.withValues(alpha: 0), p.bg.withValues(alpha: 0.75)],
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (hasSong) Positioned.fromRect(rect: mini, child: RepaintBoundary(child: MiniPlayer(compact: t > 0.5, moving: moving))),
                      Positioned.fromRect(
                        rect: nav,
                        child: GlassBox(
                          liquid: true,
                          moving: moving,
                          // 1.4.1: near-solid so the tabs read over any page
                          tint: ReadableGlass.navTint(Theme.of(context).brightness == Brightness.dark),
                          blur: 18,
                          radius: BorderRadius.circular(nav.height / 2),
                          child: Stack(
                            children: [
                              if (t < 0.98)
                                Opacity(
                                  opacity: (1 - t * 1.8).clamp(0.0, 1.0),
                                  child: OverflowBox(
                                    alignment: Alignment.centerLeft,
                                    minWidth: navE.width,
                                    maxWidth: navE.width,
                                    child: _TabRow(index: state.index, onSelect: state.select),
                                  ),
                                ),
                              if (t > 0.02)
                                Opacity(
                                  opacity: ((t - 0.4) / 0.6).clamp(0.0, 1.0),
                                  child: Center(
                                    child: IconButton(
                                      tooltip: ShellState.tabs[state.index].$3,
                                      onPressed: state.tapCompactTab,
                                      icon: tabGlyph(state.index, ShellState.tabs[state.index].$2, color: p.label, size: 26),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      Positioned.fromRect(
                        rect: search,
                        child: Tooltip(
                          message: 'Search',
                          child: Pressable(
                            onTap: () => state.select(3),
                            child: GlassBox(
                              liquid: true,
                              moving: moving,
                              tint: ReadableGlass.navTint(Theme.of(context).brightness == Brightness.dark),
                              blur: 18,
                              radius: BorderRadius.circular(search.height / 2),
                              child: Center(
                                // Size bar ke spring rect se hi aata hai; alag
                                // implicit animation har frame restart hokar
                                // usse ladta tha (double animation jank).
                                child: Container(
                                  width: search.height - 10,
                                  height: search.height - 10,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: state.index == 3 ? p.accent.withValues(alpha: 0.11) : Colors.transparent,
                                  ),
                                  child: AnimatedScale(
                                    scale: state.index == 3 && !ByteMotion.reduced(context) ? 1.12 : 1,
                                    duration: ByteMotion.dur(context, ByteMotion.tab),
                                    curve: ByteMotion.bouncy,
                                    child: Icon(Icons.search_rounded, size: 28, color: state.index == 3 ? p.accent : p.label, semanticLabel: 'Search'),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              );
            },
          ),
          ),
        );
      },
    );
  }
}

class _TabRow extends StatefulWidget {
  final int index;
  final ValueChanged<int> onSelect;
  const _TabRow({required this.index, required this.onSelect});
  @override
  State<_TabRow> createState() => _TabRowState();
}

class _TabRowState extends State<_TabRow> with SingleTickerProviderStateMixin {
  // Lens physics spring se slide hota hai: tez tab tap par velocity bani
  // rehti hai aur chalte hue lens halka stretch hota hai (jelly).
  late final AnimationController _pos = AnimationController.unbounded(
    vsync: this,
    value: ShellState.pillTabs.indexOf(widget.index).clamp(0, 2).toDouble(),
  );

  @override
  void didUpdateWidget(covariant _TabRow old) {
    super.didUpdateWidget(old);
    if (widget.index != old.index) {
      final pos = ShellState.pillTabs.indexOf(widget.index);
      if (pos >= 0) {
        ByteMotion.springTo(
          _pos,
          pos.toDouble(),
          spring: ByteMotion.springSnappy,
          reduce: ByteMotion.reduced(context),
        );
      }
    }
  }

  @override
  void dispose() {
    _pos.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = BytePalette.of(context);
    final index = widget.index;
    return LayoutBuilder(
      builder: (context, c) {
        final tabs = ShellState.pillTabs;
        final w = (c.maxWidth - 8) / tabs.length;
        final pos = tabs.indexOf(index);
        return Stack(
          children: [
            AnimatedBuilder(
              animation: _pos,
              builder: (context, _) {
                final stretch =
                    1 + (_pos.velocity.abs() * 0.05).clamp(0.0, 0.18);
                final width = w * stretch;
                return Positioned(
                  left: 4 + w * _pos.value - (width - w) / 2,
                  top: 4,
                  bottom: 4,
                  width: width,
                  child: AnimatedOpacity(
                    duration: ByteMotion.dur(context, ByteMotion.content),
                    curve: ByteMotion.fade,
                    opacity: pos >= 0 ? 1 : 0,
                    child: DecoratedBox(
                      // 4.0.3 nav lens: glass edge + sheen gradient.
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            p.accent.withValues(alpha: 0.16),
                            p.accent.withValues(alpha: 0.08),
                          ],
                        ),
                        borderRadius: BorderRadius.circular(28),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: Theme.of(context).brightness == Brightness.dark ? 0.22 : 0.55),
                          width: 0.7,
                        ),
                        boxShadow: [
                          BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: 10, offset: const Offset(0, 3)),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
            Row(
              children: [
                const SizedBox(width: 4),
                for (final i in tabs)
                  SizedBox(
                    width: w,
                    child: Semantics(
                      button: true,
                      selected: i == index,
                      label: ShellState.tabs[i].$3,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => widget.onSelect(i),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            AnimatedScale(
                              scale: i == index && !ByteMotion.reduced(context)
                                  ? 1.14
                                  : 1,
                              duration: ByteMotion.dur(context, ByteMotion.tab),
                              curve: ByteMotion.bouncy,
                              child: tabGlyph(
                                i,
                                ShellState.tabs[i].$2,
                                size: 26,
                                color: i == index
                                    ? p.accent
                                    : ReadableGlass.navSecondary(
                                        Theme.of(context).brightness ==
                                            Brightness.dark,
                                      ),
                              ),
                            ),
                            const SizedBox(height: 2),
                            AnimatedDefaultTextStyle(
                              duration: ByteMotion.dur(context, ByteMotion.content),
                              curve: ByteMotion.fade,
                              style: BT.tab.copyWith(
                                color: i == index
                                    ? p.accent
                                    : ReadableGlass.navSecondary(
                                        Theme.of(context).brightness ==
                                            Brightness.dark,
                                      ),
                                fontWeight: i == index
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                              child: Text(ShellState.tabs[i].$3),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// Tablet: a glass sidebar instead of the bottom bar.
class _SideBar extends StatelessWidget {
  final int index;
  final ValueChanged<int> onSelect;
  const _SideBar({required this.index, required this.onSelect});
  @override
  Widget build(BuildContext context) {
    final p = BytePalette.of(context);
    final wide = MediaQuery.sizeOf(context).width >= 1100;
    return Container(
      width: wide ? 240 : 96,
      decoration: BoxDecoration(
        color: p.grouped.withValues(alpha: 0.6),
        border: Border(right: BorderSide(color: p.separator, width: 0.6)),
      ),
      child: SafeArea(
        right: false,
        child: Column(
          crossAxisAlignment: wide ? CrossAxisAlignment.start : CrossAxisAlignment.center,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(wide ? 22 : 0, 18, 0, 22),
              child: const ByteLogo(size: 34),
            ),
            for (var i = 0; i < 4; i++)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                child: Semantics(
                  button: true,
                  selected: i == index,
                  label: ShellState.tabs[i].$3,
                  child: Pressable(
                    onTap: () => onSelect(i),
                    child: AnimatedContainer(
                      duration: ByteMotion.dur(context, ByteMotion.tab),
                      curve: ByteMotion.snappy,
                      height: wide ? 48 : 64,
                      decoration: BoxDecoration(color: i == index ? p.accent.withValues(alpha: 0.11) : Colors.transparent, borderRadius: BorderRadius.circular(14)),
                      padding: EdgeInsets.symmetric(horizontal: wide ? 12 : 0),
                      child: wide
                          ? Row(
                              children: [
                                AnimatedScale(
                                  scale: i == index && !ByteMotion.reduced(context) ? 1.14 : 1,
                                  duration: ByteMotion.dur(context, ByteMotion.tab),
                                  curve: ByteMotion.bouncy,
                                  child: tabGlyph(i, ShellState.tabs[i].$2, size: 24, color: i == index ? p.accent : p.secondary),
                                ),
                                const SizedBox(width: 12),
                                Text(ShellState.tabs[i].$3, style: BT.body.copyWith(color: i == index ? p.accent : p.secondary, fontWeight: i == index ? FontWeight.w700 : FontWeight.w500)),
                              ],
                            )
                          : Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                AnimatedScale(
                                  scale: i == index && !ByteMotion.reduced(context) ? 1.14 : 1,
                                  duration: ByteMotion.dur(context, ByteMotion.tab),
                                  curve: ByteMotion.bouncy,
                                  child: tabGlyph(i, ShellState.tabs[i].$2, size: 24, color: i == index ? p.accent : p.secondary),
                                ),
                                const SizedBox(height: 2),
                                Text(ShellState.tabs[i].$3, style: BT.tab.copyWith(color: i == index ? p.accent : ReadableGlass.navSecondary(Theme.of(context).brightness == Brightness.dark), fontWeight: i == index ? FontWeight.w700 : FontWeight.w500)),
                              ],
                            ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The floating glass pill showing the song playing.
class MiniPlayer extends StatefulWidget {
  final bool compact;

  /// Bar fold ho raha hai: glass ka live blur band (budget).
  final bool moving;
  const MiniPlayer({super.key, this.compact = false, this.moving = false});
  @override
  State<MiniPlayer> createState() => _MiniPlayerState();
}

class _MiniPlayerState extends State<MiniPlayer> with SingleTickerProviderStateMixin {
  // 4.0.3 drag-follow mini: ungli ke saath khisake (translate/scale),
  // chhodne par spring wapas ya threshold par skip/open. Aane par
  // slide+fade appear bhi yahi controller deta hai.
  late final AnimationController _c = AnimationController.unbounded(vsync: this, value: 0);
  final ValueNotifier<Offset> _drag = ValueNotifier(Offset.zero);
  bool _appeared = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_appeared) return;
    _appeared = true;
    if (ByteMotion.reduced(context)) {
      _c.value = 1;
    } else {
      _c.value = 0;
      ByteMotion.springTo(_c, 1, spring: ByteMotion.springGentle);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    _drag.dispose();
    super.dispose();
  }

  void _springBack() {
    final from = _drag.value;
    if (from == Offset.zero || ByteMotion.reduced(context)) {
      _drag.value = Offset.zero;
      return;
    }
    final anim = AnimationController.unbounded(vsync: this, value: 1);
    anim.addListener(() {
      _drag.value = from * anim.value.clamp(0.0, 1.0);
    });
    ByteMotion.springTo(anim, 0, spring: ByteMotion.springSnappy)
        .whenCompleteOrCancel(anim.dispose);
  }

  @override
  Widget build(BuildContext context) {
    final compact = widget.compact;
    final moving = widget.moving;
    final p = Services.i.player;
    // 1.4.1: always white text on a near-solid, darkened cover-colour tint
    // (frosted behind it), so it reads over white pages and busy covers alike.
    const label = Colors.white;
    const secondary = ReadableGlass.miniSecondary;
    return ValueListenableBuilder<Item?>(
      valueListenable: p.current,
      builder: (context, it, _) {
        if (it == null) return const SizedBox.shrink();
        return GestureDetector(
          key: const ValueKey('mini'),
          onTap: () => NowPlayingScreen.open(context),
          onVerticalDragUpdate: (d) {
            if (ByteMotion.reduced(context)) return;
            _drag.value = Offset(_drag.value.dx, (_drag.value.dy + d.delta.dy).clamp(-90.0, 24.0));
          },
          onVerticalDragEnd: (d) {
            final v = d.primaryVelocity ?? 0;
            final dy = _drag.value.dy;
            _drag.value = Offset(_drag.value.dx, 0);
            if (v < -200 || dy < -44) NowPlayingScreen.open(context);
          },
          onHorizontalDragUpdate: (d) {
            if (ByteMotion.reduced(context)) return;
            _drag.value = Offset((_drag.value.dx + d.delta.dx).clamp(-96.0, 96.0), _drag.value.dy);
          },
          onHorizontalDragEnd: (d) {
            final v = d.primaryVelocity ?? 0;
            final dx = _drag.value.dx;
            _springBack();
            if (v < -300 || dx < -56) p.skipToNext();
            if (v > 300 || dx > 56) p.skipToPrevious();
          },
          child: AnimatedBuilder(
            animation: Listenable.merge([_c, _drag]),
            builder: (context, child) {
              final appear = _c.value.clamp(0.0, 1.0);
              final drag = _drag.value;
              return Opacity(
                opacity: appear,
                child: Transform.translate(
                  offset: Offset(drag.dx, drag.dy + 18 * (1 - appear)),
                  child: Transform.scale(scale: 1 - drag.dx.abs() / 2400, child: child),
                ),
              );
            },
            child: MiniGlass(
            url: it.thumbAt(226),
            moving: moving,
            child: Stack(
              children: [
                Row(
                  children: [
                    const SizedBox(width: 9),
                    Hero(
                      tag: 'np-art',
                      createRectTween: ByteMotion.heroRect,
                      child: AnimatedSwitcher(
                        duration: ByteMotion.dur(context, ByteMotion.content),
                        transitionBuilder: ByteMotion.contentSwitch,
                        child: Artwork(it.thumb, key: ValueKey(it.id), size: 38, radius: 8),
                      ),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: AnimatedSwitcher(
                        duration: ByteMotion.dur(context, ByteMotion.content),
                        transitionBuilder: ByteMotion.contentSwitch,
                        layoutBuilder: (cur, prev) => Stack(alignment: Alignment.centerLeft, children: [...prev, ?cur]),
                        child: Column(
                          key: ValueKey(it.id),
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              it.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15, color: label, letterSpacing: -0.2),
                            ),
                            ValueListenableBuilder<String?>(
                              valueListenable: p.error,
                              builder: (c, err, _) => Text(
                                err ?? it.artistLine,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: err != null ? const Color(0xFFFFB4AB) : secondary, fontSize: 13),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const PlayPauseButton(size: 42, plain: true, color: label),
                    const SizedBox(width: 2),
                    if (!compact) IconButton(tooltip: 'Next', onPressed: p.skipToNext, icon: const Icon(Icons.fast_forward_rounded, color: label, size: 28)),
                    SizedBox(width: compact ? 4 : 6),
                  ],
                ),
                const Positioned(left: 22, right: 22, bottom: 2, child: _MiniProgress(color: Colors.white)),
              ],
            ),
            ),
          ),
        );
      },
    );
  }
}

/// The mini player's backing: strong frosted blur + a near-solid tint of the
/// cover's colour (darkened, see [ReadableGlass.miniTint]), a thin light edge
/// and a soft shadow that lifts it off any page.
class MiniGlass extends StatefulWidget {
  final String? url;
  final Widget child;
  final bool moving;
  const MiniGlass({super.key, required this.url, required this.child, this.moving = false});
  @override
  State<MiniGlass> createState() => _MiniGlassState();
}

class _MiniGlassState extends State<MiniGlass> {
  ArtPalette _pal = ArtPalette.fallback;
  String? _for;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant MiniGlass old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) _load();
  }

  Future<void> _load() async {
    final u = widget.url;
    _for = u;
    final p = await paletteFor(u);
    if (mounted && _for == u) setState(() => _pal = p);
  }

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(28);
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: ReadableGlass.miniTint(_pal.primary)),
      duration: ByteMotion.dur(context, ByteMotion.art),
      curve: ByteMotion.fade,
      builder: (context, tint, child) => DecoratedBox(
        key: const ValueKey('mini-glass'),
        decoration: BoxDecoration(
          borderRadius: r,
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.28), blurRadius: 22, offset: const Offset(0, 8))],
        ),
        child: GlassBox(
          liquid: true,
          moving: widget.moving,
          radius: r,
          tint: tint,
          blur: 18,
          shadow: false,
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(borderRadius: r, border: Border.all(color: Colors.white.withValues(alpha: 0.16), width: 0.8)),
            child: child,
          ),
        ),
      ),
      child: widget.child,
    );
  }
}

class _MiniProgress extends StatefulWidget {
  final Color color;
  const _MiniProgress({required this.color});
  @override
  State<_MiniProgress> createState() => _MiniProgressState();
}

class _MiniProgressState extends State<_MiniProgress>
    with SingleTickerProviderStateMixin {
  // 4.0.1: progress har frame clock se interpolate hota hai (pehle
  // positionStream ke steps par kudta tha). Sirf bajte hue ticker
  // chalta hai; ruka gaana = koi frame kharcha nahi. Reduce par
  // 250 ms ke steps (progress jaankari hai, sajawat nahi).
  final _smooth = SeekSmoother();
  late final _ticker = createTicker(_tick);
  Timer? _stepTimer;
  StreamSubscription<PlaybackState>? _sub;
  Duration _last = Duration.zero;
  double _v = 0;
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    _sub = Services.i.player.playbackState.listen((_) => _sync());
    Services.i.player.current.addListener(_onSong);
    _sync();
  }

  void _onSong() {
    _smooth.reset();
    _sync();
  }

  void _sync() {
    if (!mounted || _disposed) return;
    final reduce = Services.i.settings.reduceMotion;
    final playing = Services.i.player.playing;
    if (playing && !reduce) {
      _stepTimer?.cancel();
      _stepTimer = null;
      if (!_ticker.isActive) {
        _last = Duration.zero;
        _ticker.start();
      }
    } else {
      if (_ticker.isActive) _ticker.stop();
      _stepTimer ??= Timer.periodic(
        const Duration(milliseconds: 250),
        (_) => _update(250),
      );
      _update(250);
    }
  }

  void _tick(Duration elapsed) {
    final dt = _last == Duration.zero
        ? 16.0
        : (elapsed - _last).inMicroseconds / 1000;
    _last = elapsed;
    _update(dt);
    if (!Services.i.player.playing) _sync();
  }

  void _update(double dtMs) {
    if (!mounted) return;
    final p = Services.i.player;
    final d = p.duration?.inMilliseconds ?? 0;
    final shown = _smooth.step(
      targetMs: p.clock.nowMs.toDouble(),
      dtMs: dtMs,
      playing: p.playing,
    );
    final v = d <= 0 ? 0.0 : (shown / d).clamp(0.0, 1.0);
    if ((v - _v).abs() > 0.0005) setState(() => _v = v);
  }

  @override
  void dispose() {
    _disposed = true;
    _ticker.dispose();
    _stepTimer?.cancel();
    _sub?.cancel();
    Services.i.player.current.removeListener(_onSong);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(2),
      child: LinearProgressIndicator(
        value: _v,
        minHeight: 3,
        backgroundColor: widget.color.withValues(alpha: 0.18),
        color: widget.color.withValues(alpha: 0.92),
      ),
    );
  }
}
