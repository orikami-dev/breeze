/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageRoute;
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' show audioHandler;
import 'package:musify/ongaku/catalogues/catalogue_collection_page.dart';
import 'package:musify/ongaku/catalogues/catalogue_models.dart';
import 'package:musify/ongaku/catalogues/catalogue_settings.dart';
import 'package:musify/ongaku/explore/explore_widgets.dart';
import 'package:musify/ongaku/l10n/catalogue_strings.dart';
import 'package:musify/ongaku/navigation/ondea_navigation.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;
import 'package:musify/utilities/app_utils.dart' show getItemBorderRadius;
import 'package:musify/utilities/url_launcher.dart';
import 'package:musify/widgets/song_bar.dart';

/// Path of a catalogue's page under Explore.
String freeCataloguePath(FreeCatalogue catalogue) =>
    '$ondeaExplorePath/free/${catalogue.id}';

/// The two gradient colours of a catalogue's card and pages (the app's
/// own, not the catalogue's brand).
List<Color> catalogueColors(FreeCatalogue catalogue) => switch (catalogue) {
  FreeCatalogue.audius => const [Color(0xFF7B4DFF), Color(0xFF2B1A6B)],
  FreeCatalogue.jamendo => const [Color(0xFF00A88E), Color(0xFF0B4F6C)],
};

String catalogueAbout(CatalogueStrings strings, FreeCatalogue catalogue) =>
    switch (catalogue) {
      FreeCatalogue.audius => strings.audiusAbout,
      FreeCatalogue.jamendo => strings.jamendoAbout,
    };

String catalogueCredit(CatalogueStrings strings, FreeCatalogue catalogue) =>
    switch (catalogue) {
      FreeCatalogue.audius => strings.creditAudius,
      FreeCatalogue.jamendo => strings.creditJamendo,
    };

