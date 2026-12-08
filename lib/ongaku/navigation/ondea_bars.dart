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
import 'package:musify/ongaku/theme/ongaku_palettes.dart';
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

/// Background of the tab bar and of the side rail.
Color ondeaBarColor(ColorScheme colorScheme) =>
    colorScheme.brightness == Brightness.dark
    ? const Color(0xFF1F1F1F)
    : const Color(0xFFF7F7F7);

/// The mini player as a floating rounded glass pill.
class OndeaMiniPlayerPill extends StatelessWidget {
  const OndeaMiniPlayerPill({super.key});

  @override
  Widget build(BuildContext context) {
    return const GlassSurface(borderRadius: 18, child: OngakuMiniPlayer());
  }
}

/// The four tabs in a floating glass pill (Orikami): at the bottom in
/// portrait, at the top in landscape.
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

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      child: GlassSurface(
        height: 62,
        borderRadius: 31,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          // The labels follow the system text size, within the pill.
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.2,
            child: Stack(
              children: [
                // Liquid Glass: a lens of glass slides under the chosen tab.
                if (ondeaLiquidGlass && tabs.length > 1)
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
    final dark = Theme.of(context).brightness == Brightness.dark;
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
                    color: Colors.white.withValues(alpha: dark ? 0.18 : 0.9),
                    width: 0.8,
                  ),
                ),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: dark
                      ? [
                          Colors.white.withValues(alpha: 0.2),
                          Colors.white.withValues(alpha: 0.08),
                        ]
                      : [
                          Colors.white.withValues(alpha: 0.85),
                          Colors.white.withValues(alpha: 0.5),
                        ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Portrait: the mini player pill floats above the tab pill, both above
/// the bottom of the screen.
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

    return Padding(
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
  }
}

/// Icon over a small label. Bounces when it becomes the selected tab; on the
/// rail ([indicator]) a soft pill lights up behind the icon.
class OndeaTabButton extends StatefulWidget {
  const OndeaTabButton({
    super.key,
    required this.tab,
    required this.selected,
    required this.onTap,
    this.indicator = false,
  });

  final OndeaTab tab;
  final bool selected;
  final VoidCallback onTap;
  final bool indicator;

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
    final color = selected
        ? colorScheme.primary
        : colorScheme.onSurface.withValues(alpha: 0.5);

    Widget icon = TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: color),
      duration: OngakuMotion.quick,
      builder: (context, value, _) =>
          Icon(selected ? tab.selectedIcon : tab.icon, color: value, size: 26),
    );
    if (widget.indicator) {
      icon = AnimatedContainer(
        duration: OngakuMotion.quick,
        curve: OngakuMotion.curve,
        width: 56,
        height: 32,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          color: selected
              ? colorScheme.primary.withValues(alpha: 0.14)
              : Colors.transparent,
        ),
        child: Center(child: icon),
      );
    }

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
