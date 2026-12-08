/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/l10n/navigation_strings.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/widgets/glass_motion.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/utilities/flutter_bottom_sheet.dart'
    show closeCurrentBottomSheet;

/// Branch indexes of the shell route. Upstream's four come first so their
/// indexes never move; Explore is added after them. Settings keeps its
/// branch (every `/settings/...` link still works) but is no longer a tab:
/// it opens from the round button on the Home title.
abstract final class OndeaBranch {
  static const home = 0;
  static const search = 1;
  static const library = 2;
  static const settings = 3;
  static const explore = 4;
}

/// Root of the Explore tab.
const ondeaExplorePath = '/explore';

/// Remembers the tab Settings was opened from, so closing it goes back there
/// and the bar keeps that tab lit meanwhile.
abstract final class OndeaNav {
  static int lastTab = OndeaBranch.home;
}

/// Opens Settings over the current tab, like a pushed page.
void ondeaOpenSettings(BuildContext context) {
  closeCurrentBottomSheet();
  HapticFeedback.selectionClick();
  final shell = StatefulNavigationShell.maybeOf(context);
  if (shell == null) {
    context.go('/settings');
    return;
  }
  if (shell.currentIndex != OndeaBranch.settings) {
    OndeaNav.lastTab = shell.currentIndex;
  }
  shell.goBranch(OndeaBranch.settings, initialLocation: true);
}

/// Closes Settings, back to the tab it was opened from.
void ondeaCloseSettings(BuildContext context) {
  HapticFeedback.selectionClick();
  final shell = StatefulNavigationShell.maybeOf(context);
  final target = OndeaNav.lastTab == OndeaBranch.settings
      ? OndeaBranch.home
      : OndeaNav.lastTab;
  if (shell == null) {
    context.go('/home');
    return;
  }
  shell.goBranch(target);
}

/// Scrolls the first vertical list under [root] back to the top. Returns
/// false when there is none or it is already there.
bool ondeaScrollToTop(BuildContext? root) {
  if (root is! Element) return false;
  ScrollableState? found;
  void visit(Element element) {
    if (found != null) return;
    if (element is StatefulElement && element.state is ScrollableState) {
      final state = element.state as ScrollableState;
      if (axisDirectionToAxis(state.axisDirection) == Axis.vertical) {
        found = state;
        return;
      }
    }
    element.visitChildElements(visit);
  }

  root.visitChildElements(visit);
  final position = found?.position;
  if (position == null || !position.hasPixels) return false;
  if (position.pixels <= position.minScrollExtent + 0.5) return false;
  position.animateTo(
    position.minScrollExtent,
    duration: OngakuMotion.slow,
    curve: OngakuMotion.curve,
  );
  return true;
}

/// Hosts the branch navigators: the new tab fades in over the old one;
/// Settings slides in from the right like a pushed page and slides back out
/// when it closes. Inactive branches stay alive but offstage, without
/// tickers, like go_router's indexed stack.
class OndeaBranchContainer extends StatefulWidget {
  const OndeaBranchContainer({
    super.key,
    required this.currentIndex,
    required this.children,
  });

  final int currentIndex;
  final List<Widget> children;

  @override
  State<OndeaBranchContainer> createState() => _OndeaBranchContainerState();
}

