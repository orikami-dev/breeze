/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:flutter/foundation.dart';

/// Breeze 2.4: a name to search, handed to the search page
/// (lib/ongaku/search/unified_search_view.dart listens to it): a name
/// tapped in « Crédits ».
final ondeaSearchRequest = ValueNotifier<String?>(null);
