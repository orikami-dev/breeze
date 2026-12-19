/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/l10n/navigation_strings.dart';
import 'package:musify/ongaku/l10n/tv_strings.dart';
import 'package:musify/ongaku/navigation/ondea_bars.dart';
import 'package:musify/ongaku/navigation/ondea_navigation.dart';
import 'package:musify/ongaku/screens/ongaku_now_playing_page.dart'
    show openOngakuNowPlaying;
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/tv/tv_motion.dart';
import 'package:musify/ongaku/tv/tv_settings.dart' show BreezeTvBack;
import 'package:musify/ongaku/tv/tv_widgets.dart';
import 'package:musify/ongaku/widgets/glass.dart';

/// Breeze 3.0: the app shell on a TV (10-foot layout).
///
/// tv10: a slim rail of icons on the left (Accueil, Explorer, Bibliothèque,
/// Recherche, then « À l'écoute » while something plays, and Paramètres)
/// that opens with its labels over the page only while it has the remote,
/// like the TV apps of YouTube or Netflix: the page keeps the whole width
/// for its rows and its hero, and the rail is one press of Left away (a
/// row of tabs at the top would take the hero's place and scroll away with
/// it). No mini player: what plays is the hero of Accueil and the rail's
/// « À l'écoute ».
///
/// The remote starts in the page (its hero). OK on an entry opens it and
/// gives the remote to the page; Right goes back to the page.
///
/// Back: a page's own step first (Settings' rows to its categories), then
/// Settings closes, then the remote goes to the rail, then Accueil, then
/// the app closes (pages pushed in a tab, sheets and the player go back
/// first, as on a phone).
class BreezeTvShell extends StatefulWidget {
  const BreezeTvShell({
    super.key,
    required this.shell,
    required this.tabs,
    required this.selected,
    required this.onSelected,
    required this.hasMiniPlayer,
  });

  final StatefulNavigationShell shell;
  final List<OndeaTab> tabs;
  final int selected;
  final ValueChanged<int> onSelected;

  /// Something plays: « À l'écoute » shows in the rail.
  final bool hasMiniPlayer;

  /// Width of the rail, closed and open.
  static const double railWidth = 72;
  static const double railOpenWidth = 224;

  /// Breeze 3.1.1: room inside the rail around its entries. The rail's
  /// glass starts this much before the safe area, so its entries (what the
  /// remote selects) start right on it.
  static const double railInset = 12;

  /// Space between the rail and the pages.
  static const double railGap = 8;

  @override
  State<BreezeTvShell> createState() => _BreezeTvShellState();
}

class _BreezeTvShellState extends State<BreezeTvShell> {
  /// Holds the rail's entries: has focus while one of them has it.
  final _rail = FocusNode(
    debugLabel: 'Breeze TV rail',
    canRequestFocus: false,
    skipTraversal: true,
  );

  /// Holds the pages: the remote comes back to where it was in them.
  final _content = FocusScopeNode(debugLabel: 'Breeze TV content');

  final _tabNodes = <int, FocusNode>{};
  final _nowPlaying = FocusNode(debugLabel: 'Breeze TV rail now playing');
  final _settings = FocusNode(debugLabel: 'Breeze TV rail settings');

  final _open = ValueNotifier<bool>(false);

  FocusNode _tabNode(int branch) =>
      _tabNodes[branch] ??= FocusNode(debugLabel: 'Breeze TV tab $branch');

  @override
  void initState() {
    super.initState();
    // A TV never turns: no portrait lock from the phone shell.
    SystemChrome.setPreferredOrientations(const <DeviceOrientation>[]);
    _rail.addListener(_railFocus);
    SchedulerBinding.instance.addPostFrameCallback((_) => _ensureFocus());
  }

  void _railFocus() => _open.value = _rail.hasFocus;

  /// The remote always has something selected: the page's, else the
  /// current tab's entry.
  void _ensureFocus() {
    if (!mounted) return;
    final focused = FocusManager.instance.primaryFocus;
    if (focused == null || focused is FocusScopeNode) _focusContent();
  }

  @override
  void didUpdateWidget(BreezeTvShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    SchedulerBinding.instance.addPostFrameCallback((_) => _ensureFocus());
  }

