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
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/l10n/navigation_strings.dart';
import 'package:musify/ongaku/lecteur/player_morph.dart';
import 'package:musify/ongaku/navigation/ondea_navigation.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/widgets/glass.dart';
import 'package:musify/ongaku/widgets/ongaku_mini_player.dart';

/// One tab of the bar or the side rail.
class OndeaTab {
  const OndeaTab({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.branch,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final int branch;
}

/// Accueil, Explorer, Bibliothèque and Recherche (hidden offline).
List<OndeaTab> ondeaTabs(BuildContext context, {required bool offline}) {
  final strings = NavigationStrings.of(context);
  return [
    OndeaTab(
      icon: Icons.home_outlined,
      selectedIcon: Icons.home_rounded,
      label: strings.home,
      branch: OndeaBranch.home,
    ),
    OndeaTab(
      icon: Icons.explore_outlined,
      selectedIcon: Icons.explore_rounded,
      label: strings.explore,
      branch: OndeaBranch.explore,
    ),
    OndeaTab(
      icon: Icons.library_music_outlined,
      selectedIcon: Icons.library_music_rounded,
      label: strings.library,
      branch: OndeaBranch.library,
    ),
    if (!offline)
      OndeaTab(
        icon: Icons.search_rounded,
        selectedIcon: Icons.search_rounded,
        label: strings.search,
        branch: OndeaBranch.search,
      ),
  ];
}

/// The mini player as a floating rounded glass pill. Breeze 2.1: the player
/// grows out of it, so it hides while the player is open (it is the player)
/// and comes back when the player has shrunk into its place.
class OndeaMiniPlayerPill extends StatelessWidget {
  const OndeaMiniPlayerPill({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: OndeaPlayerRoute.covering,
      builder: (context, covered, child) => IgnorePointer(
        ignoring: covered,
        child: Opacity(opacity: covered ? 0 : 1, child: child),
      ),
      child: const OndeaMorphAnchor(
        part: OndeaMorphPart.frame,
        radius: ondeaPillRadius,
        child: GlassSurface(
          borderRadius: ondeaPillRadius,
          child: OngakuMiniPlayer(),
        ),
      ),
    );
  }
}

/// The four tabs in a floating glass pill (Orikami): at the bottom in
/// portrait, at the top in landscape. A lens of glass slides under the
/// chosen tab.
class OndeaPillDock extends StatefulWidget {
  const OndeaPillDock({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onSelected,
  });

  final List<OndeaTab> tabs;
  final int selected;
  final ValueChanged<int> onSelected;

  static const double height = 62;

  @override
  State<OndeaPillDock> createState() => _OndeaPillDockState();
}

/// The lens is a drop of glass (Orikami): it springs from tab to tab and
/// stretches with its speed; held down, it lifts and follows the finger
/// from one icon to the next, and the tab under it opens on release.
class _OndeaPillDockState extends State<OndeaPillDock>
    with TickerProviderStateMixin {
  /// The lens position, in tabs (0 = first tab).
  late final AnimationController _x = AnimationController.unbounded(
    vsync: this,
    value: _selectedIndex.toDouble(),
  );

  /// Extra stretch while a finger drags the lens, easing back to 0.
  late final AnimationController _stretch = AnimationController(vsync: this);

  /// 0 at rest, 1 when the lens is held up under a finger.
  late final AnimationController _lift = AnimationController(
    vsync: this,
    duration: OngakuMotion.fast,
  );

  bool _held = false;
  int? _hover;
  double _slot = 1;
  double _lastX = 0;
  Duration _lastAt = Duration.zero;

  int get _selectedIndex => math.max(
    0,
    widget.tabs.indexWhere((tab) => tab.branch == widget.selected),
  );

  @override
  void didUpdateWidget(OndeaPillDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_held && oldWidget.selected != widget.selected) {
      _springTo(_selectedIndex.toDouble());
    } else if (oldWidget.tabs.length != widget.tabs.length && !_held) {
      _x.value = _selectedIndex.toDouble();
    }
  }

  @override
  void dispose() {
    if (_held) ondeaLensLean.value = null;
    _x.dispose();
    _stretch.dispose();
    _lift.dispose();
    super.dispose();
  }

  void _springTo(double target, {double velocity = 0}) {
    _x.animateWith(
      SpringSimulation(ondeaLensSpring, _x.value, target, velocity),
    );
  }

  double _slotAt(double dx) =>
      (dx / _slot - 0.5).clamp(0.0, widget.tabs.length - 1.0);

  void _grab(Offset local, Duration at) {
    _held = true;
    _lastX = _slotAt(local.dx);
    _lastAt = at;
    _lift.forward();
    _springTo(_lastX);
    _setHover(_lastX.round());
  }

  void _move(Offset local, Duration at) {
    if (!_held) return;
    final x = _slotAt(local.dx);
    final dt = (at - _lastAt).inMicroseconds / 1e6;
    if (dt > 0) {
      // Tabs per second: the faster the finger, the longer the drop.
      final speed = ((x - _lastX) / dt).abs();
      _stretch
        ..value = ondeaLensStretch(speed)
        ..animateTo(
          0,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
        );
    }
    _lastX = x;
    _lastAt = at;
    _x
      ..stop()
      ..value = x;
    ondeaLensLean.value = x - _selectedIndex;
    _setHover(x.round());
  }

  void _release({double velocity = 0}) {
    if (!_held) return;
    _held = false;
    ondeaLensLean.value = null;
    _lift.reverse();
    final target = _x.value.round().clamp(0, widget.tabs.length - 1);
    setState(() => _hover = null);
    _springTo(target.toDouble(), velocity: velocity / _slot);
    final branch = widget.tabs[target].branch;
    if (branch != widget.selected) widget.onSelected(branch);
  }

  void _setHover(int index) {
    if (_hover == index) return;
    if (_hover != null) HapticFeedback.selectionClick();
    setState(() => _hover = index);
  }

  @override
  Widget build(BuildContext context) {
    final tabs = widget.tabs;
    final shown = _hover ?? _selectedIndex;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      child: GlassSurface(
        height: OndeaPillDock.height,
        borderRadius: 31,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          // The labels follow the system text size, within the pill.
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.2,
            child: LayoutBuilder(
              builder: (context, constraints) {
                _slot = constraints.maxWidth / math.max(1, tabs.length);
                return GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onLongPressStart: (d) => _grab(d.localPosition, _clock()),
                  onLongPressMoveUpdate: (d) =>
                      _move(d.localPosition, _clock()),
                  onLongPressEnd: (d) =>
                      _release(velocity: d.velocity.pixelsPerSecond.dx),
                  onLongPressCancel: _release,
                  onHorizontalDragStart: (d) =>
                      _grab(d.localPosition, _clock()),
                  onHorizontalDragUpdate: (d) =>
                      _move(d.localPosition, _clock()),
                  onHorizontalDragEnd: (d) =>
                      _release(velocity: d.velocity.pixelsPerSecond.dx),
                  onHorizontalDragCancel: _release,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      if (tabs.length > 1)
                        AnimatedBuilder(
                          animation: Listenable.merge([_x, _stretch, _lift]),
                          builder: (context, _) => _GlassLens(
                            position: _x.value,
                            slot: _slot,
                            height: constraints.maxHeight,
                            stretch: math.max(
                              _stretch.value,
                              ondeaLensStretch(_x.velocity.abs()),
                            ),
                            lift: Curves.easeOutBack.transform(_lift.value),
                          ),
                        ),
                      Row(
                        children: [
                          for (var i = 0; i < tabs.length; i++)
                            Expanded(
                              child: OndeaTabButton(
                                tab: tabs[i],
                                selected: i == shown,
                                onTap: () => widget.onSelected(tabs[i].branch),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  static Duration _clock() =>
      Duration(microseconds: DateTime.now().microsecondsSinceEpoch);
}

/// The spring of the dock's lens: quick, with a small overshoot. The pages
/// of the tabs follow it (OndeaBranchContainer).
const ondeaLensSpring = OngakuMotion.lensSpring;

/// How much longer than a tab the lens gets at [speed] tabs per second:
/// none at rest, up to 45 % when flung.
double ondeaLensStretch(double speed) => (speed * 0.045).clamp(0.0, 0.45);

/// The drop of glass under the chosen tab. It stretches along its path
/// and thins as it does; held up, it swells a little past the bar.
class _GlassLens extends StatelessWidget {
  const _GlassLens({
    required this.position,
    required this.slot,
    required this.height,
    required this.stretch,
    required this.lift,
  });

  final double position;
  final double slot;
  final double height;
  final double stretch;
  final double lift;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final dark = colorScheme.brightness == Brightness.dark;
    // Thicker than the bar's glass, so the accent of the chosen tab stays
    // readable whatever shows through; lighter when lifted, like a lens.
    final fill = dark
        ? [
            Color.alphaBlend(
              Colors.white.withValues(alpha: 0.12 + 0.06 * lift),
              colorScheme.surfaceContainerHighest,
            ).withValues(alpha: 0.82 - 0.2 * lift),
            colorScheme.surfaceContainerHighest.withValues(
              alpha: 0.78 - 0.2 * lift,
            ),
          ]
        : [
            Colors.white.withValues(alpha: 0.96 - 0.16 * lift),
            Colors.white.withValues(alpha: 0.82 - 0.16 * lift),
          ];
    final baseHeight = height - 10;
    final width = (slot - 2) * (1 + stretch) * (1 + 0.1 * lift);
    final lensHeight = baseHeight * (1 - stretch * 0.22) * (1 + 0.16 * lift);
    final centerX = slot * (position + 0.5);
    return Positioned(
      left: centerX - width / 2,
      top: (height - lensHeight) / 2,
      width: width,
      height: lensHeight,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          shape: StadiumBorder(
            side: BorderSide(
              color: dark
                  ? Colors.white.withValues(alpha: 0.2 + 0.2 * lift)
                  : Colors.black.withValues(alpha: 0.06 + 0.04 * lift),
              width: 0.8 + 0.4 * lift,
            ),
          ),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: fill,
          ),
          shadows: [
            BoxShadow(
              color: Colors.black.withValues(
                alpha: (dark ? 0.25 : 0.08) + 0.12 * lift,
              ),
              blurRadius: 6 + 10 * lift,
              offset: Offset(0, 1 + 3 * lift),
            ),
          ],
        ),
      ),
    );
  }
}

/// Portrait: the mini player pill floats above the tab pill, both above
/// the bottom of the screen and over the page, which runs under them.
/// A soft scrim of the page's colour rises behind them, so a bright or
/// saturated page never shows at full strength under the glass.
class OndeaPhoneBar extends StatelessWidget {
  const OndeaPhoneBar({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onSelected,
    required this.hasMiniPlayer,
  });

  final List<OndeaTab> tabs;
  final int selected;
  final ValueChanged<int> onSelected;
  final bool hasMiniPlayer;

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);

    final bars = Padding(
      padding: EdgeInsets.fromLTRB(
        14 + padding.left,
        0,
        14 + padding.right,
        10 + padding.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedSize(
            duration: OngakuMotion.medium,
            curve: OngakuMotion.curve,
            alignment: Alignment.bottomCenter,
            child: hasMiniPlayer
                ? Padding(
                    padding: const EdgeInsets.only(top: 4, bottom: 8),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 640),
                      child: const OndeaMiniPlayerPill(),
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
          Center(
            child: OndeaPillDock(
              tabs: tabs,
              selected: selected,
              onSelected: onSelected,
            ),
          ),
        ],
      ),
    );

    return Stack(
      clipBehavior: Clip.none,
      children: [
        // The scrim starts a little above the bars, so it has no edge.
        const Positioned(
          left: 0,
          right: 0,
          top: -28,
          bottom: 0,
          child: OndeaGlassScrim(),
        ),
        bars,
      ],
    );
  }
}

/// A soft scrim of the page's colour behind the glass bars, from clear on
/// the page's side to fairly dense at the screen's edge ([atTop]: the edge
/// is the top one).
class OndeaGlassScrim extends StatelessWidget {
  const OndeaGlassScrim({super.key, this.atTop = false});

  final bool atTop;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final dark = colorScheme.brightness == Brightness.dark;
    final page = colorScheme.surface;
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: atTop ? Alignment.bottomCenter : Alignment.topCenter,
            end: atTop ? Alignment.topCenter : Alignment.bottomCenter,
            colors: [
              page.withValues(alpha: 0),
              page.withValues(alpha: dark ? 0.42 : 0.36),
              page.withValues(alpha: dark ? 0.8 : 0.72),
            ],
            stops: const [0, 0.4, 1],
          ),
        ),
      ),
    );
  }
}

