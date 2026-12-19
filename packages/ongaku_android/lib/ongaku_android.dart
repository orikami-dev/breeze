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

/// Colours of the widgets' glass for one mode (day or night), as ARGB
/// integers. Computed in Dart (lib/ongaku/android/widget_glass.dart), where
/// the contrast rule is tested; Android only applies them.
class WidgetGlassColors {
  const WidgetGlassColors({
    required this.surface,
    required this.surfaceAlpha,
    required this.text,
    required this.textSecondary,
    required this.accent,
    required this.onAccent,
  });

  /// The glass colour, opaque (0xFFRRGGBB).
  final int surface;

  /// Opacity of the glass over the wallpaper, 0 to 255.
  final int surfaceAlpha;

  /// Titles and icons.
  final int text;

  /// Artist line and times.
  final int textSecondary;

  /// Fill of the play button, and its glyph.
  final int accent;
  final int onAccent;

  Map<String, Object> toMap() => {
    'surface': surface,
    'surfaceAlpha': surfaceAlpha,
    'text': text,
    'textSecondary': textSecondary,
    'accent': accent,
    'onAccent': onAccent,
  };

  @override
  bool operator ==(Object other) =>
      other is WidgetGlassColors &&
      other.surface == surface &&
      other.surfaceAlpha == surfaceAlpha &&
      other.text == text &&
      other.textSecondary == textSecondary &&
      other.accent == accent &&
      other.onAccent == onAccent;

  @override
  int get hashCode =>
      Object.hash(surface, surfaceAlpha, text, textSecondary, accent, onAccent);
}

/// The look of the widgets: the app's day or night choice and the glass
/// colours of both, so « Système » can follow the phone with the app closed.
class WidgetStyle {
  const WidgetStyle({
    required this.mode,
    required this.day,
    required this.night,
  });

  /// `system`, `light` or `dark` (the app's « Clair ou sombre »).
  final String mode;
  final WidgetGlassColors day;
  final WidgetGlassColors night;

  Map<String, Object> toMap() => {
    'mode': mode,
    'day': day.toMap(),
    'night': night.toMap(),
  };

  @override
  bool operator ==(Object other) =>
      other is WidgetStyle &&
      other.mode == mode &&
      other.day == day &&
      other.night == night;

