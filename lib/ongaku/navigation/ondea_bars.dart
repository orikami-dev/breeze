/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/brand.dart' show appName;
import 'package:musify/ongaku/l10n/navigation_strings.dart';
import 'package:musify/ongaku/layout/adaptive.dart';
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

/// Phone: the mini player pill floats above a four-tab bar.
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
    final colorScheme = Theme.of(context).colorScheme;
    final padding = MediaQuery.paddingOf(context);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedSize(
          duration: OngakuMotion.medium,
          curve: OngakuMotion.curve,
          alignment: Alignment.bottomCenter,
          child: hasMiniPlayer
              ? Padding(
                  padding: EdgeInsets.fromLTRB(
                    10 + padding.left,
                    4,
                    10 + padding.right,
                    8,
                  ),
                  child: const OndeaMiniPlayerPill(),
                )
              : const SizedBox(width: double.infinity),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: ondeaBarColor(colorScheme),
            border: Border(
              top: BorderSide(
                color: colorScheme.onSurface.withValues(alpha: 0.1),
                width: 0.5,
              ),
            ),
          ),
          child: Padding(
            padding: EdgeInsets.only(
              left: padding.left,
              right: padding.right,
              bottom: padding.bottom,
            ),
            child: SizedBox(
              height: 58,
              // The labels follow the system text size, within the bar.
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.3,
                child: Row(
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
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Open foldable, tablet and desktop: the tabs in a rail on the left. Labels
/// sit under the icons on medium screens and beside them on large ones.
class OndeaSideRail extends StatelessWidget {
  const OndeaSideRail({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onSelected,
    required this.windowSize,
  });

  final List<OndeaTab> tabs;
  final int selected;
  final ValueChanged<int> onSelected;
  final WindowSize windowSize;

  bool get _extended =>
      windowSize == WindowSize.expanded || windowSize == WindowSize.large;

  static double widthFor(WindowSize size) =>
      size == WindowSize.expanded || size == WindowSize.large ? 228 : 88;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final padding = MediaQuery.paddingOf(context);
    final width = widthFor(windowSize);

    return AnimatedContainer(
      duration: OngakuMotion.medium,
      curve: OngakuMotion.curve,
      width: width + padding.left,
      decoration: BoxDecoration(
        color: ondeaBarColor(colorScheme),
        border: Border(
          right: BorderSide(
            color: colorScheme.onSurface.withValues(alpha: 0.1),
            width: 0.5,
          ),
        ),
      ),
      padding: EdgeInsets.only(
        left: padding.left,
        top: padding.top + 12,
        bottom: padding.bottom + 12,
      ),
      child: Column(
        crossAxisAlignment: _extended
            ? CrossAxisAlignment.stretch
            : CrossAxisAlignment.center,
        children: [
          _RailBrand(extended: _extended),
          const SizedBox(height: 18),
          for (final tab in tabs)
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: _extended ? 12 : 6,
                vertical: 3,
              ),
              child: _extended
                  ? _RailRowButton(
                      tab: tab,
                      selected: tab.branch == selected,
                      onTap: () => onSelected(tab.branch),
                    )
                  : SizedBox(
                      height: 64,
                      child: OndeaTabButton(
                        tab: tab,
                        selected: tab.branch == selected,
                        onTap: () => onSelected(tab.branch),
                        indicator: true,
                      ),
                    ),
            ),
          const Spacer(),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: _extended ? 16 : 0),
            child: Align(
              alignment: _extended
                  ? AlignmentDirectional.centerStart
                  : Alignment.center,
              child: const OndeaSettingsButton(size: 40),
            ),
          ),
        ],
      ),
    );
  }
}

class _RailBrand extends StatelessWidget {
  const _RailBrand({required this.extended});

  final bool extended;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final logo = ValueListenableBuilder<OngakuPalette>(
      valueListenable: ongakuPalette,
      builder: (context, palette, _) => ClipRSuperellipse(
        borderRadius: BorderRadius.circular(9),
        child: Image.asset(
          'assets/icons/palettes/${palette.name}.png',
          width: 34,
          height: 34,
          errorBuilder: (_, _, _) => const SizedBox.square(dimension: 34),
        ),
      ),
    );
    if (!extended) return logo;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        children: [
          logo,
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              appName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 20,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
                color: colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Large screens: icon and label side by side in a rounded highlight.
class _RailRowButton extends StatelessWidget {
  const _RailRowButton({
    required this.tab,
    required this.selected,
    required this.onTap,
  });

  final OndeaTab tab;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final color = selected
        ? colorScheme.primary
        : colorScheme.onSurface.withValues(alpha: 0.72);
    return Semantics(
      selected: selected,
      button: true,
      label: tab.label,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: AnimatedContainer(
            duration: OngakuMotion.quick,
            curve: OngakuMotion.curve,
            constraints: const BoxConstraints(minHeight: 46),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              color: selected
                  ? colorScheme.primary.withValues(alpha: 0.13)
                  : Colors.transparent,
            ),
            child: Row(
              children: [
                Icon(
                  selected ? tab.selectedIcon : tab.icon,
                  color: color,
                  size: 24,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    tab.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      color: color,
                      fontSize: 15,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      letterSpacing: -0.2,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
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
