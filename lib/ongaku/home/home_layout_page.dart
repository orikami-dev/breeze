/*
 *     Ondéa — a music app based on Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/home/home_layout.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';

/// Route of "Personnaliser l'accueil".
const ondeaHomeLayoutPath = '/home/customize';

/// "Personnaliser l'accueil": every section of Accueil, ticked when shown,
/// dragged by its handle into the wanted order, like Bibliothèque > Modifier.
class OndeaHomeLayoutPage extends StatelessWidget {
  const OndeaHomeLayoutPage({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = HomeLayoutStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final margin = ongakuPageMargin(context);
    return Scaffold(
      body: ValueListenableBuilder<HomeLayout>(
        valueListenable: OndeaHomeLayout.layout,
        builder: (context, layout, _) => CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: OngakuLargeTitle(title: strings.customize, showBack: true),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(margin, 12, margin, 8),
                child: Text(
                  strings.help,
                  style: TextStyle(
                    color: colorScheme.onSurface.withValues(alpha: 0.6),
                    fontSize: 14.5,
                    height: 1.35,
                  ),
                ),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.only(left: margin),
              sliver: SliverReorderableList(
                itemCount: layout.order.length,
                onReorderItem: (from, to) {
                  HapticFeedback.selectionClick();
                  OndeaHomeLayout.set(layout.moved(from, to));
                },
                proxyDecorator: (child, index, animation) => Material(
                  color: colorScheme.surfaceContainerHigh,
                  elevation: 6,
                  borderRadius: BorderRadius.circular(12),
                  child: child,
                ),
                itemBuilder: (context, index) {
                  final section = layout.order[index];
                  return _SectionRow(
                    key: ValueKey(section),
                    index: index,
                    label: strings.section(section),
                    icon: section.icon,
                    shown: !layout.hidden.contains(section),
                    shownLabel: strings.shown,
                    hiddenLabel: strings.hidden,
                    last: index == layout.order.length - 1,
                    onToggle: () {
                      HapticFeedback.selectionClick();
                      OndeaHomeLayout.set(layout.toggled(section));
                    },
                  );
                },
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(margin - 8, 20, margin, 40),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: AnimatedOpacity(
                    duration: OngakuMotion.quick,
                    opacity: layout.isStandard ? 0.35 : 1,
                    child: TextButton(
                      onPressed: layout.isStandard
                          ? null
                          : () => OndeaHomeLayout.set(HomeLayout.standard),
                      child: Text(strings.reset),
                    ),
                  ),
                ),
              ),
            ),
            const OndeaBottomInset(),
          ],
        ),
      ),
    );
  }
}

class _SectionRow extends StatelessWidget {
  const _SectionRow({
    super.key,
    required this.index,
    required this.label,
    required this.icon,
    required this.shown,
    required this.shownLabel,
    required this.hiddenLabel,
    required this.last,
    required this.onToggle,
  });

  final int index;
  final String label;
  final IconData icon;
  final bool shown;
  final String shownLabel;
  final String hiddenLabel;
  final bool last;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final margin = ongakuPageMargin(context);
    final faint = colorScheme.onSurface.withValues(alpha: 0.18);
    return Semantics(
      toggled: shown,
      label: label,
      value: shown ? shownLabel : hiddenLabel,
      child: InkWell(
        onTap: onToggle,
        child: SizedBox(
          height: 56,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: AnimatedSwitcher(
                  duration: OngakuMotion.quick,
                  child: Icon(
                    shown
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    key: ValueKey(shown),
                    size: 24,
                    color: shown ? colorScheme.primary : faint,
                  ),
                ),
              ),
              SizedBox(
                width: 34,
                child: Icon(
                  icon,
                  size: 22,
                  color: colorScheme.primary.withValues(alpha: shown ? 1 : 0.4),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: last
                        ? null
                        : Border(bottom: BorderSide(color: faint, width: 0.5)),
                  ),
                  child: Padding(
                    padding: EdgeInsets.only(right: margin),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 17,
                              color: colorScheme.onSurface.withValues(
                                alpha: shown ? 1 : 0.4,
                              ),
                            ),
                          ),
                        ),
                        ReorderableDragStartListener(
                          index: index,
                          child: Padding(
                            padding: const EdgeInsets.only(left: 12),
                            child: Icon(
                              Icons.drag_handle_rounded,
                              size: 26,
                              color: colorScheme.onSurface.withValues(
                                alpha: 0.45,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
