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

import 'dart:async';
import 'dart:io' show Platform; // Breeze 3.0.3

import 'package:app_links/app_links.dart';
import 'package:audio_service/audio_service.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/ongaku/android/app_language.dart'; // Breeze 3.1
import 'package:musify/ongaku/android/car_art.dart'; // Breeze 3.0.2
import 'package:musify/ongaku/brand.dart';
import 'package:musify/ongaku/ensemble/ensemble_routes.dart'
    show breezeEnsembleLink; // Breeze 3.0
import 'package:musify/ongaku/ensemble/link_confirm.dart'
    show breezeConfirmPlaylistLink; // Breeze 3.1
import 'package:musify/ongaku/integration/ondea_wiring.dart';
import 'package:musify/ongaku/maj/update_service.dart'; // Breeze 2.3: updates
import 'package:musify/ongaku/profils/profils_service.dart'; // Breeze 3.0
import 'package:musify/ongaku/services/ongaku_notification.dart';
import 'package:musify/ongaku/services/ongaku_updates.dart';
import 'package:musify/ongaku/sound/sound_start.dart';
import 'package:musify/ongaku/sources/sources_init.dart';
import 'package:musify/ongaku/storage/ongaku_data_move.dart';
import 'package:musify/ongaku/storage/storage_start.dart';
import 'package:musify/ongaku/theme/ongaku_palettes.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:musify/ongaku/transfert/transfer_entry.dart';
import 'package:musify/ongaku/tv/tv_cirrus.dart'; // Breeze 3.3
import 'package:musify/ongaku/tv/tv_focus.dart'; // Breeze 3.0: TV
import 'package:musify/ongaku/tv/tv_mode.dart'; // Breeze 3.3
import 'package:musify/ongaku/visuel/artwork_theme.dart';
import 'package:musify/ongaku/widgets/ongaku_system_bars.dart';
import 'package:musify/screens/local_sync_page.dart';
import 'package:musify/services/audio_service.dart';
import 'package:musify/services/data_manager.dart';
import 'package:musify/services/desktop_media_artwork.dart';
import 'package:musify/services/io_service.dart';
import 'package:musify/services/linux_media_controls.dart';
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/services/local_sync_service.dart';
import 'package:musify/services/logger_service.dart';
import 'package:musify/services/playlist_sharing.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/services/update_manager.dart';
import 'package:musify/services/windows_media_controls.dart';
import 'package:musify/theme/app_themes.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/utilities/language_utils.dart';
import 'package:musify/utilities/platform_utils.dart';
import 'package:musify/utilities/playlist_utils.dart';
import 'package:musify/utilities/sharing_intent.dart';
import 'package:path_provider/path_provider.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';

late MusifyAudioHandler audioHandler;
LinuxMediaControls? linuxMediaControls;
WindowsMediaControls? windowsMediaControls;
StreamSubscription<String?>? sharingIntentSubscription;
StreamSubscription<Uri?>? appLinksSubscription;

final logger = Logger();
final appLinks = AppLinks();

bool isFdroidBuild = false;
bool isUpdateChecked = false;

class Musify extends StatefulWidget {
  const Musify({super.key});

  static Future<void> updateAppState(
    BuildContext context, {
    ThemeMode? newThemeMode,
    Locale? newLocale,
    Color? newAccentColor,
    bool? useSystemColor,
  }) async {
    context.findAncestorStateOfType<_MusifyState>()!.changeSettings(
      newThemeMode: newThemeMode,
      newLocale: newLocale,
      newAccentColor: newAccentColor,
      systemColorStatus: useSystemColor,
    );
  }

  @override
  _MusifyState createState() => _MusifyState();
}

