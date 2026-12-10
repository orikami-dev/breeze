/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/l10n/reglages_strings.dart';
import 'package:musify/ongaku/marque/settings_search.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';

// Breeze 2.3: Settings grouped like iOS Settings. The root page is the
// search field and one row per category; a category opens its own page
// (`/settings/section/<id>`) with its rows in small titled groups. From
// [ondeaSettingsTwoPaneWidth] (open foldable, tablet) the categories stay on
// the left and the chosen one shows on the right.

/// Width from which Settings shows two panes. The inner screen of a book
/// foldable is about 670 to 830 dp wide, whichever way it is held.
const ondeaSettingsTwoPaneWidth = 660.0;

/// The category shown on the right in two panes (null: the first one). It
/// outlives the page, so unfolding or rotating keeps the choice.
final ValueNotifier<String?> ondeaSettingsSelection = ValueNotifier(null);

/// Icon of a category row, by section id.
IconData ondeaSettingsSectionIcon(String id) => switch (id) {
  'playback' => FluentIcons.play_circle_24_regular,
  'sound' => FluentIcons.speaker_2_24_regular,
  'storage' => FluentIcons.storage_24_regular,
  'appearance' => FluentIcons.paint_brush_24_regular,
  'sources' => FluentIcons.cloud_24_regular,
  'about' => FluentIcons.info_24_regular,
  _ => FluentIcons.apps_list_24_regular,
};

/// The whole Settings body: root, category page or two panes, depending on
/// the width and on [sectionId].
class OndeaSettingsBrowser extends StatefulWidget {
  const OndeaSettingsBrowser({
    super.key,
    required this.title,
    required this.showBack,
    required this.sections,
    required this.query,
    required this.searchField,
    required this.searchResults,
    required this.onOpenSection,
    this.sectionId,
    this.footer,
    this.maxContentWidth,
  });

  /// "Réglages".
  final String title;

  /// A back chevron above the title (the page was pushed).
  final bool showBack;
  final List<OndeaSettingsSection> sections;
  final String query;
  final Widget searchField;

  /// The rows matching [query], from every category.
  final Widget searchResults;

  /// Opens the page of a category (narrow screens).
  final ValueChanged<String> onOpenSection;

  /// This page shows one category (null: the root).
  final String? sectionId;

  /// Shown under a category's rows (the sponsor cards under "À propos").
  final Widget? Function(BuildContext context, String sectionId)? footer;

  /// Narrow layout only: content width cap (desktop windows).
  final double? maxContentWidth;

  @override
  State<OndeaSettingsBrowser> createState() => _OndeaSettingsBrowserState();
}

class _OndeaSettingsBrowserState extends State<OndeaSettingsBrowser> {
  bool _popping = false;

  List<OndeaSettingsSection> get _sections =>
      widget.sections.where((s) => s.items.isNotEmpty).toList();

