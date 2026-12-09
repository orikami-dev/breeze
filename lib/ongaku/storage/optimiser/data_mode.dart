/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:math' as math;

import 'package:musify/ongaku/storage/storage_policy.dart';
import 'package:musify/ongaku/storage/storage_settings.dart';
import 'package:ondea_storage/ondea_storage.dart';

/// Breeze 2.2 « Économiser les données »: the one place that says whether
/// data is being saved now. On a metered network (mobile data, a phone's
/// hotspot) with the switch on: streams in the lower quality (see
/// `effectiveStreamQuality`), no clip videos, no HD artwork. The clip video
/// setting stays as the user set it: it is only held back while saving.
///
/// The network and the switch are read through functions, so tests give
/// their own.
class DataMode {
  const DataMode({required this.network, required this.saverOn});

  /// The network in use, null when unknown (desktop, tests).
  final NetworkState? Function() network;

  /// Whether « Économiser les données » is on.
  final bool Function() saverOn;

  /// Whether data is counted now.
  bool get metered => isMeteredNetwork(network());

  /// Whether data is being saved now.
  bool get saving => saverOn() && metered;

  /// Whether a clip video may load now.
  bool get mayLoadClipVideos => !saving;

  /// Whether artwork may load in HD now.
  bool get mayLoadHdArtwork => !saving;

  /// The biggest artwork to fetch while saving data, in pixels.
  static const savingArtworkPixels = 300;

  /// [pixels] for an artwork download, capped while saving data.
  int artworkPixels(int pixels) =>
      saving ? math.min(pixels, savingArtworkPixels) : pixels;
}

/// The app's data mode: Android's network and the Stockage switch.
final ondeaDataMode = DataMode(
  network: () => ondeaNetwork.value,
  saverOn: () => ondeaDataSaver.value,
);
