/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:math' as math;

import 'package:flutter/physics.dart' show SpringSimulation;
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/l10n/navigation_strings.dart';
import 'package:musify/ongaku/maj/update_widgets.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
// Breeze 3.0: no touch chevron on a TV (Back and the rail close Settings).
import 'package:musify/ongaku/tv/tv_mode.dart' show BreezeTv;
import 'package:musify/ongaku/tv/tv_motion.dart';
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

  /// Breeze 3.3: Radios, an entry of the TV's rail only (as the car has a
  /// tab for them). On a phone they stay under Explorer and Bibliothèque.
  static const radios = 5;
}

/// Root of the Explore tab.
const ondeaExplorePath = '/explore';

/// Root of the TV's Radios.
const breezeRadiosPath = '/radios';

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

/// Order of the tabs in the dock, left to right.
const ondeaTabOrder = [
  OndeaBranch.home,
  OndeaBranch.explore,
  OndeaBranch.library,
  OndeaBranch.search,
];

/// The dock's lens while a finger holds it: its place in tabs of the dock
/// (0: the first tab, 1.5: half way between the second and the third), null
/// when nobody holds it. The pages scroll with it (OndeaBranchContainer).
class OndeaLensDrag extends ValueNotifier<double?> {
  OndeaLensDrag() : super(null);

  /// Speed of the lens when the finger left it, in tabs per second.
  double releaseVelocity = 0;
}

final ondeaLensDrag = OndeaLensDrag();

/// Hosts the branch navigators as pages side by side, in the order of the
/// dock (Breeze 2.2). Changing tab scrolls from one page to the other with
/// a spring that lands without going past its mark; while a finger holds
/// the dock's lens the pages scroll under it, like a pager. Settings
/// slides in from the right like a pushed page and slides back out when it
/// closes. Inactive branches stay alive but offstage, without tickers,
/// like go_router's indexed stack.
///
/// A page keeps the same widgets around it at all times (only their values
/// change), so no page is ever rebuilt or moved in the tree by a change of
/// tab; per frame, one translation moves.
class OndeaBranchContainer extends StatefulWidget {
  const OndeaBranchContainer({
    super.key,
    required this.currentIndex,
    required this.children,
    this.placeholder,
  });

  final int currentIndex;
  final List<Widget> children;

  /// What stands for the page of a tab not opened yet (the router builds a
  /// tab at its first visit) while the pages scroll under a held lens.
  final Widget Function(BuildContext context, int branch)? placeholder;

  /// The spring of the pages: as quick as the lens's, critically damped.
  static final pageSpring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: OngakuMotion.lensSpring.stiffness,
  );

  @override
  State<OndeaBranchContainer> createState() => _OndeaBranchContainerState();
}

