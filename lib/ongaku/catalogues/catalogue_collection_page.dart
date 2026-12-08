/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/catalogues/catalogue_models.dart';
import 'package:musify/ongaku/catalogues/catalogue_widgets.dart';
import 'package:musify/ongaku/catalogues/free_music.dart';
import 'package:musify/ongaku/home/home_widgets.dart';
import 'package:musify/ongaku/l10n/catalogue_strings.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';

/// An artist, album or playlist of a free catalogue, on Breeze's song list
/// page (cover, Lecture, Aléatoire, songs), with the catalogue's credit
/// and a link to the collection's own page under the songs.
class CatalogueCollectionPage extends StatefulWidget {
  const CatalogueCollectionPage({super.key, required this.collection});

  final CatalogueCollection collection;

  @override
  State<CatalogueCollectionPage> createState() =>
      _CatalogueCollectionPageState();
}

class _CatalogueCollectionPageState extends State<CatalogueCollectionPage> {
  late Future<List<CatalogueTrack>> _tracks;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _tracks = FreeMusic.instance.tracksOf(widget.collection);
  }

  @override
  Widget build(BuildContext context) {
    final strings = CatalogueStrings.of(context);
    final collection = widget.collection;
    final kind = switch (collection.kind) {
      CatalogueCollectionKind.artist => strings.kindArtist,
      CatalogueCollectionKind.album => strings.kindAlbum,
      CatalogueCollectionKind.playlist => strings.kindPlaylist,
    };
    final cover = OngakuCoverImage(collection.image);
    return FutureBuilder<List<CatalogueTrack>>(
      future: _tracks,
      builder: (context, snapshot) {
        final tracks = snapshot.data ?? const <CatalogueTrack>[];
        final Widget status;
        if (snapshot.connectionState != ConnectionState.done) {
          status = const CatalogueLoading();
        } else if (snapshot.hasError) {
          status = CatalogueMessage(
            text: strings.unreachable(collection.catalogue.label),
            onRetry: () => setState(_load),
          );
        } else if (tracks.isEmpty) {
          status = CatalogueMessage(text: strings.nothing);
        } else {
          status = const SizedBox.shrink();
        }
        return OndeaSongListPage(
          title: collection.title,
          subtitle: [
            kind,
            if (collection.subtitle != null) collection.subtitle!,
            collection.catalogue.label,
          ].join(' · '),
          songs: [for (final t in tracks) t.toSong()],
          colors: catalogueColors(collection.catalogue),
          cover: collection.kind == CatalogueCollectionKind.artist
              ? ClipOval(child: cover)
              : cover,
          onSongLongPress: showCatalogueSongActions,
          footer: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              status,
              CatalogueCredit(
                catalogue: collection.catalogue,
                url: collection.pageUrl,
              ),
            ],
          ),
        );
      },
    );
  }
}
