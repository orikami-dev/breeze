/*
 *     Ongaku — an Apple Music style edition of Musify.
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
import 'package:musify/main.dart';
import 'package:musify/ongaku/bibliotheque/ongaku_import.dart';
import 'package:musify/ongaku/bibliotheque/song_selection.dart';
import 'package:musify/ongaku/navigation/ondea_bars.dart';
import 'package:musify/ongaku/navigation/ondea_navigation.dart';
import 'package:musify/ongaku/screens/ongaku_logs_page.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/tv/tv_mode.dart';
import 'package:musify/ongaku/tv/tv_shell.dart';
import 'package:musify/ongaku/widgets/ongaku_mini_player.dart'
    show OngakuMiniPlayer;
import 'package:musify/services/settings_manager.dart';
import 'package:musify/utilities/flutter_bottom_sheet.dart'
    show closeCurrentBottomSheet;

/// App shell replacing upstream's BottomNavigationPage (Ondéa 2.0):
///
/// * Tabs: Accueil, Explorer, Bibliothèque, Recherche (hidden offline).
///   Settings is no longer a tab: the round button on the Home title opens
///   it over the current tab (its branch and `/settings/...` links stay).
/// * Phone / folded cover screen: the mini player floats as a glass pill
///   above the tab pill, both over the page, which runs under them. The app
///   stays in portrait there.
/// * Landscape (tablet, open foldable turned, desktop): the tab pill floats
///   at the top and the mini player at the bottom, over the page; the
///   player opens as the existing side panel.
/// * Tapping the current tab again goes back to its first page, then to the
///   top of that page.
///
/// Branch indexes: upstream's 0 home, 1 search, 2 library, 3 settings, then
/// Ondéa's 4 explore and Breeze's 5 radios, on a TV (`OndeaBranch`).
class OngakuShell extends StatefulWidget {
  const OngakuShell({required this.child, super.key});

  final StatefulNavigationShell child;

  @override
  State<OngakuShell> createState() => _OngakuShellState();
}

class _OngakuShellState extends State<OngakuShell> {
  late final _miniPlayerVisibility = audioHandler.mediaItem
      .map((mediaItem) => mediaItem != null)
      .distinct();

  bool? _previousOfflineMode;
  bool? _portraitOnly;

  @override
  void initState() {
    super.initState();
    // After a crash that closed the app, offer to export the logs.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted) ongakuOfferLogsAfterCrash(context);
      // Breeze: at the first launch, offer to bring Ongaku's library.
      if (mounted) breezeOfferOngakuImport(context);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The folded cover screen is too small for landscape; open, anything goes.
    // Breeze 3.0: a TV (960 x 540) is never locked in portrait.
    final portraitOnly =
        MediaQuery.sizeOf(context).shortestSide < 600 && !BreezeTv.active.value;
    if (portraitOnly != _portraitOnly) {
      _portraitOnly = portraitOnly;
      SystemChrome.setPreferredOrientations(
        portraitOnly
            ? const [DeviceOrientation.portraitUp]
            : const <DeviceOrientation>[],
      );
    }
  }

  int get _current => widget.child.currentIndex;

  /// The tab lit in the bar: Settings keeps the tab it was opened from.
  int get _selectedTab {
    if (_current != OndeaBranch.settings) OndeaNav.lastTab = _current;
    return OndeaNav.lastTab;
  }

  @override
  Widget build(BuildContext context) {
    // Breeze 3.0: on a TV, the 10-foot shell (lib/ongaku/tv/).
    return ValueListenableBuilder<bool>(
      valueListenable: BreezeTv.active,
      builder: (context, tv, _) => tv ? _tv() : _touch(),
    );
  }

  Widget _tv() {
    return ValueListenableBuilder<bool>(
      valueListenable: offlineMode,
      builder: (context, isOfflineMode, _) {
        if (_previousOfflineMode != null &&
            _previousOfflineMode != isOfflineMode) {
          SchedulerBinding.instance.addPostFrameCallback((_) {
            _handleOfflineModeChange(isOfflineMode);
          });
        }
        _previousOfflineMode = isOfflineMode;
        return StreamBuilder<bool>(
          stream: _miniPlayerVisibility,
          initialData: audioHandler.mediaItem.valueOrNull != null,
          builder: (context, snapshot) => BreezeTvShell(
            shell: widget.child,
            tabs: breezeTvTabs(context, offline: isOfflineMode),
            selected: _selectedTab,
            onSelected: _goToBranch,
            hasMiniPlayer: snapshot.data ?? false,
          ),
        );
      },
    );
  }

  Widget _touch() {
    return PopScope(
      canPop: _current == OndeaBranch.home,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_current == OndeaBranch.settings) {
          ondeaCloseSettings(context);
        } else if (_current != OndeaBranch.home) {
          widget.child.goBranch(OndeaBranch.home);
        } else {
          SystemNavigator.pop();
        }
      },
      child: ValueListenableBuilder<bool>(
        valueListenable: offlineMode,
        builder: (context, isOfflineMode, _) {
          if (_previousOfflineMode != null &&
              _previousOfflineMode != isOfflineMode) {
            SchedulerBinding.instance.addPostFrameCallback((_) {
              _handleOfflineModeChange(isOfflineMode);
            });
          }
          _previousOfflineMode = isOfflineMode;

          return StreamBuilder<bool>(
            stream: _miniPlayerVisibility,
            initialData: audioHandler.mediaItem.valueOrNull != null,
            builder: (context, snapshot) {
              final hasMiniPlayer = snapshot.data ?? false;
              final tabs = ondeaTabs(context, offline: isOfflineMode);
              // Ondéa: the tab pill sits at the bottom in portrait and at
              // the top in landscape (tablets, open foldables).
              final screen = MediaQuery.sizeOf(context);
              // Breeze 2.3: while songs are selected, the selection bar
              // stands in for the dock and the mini player.
              return ValueListenableBuilder<bool>(
                valueListenable: ondeaSelecting,
                builder: (context, selecting, _) {
                  _selecting = selecting;
                  return screen.width > screen.height
                      ? _landscape(tabs, hasMiniPlayer)
                      : _phone(tabs, hasMiniPlayer);
                },
              );
            },
          );
        },
      ),
    );
  }

  /// Breeze 2.2.1: Settings and its pages are full pages: no dock and no
  /// mini player over them.
  bool get _fullPage => _current == OndeaBranch.settings || _selecting;

  bool _selecting = false;
  bool _wasSettings = false;

  @override
  void didUpdateWidget(OngakuShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Another tab: a selection left behind would keep the bars hidden.
    if (_current != _shownBranch) {
      _shownBranch = _current;
      if (ondeaSelecting.value) {
        SchedulerBinding.instance.addPostFrameCallback(
          (_) => ondeaLeaveSelection(),
        );
      }
    }
  }

  late int _shownBranch = _current;

  Widget _phone(List<OndeaTab> tabs, bool hasMiniPlayer) {
    // Settings takes the bars away at once, as before; the selection fades
    // them.
    final settings = _current == OndeaBranch.settings;
    final instant = settings || _wasSettings;
    _wasSettings = settings;
    return Scaffold(
      // The pages run under the floating glass pills, in every theme. The
      // bars' height is their bottom inset: each page keeps that much room
      // at its end (OndeaBottomInset, or Musify's MiniPlayerBottomSpace).
      extendBody: true,
      body: widget.child,
      // Breeze 2.3: the bars fade out for the selection bar and back (a
      // box of the system inset's height keeps that inset for the page).
      bottomNavigationBar: AnimatedSwitcher(
        duration: instant ? Duration.zero : OngakuMotion.quick,
        child: _fullPage
            ? SizedBox(
                key: const ValueKey('no-bars'),
                height: MediaQuery.paddingOf(context).bottom,
              )
            : OndeaPhoneBar(
                key: const ValueKey('bars'),
                tabs: tabs,
                selected: _selectedTab,
                onSelected: _goToBranch,
                hasMiniPlayer: hasMiniPlayer,
              ),
      ),
    );
  }

  /// Landscape: the tab pill floats at the top and the mini player at the
  /// bottom, over the page, which runs under both (its insets are theirs).
  Widget _landscape(List<OndeaTab> tabs, bool hasMiniPlayer) {
    final media = MediaQuery.of(context);
    final padding = media.padding;
    // Breeze 2.2.1: with the keyboard up there is too little height left in
    // landscape, so the dock and the mini player step aside and the field
    // being typed in stays in view. The page keeps its place in the tree
    // (first child of the stack), so it keeps its state and its focus.
    final bare = _fullPage || media.viewInsets.bottom > 0;
    hasMiniPlayer = hasMiniPlayer && !bare;
    final top = bare ? padding.top : padding.top + 8 + OndeaPillDock.height + 4;
    final bottom = hasMiniPlayer
        ? 6 + OngakuMiniPlayer.height + 10 + padding.bottom
        : padding.bottom;
    EdgeInsets inset(EdgeInsets insets) =>
        insets.copyWith(top: top, bottom: bottom);
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(
            child: MediaQuery(
              data: media.copyWith(
                padding: inset(media.padding),
                viewPadding: inset(media.viewPadding),
              ),
              child: widget.child,
            ),
          ),
          if (!bare)
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: top + 20,
              child: const OndeaGlassScrim(atTop: true),
            ),
          if (!bare)
            Positioned(
              left: 20 + padding.left,
              right: 20 + padding.right,
              top: padding.top + 8,
              child: Center(
                child: OndeaPillDock(
                  tabs: tabs,
                  selected: _selectedTab,
                  onSelected: _goToBranch,
                ),
              ),
            ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: AnimatedSize(
              duration: OngakuMotion.medium,
              curve: OngakuMotion.curve,
              alignment: Alignment.bottomCenter,
              child: hasMiniPlayer
                  ? Stack(
                      children: [
                        const Positioned(
                          left: 0,
                          right: 0,
                          top: -20,
                          bottom: 0,
                          child: OndeaGlassScrim(),
                        ),
                        Padding(
                          padding: EdgeInsets.fromLTRB(
                            20 + padding.left,
                            6,
                            20 + padding.right,
                            10 + padding.bottom,
                          ),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 640),
                              child: const OndeaMiniPlayerPill(),
                            ),
                          ),
                        ),
                      ],
                    )
                  : const SizedBox(width: double.infinity),
            ),
          ),
        ],
      ),
    );
  }

  void _handleOfflineModeChange(bool isOfflineMode) {
    if (!mounted) return;
    final currentRoute = GoRouterState.of(context).matchedLocation;
    if (isOfflineMode &&
        (currentRoute.startsWith('/search') ||
            currentRoute.startsWith(breezeRadiosPath))) {
      widget.child.goBranch(OndeaBranch.home);
    }
  }

  void _goToBranch(int branch) {
    closeCurrentBottomSheet();
    HapticFeedback.selectionClick();

    if (branch != _current) {
      widget.child.goBranch(branch);
      return;
    }
    // Tapping the current tab again: back to its first page, then to the
    // top of that page.
    final navigator = widget.child.route.branches[branch].navigatorKey;
    if (navigator.currentState?.canPop() ?? false) {
      widget.child.goBranch(branch, initialLocation: true);
    } else {
      ondeaScrollToTop(navigator.currentContext);
    }
  }
}