class _OndeaBranchContainerState extends State<OndeaBranchContainer>
    with TickerProviderStateMixin {
  /// Which tab is in view, in tabs of the dock (1.5: half of the second
  /// and half of the third).
  late final _page = AnimationController.unbounded(
    vsync: this,
    value: math.max(0, _position(widget.currentIndex)).toDouble(),
  );

  /// Settings sliding over (or away), and the fade when animations are
  /// removed: 0 to 1.
  late final _push = AnimationController(vsync: this, value: 1);
  late final _pushed = CurvedAnimation(
    parent: _push,
    curve: OngakuMotion.settle,
  );
  late final _motion = Listenable.merge([_page, _push]);

  /// The page [_push] moves away from.
  int? _previous;

  /// A tap on a tab that is not a neighbour: the page left is shown next
  /// to the new one meanwhile, so the scroll is always one page long.
  int? _jumpBranch;
  double _jumpSlot = 0;

  bool _held = false;
  bool _fading = false;
  bool _building = false;

  /// The branches opened so far: the router has built their pages.
  final _opened = <int>{};

  /// The tabs in view, as last built.
  int _low = 0;
  int _high = 0;

  static int _position(int branch) => ondeaTabOrder.indexOf(branch);

  @override
  void initState() {
    super.initState();
    _opened.add(widget.currentIndex);
    _low = _high = _page.value.round();
    _page.addListener(_onPage);
    ondeaLensDrag.addListener(_onLens);
  }

  @override
  void dispose() {
    ondeaLensDrag.removeListener(_onLens);
    _pushed.dispose();
    _page.dispose();
    _push.dispose();
    super.dispose();
  }

  /// Rebuilds only when another page comes into view or leaves it.
  void _onPage() {
    // Within a pixel of a page, that page alone.
    final low = (_page.value + 0.002).floor();
    final high = (_page.value - 0.002).ceil();
    if (low == _low && high == _high) return;
    if (_building) {
      _low = low;
      _high = high;
    } else {
      setState(() {
        _low = low;
        _high = high;
      });
    }
  }

  /// Moves the pages at once, from within a build.
  void _jumpTo(double position) {
    _building = true;
    _page.value = position;
    _building = false;
  }

  void _onLens() {
    final lens = ondeaLensDrag.value;
    if (widget.currentIndex == OndeaBranch.settings) {
      _held = false;
      return;
    }
    if (lens != null) {
      _held = true;
      if (_jumpBranch != null) setState(() => _jumpBranch = null);
      _page.value = lens.clamp(0.0, ondeaTabOrder.length - 1.0);
    } else if (_held) {
      // Released: back to the lit tab, unless another one opens (the
      // widget then changes within the same frame and takes over).
      _held = false;
      _scrollTo(
        _position(widget.currentIndex).toDouble(),
        velocity: ondeaLensDrag.releaseVelocity,
      );
    }
  }

  void _scrollTo(double target, {double velocity = 0}) {
    if (OngakuMotion.reduced(context)) {
      _land(target);
      return;
    }
    _page
        .animateWith(
          SpringSimulation(
            OndeaBranchContainer.pageSpring,
            _page.value,
            target,
            velocity,
            // Under half a pixel and hardly moving: at rest.
            tolerance: const Tolerance(velocity: 0.01),
          ),
        )
        // Not when another motion took over.
        .then((_) => _land(target));
  }

  /// Exactly on the page (a spring stops a hair short), the others gone.
  void _land(double target) {
    if (!mounted) return;
    _page.value = target;
    if (_jumpBranch != null) setState(() => _jumpBranch = null);
  }

  @override
  void didUpdateWidget(OndeaBranchContainer oldWidget) {
    super.didUpdateWidget(oldWidget);
    final from = oldWidget.currentIndex;
    final to = widget.currentIndex;
    if (from == to) return;
    _opened.add(to);
    final target = _position(to).toDouble();
    if (BreezeTvMotion.lite) {
      // Breeze 3.1.1: on a TV, a cut: the new tab or Settings at once,
      // never two pages on screen (no slide, no cross-fade).
      _page.stop();
      _push.stop();
      _previous = null;
      _fading = false;
      _jumpBranch = null;
      _push.value = 1;
      if (target >= 0) _jumpTo(target);
      return;
    }
    final settings = to == OndeaBranch.settings || from == OndeaBranch.settings;
    final reduced = OngakuMotion.reduced(context);
    if (settings || reduced || _position(from) < 0) {
      // One page over the other: Settings pushed, or a short fade.
      _previous = from;
      _fading = reduced;
      _jumpBranch = null;
      if (target >= 0) _jumpTo(target);
      _push.value = 0;
      _push
          .animateTo(
            1,
            duration: reduced ? OngakuMotion.fast : OngakuMotion.slow,
          )
          .whenCompleteOrCancel(() {
            if (mounted && _push.isCompleted) {
              setState(() => _previous = null);
            }
          });
      return;
    }
    final velocity = _page.isAnimating ? _page.velocity : 0.0;
    _jumpBranch = null;
    if ((target - _page.value).abs() > 1.001) {
      // Not a neighbour: the page left stands next to the new one.
      final side = target > _page.value ? -1.0 : 1.0;
      _jumpBranch = from;
      _jumpSlot = target + side;
      _jumpTo(_jumpSlot);
    }
    _scrollTo(target, velocity: velocity);
  }

  /// Where [branch]'s page stands, in tabs of the dock; null: not a tab.
  double? _slot(int branch) {
    if (branch == _jumpBranch) return _jumpSlot;
    final position = _position(branch);
    return position < 0 ? null : position.toDouble();
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.currentIndex;
    final previous = _previous;
    final opening = current == OndeaBranch.settings;
    final closing = previous == OndeaBranch.settings;
    final fading = _fading && previous != null;
    final jump = _jumpBranch;
    final shadow = BoxDecoration(
      color: Theme.of(context).scaffoldBackgroundColor,
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.14),
          blurRadius: 18,
          offset: const Offset(-4, 0),
        ),
      ],
    );

    Widget slot(int index) {
      final isCurrent = index == current;
      final isPrevious = index == previous;
      final isSettings = index == OndeaBranch.settings;
      final slot = _slot(index);
      final bool shown;
      if (isCurrent || isPrevious) {
        shown = true;
      } else if (opening || slot == null || previous != null) {
        shown = false;
      } else if (jump != null) {
        shown = index == jump;
      } else {
        // The neighbour the pages scroll to or from.
        shown = slot >= _low && slot <= _high;
      }
      // Settings moves by itself, over the tab it was opened from.
      final pushed =
          isSettings && (opening || closing) && previous != null && !fading;
      final scrolls = slot != null && !opening && previous == null;
      return KeyedSubtree(
        key: ValueKey<int>(index),
        // Breeze 3.0: the other tabs cannot take the keyboard's or the TV
        // remote's focus either (they keep their state).
        child: ExcludeFocus(
          excluding: !isCurrent,
          child: IgnorePointer(
            ignoring: !isCurrent,
            child: AnimatedBuilder(
              animation: _motion,
              builder: (context, child) {
                var dx = 0.0;
                var opacity = 1.0;
                if (fading) {
                  opacity = isCurrent ? _push.value : 1 - _push.value;
                } else if (pushed) {
                  dx = opening ? 1 - _pushed.value : _pushed.value;
                } else if (scrolls && shown) {
                  dx = slot - _page.value;
                }
                return FractionalTranslation(
                  translation: Offset(dx, 0),
                  child: Opacity(opacity: opacity, child: child),
                );
              },
              child: DecoratedBox(
                decoration: pushed ? shadow : const BoxDecoration(),
                child: Offstage(
                  offstage: !shown,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      TickerMode(
                        key: const ValueKey('page'),
                        enabled: isCurrent,
                        child: widget.children[index],
                      ),
                      // Not opened yet: there is no page to show under the
                      // lens, a still outline of one stands for it.
                      if (shown &&
                          widget.placeholder != null &&
                          !_opened.contains(index))
                        TickerMode(
                          enabled: false,
                          child: widget.placeholder!(context, index),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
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

/// Settings page root: Musify's page as it is, with a back chevron above
/// its large title since it is no longer a tab.
class OndeaSettingsHost extends StatelessWidget {
  const OndeaSettingsHost({super.key, required this.child});

  final Widget child;

  static const _backRow = 46.0;

  @override
  Widget build(BuildContext context) {
    // Breeze 3.0: on a TV, Back and the rail close Settings: no chevron.
    if (BreezeTv.active.value) {
      return Material(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: child,
      );
    }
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
          // Breeze 2.3: a dot while an update waits (maj/).
          child: BreezeUpdateBadge(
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
      ),
    );
  }
}
