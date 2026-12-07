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
import 'package:musify/ongaku/layout/adaptive.dart';
import 'package:musify/ongaku/navigation/ondea_bars.dart';
import 'package:musify/ongaku/navigation/ondea_navigation.dart';
import 'package:musify/ongaku/screens/ongaku_logs_page.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/utilities/flutter_bottom_sheet.dart'
    show closeCurrentBottomSheet;

/// App shell replacing upstream's BottomNavigationPage (Ondéa 2.0):
///
/// * Tabs: Accueil, Explorer, Bibliothèque, Recherche (hidden offline).
///   Settings is no longer a tab: the round button on the Home title opens
///   it over the current tab (its branch and `/settings/...` links stay).
/// * Phone / folded cover screen: the mini player floats as a glass pill
///   above the tab bar. The app stays in portrait there.
/// * Open foldable, tablet, desktop: the tabs move to a rail on the left and
///   the pill floats at the bottom of the page; the player opens as the
///   existing side panel.
/// * Tapping the current tab again goes back to its first page, then to the
///   top of that page.
///
/// Branch indexes: upstream's 0 home, 1 search, 2 library, 3 settings, then
/// Ondéa's 4 explore (`OndeaBranch`).
class OngakuShell extends StatefulWidget {
  const OngakuShell({required this.child, super.key});

  final StatefulNavigationShell child;

  /// Bar colour shared with the player panel edges and the system bars.
  static Color barColor(ColorScheme colorScheme) => ondeaBarColor(colorScheme);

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
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The folded cover screen is too small for landscape; open, anything goes.
    final portraitOnly = MediaQuery.sizeOf(context).shortestSide < 600;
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
              final size = windowSizeOf(context);
              return size == WindowSize.compact
                  ? _phone(tabs, hasMiniPlayer)
                  : _wide(tabs, hasMiniPlayer, size);
            },
          );
        },
      ),
    );
  }

  Widget _phone(List<OndeaTab> tabs, bool hasMiniPlayer) {
    return Scaffold(
      body: widget.child,
      bottomNavigationBar: OndeaPhoneBar(
        tabs: tabs,
        selected: _selectedTab,
        onSelected: _goToBranch,
        hasMiniPlayer: hasMiniPlayer,
      ),
    );
  }

  Widget _wide(List<OndeaTab> tabs, bool hasMiniPlayer, WindowSize size) {
    final padding = MediaQuery.paddingOf(context);
    return Scaffold(
      body: Row(
        children: [
          OndeaSideRail(
            tabs: tabs,
            selected: _selectedTab,
            onSelected: _goToBranch,
            windowSize: size,
          ),
          Expanded(
            child: Column(
              children: [
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      // Pages measure the space they really have: the rail
                      // takes the left inset and part of the width, the
                      // pill the bottom inset.
                      final media = MediaQuery.of(context);
                      EdgeInsets trim(EdgeInsets insets) => insets.copyWith(
                        left: 0,
                        bottom: hasMiniPlayer ? 0 : insets.bottom,
                      );
                      return MediaQuery(
                        data: media.copyWith(
                          size: Size(constraints.maxWidth, media.size.height),
                          padding: trim(media.padding),
                          viewPadding: trim(media.viewPadding),
                        ),
                        child: widget.child,
                      );
                    },
                  ),
                ),
                AnimatedSize(
                  duration: OngakuMotion.medium,
                  curve: OngakuMotion.curve,
                  alignment: Alignment.bottomCenter,
                  child: hasMiniPlayer
                      ? Padding(
                          padding: EdgeInsets.fromLTRB(
                            20,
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
                        )
                      : const SizedBox(width: double.infinity),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _handleOfflineModeChange(bool isOfflineMode) {
    if (!mounted) return;
    final currentRoute = GoRouterState.of(context).matchedLocation;
    if (isOfflineMode && currentRoute.startsWith('/search')) {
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