  OndeaSettingsSection? _find(String? id) {
    if (id == null) return null;
    for (final section in _sections) {
      if (section.key == id) return section;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= ondeaSettingsTwoPaneWidth;
        final own = _find(widget.sectionId);
        if (wide) {
          if (own != null) _leaveForTwoPanes(own.key);
          return _twoPanes(context, constraints.maxWidth);
        }
        if (own != null) return _categoryPage(context, own);
        return _rootPage(context);
      },
    );
  }

  /// A category page pushed on a narrow screen that becomes wide (the
  /// phone is unfolded): the root behind it shows both panes, with this
  /// category chosen.
  void _leaveForTwoPanes(String id) {
    final route = ModalRoute.of(context);
    if (_popping || route == null || !route.isCurrent || !route.canPop) {
      return;
    }
    _popping = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ondeaSettingsSelection.value = id;
      if (mounted) Navigator.of(context).maybePop();
    });
  }

  Widget _scroll(
    BuildContext context,
    Widget child, {
    double? maxWidth,
    bool start = false,
  }) {
    return SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.symmetric(
        horizontal: ongakuPageMargin(context),
        vertical: 20,
      ),
      child: maxWidth == null
          ? child
          : Align(
              alignment: start
                  ? AlignmentDirectional.topStart
                  : Alignment.topCenter,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxWidth),
                child: child,
              ),
            ),
    );
  }

  Widget _page(BuildContext context, String title, Widget content) {
    return Column(
      children: [
        OngakuLargeTitle(title: title, showBack: widget.showBack),
        Expanded(
          child: _scroll(context, content, maxWidth: widget.maxContentWidth),
        ),
      ],
    );
  }

  Widget _rootPage(BuildContext context) {
    return _page(
      context,
      widget.title,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          widget.searchField,
          const SizedBox(height: 22),
          if (widget.query.trim().isEmpty)
            _CategoryList(
              sections: _sections,
              onTap: (id) {
                ondeaSettingsSelection.value = id;
                widget.onOpenSection(id);
              },
            )
          else
            widget.searchResults,
          const SizedBox(height: 20),
          const MiniPlayerBottomSpace(),
        ],
      ),
    );
  }

  Widget _categoryPage(BuildContext context, OndeaSettingsSection section) {
    return _page(
      context,
      section.title,
      _CategoryRows(
        key: ValueKey('ondea-settings-rows-${section.key}'),
        section: section,
        footer: widget.footer?.call(context, section.key),
      ),
    );
  }

  Widget _twoPanes(BuildContext context, double width) {
    final colorScheme = Theme.of(context).colorScheme;
    final sections = _sections;
    final leftWidth = (width * 0.38).clamp(280.0, 380.0);
    return ValueListenableBuilder<String?>(
      valueListenable: ondeaSettingsSelection,
      builder: (context, selectedId, _) {
        // A category page about to leave shows its own category meanwhile.
        final selected =
            (_popping ? _find(widget.sectionId) : null) ??
            _find(selectedId) ??
            _find(widget.sectionId) ??
            (sections.isEmpty ? null : sections.first);
        final searching = widget.query.trim().isNotEmpty;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              key: const ValueKey('ondea-settings-pane-categories'),
              width: leftWidth,
              child: Column(
                children: [
                  OngakuLargeTitle(
                    title: widget.title,
                    showBack: widget.showBack,
                  ),
                  Expanded(
                    child: _scroll(
                      context,
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          widget.searchField,
                          const SizedBox(height: 22),
                          _CategoryList(
                            sections: sections,
                            selectedId: searching ? null : selected?.key,
                            onTap: (id) {
                              FocusScope.of(context).unfocus();
                              ondeaSettingsSelection.value = id;
                            },
                          ),
                          const MiniPlayerBottomSpace(),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            VerticalDivider(
              width: 0.5,
              thickness: 0.5,
              color: colorScheme.onSurface.withValues(alpha: 0.12),
            ),
            Expanded(
              key: const ValueKey('ondea-settings-pane-rows'),
              child: Column(
                children: [
                  OngakuLargeTitle(
                    title: searching
                        ? ReglagesStrings.of(context).results
                        : selected?.title ?? '',
                  ),
                  Expanded(
                    child: _scroll(
                      context,
                      searching || selected == null
                          ? widget.searchResults
                          : _CategoryRows(
                              key: ValueKey(
                                'ondea-settings-rows-${selected.key}',
                              ),
                              section: selected,
                              footer: widget.footer?.call(
                                context,
                                selected.key,
                              ),
                            ),
                      maxWidth: 720,
                      // Lined up with the pane's title.
                      start: true,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// One glass group with a row per category: tinted icon, title, what is
/// inside, chevron.
class _CategoryList extends StatelessWidget {
  const _CategoryList({
    required this.sections,
    required this.onTap,
    this.selectedId,
  });

  final List<OndeaSettingsSection> sections;
  final ValueChanged<String> onTap;
  final String? selectedId;

  @override
  Widget build(BuildContext context) {
    final strings = ReglagesStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return OngakuSettingsGroup(
      title: '',
      tint: colorScheme.primary,
      children: [
        for (final section in sections)
          OngakuSettingsRow(
            key: ValueKey('ondea-settings-category-${section.key}'),
            title: section.title,
            icon: ondeaSettingsSectionIcon(section.key),
            iconColor: section.tint,
            description: strings.summary(section.key),
            backgroundColor: section.key == selectedId
                ? Color.alphaBlend(
                    colorScheme.primary.withValues(alpha: 0.14),
                    colorScheme.surfaceContainerLow,
                  )
                : null,
            onTap: () => onTap(section.key),
          ),
      ],
    );
  }
}

/// A category's rows, in its small titled groups.
class _CategoryRows extends StatelessWidget {
  const _CategoryRows({super.key, required this.section, this.footer});

  final OndeaSettingsSection section;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (caption, items) in section.groups())
          OngakuSettingsGroup(
            key: ValueKey('group:${section.key}:$caption'),
            title: caption,
            tint: section.tint,
            children: [
              for (final item in items)
                KeyedSubtree(
                  key: ValueKey(item.id),
                  child: item.builder(context),
                ),
            ],
          ),
        ?footer,
        const SizedBox(height: 20),
        const MiniPlayerBottomSpace(),
      ],
    );
  }
}
