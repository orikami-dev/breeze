/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:flutter/foundation.dart';
import 'package:musify/database/radio_stations.db.dart';
import 'package:musify/models/radio_model.dart';
import 'package:musify/services/common_services.dart'
    show userLikedRadioStations;

/// The user's favourite stations, for the car's Radios tab.
///
/// Integration point: the world radio directory plugs its favourites (kept
/// in Hive) here, mapped to Musify's [RadioStation], for example
/// `radioStationsProvider = () async => favourites.map(toRadio).toList();`
/// and calls [notifyRadioStationsChanged] when they change. Left null, or
/// when it fails or times out, the tab shows the stations liked among
/// Musify's fixed list.
Future<List<RadioStation>> Function()? radioStationsProvider;

/// Redraws the car's Radios tab (call it when the provider's favourites
/// change).
void notifyRadioStationsChanged() => radioStationsRevision.value++;

/// Bumped by [notifyRadioStationsChanged]; the car browser listens to it.
final radioStationsRevision = ValueNotifier<int>(0);

/// The Radios tab: favourites first, then Musify's fixed stations that are
/// not already among them.
typedef AutoRadioStations = ({
  List<RadioStation> favourites,
  List<RadioStation> stations,
});

const _providerTimeout = Duration(seconds: 6);
const _maxFavourites = 60;

/// Stations liked among Musify's fixed list, in the list's order.
List<RadioStation> likedFixedStations() {
  final liked = userLikedRadioStations.value.toSet();
  return [
    for (final station in radioStationsDB)
      if (liked.contains(station.id)) station,
  ];
}

bool _valid(RadioStation station) {
  if (station.id.isEmpty || station.name.trim().isEmpty) return false;
  final uri = Uri.tryParse(station.streamUrl);
  return uri != null &&
      (uri.scheme == 'https' || uri.scheme == 'http') &&
      uri.host.isNotEmpty;
}

/// Reads [radioStationsProvider] with a time limit, falling back to the
/// liked fixed stations.
Future<AutoRadioStations> loadAutoRadioStations({
  void Function(Object error)? onError,
}) async {
  var favourites = likedFixedStations();
  final provider = radioStationsProvider;
  if (provider != null) {
    try {
      final provided = await provider().timeout(_providerTimeout);
      final seen = <String>{};
      final valid = [
        for (final station in provided)
          if (_valid(station) && seen.add(station.id)) station,
      ];
      if (valid.isNotEmpty) {
        // Musify's own liked stations stay, after the provider's.
        favourites = [
          ...valid,
          for (final station in favourites)
            if (seen.add(station.id)) station,
        ];
      }
    } catch (error) {
      onError?.call(error);
    }
  }
  if (favourites.length > _maxFavourites) {
    favourites = favourites.sublist(0, _maxFavourites);
  }
  final favouriteIds = {for (final s in favourites) s.id};
  return (
    favourites: favourites,
    stations: [
      for (final station in radioStationsDB)
        if (!favouriteIds.contains(station.id)) station,
    ],
  );
}
