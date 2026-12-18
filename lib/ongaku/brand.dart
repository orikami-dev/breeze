/*
 *     Ondéa (formerly Ongaku) — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:ui' show PlatformDispatcher;

import 'package:musify/localization/app_localizations.dart';

/// Everything that names the app lives here, so upstream Musify files only
/// need a one-line reference instead of a hard-coded name.
const appName = 'Breeze';

/// The app's name up to 1.3, still shown on the About page ("Anciennement
/// Ongaku") so users recognise the app after the update.
const formerAppName = 'Ongaku';

/// ORIKAMI, the studio publishing the app (credited as "Ondéa par ORIKAMI").
const studioName = 'ORIKAMI';

/// Android application id (must match android/app/build.gradle.kts). From
/// 2.3 it is `dev.orikami.breeze` (Orikami, 2026-12-10): a new app for
/// Android, installed next to the previous ones, whose library comes over
/// with « Importer depuis l'ancienne app » (bibliotheque/ongaku_import.dart).
const androidApplicationId = 'dev.orikami.breeze';

/// Breeze 2.0–2.2's application id (the previous Breeze, offered first by
/// the import). Deliberately the old id: do not rename.
const previousAndroidApplicationId = 'com.orikami.breeze';

/// Ongaku's application id (up to 1.3), offered by the import when the
/// previous Breeze is not installed.
const formerAndroidApplicationId = 'com.orikami.ongaku';

/// GitHub repository that publishes Breeze releases (used by update checks).
/// Ongaku 1.3 still reads `ongaku`: its `update` branch announces Breeze.
const releaseRepoOwner = 'orikami-dev';
const releaseRepoName = 'breeze';

const updateCheckUrl =
    'https://raw.githubusercontent.com/$releaseRepoOwner/$releaseRepoName/update/check.json';
const latestReleaseApiUrl =
    'https://api.github.com/repos/$releaseRepoOwner/$releaseRepoName/releases/latest';

/// ASCII only: some download managers and file systems mangle accents.
const apkDownloadFilename = 'Breeze.apk';

/// The app's own version, not Musify's: 1.0.x for upstream fixes only,
/// 1.x.0 for a visible feature, x.0 for a redesign (2.0: Ondéa). Keep it in
/// step with `version:` in pubspec.yaml, whose version code only goes up
/// (Ongaku 1.3 was 1330, Ondéa 2.0 is 2000).
const ongakuVersion = '3.0.2';

/// The version code of pubspec.yaml, for the logs report and the in-app
/// update check (an update must have a higher code).
const ongakuVersionCode = 3020;

/// The app's author, credited first on the About and sponsor sections.
const ongakuAuthor = 'Orikami';

/// The app's public repository and donation page. Shown dimmed ("bientôt
/// disponible") until they exist: set them once they are online.
// ignore: unnecessary_nullable_for_final_variable_declarations
const String? ongakuRepoUrl = 'https://github.com/orikami-dev/breeze';
const String? ongakuSponsorUrl = null;

/// Upstream project this app is based on (credited in the About page).
const upstreamName = 'Musify';
const upstreamAuthor = 'Valeri Gokadze';
const upstreamUrl = 'https://github.com/gokadzev/Musify';
const upstreamSponsorUrl = 'https://ko-fi.com/gokadzev';

/// Default accent of the Ondéa theme: the aurora pink of the icon (it
/// replaced Apple Music's red in 2.0; an accent the user chose is kept).
const ondeaAccentValue = 0xFFFF2E7E;

/// Small one-colour wave of the app, for the listening recap card.
const appGlyphAsset = 'assets/icons/ondea_glyph.png';

/// Language used until the user picks one: the phone's, when the app has
/// it, otherwise English (Musify always starts in English).
String ongakuDefaultLanguageCode() {
  final code = PlatformDispatcher.instance.locale.languageCode;
  return AppLocalizations.supportedLocales.any((l) => l.languageCode == code)
      ? code
      : 'en';
}