class _MusifyState extends State<Musify> with WidgetsBindingObserver {
  void changeSettings({
    ThemeMode? newThemeMode,
    Locale? newLocale,
    Color? newAccentColor,
    bool? systemColorStatus,
  }) {
    setState(() {
      if (newThemeMode != null) {
        themeMode = newThemeMode;
        brightness = getBrightnessFromThemeMode(newThemeMode);
      }
      if (newLocale != null) {
        languageSetting = newLocale;
      }
      if (newAccentColor != null) {
        if (systemColorStatus != null &&
            useSystemColor.value != systemColorStatus) {
          useSystemColor.value = systemColorStatus;
          addOrUpdateData<bool>(
            'settings',
            'useSystemColor',
            systemColorStatus,
          );
        }
        primaryColorSetting = newAccentColor;
      }
    });
  }

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);
    // Breeze 3.1: one language setting with Android 13+'s « Langue des applis ».
    BreezeAppLanguage.start((locale) {
      if (mounted) changeSettings(newLocale: locale);
    });

    if (isMobilePlatform) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }

    final platformDispatcher = PlatformDispatcher.instance;

    // This callback is called every time the brightness changes.
    platformDispatcher.onPlatformBrightnessChanged = () {
      if (themeMode == ThemeMode.system) {
        setState(() {
          brightness = platformDispatcher.platformBrightness;
        });
      }
    };

    offlineMode.addListener(_onOfflineModeChanged);
    LocalSyncService.instance.incomingPairingRequest.addListener(
      showIncomingPairingDialog,
    );

    if (isMobilePlatform) {
      sharingIntentSubscription = ReceiveSharingIntent.getTextStream().listen(
        (String? value) async {
          // Breeze 3.3: « Écouter dans Breeze » of Cirrus opens the player.
          if (BreezeTv.active.value) return breezeTvPlayLink(value);
          await consumeYoutubeSharedTextIntent(
            value,
            audioHandler: audioHandler,
            onError: (error, stackTrace) {
              logger.log(
                'Error while playing shared song:',
                error: error,
                stackTrace: stackTrace,
              );
            },
          );
        },
        onError: (err) {
          logger.log('getTextStream error:', error: err);
        },
      );
      // Breeze 3.3: the same when that link starts the app (a TV only).
      if (BreezeTv.active.value) unawaited(breezeTvPlayOpeningLink());
    }

    // Breeze 3.0.3: Paytone One (and its licence) no longer shipped: never
    // shown, getOngakuTheme gives app bar titles Inter. Inter's own licence
    // (SIL OFL) is listed in Licences instead.
    LicenseRegistry.addLicense(() async* {
      try {
        final license = await rootBundle.loadString(
          'assets/fonts/inter/OFL.txt',
        );
        yield LicenseEntryWithLineBreaks(['Inter'], license);
      } catch (_) {}
    });

    if (!isFdroidBuild && isMobilePlatform) {
      // Ongaku: automatic updates on (once; the setting still turns them off).
      ongakuEnableAutoUpdatesOnce();
      // Breeze 2.3: quiet check, update pop-up, « Quoi de neuf » (ongaku/maj/).
      SchedulerBinding.instance.addPostFrameCallback(
        (_) => BreezeUpdates.atStart(mayCheck: kReleaseMode),
      );
      if (shouldWeCheckUpdates.value == true) {
        isUpdateChecked = true; // Breeze 2.3: checked by BreezeUpdates
      } else {
        if (shouldWeCheckUpdates.value == null) {
          // show dialog that asks user if they want to enable update checks
          SchedulerBinding.instance.addPostFrameCallback((_) {
            showUpdateCheckDialog(NavigationManager().context);
          });
        } else {
          SchedulerBinding.instance.addPostFrameCallback((_) async {
            if (!offlineMode.value) {
              await fetchAnnouncementOnly();
            }
          });
        }
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(LocalSyncService.instance.syncOnResume());
    }
    super.didChangeAppLifecycleState(state);
    // Persist listening stats when the app leaves the foreground. This is the
    // reliable moment to snapshot and flush: unlike widget dispose, these
    // callbacks are delivered before the OS suspends or terminates the process.
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      listeningStatsService.recordListeningSessionProgress(
        wasPlaying: audioHandler.audioPlayer.playing,
      );
      unawaited(listeningStatsService.flush());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    offlineMode.removeListener(_onOfflineModeChanged);
    PlatformDispatcher.instance.onPlatformBrightnessChanged = null;

    LocalSyncService.instance.incomingPairingRequest.removeListener(
      showIncomingPairingDialog,
    );
    unawaited(LocalSyncService.instance.dispose());
    unawaited(linuxMediaControls?.dispose());
    unawaited(windowsMediaControls?.dispose());
    Hive.close();
    unawaited(sharingIntentSubscription?.cancel());
    unawaited(appLinksSubscription?.cancel());
    super.dispose();
  }

  void _onOfflineModeChanged() {
    // Force rebuild when offline mode changes
    setState(() {});
  }

  // Breeze 2.4: « Couleurs de la pochette », the theme follows the cover.
  @override
  Widget build(BuildContext context) => OndeaArtworkTheme(builder: _buildApp);

  Widget _buildApp(BuildContext context, AnimationStyle? themeAnimation) {
    final isDark = brightness == Brightness.dark;
    final iconBrightness = isDark ? Brightness.light : Brightness.dark;

    return DynamicColorBuilder(
      builder: (lightColorScheme, darkColorScheme) {
        final colorScheme = getOngakuColorScheme(
          lightColorScheme,
          darkColorScheme,
        );

        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: Colors.transparent,
            systemNavigationBarContrastEnforced: true,
            statusBarBrightness: iconBrightness,
            statusBarIconBrightness: iconBrightness,
            systemNavigationBarIconBrightness: iconBrightness,
          ),
          child: MaterialApp.router(
            themeMode: themeMode,
            themeAnimationStyle: themeAnimation, // Breeze 2.4
            darkTheme: getOngakuTheme(colorScheme),
            theme: getOngakuTheme(colorScheme),
            scrollBehavior: const OngakuScrollBehavior(),
            localizationsDelegates: [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: appSupportedLocales,
            locale: languageSetting,
            routerConfig: NavigationManager.router,
            // Ongaku: the system bars follow the app's theme. Ondéa: the
            // music transfer's card above the app, and shared playlists.
            builder: (context, child) => OngakuSystemBars(
              // Breeze 3.0: TV text size, remote focus ring, search key.
              child: BreezeTvLayer(child: OndeaTransferHost(child: child!)),
            ),
          ),
        );
      },
    );
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initialisation();
  // Breeze 3.3: whether this is a TV is known before the first picture.
  // The phone's Home came first otherwise: it turned the TV to portrait and
  // back, and loaded everything twice (lib/ongaku/tv/tv_mode.dart).
  await BreezeTv.detect().timeout(const Duration(seconds: 2), onTimeout: () {});

  runApp(const Musify());
}