  @override
  void dispose() {
    _rail
      ..removeListener(_railFocus)
      ..dispose();
    _content.dispose();
    _nowPlaying.dispose();
    _settings.dispose();
    _open.dispose();
    for (final node in _tabNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  int get _current => widget.shell.currentIndex;
  bool get _inSettings => _current == OndeaBranch.settings;

  /// The entries of the rail, top to bottom.
  List<FocusNode> get _entries => [
    for (final tab in widget.tabs) _tabNode(tab.branch),
    if (widget.hasMiniPlayer) _nowPlaying,
    _settings,
  ];

  FocusNode get _currentEntry =>
      _inSettings ? _settings : _tabNode(widget.selected);

  void _openRail() => _currentEntry.requestFocus();

  /// Gives the remote to the page in view: where it was, else its first
  /// row (a TV page), else its first focusable widget (a pushed page).
  void _focusContent() {
    if (!mounted) return;
    if (BreezeTvPage.focusVisible()) return;
    _content.requestFocus();
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (BreezeTvPage.focusVisible()) return;
      final focused = FocusManager.instance.primaryFocus;
      if (focused != null && focused is! FocusScopeNode) return;
      final first = breezeTvFirstFocus(_content);
      if (first != null) {
        first.requestFocus();
      } else {
        // An empty page: the rail keeps the remote.
        _openRail();
      }
    });
  }

  void _select(int branch) {
    widget.onSelected(branch);
    SchedulerBinding.instance.addPostFrameCallback((_) => _focusContent());
  }

  void _toggleSettings() {
    if (_inSettings) {
      ondeaCloseSettings(context);
    } else {
      ondeaOpenSettings(context);
    }
    SchedulerBinding.instance.addPostFrameCallback((_) => _focusContent());
  }

  void _back() {
    if (BreezeTvBack.handle()) return;
    if (_inSettings) {
      ondeaCloseSettings(context);
      SchedulerBinding.instance.addPostFrameCallback((_) => _focusContent());
    } else if (!_rail.hasFocus) {
      _openRail();
    } else if (_current != OndeaBranch.home) {
      widget.onSelected(OndeaBranch.home);
      _tabNode(OndeaBranch.home).requestFocus();
    } else {
      SystemNavigator.pop();
    }
  }

