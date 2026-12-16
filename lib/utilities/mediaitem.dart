/*
 *     Copyright (C) 2026 Valeri Gokadze
 *
 *     Musify is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 *
 *     Musify is distributed in the hope that it will be useful,
 *     but WITHOUT ANY WARRANTY; without even the implied warranty of
 *     MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *     GNU General Public License for more details.
 *
 *     You should have received a copy of the GNU General Public License
 *     along with this program.  If not, see <https://www.gnu.org/licenses/>.
 *
 *
 *     For more information about Musify, including how to contribute,
 *     please visit: https://github.com/gokadzev/Musify
 */

import 'package:audio_service/audio_service.dart';
import 'package:musify/ongaku/android/car_art.dart'; // Breeze 3.0.1
import 'package:musify/ongaku/storage/artwork/ondea_artwork.dart';
import 'package:musify/ongaku/storage/storage_hooks.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/utilities/media_duration.dart';

Map mediaItemToMap(MediaItem mediaItem) {
  final extras = mediaItem.extras;
  return {
    'id': mediaItem.id,
    'ytid': extras?['ytid'],
    'album': mediaItem.album.toString(),
    // Ondéa: the stored title and artist, not the cleaned ones shown.
    'artist': extras?['ondeaRawArtist'] ?? mediaItem.artist.toString(),
    'title': extras?['ondeaRawTitle'] ?? mediaItem.title,
    'artistId': extras?['artistId'],
    'videoAuthor': extras?['videoAuthor'],
    'highResImage': extras?['highResImage'] ?? mediaItem.artUri.toString(),
    'lowResImage': extras?['lowResImage'],
    'isLive': extras?['isLive'] ?? false,
    if (extras?['explicit'] == true) 'explicit': true, // Breeze 2.3
    if (mediaItem.duration case final duration?) 'duration': duration.inSeconds,
    // Ongaku: keep local files playable when the song is liked or added to a
    // playlist from the player.
    if (extras?['isLocal'] == true) ...{
      'isLocal': true,
      'audioPath': extras?['audioPath'],
      'artworkPath': extras?['localArtworkPath'],
    },
  };
}

MediaItem mapToMediaItem(Map song) {
  final ytid = song['ytid']?.toString();
  final offlineSong = ytid != null
      ? getOfflineSongByYtid(ytid)
      : <String, dynamic>{};
  final isOffline = offlineSong.isNotEmpty;

  // Ongaku: songs imported from the device carry their own artwork file.
  final isLocal = song['isLocal'] == true;
  final localArtwork = isLocal ? song['artworkPath']?.toString() : null;

  final artUri = isOffline && offlineSong['artworkPath'] != null
      ? Uri.file(offlineSong['artworkPath'].toString())
      : localArtwork != null
      ? Uri.file(localArtwork)
      : Uri.parse(song['highResImage'].toString());

  final shownArt = ondeaArtUri(song, artUri);
  return MediaItem(
    id: song['id'].toString(),
    // Ondéa: titles cleaned for display ("(Official Video)" removed, guests
    // with the artist), the real album cover of a clip when known.
    artist: ondeaDisplayArtist(song['artist'], song['title']).trim(),
    title: ondeaDisplayTitle(song['title'], song['artist']),
    artUri: shownArt,
    duration: readMediaDuration(song['duration']),
    extras: {
      'ondeaRawTitle': song['title']?.toString(),
      'ondeaRawArtist': song['artist']?.toString(),
      'lowResImage': song['lowResImage'],
      'ytid': song['ytid'],
      'artistId': song['artistId'],
      'videoAuthor': song['videoAuthor'],
      'isLive': song['isLive'],
      'highResImage': song['highResImage'],
      if (song['explicit'] == true) 'explicit': true, // Breeze 2.3: « E »
      ...breezeCarArtExtra(shownArt), // Breeze 3.0.1: the car's cover
      'artWorkPath':
          (isOffline
                  ? offlineSong['artworkPath']
                  : localArtwork ?? song['highResImage'])
              ?.toString() ??
          '',
      if (isLocal) ...{
        'isLocal': true,
        'audioPath': song['audioPath'],
        'localArtworkPath': localArtwork,
      },
    },
  );
}

/// Compares two Duration objects with tolerance for minor differences.
///
/// This prevents unnecessary updates when duration values have minor variations
/// (e.g., due to buffering or precision differences).
bool durationEquals(Duration? prev, Duration? curr) {
  if (prev == curr) return true;
  if (prev == null || curr == null) return prev == curr;

  // Consider durations equal if they differ by less than 1 second
  return (prev - curr).abs() < const Duration(seconds: 1);
}