Future<void> initialisation() async {
  try {
    final documents = (await getApplicationDocumentsDirectory()).path;
    applicationDirPath = '$documents/Musify';
    // Ondéa: Ongaku 1.3 kept its data in the documents folder itself.
    final movedOngakuData = await ondeaMoveOngakuData(
      documents,
      applicationDirPath,
    );
    await FilePaths.ensureDirectoriesExist();

    Hive.init(applicationDirPath);

    await Future.wait([
      Hive.openBox('settings'),
      Hive.openBox('user'),
      Hive.openBox('userNoBackup'),
      Hive.openBox('cache'),
    ]);
    if (movedOngakuData) {
      await ondeaFixMovedPaths(documents, applicationDirPath);
    }
    // Breeze 3.0: « Profils »: a switch cut short ends, the first profile
    // is created, before anything reads the boxes (lib/ongaku/profils/).
    await BreezeProfils.start();

    // Nothing else removes cache entries nobody asks for again.
    unawaited(cleanupOldCacheEntries());

    unawaited(() async {
      try {
        await LocalSyncService.instance.initialise();
      } catch (e, stackTrace) {
        logger.log(
          'Local sync could not start',
          error: e,
          stackTrace: stackTrace,
        );
      }
    }());

    // Breeze 2.1: servers, catalogues and podcasts, before any playback.
    ondeaRegisterSources();
    // Breeze 3.0.2: the cover of the song playing for the car and the lock
    // screen is a picture already on the phone (car_art.dart).
    breezeCarArtInit();

    if (isMobilePlatform) {
      audioHandler = await AudioService.init(
        builder: MusifyAudioHandler.new,
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'com.gokadzev.musify',
          androidNotificationChannelName: appName,
          androidNotificationIcon: 'drawable/ic_launcher_foreground',
          androidShowNotificationBadge: true,
          androidStopForegroundOnPause: false,
          // Breeze 3.0.2: covers decoded at about 1024 px for the session
          // (the system shows them at 320 dp at most): a 3000 px server
          // cover took 36 MB and a long decode at every song.
          artDownscaleWidth: 1024,
          artDownscaleHeight: 1024,
          // Handed to Android Auto on the browsable root. Without the search
          // flag the car never offers a search box, and without the content
          // style keys it falls back to an undifferentiated list of everything.
          androidBrowsableRootExtras: {
            AndroidContentStyle.supportedKey: true,
            AndroidContentStyle.browsableHintKey:
                AndroidContentStyle.gridItemHintValue,
            AndroidContentStyle.playableHintKey:
                AndroidContentStyle.listItemHintValue,
            'android.media.browse.SEARCH_SUPPORTED': true,
          },
        ),
      );
      ongakuWatchNotificationState();
      // Ongaku: calibrated sound and smooth transitions.
      ongakuStartSound(audioHandler);
      // Ongaku: the app icon follows the theme.
      ongakuWatchPaletteIcon();
    } else {
      // Use the desktop audio backend without mobile service plugins.
      JustAudioMediaKit.title = appName;
      JustAudioMediaKit.ensureInitialized();
      audioHandler = MusifyAudioHandler();
    }

    unawaited(initializeWindowsMediaControls());
    unawaited(initializeLinuxMediaControls());
    // Ondéa: listening cache, downloads resumed after a restart, smart
    // downloads.
    unawaited(ondeaStartStorage(audioHandler));
    // Ondéa: links between the 2.0 zones (car radios, backup restore).
    ondeaWireZones();

    // Init router
    NavigationManager.instance;

    try {
      // Listen to incoming links while app is running
      appLinksSubscription = appLinks.uriLinkStream.listen(
        handleIncomingLink,
        onError: (err) {
          logger.log('URI link error:', error: err);
        },
      );
    } on PlatformException {
      logger.log('Failed to get initial uri');
    }

    if (isFdroidBuild && !offlineMode.value) {
      unawaited(fetchAnnouncementOnly());
    }
  } catch (e, stackTrace) {
    logger.log('Initialization Error', error: e, stackTrace: stackTrace);
  }
}