/// Icon over a small label, on the glass of the tab pill. Bounces when it
/// becomes the selected tab.
class OndeaTabButton extends StatefulWidget {
  const OndeaTabButton({
    super.key,
    required this.tab,
    required this.selected,
    required this.onTap,
  });

  final OndeaTab tab;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<OndeaTabButton> createState() => _OndeaTabButtonState();
}

class _OndeaTabButtonState extends State<OndeaTabButton>
    with SingleTickerProviderStateMixin {
  late final _bounce = AnimationController(
    vsync: this,
    duration: OngakuMotion.slow,
    value: 1,
  );
  bool _pressed = false;

  @override
  void didUpdateWidget(OndeaTabButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected && !oldWidget.selected) _bounce.forward(from: 0);
  }

  @override
  void dispose() {
    _bounce.dispose();
    super.dispose();
  }

  void _setPressed(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tab = widget.tab;
    final selected = widget.selected;
    // On glass: a halo behind the icon and the label, and the other tabs
    // in a stronger gray than on a plain page.
    final halo = GlassSurface.halo(context);
    final color = selected
        ? colorScheme.primary
        : colorScheme.onSurface.withValues(alpha: 0.66);

    final icon = TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: color),
      duration: OngakuMotion.quick,
      builder: (context, value, _) => Icon(
        selected ? tab.selectedIcon : tab.icon,
        color: value,
        size: 26,
        shadows: halo,
      ),
    );

    return Semantics(
      selected: selected,
      button: true,
      label: tab.label,
      excludeSemantics: true,
      child: GestureDetector(
        key: ValueKey('ondea-tab-${tab.branch}'),
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onTapDown: (_) => _setPressed(true),
        onTapUp: (_) => _setPressed(false),
        onTapCancel: () => _setPressed(false),
        child: AnimatedOpacity(
          opacity: _pressed ? 0.55 : 1,
          duration: OngakuMotion.fast,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ScaleTransition(
                scale: TweenSequence<double>([
                  TweenSequenceItem(
                    tween: Tween<double>(begin: 1, end: 0.82),
                    weight: 30,
                  ),
                  TweenSequenceItem(
                    tween: Tween<double>(
                      begin: 0.82,
                      end: 1,
                    ).chain(CurveTween(curve: Curves.elasticOut)),
                    weight: 70,
                  ),
                ]).animate(_bounce),
                child: icon,
              ),
              const SizedBox(height: 3),
              AnimatedDefaultTextStyle(
                duration: OngakuMotion.quick,
                style: TextStyle(
                  fontFamily: 'Inter',
                  color: color,
                  fontSize: 10.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  letterSpacing: -0.1,
                  shadows: halo,
                ),
                child: Text(
                  tab.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
