/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/transfert/transfer_links.dart';
import 'package:musify/utilities/platform_utils.dart';
import 'package:simple_icons/simple_icons.dart';

/// A music app Ondéa can send the listener to, to share playlists back.
@immutable
class MusicApp {
  const MusicApp(this.service, this.packageName);

  final MusicService service;

  /// Android package. Each one is also declared in the manifest's
  /// `<queries>` (Android 11+ only shows an app the packages it names) and
  /// in the allowlist of `OndeaTransferPlugin` (Kotlin).
  final String packageName;

  String get name => service.label;
}

/// The apps the assistant looks for, in the order it lists them.
const musicApps = <MusicApp>[
  MusicApp(MusicService.spotify, 'com.spotify.music'),
  MusicApp(MusicService.deezer, 'deezer.android.app'),
  MusicApp(MusicService.youtubeMusic, 'com.google.android.apps.youtube.music'),
  MusicApp(MusicService.appleMusic, 'com.apple.android.music'),
  MusicApp(MusicService.amazonMusic, 'com.amazon.mp3'),
  MusicApp(MusicService.tidal, 'com.aspiro.tidal'),
  MusicApp(MusicService.soundCloud, 'com.soundcloud.android'),
  MusicApp(MusicService.qobuz, 'com.qobuz.music'),
];

/// The service's logo from Simple Icons, or null when it has none (Amazon
/// Music and Qobuz: a letter stands in).
IconData? serviceIcon(MusicService service) => switch (service) {
  MusicService.spotify => SimpleIcons.spotify,
  MusicService.deezer => SimpleIcons.deezer,
  MusicService.appleMusic => SimpleIcons.applemusic,
  MusicService.youtubeMusic => SimpleIcons.youtubemusic,
  MusicService.youtube => SimpleIcons.youtube,
  MusicService.soundCloud => SimpleIcons.soundcloud,
  MusicService.tidal => SimpleIcons.tidal,
  MusicService.amazonMusic || MusicService.qobuz => null,
  MusicService.file => Icons.description_rounded,
};

/// The service's colour, for its logo tile.
Color serviceColor(MusicService service) => switch (service) {
  MusicService.spotify => const Color(0xFF1DB954),
  MusicService.deezer => SimpleIconColors.deezer,
  MusicService.appleMusic => SimpleIconColors.applemusic,
  MusicService.youtubeMusic || MusicService.youtube => const Color(0xFFFF0000),
  MusicService.soundCloud => SimpleIconColors.soundcloud,
  MusicService.tidal => const Color(0xFF000000),
  MusicService.amazonMusic => const Color(0xFF1A98B9),
  MusicService.qobuz => const Color(0xFF0B5FD6),
  MusicService.file => const Color(0xFF8E8E93),
};

/// The service's logo on a rounded tile of its colour.
class ServiceLogo extends StatelessWidget {
  const ServiceLogo(this.service, {super.key, this.size = 36});

  final MusicService service;
  final double size;

  @override
  Widget build(BuildContext context) {
    final icon = serviceIcon(service);
    final outline = Theme.of(context).colorScheme.outlineVariant;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: ShapeDecoration(
          color: serviceColor(service),
          shape: RoundedSuperellipseBorder(
            borderRadius: BorderRadius.circular(size * 0.27),
            // TIDAL's black tile stays visible on a dark background.
            side: BorderSide(
              color: outline.withValues(alpha: 0.35),
              width: 0.5,
            ),
          ),
        ),
        child: icon != null
            ? Icon(icon, size: size * 0.56, color: Colors.white)
            : Text(
                service.label.substring(0, 1).toLowerCase(),
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: size * 0.56,
                  height: 1,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
      ),
    );
  }
}

/// Finds which [musicApps] are installed and opens them, through the
/// `ondea/transfer` channel (`OndeaTransferPlugin`, Kotlin). Android only:
/// elsewhere no app is found.
///
/// Only the packages of [musicApps] are ever asked about, and only whether
/// they can be opened: Ondéa never reads another app's data.
class MusicAppDetector {
  MusicAppDetector({MethodChannel? channel, this.supportedOverride})
    : _channel = channel ?? const MethodChannel('ondea/transfer');

  final MethodChannel _channel;

  /// Forces the platform check (tests); Android only by default.
  final bool? supportedOverride;

  bool get supported => supportedOverride ?? isAndroidPlatform;

  /// The installed apps, in the order of [musicApps]; none on error.
  Future<List<MusicApp>> installed() async {
    if (!supported) return const [];
    try {
      final found = await _channel
          .invokeListMethod<String>('installed', {
            'packages': [for (final app in musicApps) app.packageName],
          })
          .timeout(const Duration(seconds: 5));
      final names = {...?found};
      return [
        for (final app in musicApps)
          if (names.contains(app.packageName)) app,
      ];
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    } on TimeoutException {
      return const [];
    }
  }

  /// Opens [app] on its home screen; false when it could not be opened.
  Future<bool> open(MusicApp app) async {
    if (!supported) return false;
    try {
      final opened = await _channel
          .invokeMethod<bool>('open', {'package': app.packageName})
          .timeout(const Duration(seconds: 5));
      return opened ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    } on TimeoutException {
      return false;
    }
  }
}