Future<void> initializeWindowsMediaControls() async {
  // Breeze 3.0.3: Platform.isWindows is a compile-time constant in release
  // builds, so Android's build leaves this desktop code out (dbus...).
  if (!Platform.isWindows || defaultTargetPlatform != TargetPlatform.windows) {
    return;
  }
  final artwork = DesktopMediaArtwork();
  final controls = WindowsMediaControls(
    canGoNext: () => audioHandler.canSkipToNext,
    canGoPrevious: () => audioHandler.hasPrevious,
    navigationChanges: Listenable.merge([
      repeatNotifier,
      playNextSongAutomatically,
      offlineMode,
    ]),
    resolveArtwork: artwork.resolve,
    onError: (error, stackTrace) => logger.log(
      'Windows media controls error',
      error: error,
      stackTrace: stackTrace,
    ),
  );
  try {
    await controls.start(audioHandler);
    windowsMediaControls = controls;
  } catch (error, stackTrace) {
    logger.log(
      'Could not initialize Windows media controls',
      error: error,
      stackTrace: stackTrace,
    );
  }
}

Future<void> initializeLinuxMediaControls() async {
  // Breeze 3.0.3: Platform.isLinux is a compile-time constant in release
  // builds, so Android's build leaves this desktop code out (dbus...).
  if (!Platform.isLinux || defaultTargetPlatform != TargetPlatform.linux) {
    return;
  }

  final artwork = DesktopMediaArtwork();
  final controls = LinuxMediaControls(
    handler: audioHandler,
    skipToNext: () => audioHandler.skipToNext(
      playWhenReady: audioHandler.shouldContinuePlayback,
    ),
    skipToPrevious: () => audioHandler.skipToPrevious(
      playWhenReady: audioHandler.shouldContinuePlayback,
    ),
    resolveArtwork: artwork.resolve,
    volume: () => audioHandler.volume,
    volumeStream: audioHandler.volumeStream,
    setVolume: audioHandler.setVolume,
    canGoNext: () => audioHandler.canSkipToNext,
    navigationChanges: Listenable.merge([
      repeatNotifier,
      playNextSongAutomatically,
      offlineMode,
    ]),
    canGoPrevious: () => audioHandler.hasPrevious,
    raise: () =>
        const MethodChannel('musify/window').invokeMethod<void>('raise'),
    position: () => audioHandler.currentPositionData.position,
    onError: (error, stackTrace) => logger.log(
      'Linux media controls error',
      error: error,
      stackTrace: stackTrace,
    ),
  );
  try {
    await controls.start();
    linuxMediaControls = controls;
  } catch (error, stackTrace) {
    logger.log(
      'Could not initialize Linux media controls',
      error: error,
      stackTrace: stackTrace,
    );
  }
}