  @override
  int get hashCode => Object.hash(mode, day, night);
}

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
    this.resumable = false,
    this.positionMs = 0,
    this.durationMs = 0,
    this.speed = 1,
    this.sentAtMs = 0,
    this.style,
  });

  const NowPlayingSnapshot.empty()
    : hasItem = false,
      title = '',
      artist = '',
      artPath = '',
      playing = false,
      liked = false,
      live = false,
      active = false,
      resumable = false,
      positionMs = 0,
      durationMs = 0,
      speed = 1,
      sentAtMs = 0,
      style = null;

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

  /// Nothing is loaded but a play would start something (« Reprendre »).
  final bool resumable;

  /// Position at [sentAtMs] (wall clock), and the song's length (0 when
  /// unknown). The widgets count on from there by themselves while it
  /// plays: no update per second.
  final int positionMs;
  final int durationMs;
  final double speed;
  final int sentAtMs;

  /// Glass colours; null keeps the ones the widgets already have.
  final WidgetStyle? style;

  Map<String, Object> toMap() => {
    'hasItem': hasItem,
    'title': title,
    'artist': artist,
    'artPath': artPath,
    'playing': playing,
    'liked': liked,
    'live': live,
    'active': active,
    'resumable': resumable,
    'positionMs': positionMs,
    'durationMs': durationMs,
    'speed': speed,
    'sentAtMs': sentAtMs,
    if (style != null) 'style': style!.toMap(),
  };

  /// Where the song is at [nowMs], counting on from [positionMs] while it
  /// plays.
  int positionAt(int nowMs) {
    if (!playing) return positionMs;
    final elapsed = ((nowMs - sentAtMs) * speed).round();
    return positionMs + (elapsed < 0 ? 0 : elapsed);
  }

  /// Whether [other] shows the same thing: the same song, state and
  /// colours, and a position that follows from this one (no seek). Used to
  /// skip redraws.
  bool showsSameAs(NowPlayingSnapshot other, {int toleranceMs = 1500}) {
    if (!_sameState(other)) return false;
    final expected = positionAt(other.sentAtMs);
    return (expected - other.positionMs).abs() <= toleranceMs;
  }

  bool _sameState(NowPlayingSnapshot other) =>
      other.hasItem == hasItem &&
      other.title == title &&
      other.artist == artist &&
      other.artPath == artPath &&
      other.playing == playing &&
      other.liked == liked &&
      other.live == live &&
      other.active == active &&
      other.resumable == resumable &&
      other.durationMs == durationMs &&
      other.speed == speed &&
      other.style == style;

  @override
  bool operator ==(Object other) =>
      other is NowPlayingSnapshot &&
      _sameState(other) &&
      other.positionMs == positionMs &&
      other.sentAtMs == sentAtMs;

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
    resumable,
    positionMs,
    durationMs,
    speed,
    sentAtMs,
    style,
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

  /// Breeze 3.1: the language chosen for the app in Android 13+'s « Langue
  /// des applis », as a BCP 47 tag; '' when it follows the phone's
  /// language; null before Android 13 (and off Android).
  static Future<String?> appLanguage() =>
      _methods.invokeMethod<String>('appLanguage');

  /// Breeze 3.1: sets it ('' goes back to the phone's language). False
  /// before Android 13.
  static Future<bool> setAppLanguage(String tag) async =>
      await _methods.invokeMethod<bool>('setAppLanguage', {'tag': tag}) ??
      false;

  /// What the tile or the « Raccourcis » widget asked when it opened the
  /// app ("play", "mix", "favorites", "offlineRadio"), once. Requests older
  /// than a minute are dropped.
  static Future<String?> takeLaunchAction() =>
      _methods.invokeMethod<String>('takeLaunchAction');

  /// Called when the tile or a widget left a launch action while the app
  /// runs.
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

/// Breeze 2.4: the floating lyrics bubble over other apps (« Paroles
/// flottantes »). The app sends a line only when it changes; Android draws
/// it and reports the bubble's buttons back.
class BreezeLyricsBubble {
  BreezeLyricsBubble._();

  static const _channel = MethodChannel('ongaku_android/bulle');

  /// Whether Android lets the app draw over other apps.
  static Future<bool> canDrawOverlays() async =>
      await _channel.invokeMethod<bool>('canDrawOverlays') ?? false;

  /// Opens Android's « Afficher par-dessus les autres applis » page for the
  /// app; false when it could not open.
  static Future<bool> openOverlaySettings() async =>
      await _channel.invokeMethod<bool>('openOverlaySettings') ?? false;

  /// Shows or updates the bubble. [size] is `small`, `medium` or `large`;
  /// [labels] are the texts Android shows (`close`, `open`).
  static Future<void> show({
    required String mediaId,
    required String line,
    required String next,
    required String size,
    required Map<String, String> labels,
  }) => _channel.invokeMethod<void>('show', {
    'mediaId': mediaId,
    'line': line,
    'next': next,
    'size': size,
    'labels': labels,
  });

  static Future<void> hide() => _channel.invokeMethod<void>('hide');

  /// [onClosed]: the bubble was dropped on « Fermer » (with the song's id);
  /// [onOpenPlayer]: its open button or a double tap.
  static void listen({
    required void Function(String mediaId) onClosed,
    required void Function() onOpenPlayer,
  }) {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'closed':
          final args = call.arguments;
          onClosed(args is Map ? (args['mediaId']?.toString() ?? '') : '');
        case 'openPlayer':
          onOpenPlayer();
      }
    });
  }
}
