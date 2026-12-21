/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:musify/ongaku/catalogues/catalogue_sources.dart';
import 'package:musify/ongaku/catalogues/soundcloud_source.dart';
import 'package:musify/ongaku/podcasts/podcast_playback.dart';
import 'package:musify/ongaku/serveurs/server_source.dart';
import 'package:musify/ongaku/sources/ondea_source.dart';

/// Registers every Breeze 2.1 source (one line each), at start.
void ondeaRegisterSources() {
  // Breeze 2.1: each source adds its registerOndeaSource(...) line here.
  registerOndeaSource(const AudiusSource()); // Musique libre: Audius
  registerOndeaSource(JamendoSource()); // Musique libre: Jamendo
  registerOndeaSource(ondeaPodcastSource());
  registerOndeaSource(SoundCloudSource()); // Breeze 3.2: imported sets
  registerServerSources(); // Jellyfin and Subsonic servers (both ids).
}
