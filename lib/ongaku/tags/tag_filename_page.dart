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
import 'package:musify/ongaku/harmonie/glass_parts.dart';
import 'package:musify/ongaku/l10n/tags_strings.dart';
import 'package:musify/ongaku/tags/tag_batch.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';

/// Breeze 2.5 « Titre depuis le nom du fichier »: a pattern, the preview of
/// every file, then « Appliquer » (nothing is written before the editor's
/// « Enregistrer »).
class TagFilenamePage extends StatefulWidget {
  const TagFilenamePage({super.key, required this.paths, this.initial});

  final List<String> paths;
  final FilenamePattern? initial;

  @override
  State<TagFilenamePage> createState() => _TagFilenamePageState();
}

class _TagFilenamePageState extends State<TagFilenamePage> {
  late FilenamePattern _pattern = widget.initial ?? FilenamePattern.artistTitle;

  @override
  Widget build(BuildContext context) {
    final strings = TagsStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final margin = ongakuPageMargin(context);
    final results = [
      for (final path in widget.paths) (path, tagsFromFilename(path, _pattern)),
    ];
    final matched = results.where((r) => r.$2 != null).length;

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: OngakuLargeTitle(
              title: strings.titleFromName,
              showBack: true,
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(margin, 14, margin, 8),
            sliver: SliverToBoxAdapter(
              child: OndeaChipGrid(
                minChipWidth: 96,
                gap: 8,
                children: [
                  for (final p in FilenamePattern.values)
                    OndeaActionChip(
                      icon: p == _pattern
                          ? Icons.check_circle_rounded
                          : Icons.circle_outlined,
                      label: strings.pattern(p),
                      selected: p == _pattern,
                      onTap: () => setState(() => _pattern = p),
                    ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(margin + 4, 10, margin, 8),
            sliver: SliverToBoxAdapter(
              child: Text(
                '${strings.preview.toUpperCase()} · '
                '${strings.matched(matched, results.length)}',
                style: TextStyle(
                  color: colorScheme.onSurface.withValues(alpha: 0.55),
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.4,
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: margin),
            sliver: SliverList.separated(
              itemCount: results.length,
              separatorBuilder: (_, _) => Divider(
                height: 0.5,
                thickness: 0.5,
                color: colorScheme.onSurface.withValues(alpha: 0.08),
              ),
              itemBuilder: (context, index) {
                final (path, tags) = results[index];
                return _PreviewRow(
                  name: path.split('/').last,
                  tags: tags,
                  noMatch: strings.noMatch,
                );
              },
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: EdgeInsets.fromLTRB(margin, 8, margin, 12),
        child: FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          onPressed: matched == 0
              ? null
              : () => Navigator.of(context).pop(_pattern),
          child: Text(strings.apply),
        ),
      ),
    );
  }
}

class _PreviewRow extends StatelessWidget {
  const _PreviewRow({
    required this.name,
    required this.tags,
    required this.noMatch,
  });

  final String name;
  final FilenameTags? tags;
  final String noMatch;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final t = tags;
    final parts = t == null
        ? null
        : [
            if (t.track != null) t.track!,
            if (t.artist != null) t.artist!,
          ].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              t == null
                  ? FluentIcons.dismiss_circle_24_regular
                  : FluentIcons.checkmark_circle_24_regular,
              size: 18,
              color: t == null ? colorScheme.error : colorScheme.primary,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: colorScheme.onSurface.withValues(alpha: 0.55),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  t?.title ?? noMatch,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                    fontStyle: t == null ? FontStyle.italic : null,
                    color: t == null
                        ? colorScheme.onSurface.withValues(alpha: 0.5)
                        : colorScheme.onSurface,
                  ),
                ),
                if (parts != null && parts.isNotEmpty)
                  Text(
                    parts,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: colorScheme.onSurface.withValues(alpha: 0.7),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
