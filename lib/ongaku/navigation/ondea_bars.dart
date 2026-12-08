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

import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/l10n/navigation_strings.dart';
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

/// The mini player as a floating rounded glass pill.
class OndeaMiniPlayerPill extends StatelessWidget {
  const OndeaMiniPlayerPill({super.key});

  @override
  Widget build(BuildContext context) {
    return const GlassSurface(borderRadius: 18, child: OngakuMiniPlayer());
  }
}

/// The four tabs in a floating glass pill (Orikami): at the bottom in
/// portrait, at the top in landscape. A lens of glass slides under the
/// chosen tab.
class OndeaPillDock extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      child: GlassSurface(
        height: height,
        borderRadius: 31,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          // The labels follow the system text size, within the pill.
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.2,
            child: Stack(
              children: [
                if (tabs.length > 1)
                  _GlassLens(
                    index: math.max(
                      0,
                      tabs.indexWhere((tab) => tab.branch == selected),
                    ),
                    count: tabs.length,
                  ),
                Row(
                  children: [
                    for (final tab in tabs)
                      Expanded(
                        child: OndeaTabButton(
                          tab: tab,
                          selected: tab.branch == selected,
                          onTap: () => onSelected(tab.branch),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The capsule of glass under the selected tab, which slides from tab to
/// tab with a little overshoot, like a drop.
class _GlassLens extends StatelessWidget {
  const _GlassLens({required this.index, required this.count});

  final int index;
  final int count;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final dark = colorScheme.brightness == Brightness.dark;
    // Thicker than the bar's glass, so the accent of the chosen tab stays
    // readable whatever shows through.
    final fill = dark
        ? [
            Color.alphaBlend(
              Colors.white.withValues(alpha: 0.12),
              colorScheme.surfaceContainerHighest,
            ).withValues(alpha: 0.82),
            colorScheme.surfaceContainerHighest.withValues(alpha: 0.78),
          ]
        : [
            Colors.white.withValues(alpha: 0.96),
            Colors.white.withValues(alpha: 0.82),
          ];
    return Positioned.fill(
      child: AnimatedAlign(
        alignment: Alignment(-1 + 2 * index / (count - 1), 0),
        duration: OngakuMotion.medium,
        curve: Curves.easeOutBack,
        child: FractionallySizedBox(
          widthFactor: 1 / count,
          heightFactor: 1,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 1),
            child: DecoratedBox(
              decoration: ShapeDecoration(
                shape: StadiumBorder(
                  side: BorderSide(
                    color: dark
                        ? Colors.white.withValues(alpha: 0.2)
                        : Colors.black.withValues(alpha: 0.06),
                    width: 0.8,
                  ),
                ),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: fill,
                ),
                shadows: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: dark ? 0.25 : 0.08),
                    blurRadius: 6,
                    offset: const Offset(0, 1),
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