  KeyEventResult _onRailKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final entries = _entries;
    final at = entries.indexWhere((n) => n.hasPrimaryFocus);
    if (at < 0) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.arrowDown) {
      if (at < entries.length - 1) entries[at + 1].requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      if (at > 0) entries[at - 1].requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      _focusContent();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) return KeyEventResult.handled;
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final strings = NavigationStrings.of(context);
    final settings = _inSettings;
    // Breeze 3.1.1: the TV's safe area (BreezeTvLayer puts it in the
    // screen's insets): the rail's entries and the pages stay inside it,
    // only the background goes to the edges.
    final safe = media.padding;
    final railLeft = safe.left - BreezeTvShell.railInset;
    final contentStart =
        railLeft + BreezeTvShell.railWidth + BreezeTvShell.railGap;

    final rail = Focus(
      focusNode: _rail,
      onKeyEvent: _onRailKey,
      child: FocusTraversalGroup(
        child: ValueListenableBuilder<bool>(
          valueListenable: _open,
          builder: (context, open, _) => _TvRail(
            open: open,
            children: [
              for (final tab in widget.tabs)
                _TvRailItem(
                  key: ValueKey('breeze-tv-tab-${tab.branch}'),
                  focusNode: _tabNode(tab.branch),
                  open: open,
                  icon: tab.branch == widget.selected && !settings
                      ? tab.selectedIcon
                      : tab.icon,
                  label: tab.label,
                  selected: tab.branch == widget.selected && !settings,
                  onTap: () => _select(tab.branch),
                ),
              const Spacer(),
              if (widget.hasMiniPlayer)
                _TvRailItem(
                  key: const ValueKey('breeze-tv-now-playing'),
                  focusNode: _nowPlaying,
                  open: open,
                  icon: Icons.graphic_eq_rounded,
                  label: TvStrings.of(context).nowPlaying,
                  onTap: () => openOngakuNowPlaying(context),
                ),
              _TvRailItem(
                key: const ValueKey('breeze-tv-settings'),
                focusNode: _settings,
                open: open,
                icon: Icons.settings_rounded,
                label: strings.settings,
                selected: settings,
                onTap: _toggleSettings,
              ),
            ],
          ),
        ),
      ),
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        body: BreezeTvNavigation(
          onRail: _openRail,
          child: Stack(
            children: [
              // Every page of every tab (the TV pages, Settings, a phone
              // page opened from them) lies in the safe area and is cut at
              // its edges: nothing of it is drawn where a TV may crop.
              Positioned.fill(
                left: contentStart,
                top: safe.top,
                right: safe.right,
                bottom: safe.bottom,
                child: FocusScope(
                  node: _content,
                  child: ClipRect(
                    child: MediaQuery(
                      data: media.copyWith(
                        padding: EdgeInsets.zero,
                        viewPadding: EdgeInsets.zero,
                      ),
                      child: widget.shell,
                    ),
                  ),
                ),
              ),
              // The open rail darkens the page beside it a little (at once:
              // no fade of a layer as large as the screen on a TV).
              Positioned.fill(
                child: IgnorePointer(
                  child: ValueListenableBuilder<bool>(
                    valueListenable: _open,
                    builder: (context, open, _) => Opacity(
                      opacity: open ? 1 : 0,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              Theme.of(context).colorScheme.surface
                                  .withValues(alpha: 0.92),
                              Theme.of(context).colorScheme.surface
                                  .withValues(alpha: 0),
                            ],
                            stops: const [0.25, 0.7],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: railLeft,
                top: safe.top,
                bottom: safe.bottom,
                child: rail,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The first focusable widget of [scope], top to bottom and left to right
/// (a page pushed in a tab, a sheet), or null.
FocusNode? breezeTvFirstFocus(FocusNode scope) {
  final nodes = [
    for (final node in scope.traversalDescendants)
      if (node.canRequestFocus &&
          node is! FocusScopeNode &&
          node.context != null)
        node,
  ];
  if (nodes.isEmpty) return null;
  Rect rectOf(FocusNode node) {
    try {
      return node.rect;
    } on Object {
      return Rect.zero;
    }
  }

  nodes.sort((a, b) {
    final ra = rectOf(a);
    final rb = rectOf(b);
    final dy = ra.top.compareTo(rb.top);
    return dy != 0 ? dy : ra.left.compareTo(rb.left);
  });
  return nodes.first;
}

/// The rail itself: a slim column of icons on a pane of glass, which widens
/// with the labels while it has the remote.
class _TvRail extends StatelessWidget {
  const _TvRail({required this.open, required this.children});

  final bool open;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      // Breeze 3.1.1: a short widening (it lies over the page, which is
      // not laid out again).
      duration: BreezeTvMotion.pageIn,
      curve: OngakuMotion.curve,
      width: open ? BreezeTvShell.railOpenWidth : BreezeTvShell.railWidth,
      // An opaque backing: the open rail lies over the page, whose titles
      // must not show through its labels.
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(26),
      ),
      child: GlassSurface(
        blur: false,
        borderRadius: 26,
        showShadow: false,
        // Scrolls only when a very large system text makes it taller than
        // the screen.
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: const EdgeInsets.symmetric(
              horizontal: BreezeTvShell.railInset,
              vertical: 14,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: (constraints.maxHeight - 32).clamp(
                  0,
                  double.infinity,
                ),
              ),
              child: IntrinsicHeight(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: children,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One entry of the rail: its icon, and its label while the rail is open.
/// The current tab is in the theme's colour with a dot; the entry under
/// the remote fills with that colour.
class _TvRailItem extends StatelessWidget {
  const _TvRailItem({
    super.key,
    required this.focusNode,
    required this.open,
    required this.icon,
    required this.label,
    required this.onTap,
    this.selected = false,
  });

  final FocusNode focusNode;
  final bool open;
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: BreezeTvPressable(
        focusNode: focusNode,
        onTap: onTap,
        semanticLabel: label,
        builder: (context, focused) {
          final color = focused
              ? colorScheme.onPrimary
              : selected
              ? colorScheme.primary
              : colorScheme.onSurface.withValues(alpha: 0.72);
          // Breeze 3.1.1: the colour changes at once, no shadow.
          return Container(
            height: 48,
            decoration: BoxDecoration(
              color: focused
                  ? colorScheme.primary
                  : selected
                  ? colorScheme.primary.withValues(alpha: 0.14)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(24),
            ),
            child: ClipRect(
              child: OverflowBox(
                alignment: Alignment.centerLeft,
                minWidth: 0,
                maxWidth:
                    BreezeTvShell.railOpenWidth - 2 * BreezeTvShell.railInset,
                child: Row(
                  children: [
                    SizedBox(
                      width:
                          BreezeTvShell.railWidth - 2 * BreezeTvShell.railInset,
                      child: Icon(icon, size: 24, color: color),
                    ),
                    Expanded(
                      child: Opacity(
                        opacity: open ? 1 : 0,
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Inter',
                            color: color,
                            fontSize: 16,
                            fontWeight: selected || focused
                                ? FontWeight.w700
                                : FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
