/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:musify/ongaku/radio/radio_browser.dart'
    show ondeaRadioUserAgent;

/// Request headers for a radio stream, used by `buildAudioSource`.
///
/// Android only lets the app's own network stack speak plain HTTP to
/// 127.0.0.1 (`network_security_config.xml`), and many radios only
/// broadcast in HTTP. Giving a plain-HTTP live stream request headers makes
/// just_audio serve it through its proxy on 127.0.0.1: ExoPlayer then only
/// talks to the device itself, and the stream is fetched by Dart's HTTP
/// client, which also reads old SHOUTcast "ICY 200 OK" answers. The rest of
/// the app keeps HTTPS only. HTTPS streams are untouched (null: played
/// directly), and so is every other song.
Map<String, String>? ondeaRadioStreamHeaders(Map song, Uri uri) {
  if (song['isLive'] != true || uri.scheme != 'http') return null;
  return const {'User-Agent': ondeaRadioUserAgent};
}
