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
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/home/big_screen_home.dart';
import 'package:musify/ongaku/home/home_layout.dart';
import 'package:musify/ongaku/l10n/tv_strings.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/tv/tv_motion.dart';
import 'package:musify/ongaku/tv/tv_widgets.dart';

/// Breeze 3.3: « Personnaliser l'accueil » with a remote. One line per row
/// of the TV's Accueil: OK on its name shows or hides it, OK on its arrows
/// moves it one place (the remote stays on the arrow, so it can go on).
/// The phone's page is dragged with a finger, which a remote cannot do; the
/// layout is the same one, so the car follows it too.
class BreezeTvHomeLayoutPage extends StatelessWidget {
  const BreezeTvHomeLayoutPage({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = HomeLayoutStrings.of(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: ValueListenableBuilder<HomeLayout>(
        valueListenable: OndeaHomeLayout.layout,
        builder: (context, layout, _) => BreezeTvPage(
          band: 160,
          children: [
            BreezeTvTitle(strings.customize),
            for (final section in bigScreenOrder(layout))
              _SectionLine(
                key: ValueKey('breeze-tv-layout-${section.name}'),
                section: section,
                layout: layout,
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                TvMetrics.pageStart,
                14,
                TvMetrics.pageEnd,
                8,
              ),
              child: BreezeTvRow.custom(
                key: const ValueKey('breeze-tv-layout-reset-row'),
                itemCount: layout.isStandard ? 0 : 1,
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: layout.isStandard
                      ? const SizedBox(height: 44)
                      : BreezeTvRowItem(
                          index: 0,
                          child: BreezeTvButton(
                            key: const ValueKey('breeze-tv-layout-reset'),
                            icon: Icons.restart_alt_rounded,
                            label: strings.reset,
                            onTap: () => _reset(context),
                          ),
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The button goes away with the change: the remote goes back to the
  /// first line.
  static void _reset(BuildContext context) {
    OndeaHomeLayout.set(HomeLayout.standard);
    SchedulerBinding.instance.addPostFrameCallback(
      (_) => BreezeTvPage.focusVisible(),
    );
  }
}

class _SectionLine extends StatelessWidget {
  const _SectionLine({super.key, required this.section, required this.layout});

  final HomeSection section;
  final HomeLayout layout;

  void _move(BuildContext context, int by) {
    final moved = bigScreenMoved(layout, section, by);
    if (identical(moved, layout)) return;
    OndeaHomeLayout.set(moved);
    // The line keeps the remote; the page follows it.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!context.mounted) return;
      Scrollable.ensureVisible(
        context,
        alignment: 0.4,
        duration: BreezeTvMotion.scroll,
        curve: OngakuMotion.curve,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = HomeLayoutStrings.of(context);
    final tv = TvStrings.of(context);
    final movable = bigScreenMovable(section);
    final shown = !layout.hidden.contains(section);
    final title = bigScreenTitle(
      section,
      Localizations.maybeLocaleOf(context)?.languageCode ?? 'en',
    );
    Widget arrow(int index, String id, IconData icon, String label, int by) =>
        BreezeTvRowItem(
          index: index,
          child: _Arrow(
            key: ValueKey('breeze-tv-layout-${section.name}-$id'),
            icon: icon,
            label: '$label, $title',
            enabled: !identical(bigScreenMoved(layout, section, by), layout),
            onTap: () => _move(context, by),
          ),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        TvMetrics.pageStart,
        3,
        TvMetrics.pageEnd,
        3,
      ),
      child: BreezeTvRow.custom(
        itemCount: movable ? 3 : 1,
        child: Row(
          children: [
            Expanded(
              child: BreezeTvRowItem(
                index: 0,
                child: _NameButton(
                  key: ValueKey('breeze-tv-layout-${section.name}-shown'),
                  icon: section.icon,
                  title: title,
                  shown: shown,
                  state: shown ? strings.shown : strings.hidden,
                  onTap: () => OndeaHomeLayout.set(layout.toggled(section)),
                ),
              ),
            ),
            const SizedBox(width: 14),
            if (movable) ...[
              arrow(1, 'up', Icons.arrow_upward_rounded, tv.moveUp, -1),
              const SizedBox(width: 10),
              arrow(2, 'down', Icons.arrow_downward_rounded, tv.moveDown, 1),
            ] else
              const SizedBox(width: _Arrow.size * 2 + 10),
          ],
        ),
      ),
    );
  }
}

/// The name of a row and whether it shows.
class _NameButton extends StatelessWidget {
  const _NameButton({
    super.key,
    required this.icon,
    required this.title,
    required this.shown,
    required this.state,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final bool shown;
  final String state;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return BreezeTvPressable(
      onTap: onTap,
      semanticLabel: '$title, $state',
      builder: (context, focused) {
        final ink = focused ? colorScheme.onPrimary : colorScheme.onSurface;
        final faded = shown ? 1.0 : 0.5;
        return AnimatedContainer(
          duration: BreezeTvMotion.focus,
          height: _Arrow.size,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: focused
                ? colorScheme.primary
                : colorScheme.onSurface.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Icon(
                icon,
                size: 22,
                color: (focused ? ink : colorScheme.primary).withValues(
                  alpha: faded,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: ink.withValues(alpha: faded),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Text(
                state,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 14,
                  color: ink.withValues(alpha: focused ? 0.85 : 0.55),
                ),
              ),
              const SizedBox(width: 10),
              Icon(
                shown
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 22,
                color: focused
                    ? ink
                    : shown
                    ? colorScheme.primary
                    : ink.withValues(alpha: 0.35),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Arrow extends StatelessWidget {
  const _Arrow({
    super.key,
    required this.icon,
    required this.label,
    required this.enabled,
    required this.onTap,
  });

  static const double size = 46;

  final IconData icon;
  final String label;

  /// False at the end of the list: the arrow stays (the remote is on it),
  /// faded, and does nothing.
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return BreezeTvPressable(
      onTap: enabled ? onTap : null,
      semanticLabel: label,
      builder: (context, focused) => AnimatedContainer(
        duration: BreezeTvMotion.focus,
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: focused
              ? colorScheme.primary
              : colorScheme.onSurface.withValues(alpha: 0.06),
        ),
        child: Icon(
          icon,
          size: 22,
          color: (focused ? colorScheme.onPrimary : colorScheme.onSurface)
              .withValues(alpha: enabled ? 1 : 0.3),
        ),
      ),
    );
  }
}
