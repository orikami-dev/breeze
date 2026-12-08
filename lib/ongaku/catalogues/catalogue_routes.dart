/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/catalogues/catalogue_page.dart';
import 'package:musify/ongaku/catalogues/catalogue_widgets.dart';
import 'package:musify/ongaku/l10n/catalogue_strings.dart';
import 'package:musify/ongaku/ongaku_routes.dart' show PushPageBuilder;
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';

/// `<tab>/free/<catalogue>`: a free catalogue's page (Explore's « Musique
/// libre » cards). Artists, albums and playlists are pushed from there
/// with the navigator.
List<GoRoute> freeMusicRoutes(PushPageBuilder pushPage) => [
  GoRoute(
    path: 'free/:catalogue',
    pageBuilder: (context, state) {
      final catalogue = FreeCataloguePage.catalogueOf(
        state.pathParameters['catalogue'],
      );
      return pushPage(
        child: catalogue == null
            ? const _Unavailable()
            : FreeCataloguePage(catalogue: catalogue),
        state: state,
      );
    },
  ),
];

class _Unavailable extends StatelessWidget {
  const _Unavailable();

  @override
  Widget build(BuildContext context) {
    final strings = CatalogueStrings.of(context);
    return Scaffold(
      body: ListView(
        children: [
          OngakuLargeTitle(title: strings.freeMusic, showBack: true),
          CatalogueMessage(text: strings.nothing),
        ],
      ),
    );
  }
}
