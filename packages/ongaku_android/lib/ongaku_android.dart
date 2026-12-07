/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:flutter/services.dart';

/// What the home screen widgets and the Quick Settings tile show.
class NowPlayingSnapshot {
  const NowPlayingSnapshot({
    required this.hasItem,
    required this.title,
    required this.artist,
    required this.artPath,
    required this.playing,
    required this.liked,
    required this.live,
    required this.active,
  });

  const NowPlayingSnapshot.empty()
    : hasItem = false,
      title = '',
      artist = '',
      artPath = '',
      playing = false,
      liked = false,
      live = false,
      active = false;

  final bool hasItem;
  final String title;
  final String artist;

  /// Artwork file in the app's own storage (cache or artwork folder), or
  /// empty.
  final String artPath;
  final bool playing;
  final bool liked;

  /// A radio stream: no previous / next.
  final bool live;

  /// The player has something loaded (its service is in the foreground), so
  /// the tile can play / pause without opening the app.
  final bool active;

  Map<String, Object> toMap() => {
    'hasItem': hasItem,
    'title': title,
    'artist': artist,
    'artPath': artPath,
    'playing': playing,
    'liked': liked,
    'live': live,
    'active': active,
  };

  @override
  bool operator ==(Object other) =>
      other is NowPlayingSnapshot &&
      other.hasItem == hasItem &&
      other.title == title &&
      other.artist == artist &&
      other.artPath == artPath &&
      other.playing == playing &&
      other.liked == liked &&
      other.live == live &&
      other.active == active;

  @override
  int get hashCode => Object.hash(
    hasItem,
    title,
    artist,
    artPath,
    playing,
    liked,
    live,
    active,
  );
}

/// Ondéa's Android integrations (home screen widgets, Quick Settings tile,
/// artwork for the car, car connection).
class OngakuAndroid {
  OngakuAndroid._();

  static const _methods = MethodChannel('ongaku_android');
  static const _car = EventChannel('ongaku_android/car');

  /// The installed package name (with the flavour and build type suffixes).
  static Future<String?> packageName() =>
      _methods.invokeMethod<String>('packageName');

  /// Authority of the content provider that serves artwork to the car.
  static Future<String?> artAuthority() =>
      _methods.invokeMethod<String>('artAuthority');

  /// Redraws the widgets and the tile.
  static Future<void> updateNowPlaying(NowPlayingSnapshot snapshot) =>
      _methods.invokeMethod<void>('updateNowPlaying', snapshot.toMap());

  /// What the tile asked when it opened the app ("play"), once. Requests
  /// older than a minute are dropped.
  static Future<String?> takeLaunchAction() =>
      _methods.invokeMethod<String>('takeLaunchAction');

  /// Called when the tile left a launch action while the app runs.
  static void onLaunchAction(void Function() handler) {
    _methods.setMethodCallHandler((call) async {
      if (call.method == 'launchAction') handler();
    });
  }

  /// True while the phone is connected to a car (Android Auto or car mode).
  /// The current state comes first.
  static Stream<bool> get carConnected =>
      _car.receiveBroadcastStream().map((event) => event == true);
}
