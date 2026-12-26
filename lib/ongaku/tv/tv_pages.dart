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
import 'package:musify/ongaku/tv/tv_explore.dart';
import 'package:musify/ongaku/tv/tv_home.dart';
import 'package:musify/ongaku/tv/tv_library.dart';
import 'package:musify/ongaku/tv/tv_radio.dart';
import 'package:musify/ongaku/tv/tv_search.dart';
import 'package:musify/ongaku/tv/tv_widgets.dart';

/// The tabs that have a page of their own on a TV.
enum BreezeTvRoot { home, explore, library, radios, search }

/// Breeze 3.0 (tv10): the hook of the tabs' first pages: on a TV the
/// remote-first page of [root], elsewhere [touch], unchanged.
Widget breezeTvOr(BreezeTvRoot root, Widget touch) => BreezeTvSwitch(
  tv: (_) => switch (root) {
    BreezeTvRoot.home => const BreezeTvHomePage(),
    BreezeTvRoot.explore => const BreezeTvExplorePage(),
    BreezeTvRoot.library => const BreezeTvLibraryPage(),
    BreezeTvRoot.radios => const BreezeTvRadioPage(),
    BreezeTvRoot.search => const BreezeTvSearchPage(),
  },
  child: touch,
);