/// Explore's « Musique libre » shelf: one card per catalogue switched on,
/// each opening its page. Nothing offline or with every catalogue off. No
/// request until a card is opened.
class FreeMusicShelf extends StatelessWidget {
  const FreeMusicShelf({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([offlineMode, FreeMusicSettings.changes]),
      builder: (context, _) {
        final catalogues = FreeMusicSettings.enabled;
        if (offlineMode.value || catalogues.isEmpty) {
          return const SizedBox.shrink();
        }
        final strings = CatalogueStrings.of(context);
        final margin = ongakuPageMargin(context);
        final textScale = MediaQuery.textScalerOf(context)
            .scale(1)
            .clamp(1.0, 1.6);
        return Column(
          key: const ValueKey('ondea-free-music-shelf'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            OngakuSectionTitle(title: strings.freeMusic),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: margin),
              child: SizedBox(
                height: 132 * textScale,
                child: Row(
                  children: [
                    for (final (i, catalogue) in catalogues.indexed) ...[
                      if (i > 0) const SizedBox(width: 12),
                      Expanded(
                        child: ExploreChartCard(
                          key: ValueKey('ondea-free-${catalogue.id}'),
                          title: catalogue.label,
                          caption: catalogueAbout(strings, catalogue),
                          badge: catalogue.label.substring(0, 1),
                          colors: catalogueColors(catalogue),
                          onTap: () =>
                              context.push(freeCataloguePath(catalogue)),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// A small pill naming where a result comes from (Audius, Jamendo).
class CatalogueBadge extends StatelessWidget {
  const CatalogueBadge(this.catalogue, {super.key});

  final FreeCatalogue catalogue;

  @override
  Widget build(BuildContext context) {
    final color = catalogueColors(catalogue).first;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        catalogue.label,
        maxLines: 1,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.2,
          color: Color.lerp(
            color,
            Theme.of(context).colorScheme.onSurface,
            0.35,
          ),
        ),
      ),
    );
  }
}

/// Opens [url] in the browser (attribution links).
void openCatalogueLink(String? url) {
  final uri = url == null ? null : Uri.tryParse(url);
  if (uri == null || !uri.isScheme('https')) return;
  launchURL(uri);
}

/// Long press on a catalogue song: its page on the catalogue's site and
/// its licence, as the catalogues' terms ask.
Future<void> showCatalogueSongActions(BuildContext context, Map song) async {
  final catalogue = FreeCatalogue.byId(song['source']);
  if (catalogue == null) return;
  HapticFeedback.selectionClick().ignore();
  final strings = CatalogueStrings.of(context);
  final page = song['sourceUrl']?.toString();
  final license = song['license']?.toString();
  await showModalBottomSheet<void>(
    sheetAnimationStyle: ondeaSheetAnimation,
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    builder: (sheetContext) {
      final colorScheme = Theme.of(sheetContext).colorScheme;
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                song['title']?.toString() ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(song['artist']?.toString() ?? ''),
              trailing: CatalogueBadge(catalogue),
            ),
            ListTile(
              leading: Icon(
                Icons.open_in_new_rounded,
                color: colorScheme.primary,
              ),
              title: Text(strings.seeOn(catalogue.label)),
              onTap: () {
                Navigator.of(sheetContext).pop();
                openCatalogueLink(page ?? catalogue.homepage);
              },
            ),
            if (license != null && license.isNotEmpty)
              ListTile(
                leading: Icon(
                  Icons.copyright_rounded,
                  color: colorScheme.primary,
                ),
                title: Text(strings.license),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  openCatalogueLink(license);
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      );
    },
  );
}

/// Catalogue songs as Breeze's song rows: a tap plays them as a queue
/// from that song, a long press offers the catalogue's page.
class CatalogueSongsSliver extends StatelessWidget {
  const CatalogueSongsSliver({super.key, required this.tracks});

  final List<CatalogueTrack> tracks;

  @override
  Widget build(BuildContext context) {
    final songs = [for (final t in tracks) t.toSong()];
    final margin = ongakuPageMargin(context);
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: margin),
      sliver: SliverList.builder(
        itemCount: songs.length,
        itemBuilder: (context, i) => GestureDetector(
          onLongPress: () => showCatalogueSongActions(context, songs[i]),
          child: SongBar(
            songs[i],
            true,
            key: ValueKey('catalogue-${songs[i]['ytid']}'),
            showMusicDuration: true,
            borderRadius: getItemBorderRadius(i, songs.length),
            onPlay: () => audioHandler.addPlaylistToQueue(
              List<Map>.from(songs),
              replace: true,
              startIndex: i,
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens an artist, album or playlist of a catalogue, in the current tab.
void openCatalogueCollection(
  BuildContext context,
  CatalogueCollection collection,
) {
  Navigator.of(context).push(
    CupertinoPageRoute<void>(
      builder: (_) => CatalogueCollectionPage(collection: collection),
    ),
  );
}

/// A square (round for artists) tile of a collection, with its source.
class CatalogueCollectionTile extends StatelessWidget {
  const CatalogueCollectionTile({
    super.key,
    required this.collection,
    this.showBadge = false,
  });

  final CatalogueCollection collection;
  final bool showBadge;

  @override
  Widget build(BuildContext context) {
    final artwork = OngakuCoverImage(collection.image);
    final subtitle = collection.subtitle;
    return Stack(
      children: [
        OngakuSquareTile(
          artwork: collection.kind == CatalogueCollectionKind.artist
              ? ClipOval(child: artwork)
              : artwork,
          title: collection.title,
          subtitle: subtitle,
          onTap: () => openCatalogueCollection(context, collection),
        ),
        if (showBadge)
          Positioned(
            left: 6,
            top: 6,
            child: IgnorePointer(child: CatalogueBadge(collection.catalogue)),
          ),
      ],
    );
  }
}

/// A horizontal shelf of collections.
class CatalogueCollectionShelf extends StatelessWidget {
  const CatalogueCollectionShelf({
    super.key,
    required this.items,
    this.showBadges = false,
  });

  final List<CatalogueCollection> items;
  final bool showBadges;

  @override
  Widget build(BuildContext context) {
    final width = ongakuShelfItemWidth(context, phone: 2.3, wide: 4.6);
    final scaler = MediaQuery.textScalerOf(context);
    return OngakuShelf(
      height: width + 8 + scaler.scale(14) * 1.4 + scaler.scale(13) * 1.4 + 6,
      itemWidth: width,
      itemCount: items.length,
      itemBuilder: (context, i) =>
          CatalogueCollectionTile(collection: items[i], showBadge: showBadges),
    );
  }
}

/// The catalogue's credit and a link to it, under its lists (the API
/// terms ask apps to credit the artists and the catalogue).
class CatalogueCredit extends StatelessWidget {
  const CatalogueCredit({super.key, required this.catalogue, this.url});

  final FreeCatalogue catalogue;

  /// The page linked (the collection's own page, or the catalogue's site).
  final String? url;

  @override
  Widget build(BuildContext context) {
    final strings = CatalogueStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final margin = ongakuPageMargin(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(margin, 20, margin, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            catalogueCredit(strings, catalogue),
            style: TextStyle(
              fontSize: 13,
              color: colorScheme.onSurface.withValues(alpha: 0.55),
            ),
          ),
          TextButton.icon(
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
            ),
            onPressed: () => openCatalogueLink(url ?? catalogue.homepage),
            icon: const Icon(Icons.open_in_new_rounded, size: 16),
            label: Text(strings.seeOn(catalogue.label)),
          ),
        ],
      ),
    );
  }
}

/// A short message with a retry button (catalogue unreachable).
class CatalogueMessage extends StatelessWidget {
  const CatalogueMessage({super.key, required this.text, this.onRetry});

  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      child: Column(
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15,
              color: colorScheme.onSurface.withValues(alpha: 0.65),
            ),
          ),
          if (onRetry != null)
            TextButton(
              onPressed: onRetry,
              child: Text(CatalogueStrings.of(context).retry),
            ),
        ],
      ),
    );
  }
}

/// A small centred spinner while a catalogue answers.
class CatalogueLoading extends StatelessWidget {
  const CatalogueLoading({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Center(
        child: SizedBox.square(
          dimension: 24,
          child: CircularProgressIndicator(
            strokeWidth: 2.4,
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
      ),
    );
  }
}
