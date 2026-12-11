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
import 'package:musify/ongaku/tv/tv_focus.dart';
import 'package:musify/ongaku/tv/tv_mode.dart';
import 'package:musify/ongaku/widgets/glass.dart';
import 'package:musify/ongaku/widgets/ongaku_mini_player.dart'
    show OngakuMiniPlayer;

/// Breeze 3.0: the app shell on a TV (10-foot layout). A glass side rail on
/// the left (Accueil, Explorer, Bibliothèque, Recherche, then À l'écoute and
/// Paramètres), the page beside it within the TV's safe area, and the mini
/// player floating at the bottom of the page. Everything is reached with the
/// remote's arrows; the rail is focused at start.
///
/// Back: closes Settings, then brings the remote to the rail, then goes to
/// Accueil, then leaves the app (pages pushed in a tab go back first, as on
/// a phone).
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
  final bool hasMiniPlayer;

  static const double railWidth = 212;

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

  /// The tabs' entries, to bring the remote back to the current one.
  final _tabNodes = <int, FocusNode>{};

  FocusNode _tabNode(int branch) =>
      _tabNodes[branch] ??= FocusNode(debugLabel: 'Breeze TV tab $branch');

  @override
  void initState() {
    super.initState();
    // A TV never turns: no portrait lock from the phone shell.
    SystemChrome.setPreferredOrientations(const <DeviceOrientation>[]);
    SchedulerBinding.instance.addPostFrameCallback((_) => _ensureFocus());
  }

  /// The remote always has something selected: the current tab's entry
  /// when nothing else is (at start, or after the route took the focus
  /// back to itself).
  void _ensureFocus() {
    if (!mounted) return;
    final focused = FocusManager.instance.primaryFocus;
    if (focused == null || focused is FocusScopeNode) {
      _tabNode(widget.selected).requestFocus();
    }
  }

  @override
  void didUpdateWidget(BreezeTvShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    SchedulerBinding.instance.addPostFrameCallback((_) => _ensureFocus());
  }

  @override
  void dispose() {
    _rail.dispose();
    for (final node in _tabNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  int get _current => widget.shell.currentIndex;

  void _back() {
    if (_current == OndeaBranch.settings) {
      ondeaCloseSettings(context);
    } else if (!_rail.hasFocus) {
      _tabNode(widget.selected).requestFocus();
    } else if (_current != OndeaBranch.home) {
      widget.onSelected(OndeaBranch.home);
    } else {
      SystemNavigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final settings = _current == OndeaBranch.settings;
    final strings = NavigationStrings.of(context);
    final bottom = widget.hasMiniPlayer
        ? 16 + OngakuMiniPlayer.height + BreezeTv.safeVertical
        : BreezeTv.safeVertical;
    final pagePadding = EdgeInsets.only(
      top: BreezeTv.safeVertical,
      bottom: bottom,
    );

    // A traversal group, not a focus scope: the arrows must be able to
    // leave the rail for the page and come back.
    final rail = Focus(
      focusNode: _rail,
      child: FocusTraversalGroup(
        child: _TvRail(
          children: [
            for (final tab in widget.tabs)
              _TvRailItem(
                key: ValueKey('breeze-tv-tab-${tab.branch}'),
                focusNode: _tabNode(tab.branch),
                icon: tab.branch == widget.selected && !settings
                    ? tab.selectedIcon
                    : tab.icon,
                label: tab.label,
                selected: tab.branch == widget.selected && !settings,
                autofocus: tab.branch == widget.selected,
                onTap: () => widget.onSelected(tab.branch),
              ),
            const Spacer(),
            if (widget.hasMiniPlayer)
              _TvRailItem(
                key: const ValueKey('breeze-tv-now-playing'),
                icon: Icons.graphic_eq_rounded,
                label: TvStrings.of(context).nowPlaying,
                onTap: () => openOngakuNowPlaying(context),
              ),
            _TvRailItem(
              key: const ValueKey('breeze-tv-settings'),
              icon: Icons.settings_rounded,
              label: strings.settings,
              selected: settings,
              onTap: () => settings
                  ? ondeaCloseSettings(context)
                  : ondeaOpenSettings(context),
            ),
          ],
        ),
      ),
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        body: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                BreezeTv.safeHorizontal - 16 + media.padding.left,
                BreezeTv.safeVertical,
                8,
                BreezeTv.safeVertical,
              ),
              child: SizedBox(width: BreezeTvShell.railWidth, child: rail),
            ),
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(
                    right: BreezeTv.safeHorizontal - 24,
                    child: FocusTraversalGroup(
                      child: MediaQuery(
                        data: media.copyWith(
                          padding: pagePadding,
                          viewPadding: pagePadding,
                        ),
                        child: widget.shell,
                      ),
                    ),
                  ),
                  if (widget.hasMiniPlayer && !settings)
                    Positioned(
                      left: 16,
                      right: BreezeTv.safeHorizontal,
                      bottom: BreezeTv.safeVertical,
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 640),
                          child: BreezeTvFocusable(
                            onTap: () => openOngakuNowPlaying(context),
                            child: const OndeaMiniPlayerPill(),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The rail itself: a column of entries on a pane of glass.
class _TvRail extends StatelessWidget {
  const _TvRail({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return GlassSurface(
      blur: false,
      borderRadius: 28,
      // Scrolls only when a very large system text makes it taller than
      // the screen.
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: (constraints.maxHeight - 28).clamp(0, double.infinity),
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
    );
  }
}

/// One entry of the rail: icon and label; the selected tab in the theme's
/// colour on a light tint. The remote's ring (BreezeTvLayer) shows which
/// one is under the remote.
class _TvRailItem extends StatelessWidget {
  const _TvRailItem({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.selected = false,
    this.autofocus = false,
    this.focusNode,
  });

  final FocusNode? focusNode;
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool selected;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final color = selected
        ? colorScheme.primary
        : colorScheme.onSurface.withValues(alpha: 0.78);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        excludeSemantics: true,
        child: FocusableActionDetector(
          focusNode: focusNode,
          autofocus: autofocus,
          mouseCursor: SystemMouseCursors.click,
          actions: <Type, Action<Intent>>{
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                onTap();
                return null;
              },
            ),
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: AnimatedContainer(
              duration: OngakuMotion.quick,
              curve: OngakuMotion.curve,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: BoxDecoration(
                color: selected
                    ? colorScheme.primary.withValues(alpha: 0.16)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  Icon(icon, size: 26, color: color),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        color: color,
                        fontSize: 17,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