class _OndeaBranchContainerState extends State<OndeaBranchContainer>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: OngakuMotion.quick,
    value: 1,
  );
  int? _previous;

  @override
  void didUpdateWidget(OndeaBranchContainer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentIndex != widget.currentIndex) {
      _previous = oldWidget.currentIndex;
      final settings =
          widget.currentIndex == OndeaBranch.settings ||
          _previous == OndeaBranch.settings;
      _controller.duration = settings ? OngakuMotion.slow : OngakuMotion.quick;
      _controller.forward(from: 0).whenCompleteOrCancel(() {
        if (mounted) setState(() => _previous = null);
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.currentIndex;
    final previous = _previous;
    final opening = current == OndeaBranch.settings;
    final closing = previous == OndeaBranch.settings;
    final curved = CurvedAnimation(
      parent: _controller,
      curve: OngakuMotion.curve,
      reverseCurve: OngakuMotion.curveIn,
    );

    Widget slot(int index) {
      final child = widget.children[index];
      final isCurrent = index == current;
      final isPrevious = index == previous;
      Widget content = TickerMode(enabled: isCurrent, child: child);
      if (!isCurrent && !isPrevious) {
        content = Offstage(child: content);
      } else if (isCurrent && opening) {
        content = SlideTransition(
          position: Tween(
            begin: const Offset(1, 0),
            end: Offset.zero,
          ).animate(curved),
          child: _Shadowed(child: content),
        );
      } else if (isPrevious && closing) {
        content = IgnorePointer(
          child: SlideTransition(
            position: Tween(
              begin: Offset.zero,
              end: const Offset(1, 0),
            ).animate(curved),
            child: _Shadowed(child: content),
          ),
        );
      } else if (isCurrent && !closing) {
        // Ondéa Glass: the tab fades in and settles (opacity + scale only).
        content = OndeaGlassReveal(
          animation: CurvedAnimation(
            parent: _controller,
            curve: OngakuMotion.curve,
          ),
          child: content,
        );
      } else if (isPrevious) {
        content = IgnorePointer(child: content);
      }
      return KeyedSubtree(key: ValueKey<int>(index), child: content);
    }

    // Paint order: the page sliding over (or out) is on top.
    final order = [
      for (var i = 0; i < widget.children.length; i++)
        if (i != current && i != previous) i,
      if (closing) ...[current, ?previous] else ...[?previous, current],
    ];
    return Stack(
      fit: StackFit.expand,
      children: [for (final index in order) slot(index)],
    );
  }
}

/// A soft shadow on the left edge of a page sliding over another.
class _Shadowed extends StatelessWidget {
  const _Shadowed({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.14),
            blurRadius: 18,
            offset: const Offset(-4, 0),
          ),
        ],
      ),
      child: child,
    );
  }
}

/// Settings page root: Musify's page as it is, with a back chevron above
/// its large title since it is no longer a tab.
class OndeaSettingsHost extends StatelessWidget {
  const OndeaSettingsHost({super.key, required this.child});

  final Widget child;

  static const _backRow = 46.0;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final top = media.padding.top;
    final margin = ongakuPageMargin(context);
    final colorScheme = Theme.of(context).colorScheme;
    final label = NavigationStrings.of(context).back;
    return Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Stack(
        children: [
          // The page lays its title out under the chevron: the status bar
          // inset it reads is made taller by the chevron's row.
          MediaQuery(
            data: media.copyWith(
              padding: media.padding.copyWith(top: top + _backRow - 20),
              viewPadding: media.viewPadding.copyWith(
                top: media.viewPadding.top + _backRow - 20,
              ),
            ),
            child: child,
          ),
          Positioned(
            top: top + 6,
            left: margin - 10,
            child: Tooltip(
              message: label,
              child: Semantics(
                button: true,
                label: label,
                excludeSemantics: true,
                child: OngakuPressable(
                  onTap: () => ondeaCloseSettings(context),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(10, 8, 16, 8),
                    child: Icon(
                      Icons.arrow_back_ios_new_rounded,
                      size: 22,
                      color: colorScheme.primary,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Round settings button, on the right of the Home large title.
class OndeaSettingsButton extends StatelessWidget {
  const OndeaSettingsButton({super.key, this.size = 44});

  final double size;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final label = NavigationStrings.of(context).settings;
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: OngakuPressable(
          key: const ValueKey('ondea-settings-button'),
          onTap: () => ondeaOpenSettings(context),
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: colorScheme.primary.withValues(alpha: 0.16),
            ),
            child: Icon(
              Icons.settings_rounded,
              size: size * 0.55,
              color: colorScheme.primary,
            ),
          ),
        ),
      ),
    );
  }
}
