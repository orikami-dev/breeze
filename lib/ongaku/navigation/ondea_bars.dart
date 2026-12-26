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

import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart' show SpringSimulation;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/l10n/auto_strings.dart';
import 'package:musify/ongaku/l10n/navigation_strings.dart';
import 'package:musify/ongaku/lecteur/player_morph.dart';
import 'package:musify/ongaku/navigation/ondea_navigation.dart';
import 'package:musify/ongaku/navigation/ondea_skeleton.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/widgets/glass.dart';
import 'package:musify/ongaku/widgets/ongaku_mini_player.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';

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

/// Breeze 3.3: the entries of the TV's rail: the phone's tabs, and Radios
/// before Recherche (the car's fourth tab), hidden offline like it.
List<OndeaTab> breezeTvTabs(BuildContext context, {required bool offline}) {
  final tabs = ondeaTabs(context, offline: offline);
  if (offline) return tabs;
  final auto = AutoStrings.forLanguage(
    Localizations.localeOf(context).languageCode,
  );
  return tabs..insert(
    tabs.length - 1,
    OndeaTab(
      icon: Icons.radio_outlined,
      selectedIcon: Icons.radio_rounded,
      label: auto.radios,
      branch: OndeaBranch.radios,
    ),
  );
}

/// Breeze 2.2: stands for the page of a tab not opened yet while the pages
/// scroll under the dock's held lens: its title and a still outline of a
/// page, as a tab looks while it loads.
Widget ondeaTabPlaceholder(BuildContext context, int branch) {
  final tabs = ondeaTabs(context, offline: false);
  final title = tabs
      .firstWhere((tab) => tab.branch == branch, orElse: () => tabs.first)
      .label;
  return ColoredBox(
    key: ValueKey('ondea-tab-outline-$branch'),
    color: Theme.of(context).scaffoldBackgroundColor,
    child: ClipRect(
      child: OverflowBox(
        alignment: Alignment.topCenter,
        minHeight: 0,
        maxHeight: double.infinity,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OngakuLargeTitle(title: title),
            const OndeaSkeletonShelf(itemWidth: 150),
            const OndeaSkeletonShelf(itemWidth: 150),
            const OndeaSkeletonShelf(itemWidth: 150),
          ],
        ),
      ),
    ),
  );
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
/// stretches with its speed. Held down, it lifts, comes under the finger
/// and follows it from one icon to the next; slid sideways without waiting,
/// it moves with the finger from where it is. The pages scroll with it
/// ([ondeaLensDrag]) and the nearest tab opens on release; a quick flick
/// goes one tab further that way.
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

  /// How long a finger rests on the dock before the lens comes to it.
  static const _hold = Duration(milliseconds: 220);

  /// Finger speed, in points per second, from which a release is a flick.
  static const _flick = 320.0;

  bool _held = false;

  /// Slid without holding: the lens keeps its distance to the finger.
  double? _offset;
  bool _moved = false;
  int? _hover;
  double _slot = 1;
  double _lastX = 0;

  /// Where the finger took the lens, in points.
  double _from = 0;

  /// The finger's speed while it slides: a short flick ends before the
  /// recogniser has enough of it to call it a fling.
  VelocityTracker? _tracker;
  Duration _lastAt = Duration.zero;

  int get _selectedIndex => math.max(
    0,
    widget.tabs.indexWhere((tab) => tab.branch == widget.selected),
  );

  @override
  void initState() {
    super.initState();
    // The pages scroll with the held lens, also while it comes to the
    // finger.
    _x.addListener(() {
      if (_held) ondeaLensDrag.value = _x.value;
    });
  }

  @override
  void didUpdateWidget(OndeaPillDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_held && oldWidget.selected != widget.selected) {
      _springTo(_selectedIndex.toDouble(), velocity: _x.velocity);
    } else if (oldWidget.tabs.length != widget.tabs.length && !_held) {
      _x.value = _selectedIndex.toDouble();
    }
  }

  @override
  void dispose() {
    if (_held) {
      _held = false;
      final lens = ondeaLensDrag;
      // Not while the tree is locked: the pages listen.
      WidgetsBinding.instance.addPostFrameCallback((_) => lens.value = null);
    }
    _x.dispose();
    _stretch.dispose();
    _lift.dispose();
    super.dispose();
  }

  void _springTo(double target, {double velocity = 0}) {
    _x.animateWith(
      SpringSimulation(
        ondeaLensSpring,
        _x.value,
        target,
        velocity,
        // Stops once it no longer moves on screen, instead of ticking on
        // for hundredths of a pixel.
        tolerance: const Tolerance(distance: 0.003, velocity: 0.03),
      ),
    );
  }

  double _clamp(double x) => x.clamp(0.0, widget.tabs.length - 1.0);

  double _slotAt(double dx) => _clamp(dx / _slot - 0.5);

  /// [follow]: the lens comes under the finger (held); otherwise it moves
  /// with the finger from where it is (slid).
  void _grab(Offset local, Duration at, {required bool follow}) {
    _held = true;
    // A slide has moved already; a hold may still be a slow tap.
    _moved = !follow;
    final finger = _slotAt(local.dx);
    _offset = follow ? null : _x.value - (local.dx / _slot - 0.5);
    _lastX = follow ? finger : _x.value;
    _from = local.dx;
    _lastAt = at;
    _lift.forward();
    ondeaLensDrag
      ..releaseVelocity = 0
      ..value = _x.value;
    if (follow) _springTo(finger);
    _setHover(_lastX.round());
  }

  void _move(Offset local, Duration at) {
    if (!_held) return;
    final offset = _offset;
    final x = offset == null
        ? _slotAt(local.dx)
        : _clamp(local.dx / _slot - 0.5 + offset);
    final dt = (at - _lastAt).inMicroseconds / 1e6;
    if (dt > 0) {
      // Tabs per second: the faster the finger, the longer the drop.
      final speed = ((x - _lastX) / dt).abs();
      _stretch
        ..value = ondeaLensStretch(speed)
        ..animateTo(
          0,
          duration: OngakuMotion.glassPanel,
          curve: OngakuMotion.curve,
        );
    }
    if ((local.dx - _from).abs() > 2) _moved = true;
    _lastX = x;
    _lastAt = at;
    _x
      ..stop()
      ..value = x;
    _setHover(x.round());
  }

  /// [velocity]: of the finger, in points per second.
  void _release({double velocity = 0}) {
    if (!_held) return;
    _held = false;
    _lift.reverse();
    final last = widget.tabs.length - 1;
    // Held: the tab under the finger, even if the lens is still on its way.
    final at = _offset == null ? _lastX : _x.value;
    var target = at.round();
    if (_offset != null && velocity.abs() > _flick) {
      // A flick: one tab further that way.
      target = velocity > 0 ? at.floor() + 1 : at.ceil() - 1;
    }
    target = target.clamp(0, last);
    final speed = (velocity / _slot).clamp(-12.0, 12.0);
    setState(() => _hover = null);
    _springTo(target.toDouble(), velocity: speed);
    ondeaLensDrag
      ..releaseVelocity = speed
      ..value = null;
    final branch = widget.tabs[target].branch;
    // Held without sliding is a slow tap, also on the lit tab.
    if (branch != widget.selected || !_moved) widget.onSelected(branch);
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
    final bar = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      // The labels follow the system text size, within the pill.
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.2,
        child: LayoutBuilder(
          builder: (context, constraints) {
            _slot = constraints.maxWidth / math.max(1, tabs.length);
            return RawGestureDetector(
              behavior: HitTestBehavior.translucent,
              gestures: {
                LongPressGestureRecognizer:
                    GestureRecognizerFactoryWithHandlers<
                      LongPressGestureRecognizer
                    >(
                      () => LongPressGestureRecognizer(
                        duration: _hold,
                        debugOwner: this,
                      ),
                      (recognizer) => recognizer
                        ..onLongPressStart = (d) {
                          _grab(d.localPosition, _clock(), follow: true);
                        }
                        ..onLongPressMoveUpdate = (d) {
                          _move(d.localPosition, _clock());
                        }
                        ..onLongPressEnd = (d) {
                          _release(velocity: d.velocity.pixelsPerSecond.dx);
                        }
                        ..onLongPressCancel = _release,
                    ),
                HorizontalDragGestureRecognizer:
                    GestureRecognizerFactoryWithHandlers<
                      HorizontalDragGestureRecognizer
                    >(
                      () => HorizontalDragGestureRecognizer(debugOwner: this),
                      (recognizer) => recognizer
                        // From where the finger came down: the lens
                        // makes up the few points it took to tell a
                        // slide from a tap.
                        ..dragStartBehavior = DragStartBehavior.down
                        ..onStart = (d) {
                          _tracker =
                              VelocityTracker.withKind(
                                d.kind ?? PointerDeviceKind.touch,
                              )..addPosition(
                                _stamp(d.sourceTimeStamp),
                                d.localPosition,
                              );
                          _grab(d.localPosition, _clock(), follow: false);
                        }
                        ..onUpdate = (d) {
                          _tracker?.addPosition(
                            _stamp(d.sourceTimeStamp),
                            d.localPosition,
                          );
                          _move(d.localPosition, _clock());
                        }
                        ..onEnd = (d) {
                          final fling = d.velocity.pixelsPerSecond.dx;
                          _release(
                            velocity: fling != 0
                                ? fling
                                : _tracker?.getVelocity().pixelsPerSecond.dx ??
                                      0,
                          );
                        }
                        ..onCancel = _release,
                    ),
              },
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
                        lift: OngakuMotion.glass.transform(_lift.value),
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
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      // Under the open player nobody sees through the dock: no blur then.
      child: ValueListenableBuilder<bool>(
        valueListenable: OndeaPlayerRoute.hidesBars,
        builder: (context, hidden, child) => GlassSurface(
          height: OndeaPillDock.height,
          borderRadius: 31,
          blur: !hidden,
          child: child!,
        ),
        child: bar,
      ),
    );
  }

  static Duration _clock() =>
      Duration(microseconds: DateTime.now().microsecondsSinceEpoch);

  static Duration _stamp(Duration? source) => source ?? _clock();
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
                    ).chain(CurveTween(curve: OngakuMotion.glass)),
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