void handleIncomingLink(Uri? uri) async {
  // Breeze 3.0: « Ensemble » join links and shared playlists (?collab=1).
  if (breezeEnsembleLink(uri)) return;
  if (uri == null || uri.scheme != 'musify' || uri.host != 'playlist') return;

  if (uri.pathSegments.length < 2 || uri.pathSegments[0] != 'custom') return;

  try {
    final encodedPlaylist = uri.pathSegments[1];
    // Breeze 3.1: « Ajouter la playlist « <nom> » ? » before anything is
    // looked up or added.
    if (!await breezeConfirmPlaylistLink(encodedPlaylist)) return;
    final playlist = await PlaylistSharingService.decodeAndExpandPlaylist(
      encodedPlaylist,
    );

    if (playlist == null) {
      _showPlaylistError();
      return;
    }

    // Ensure the incoming playlist has a unique id so it can be removed later
    if (playlist['ytid'] == null || playlist['ytid'].toString().isEmpty) {
      playlist['ytid'] = PlaylistUtils.generateCustomPlaylistId();
    }

    // Check for duplicate by title and song ytids
    final incomingYtids = (playlist['list'] as List<dynamic>)
        .map((s) => s['ytid'].toString())
        .toList();

    final isDuplicate = PlaylistUtils.playlistExists(
      playlist,
      incomingYtids,
      userCustomPlaylists.value,
    );

    if (isDuplicate) {
      showToast(
        NavigationManager().context,
        NavigationManager().context.l10n!.playlistAlreadyExists,
      );
    } else {
      userCustomPlaylists.value = [...userCustomPlaylists.value, playlist];
      unawaited(
        addOrUpdateData<List>(
          'user',
          'customPlaylists',
          userCustomPlaylists.value,
        ),
      );
      showToast(
        NavigationManager().context,
        '${NavigationManager().context.l10n!.addedSuccess}!',
      );
    }
  } catch (e) {
    _showPlaylistError();
  }
}

void _showPlaylistError() {
  showToast(
    NavigationManager().context,
    NavigationManager().context.l10n!.failedToLoadPlaylist,
  );
}
