/*
 *     Ondéa (formerly Ongaku) — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/l10n/marque_strings.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';

/// Lower case without accents, so "theme" finds "Thème" and "reglages"
/// finds "Réglages".
String ondeaFold(String text) {
  const from = 'àâäáãåçéèêëíìîïñóòôöõúùûüýÿœæ';
  const to = 'aaaaaaceeeeiiiinooooouuuuyyoa';
  final lower = text.toLowerCase();
  final out = StringBuffer();
  for (final ch in lower.split('')) {
    final i = from.indexOf(ch);
    out.write(i < 0 ? ch : to[i]);
  }
  return out.toString();
}

/// One row of the Settings page and the words it is found by: its title,
/// its caption and a few synonyms (French and English).
@immutable
class OndeaSettingsItem {
  const OndeaSettingsItem({
    required this.id,
    required this.terms,
    required this.builder,
    this.group,
    this.searchOnly = false,
  });

  /// Stable key, so a row keeps its state (an unfolded picker) while the
  /// rows around it are filtered.
  final String id;
  final List<String?> terms;
  final WidgetBuilder builder;

  /// Breeze 2.3: caption of the small group this row sits in on its
  /// category page ("Gestes"). Null: the first group of the category.
  final String? group;

  /// Breeze 3.0.2: a search hit only, never on its category's page (the
  /// row that opens « À propos et aide » when « Orikami » is typed).
  final bool searchOnly;

  /// Whether every word of [words] (already folded) appears in the row's
  /// terms, its group or its section's title.
  bool matches(List<String> words, String sectionTitle) {
    if (words.isEmpty) return true;
    final haystack = ondeaFold(
      [sectionTitle, ?group, ...terms.whereType<String>()].join(' '),
    );
    return words.every(haystack.contains);
  }
}

/// A section of the Settings page: caption, tile colour and rows.
@immutable
class OndeaSettingsSection {
  const OndeaSettingsSection({
    required this.title,
    required this.tint,
    required this.items,
    this.id,
  });

  final String title;
  final Color tint;
  final List<OndeaSettingsItem> items;

  /// Breeze 2.3: stable name of the category, used in its page's link
  /// (`/settings/section/<id>`). Defaults to the title.
  final String? id;

  String get key => id ?? title;

  /// The rows in small titled groups, in the order of their first row; rows
  /// without a group come first, captioned with the category's title only
  /// when other groups follow.
  List<(String, List<OndeaSettingsItem>)> groups([
    List<String> words = const [],
  ]) {
    final first = <OndeaSettingsItem>[];
    final named = <String, List<OndeaSettingsItem>>{};
    for (final item in visibleItems(words)) {
      if (item.searchOnly) continue;
      final group = item.group;
      if (group == null || group.isEmpty || group == title) {
        first.add(item);
      } else {
        (named[group] ??= []).add(item);
      }
    }
    if (named.isEmpty) return [if (first.isNotEmpty) ('', first)];
    return [
      if (first.isNotEmpty) (title, first),
      for (final entry in named.entries) (entry.key, entry.value),
    ];
  }

  List<OndeaSettingsItem> visibleItems(List<String> words) =>
      items.where((item) => item.matches(words, title)).toList();
}

/// The words of a search, folded; empty when nothing is typed.
List<String> ondeaSearchWords(String query) =>
    ondeaFold(query).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();

/// The sections as iOS grouped blocks, with only the rows matching
/// [query]; a short message when nothing matches.
class OndeaSettingsSections extends StatelessWidget {
  const OndeaSettingsSections({
    super.key,
    required this.sections,
    required this.query,
  });

  final List<OndeaSettingsSection> sections;
  final String query;

  @override
  Widget build(BuildContext context) {
    final words = ondeaSearchWords(query);
    final groups = <Widget>[];
    for (final section in sections) {
      final items = section.visibleItems(words);
      if (items.isEmpty) continue;
      groups.add(
        OngakuSettingsGroup(
          key: ValueKey('section:${section.title}'),
          title: section.title,
          tint: section.tint,
          children: [
            for (final item in items)
              KeyedSubtree(
                key: ValueKey(item.id),
                child: item.builder(context),
              ),
          ],
        ),
      );
    }
    if (groups.isEmpty) return _NoResult(query: query.trim());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: groups,
    );
  }
}

class _NoResult extends StatelessWidget {
  const _NoResult({required this.query});

  final String query;

  @override
  Widget build(BuildContext context) {
    final strings = MarqueStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 16),
      child: Column(
        children: [
          Icon(
            FluentIcons.search_24_regular,
            size: 40,
            color: colorScheme.onSurface.withValues(alpha: 0.3),
          ),
          const SizedBox(height: 12),
          Text(
            strings.noSettingFound(query),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color: colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            strings.noSettingFoundHint,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              color: colorScheme.onSurface.withValues(alpha: 0.55),
            ),
          ),
        ],
      ),
    );
  }
}

/// Whether [hint] shows whole in a field of [constraints] (its icons and
/// padding take about 100 dp).
bool _fits(BuildContext context, String hint, BoxConstraints constraints) {
  if (!constraints.hasBoundedWidth) return true;
  final painter = TextPainter(
    text: TextSpan(text: hint, style: Theme.of(context).textTheme.bodyLarge),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final fits = painter.width <= constraints.maxWidth - 100;
  painter.dispose();
  return fits;
}

/// "Rechercher dans les réglages": the field at the top of Settings.
class OndeaSettingsSearchField extends StatelessWidget {
  const OndeaSettingsSearchField({
    super.key,
    required this.controller,
    required this.onChanged,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final strings = MarqueStrings.of(context);
    return LayoutBuilder(
      builder: (context, constraints) =>
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, value, _) {
              return TextField(
                controller: controller,
                onChanged: onChanged,
                textInputAction: TextInputAction.search,
                onTapOutside: (_) => FocusScope.of(context).unfocus(),
                decoration: InputDecoration(
                  // Breeze 2.3: the short hint when the long one would be cut
                  // (the left pane of the open Fold).
                  hintText: _fits(context, strings.searchSettings, constraints)
                      ? strings.searchSettings
                      : strings.searchSettingsShort,
                  hintMaxLines: 1,
                  prefixIcon: const Icon(
                    FluentIcons.search_24_regular,
                    size: 20,
                  ),
                  suffixIcon: AnimatedSwitcher(
                    duration: OngakuMotion.quick,
                    child: value.text.isEmpty
                        ? const SizedBox.shrink()
                        : IconButton(
                            key: const ValueKey('clear'),
                            tooltip: strings.clearSearch,
                            icon: const Icon(
                              FluentIcons.dismiss_circle_24_filled,
                              size: 20,
                            ),
                            onPressed: () {
                              controller.clear();
                              onChanged('');
                            },
                          ),
                  ),
                ),
              );
            },
          ),
    );
  }
}
