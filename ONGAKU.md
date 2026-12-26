# Breeze

Apple Music style edition of [Musify](https://github.com/gokadzev/Musify) (GPL-3.0).
Same features and library as Musify, new interface, plus many features of its
own (see the sections below). Android only: phones, foldables, tablets,
Android TV, Android Auto and Wear OS media controls (Musify's Linux and
Windows folders stay for upstream merges, they are not shipped).

**Formerly Ongaku, then Ondéa.** The app was Ongaku up to 1.3, then Ondéa
(2.0), and is Breeze since (see « Changing the name » and the 2.0 sections
below, written under the old names). The code keeps the old names where users
never see them: the `lib/ongaku/` folder, `Ongaku*` / `Ondea*` classes and
functions, Hive keys, the theme value `ongaku` (the default theme) and its
launcher alias. The application id is `dev.orikami.breeze` from 2.3 on
(`com.orikami.ongaku` up to 1.3, `com.orikami.breeze` for 2.0–2.2): each id
is a new app for Android, so the library comes over with « Importer depuis
l'ancienne app » (`lib/ongaku/bibliotheque/ongaku_import.dart`). Everything
the user sees comes from `lib/ongaku/brand.dart` (`appName`),
`android/app/src/main/res/values/strings.xml` (`app_name`) and
`scripts/brand_strings.py` (texts); `test/breeze_old_names_test.dart` keeps
the old names out of the texts.

## How it stays in sync with Musify

All Breeze code lives in **`lib/ongaku/`** (theme, shell, mini player, full-screen
player, local files, layout helpers, branding, and every feature since). Upstream
files are only touched by small hooks marked `Ongaku:`, `Ondéa:` or
`Breeze x.y:`, or importing `package:musify/ongaku/...`:

| File | Hook |
| --- | --- |
| `lib/main.dart` | `getOngakuTheme` / `getOngakuColorScheme` / `OngakuScrollBehavior`, name constants |
| `lib/services/router_service.dart` | `OngakuShell` instead of `BottomNavigationPage`, iOS page transitions, Local Files route |
| `lib/screens/library_page.dart` | "Local Files" row, large title |
| `lib/screens/search_page.dart` | Ondéa: the page is `OndeaUnifiedSearch` (`lib/ongaku/search/`): one search for songs, artists, albums, playlists, radios and phone files, filter chips, top result, recent searches, Browse grid, voice search; `searchHistoryNotifier` stays here |
| `lib/screens/radio_stations_page.dart` | Ondéa: the page is `OndeaRadioPage` (`lib/ongaku/radio/`): radios of the world from Radio Browser, Musify's 20 stations as the offline fallback |
| `lib/services/audio_service.dart` (`buildAudioSource`) | Ondéa: `ondeaRadioStreamHeaders`: plain-HTTP radio streams go through just_audio's proxy on 127.0.0.1 (the network security config stays HTTPS only) |
| `android/app/src/main/AndroidManifest.xml` (voice search) | Ondéa: `<queries>` for `RECOGNIZE_SPEECH` and the `OndeaVoiceSearchInit` provider, which adds the voice search channel (`android/app/src/main/kotlin/dev/orikami/breeze/voice/`) to audio_service's Flutter engine |
| `lib/widgets/section_header.dart` | Ongaku section title, compact action buttons |
| `lib/services/common_services.dart` | 3 guards: local songs never call YouTube |
| `lib/utilities/mediaitem.dart` | carries local artwork/path through `MediaItem` |
| `lib/widgets/song_bar.dart` | shows local artwork |
| `lib/services/update_manager.dart` | update URLs point at Ongaku, not Musify |
| `lib/services/settings_manager.dart`, `lib/theme/app_colors.dart` | default accent (aurora pink #FF2E7E since 2.0, Apple red before; a stored choice is kept), system colors off |
| `lib/widgets/shapes/*` | squircle instead of cookie shapes |
| `lib/widgets/playlist_hero_artwork.dart` | square cover instead of the star clip |
| `lib/screens/settings_page.dart` | pickers close with `ongakuClosePicker`; Spotify row opens Ongaku's import; Deezer / Apple Music import rows; dynamic colour switch inside the Couleur picker (`ongakuAccentSheet`), swatch shows the system colour; no audio quality badge row; sponsor section is `OngakuSponsorCards` |
| `lib/screens/about_page.dart` | Breeze 3.0.2 (one page): `AboutPage` is only a name for `SettingsPage(section: 'about')`; « À propos et aide » holds everything (see « Breeze 3.0.2: À propos ») |
| `lib/services/router_service.dart` (about) | Breeze 3.0.2: `/settings/about` has `redirect: … ondeaSettingsSectionPath('about')` (old links, notes, tests land on « À propos et aide »); no `AboutPage` import |
| `lib/screens/playlist_page.dart`, `artist_page.dart` | round buttons above Play / Shuffle |
| `lib/services/router_service.dart` (license) | `applicationVersion: ongakuVersion` |
| `lib/services/update_manager.dart` | update check compares with `ongakuVersion` (Ongaku's releases, not Musify's) |
| `lib/utilities/flutter_toast.dart` | a toast replaces the one on screen; quicker `ongakuToastAnimation` |
| `android/app/src/main/res` (styles, launch_background) | opening screen is the plain app background (`ongaku_launch`), no logo; Android 12+ splash icon blank (`ongaku_splash_blank`); `setOpeningMode` keeps it on the app's day/night mode |
| `lib/widgets/playlist_page/like_button.dart` | liked star takes `onPrimary` (the theme's accent hid it) |
| `lib/screens/settings_page.dart` (updates, imports) | "Rechercher une mise à jour" row (`ongakuCheckUpdatesNow`); brand logos on import rows; SoundCloud import |
| `lib/services/router_service.dart` (home) | `ongakuLikedRoute` |
| `lib/utilities/flutter_bottom_sheet.dart` | `isCustomBottomSheetOpen`; one handle; modal sheet on the root navigator, above the floating dock (since 2.3 through `showOndeaModalSheet`, see the 2.3 harmonie row) |
| `lib/widgets/confirmation_dialog.dart`, `rename_song_dialog.dart` | readable text on the coloured confirm button |
| `lib/screens/{home,about}_page.dart`, `listening_recap_card.dart`, `linux_media_controls.dart` | app name |
| `android/`, `linux/`, `windows/` | app id `dev.orikami.breeze` (2.3), labels and window titles "Breeze" (`@string/app_name` on the application and every theme alias; `linux/install-linux-desktop.sh` entry name; `windows/runner/main.cpp` title) |
| `lib/localization/app_*.arb` | The app's name (`appName`, Breeze) instead of "Musify" or "Ongaku" in texts (local sync's "Musify devices" included, Crowdin texts excepted), rewritten by `scripts/brand_strings.py` after each merge |
| `pubspec.yaml` | 4 dependencies (`# Ongaku`, including the local `packages/ongaku_sound` plugin), Inter font, About page artwork |
| `lib/main.dart` (start) | `ongakuStartSound(audioHandler)`: calibrated sound and Mode doux; `ongakuWatchPaletteIcon()`: app icon of the theme |
| `lib/main.dart` (app builder) | `OngakuSystemBars`: status and navigation bars follow the app theme, not the system |
| `android/app/src/main/AndroidManifest.xml` | launcher filter moved to one `activity-alias` per theme |
| `lib/screens/settings_page.dart` (Apparence) | `OngakuPalettePicker` (the Thème row, unfolding its cards) first; no Couleur row |
| `lib/services/router_service.dart` (settings) | `ongakuSoundRoutes` |
| `lib/screens/settings_page.dart` (Lecture) | Musify's Égaliseur row removed, "Son calibré" row in its place (Android) |
| `lib/widgets/playlist_page/playlist_sliver_app_bar.dart` | `OngakuPlaylistSpace`: title fixed under the cover, small title in the bar once collapsed |
| `lib/widgets/playlist_page/playlist_header.dart` | `actions`: type and count chips left and right of the round buttons (`OngakuChipRow`) |
| `lib/screens/playlist_page.dart`, `artist_page.dart` (header) | round buttons passed to `PlaylistHeader.actions` |
| `lib/services/audio_service.dart` (Android Auto) | `OngakuAutoBrowser`: Accueil, Bibliothèque (Tous les titres, fichiers locaux), Lecture aléatoire rows |
| `lib/services/router_service.dart`, `lib/screens/library_page.dart` | "Tous les titres": `ongakuAllSongsRoute`, `ongakuAllSongsBar` |
| `lib/services/router_service.dart`, `lib/screens/library_page.dart` | Apple Music Library tab: `OngakuLibraryPage` as tab root, `ongakuLibraryRoutes`; `ongakuPlaylistsOnly` turns the upstream page into Library > Playlists |
| `lib/widgets/song_bar.dart` | Swipe a song to the right to like it (`OngakuSwipeToLike`, theme colour) |
| `lib/services/logger_service.dart` | every log line also goes to `OngakuJournal` (for "Exporter les journaux") |
| `lib/screens/settings_page.dart` | "Aide et dépannage" group: "Exporter les journaux" replaces "Copy logs" |
| `lib/services/update_manager.dart` | `ongakuOfferUpdate`: download, check (same signing key, newer, SHA-256) and install in the app; Musify's dialog stays as the fallback |
| `lib/main.dart` | `ongakuEnableAutoUpdatesOnce()`: automatic updates on from 1.3, once (Breeze 2.3: only sets the default when no choice is stored) |
| `lib/services/update_manager.dart` (network audit) | Ondéa: check.json goes through `ondeaValidUpdateCheck` (version made of dotted numbers, `url` / `arm64url` / `announcementurl` https only, otherwise the file is ignored); `ondeaUpdateRequestTimeout` on its three requests; release notes may be null |
| `lib/services/playlist_sharing.dart` (network audit) | Ondéa: a `musify://playlist/custom/...` link (any page or app can open one) goes through `ondeaSafeSharedPlaylist` (`lib/ongaku/reseau/net_guards.dart`): name cleaned and cut, https cover only, YouTube video ids only (1,000 at most), no id or other field from the link |
| `lib/services/common_services.dart` (network audit) | Ondéa: the HEAD check of a cached stream URL gives up after 10 s (a fresh URL is fetched) instead of waiting for ever |
| `lib/screens/settings_page.dart` | Listening statistics switch, clear play history and clear statistics rows removed (now on the Statistiques d'écoute page), clear search history row removed (Search tab); `_toggleWrapped` removed with them |
| `lib/screens/settings_page.dart` (2.0) | Ondéa: six sections in order (Lecture, Son, Stockage, Apparence, Sources, À propos et aide) as `OndeaSettingsSection` / `OndeaSettingsItem` (`lib/ongaku/marque/settings_search.dart`); `OndeaSettingsSearchField` "Rechercher un paramètre" filters the rows; places `// Ondéa: entrée <zone>` for the other zones' pages; back chevron when pushed (`ModalRoute.canPop`); sub-pages pushed with `context.push`; Musify 10.7's local sync row back (Stockage) |
| `lib/services/local_sync_service.dart`, `lib/screens/local_sync_page.dart` | Ondéa: this device's name and the fallback names use `appName` |
| `lib/widgets/listening_recap_card.dart` | Ondéa: `appGlyphAsset` (the wave) instead of Musify's logo |
| `lib/services/common_services.dart`, `audio_service.dart`, `lib/main.dart` (2.1 sources) | Breeze 2.1: songs of another source have `ytid` `src:<source>:<id>` (`lib/ongaku/sources/`): `fetchSongStreamUrl` asks the source (`ondeaSourceStreamUrl`), YouTube lookups and downloads skip them (`isNotYoutubeSongId`), plain-HTTP server streams go through the 127.0.0.1 proxy (`ondeaSourceStreamHeaders`), no SponsorBlock; `ondeaRegisterSources()` before `AudioService.init` |
| `lib/services/audio_service.dart` (2.1 resume) | Breeze 2.1: `OndeaResume.attach(this)` in the constructor (`lib/ongaku/reprise/`); `ondeaOriginalQueue`, `ondeaRestoreQueue` (the saved queue back without playing) and `ondeaLoadPaused` (its song loaded paused at its position, quietly: errors left to the caller, no `updateRecentlyPlayed`); `OndeaResume.beforePlay()` first in `play()`; `OndeaResume.playIfRestored` first in `playResumableSong` (the system's and the car's "recent" item) |
| `lib/services/listening_stats_service.dart` | Breeze 2.1: `ondeaMarkSessionCounted(ytid)`: a song resumed after a restart past its counting point is not counted a second time |
| `lib/screens/settings_page.dart` (2.1 resume) | Breeze 2.1: « Reprendre la lecture » row in Lecture (`ondeaResumeSettingsEntry`, phones) |
| `lib/screens/settings_page.dart` (Sources), `lib/services/router_service.dart` (settings) | Breeze 2.1: "Scrobbling" row (`ondeaScrobbleSettingsEntry`) and `ondeaScrobbleRoutes(_pushPage)` (`/settings/scrobbling`): ListenBrainz (user token) and Last.fm (the user's own API key and secret, entered on the page and checked with `auth.getToken`, then the sign-in; `--dart-define=LASTFM_API_KEY/LASTFM_API_SECRET` only an optional default), code in `lib/ongaku/scrobble/`; playback is followed from `ondeaWatchListening` (`lib/ongaku/reco/reco_recorder.dart` calls `ondeaWatchScrobbling`), no hook in the audio handler; tokens, session key, the user's Last.fm key and secret and waiting listens in `userNoBackup` (out of cloud backups and of the app's backup file) |
| `lib/screens/settings_page.dart` (2.1 Musique libre) | Breeze 2.1: Sources > « Musique libre » row (`freeMusicSettingsEntry`, `lib/ongaku/catalogues/`): opens a page (pushed, no route): one switch per catalogue, Audius on by default; Jamendo once the user saved their own Client ID there (checked with one `tracks?limit=1` request, kept in `userNoBackup`, masked; `--dart-define=JAMENDO_CLIENT_ID=...` only an optional default; `AUDIUS_API_KEY` stays build-only, users are not asked); Explore shelf, catalogue pages and the search chip live in Breeze files |
| `lib/screens/settings_page.dart` (Sources), `lib/services/router_service.dart` (settings) | Breeze 2.1: "Scrobbling" row (`ondeaScrobbleSettingsEntry`) and `ondeaScrobbleRoutes(_pushPage)` (`/settings/scrobbling`): ListenBrainz (user token) and Last.fm (only when built with `--dart-define=LASTFM_API_KEY=... --dart-define=LASTFM_API_SECRET=...`), code in `lib/ongaku/scrobble/`; playback is followed from `ondeaWatchListening` (`lib/ongaku/reco/reco_recorder.dart` calls `ondeaWatchScrobbling`), no hook in the audio handler; tokens, session key and waiting listens in `userNoBackup` (out of cloud backups and of the app's backup file) |
| `lib/screens/settings_page.dart` (2.1 Musique libre) | Breeze 2.1: Sources > « Musique libre » row (`freeMusicSettingsEntry`, `lib/ongaku/catalogues/`): one switch per catalogue, Audius on by default, Jamendo only in builds made with `--dart-define=JAMENDO_CLIENT_ID=...` (optional `AUDIUS_API_KEY` raises Audius' rate limit); Explore shelf, catalogue pages and the search chip live in Breeze files |
| `lib/widgets/song_bar.dart` (2.1 mix) | Breeze 2.1: « Créer un mix » in the song menu: `...ondeaMixMenuItems(context, song, colorScheme)` in `_buildSongMenuItems` and `ondeaHandleMixMenuAction` first in `_handleSongMenuAction` (`lib/ongaku/mix/`): a mix of about 40 songs close to the song (YouTube related songs ranked by the taste profile, no duplicates, at most 4 per artist and never two in a row, songs set aside and blocked artists left out; phone files and other sources searched by artist and title, never sent to YouTube by id), Lecture, Aléatoire, Lire ensuite, À la suite, « Enregistrer en playlist » (an ordinary user playlist); the player's ⋯ menu and Home's long press have the row too (Breeze files); offline it says a connection is needed |
| `lib/utilities/playlist_dialogs.dart`, `offline_playlist_dialogs.dart`, `lib/services/update_manager.dart`, `lib/screens/library_page.dart`, `playlist_page.dart`, `playlist_folder_page.dart`, `user_songs_page.dart`, `local_sync_page.dart`, `settings_page.dart`, `lib/widgets/song_bar.dart`, `playlist_bar.dart` (2.1 motion) | Breeze 2.1: `showDialog` → `showOndeaDialog` (`lib/ongaku/widgets/glass_motion.dart`): dialogs fade in and settle like the glass sheets, a short fade with "remove animations"; one import line per file (`glass_motion.dart`). Dead upstream screens (`queue_list_view.dart`, `now_playing/bottom_actions_row.dart`) left as they are |
| `lib/screens/playlist_folder_page.dart` (2.1 motion) | Breeze 2.1: `popUpAnimationStyle: ondeaMenuAnimation` on its ⋯ menu (2.3: the ⋯ of `overflow_menu_button.dart` and the time machine sheet are glass, see the 2.3 harmonie rows) |
| `lib/services/router_service.dart` (2.1 motion) | Breeze 2.1: `getPage` fades with the motion tokens (`OngakuMotion.quick`/`fast`, `curve`/`curveIn`) instead of 180/150 ms `easeOut` |
| `lib/services/common_services.dart`, `lib/services/listening_stats_service.dart` (2.1 podcasts) | Breeze 2.1: podcast episodes (`src:podcast:<key>`, `lib/ongaku/podcasts/`) stay out of the recently played list (`updateRecentlyPlayed`) and the listening statistics (`startListeningSession`); `getSimilarSong` returns null for ids that are not YouTube's (`isNotYoutubeSongId`) |
| `lib/screens/settings_page.dart` (2.1 servers) | Breeze 2.1: « Serveurs » row in Sources (`breezeServersSettingsEntry`, `lib/ongaku/serveurs/`): Jellyfin and Subsonic servers (Navidrome, Airsonic, Gonic) |
| `lib/services/common_services.dart` (2.1 servers) | Breeze 2.1: `getSimilarSong` returns null for a phone file or another source's song (`isNotYoutubeSongId`): no YouTube "related" lookup for them |
| `lib/services/router_service.dart` (2.2 perf) | Breeze 2.2: `placeholder: ondeaTabPlaceholder` on `OndeaBranchContainer` (an outline for a tab not opened yet while the pages scroll under the dock's held lens) and the `ondea_bars.dart` import |
| `lib/services/audio_service.dart` (2.2 fades) | Breeze 2.2: « Fondu pause/reprise » (`lib/ongaku/lecteur/player_fader.dart`): `OndeaPlayerFader.of(audioPlayer).beforePlay()` just before `audioPlayer.play()` in `play()`; `pause()` calls `OndeaPlayerFader.of(audioPlayer).pause(audioPlayer.pause)` (a 250 ms fade on the player's own gain, then the pause; focus-loss pauses stay inside just_audio, immediate); one import line |
| `lib/screens/user_songs_page.dart`, `playlist_page.dart` (2.2 export) | Breeze 2.2: `ondeaExportIconButton` (`lib/ongaku/bibliotheque/playlist_export_sheet.dart`) in the liked songs header and next to Share / Edit of an own playlist: « Exporter » as M3U or CSV; one import line each |
| `lib/utilities/app_utils.dart` (2.2 stockage) | Breeze 2.2: in `selectAudioOnlyStreamForQuality`, `if (qualitySetting == 'eco') return ondeaEconomyStream(selectionPool);`: the « Économe » download quality takes the lightest good stream (Opus ~50–70 kbit/s, `selectEconomyStream` in `lib/ongaku/storage/optimiser/download_selection.dart`). Downloads only (set through the download quality zone of `ondeaTrackedDownload` and by « Alléger les téléchargements »). Everything else of « Optimiser » (size cap, automatic cleanup, « Libérer de la place », lighten, data mode) lives in `lib/ongaku/storage/optimiser/` and removes songs only through Musify's `removeSongFromOfflineAndResync` |
| `lib/screens/settings_page.dart` (Lecture: Toucher deux fois, Secouer pour passer) | Breeze 2.2: two `OndeaSettingsItem` rows (`ondeaDoubleTapSettingsEntry`, `ondeaShakeSettingsEntry`, `lib/ongaku/gestes/gesture_settings.dart`); the gestures themselves live in `lib/ongaku/gestes/` (artwork double tap in `ongaku_now_playing_page.dart`, shake started by `ondeaWireZones`) |
| `pubspec.yaml` (`sensors_plus`) | Breeze 2.2: the accelerometer for « Secouer pour passer », listened to only while the setting is on, music plays and the app is on screen |
| `lib/screens/settings_page.dart` (2.3 old app import) | Breeze 2.3: the old app import is the « Depuis l'ancienne app » group of Sauvegarde (search words « ancienne app » on the Sauvegarde row; the separate row `ondeaFormerAppImportSettingsEntry` was removed as a duplicate in 2.3 « reglages2 », the welcome dialog still opens `/settings/backup?from=former`, the previous Breeze (`com.orikami.breeze`) or else Ongaku (`com.orikami.ongaku`) steps first; one import line |
| `android/app/build.gradle.kts`, `AndroidManifest.xml`, Kotlin packages (2.3 app id) | Breeze 2.3: application id and Kotlin packages of the app and of `packages/ongaku_android`, `ongaku_sound`, `ondea_storage` are `dev.orikami.breeze` (launcher aliases `dev.orikami.breeze.palette.*`); `<queries>` and the transfer channel's `FORMER_APPS` name `com.orikami.breeze` and `com.orikami.ongaku` on purpose (open the old app for the import) |
| `lib/screens/settings_page.dart` (2.3 grouped) | Breeze 2.3: `SettingsPage({section})` builds `OndeaSettingsBrowser` (`lib/ongaku/reglages/settings_browser.dart`): the root shows the search field and a large card per section (`settings_cards.dart`, live values from `settings_values.dart` through `cardValue:`), a section opens its page (`/settings/section/<id>`), two panes from 660 dp; each `OndeaSettingsSection` has an `id:`, some rows a `group:` (`ReglagesStrings`); Breeze 3.0.2: `header:` / `footer:` of the browser put Breeze's banner above « À propos et aide » and the credits and sponsor cards below it, `searchOnly:` rows show in the search only |
| `lib/services/router_service.dart` (2.3 settings) | Breeze 2.3: `ondeaSettingsSectionRoute(_pushPage)` (`lib/ongaku/reglages/settings_routes.dart`) under `/settings` |
| `lib/services/audio_service.dart` (2.3 filtres) | Breeze 2.3: in `_backgroundAddSongsToQueue`, without a network (`ondeaIsOffline()`: offline mode, or no network) the next song is `ondeaOfflineNextSong(_queueList, _historyList)` (downloads and phone files, `lib/ongaku/filtres/offline_radio_service.dart`) instead of nothing; in `addPlaylistToQueue`, `!ondeaSkipInQueue(song)` leaves explicit songs out while « Masquer les titres explicites » is on; two import lines |
| `lib/services/common_services.dart` (2.3 filtres) | Breeze 2.3: `ondeaProposals(...)` (`lib/ongaku/filtres/filtres_hooks.dart`) around the results of `getRecommendedSongs` and `getRecommendedSongsForPlaylist` (and its cache): songs set to « Ne plus proposer » and hidden explicit songs never come; one import line. Autoplay's `getSimilarSong` is covered by the taste profile (`TasteProfile.isExcluded` asks `OndeaFiltres.hides`) |
| `lib/utilities/mediaitem.dart` (2.3 explicit) | Breeze 2.3: `explicit: true` carried through `MediaItem.extras` both ways (the « E » badge and the explicit filter in the queue) |
| `lib/widgets/song_bar.dart` (2.3 filtres) | Breeze 2.3: `ondeaExplicitMark(song)` (small « E ») before the artist in `_SongInfo`; while « Masquer les titres explicites » is on, an explicit row is shown at 40 % and a tap explains instead of playing (`ondeaIsLocked`, `ondeaExplainLocked`); the menu rows come through `ondeaRecoMenuItems` (no new hook); two import lines |
| `lib/screens/settings_page.dart` (Lecture: masqués, explicite) | Breeze 2.3: two `OndeaSettingsItem` rows, « Titres et artistes masqués » (`ondeaHiddenSettingsEntry`) and « Masquer les titres explicites » (`ondeaExplicitSettingsEntry`), `lib/ongaku/filtres/hidden_page.dart` |
| `lib/services/router_service.dart` (2.3 filtres) | Breeze 2.3: `...ondeaFiltresRoutes(_pushPage)` (`/settings/hidden`) in the settings branch |
| `lib/screens/settings_page.dart` (Sources: Notifier les sorties) | Breeze 2.3: one `OndeaSettingsItem` (`breezeSortiesSettingsEntry`, Android only, `lib/ongaku/decouverte/sorties_page.dart`): the switch asks POST_NOTIFICATIONS when turned on and stays off when refused. « Sorties » (new releases of the followed artists, checked at app start at most every 12 h, online, never while « Économiser les données » saves data on a metered network; no background work), « Mix du jour » and « Mode voyage » live in `lib/ongaku/decouverte/` (Home section `sorties`, first mix tile, `/home/sorties`, `/home/daily`, `/library/travel`, Stockage row) |
| `pubspec.yaml` (`flutter_local_notifications`), `android/app/build.gradle.kts` (desugaring) | Breeze 2.3: the « Sorties » notifications (one channel « Sorties », grouped with a summary, a tap opens the release). The plugin's manifest adds POST_NOTIFICATIONS and VIBRATE; it needs `isCoreLibraryDesugaringEnabled = true` and `coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")` |
| `lib/services/listening_stats_service.dart` (2.3 stats) | Breeze 2.3: `ondeaMonthlyStats` (`lib/ongaku/stats/`) gets the same time (`recordListeningTime`) and plays (`recordListening`) as Musify's statistics, is written at the same checkpoints (`flush`) and cleared with them (`clearStats`) |
| `lib/screens/artist_page.dart` (2.3 stats) | Breeze 2.3: `OndeaArtistListeningBlock` « Vos écoutes » under the top songs (nothing when the artist was never played) |
| `lib/widgets/song_bar.dart` (2.3 harmonie, menu) | Breeze 2.3: `OndeaSongMenuButton(song: widget.song, ...)` in place of `OverflowMenuButton<String>`, with the same `itemBuilder` and `onSelected`: Musify's values become the chips and rows of the one glass song menu (`lib/ongaku/harmonie/song_menu.dart`) |
| `lib/widgets/song_bar.dart` (2.3 harmonie, swipe) | Breeze 2.3: `OngakuSwipeToLike(..., onRemove: widget.onRemove)`: a swipe to the left removes (playlist rows give their `onRemove`; the list kind decides elsewhere, `lib/ongaku/harmonie/swipe_remove.dart`) |
| `lib/screens/user_songs_page.dart` (2.3 harmonie) | Breeze 2.3: `page: widget.page` given to `.ondeaSongSelection(...)` (what a left swipe removes: favourite, download, history); the shuffle button reads `HarmonieStrings.of(context).shuffle` (« Aléatoire », one line) |
| `lib/widgets/playlist_page/playlist_action_buttons.dart` (2.3 harmonie) | Breeze 2.3: the shuffle button reads `HarmonieStrings.of(context).shuffle` (« Aléatoire »): the « Lecture » / « Aléatoire » pair stays on one line |
| `lib/widgets/playlist_page/playlist_header.dart` (2.3 harmonie) | Breeze 2.3: the count chip reads `HarmonieStrings.of(context).songCount(songsLength!)` (« 1 titre », not « 1 Titres ») |
| `lib/utilities/flutter_toast.dart` (2.3 harmonie) | Breeze 2.3: `showToast` and `showToastWithButton` build `ondeaGlassSnackBar(...)` (`lib/ongaku/harmonie/glass_toast.dart`): a pane of the app's glass, « Annuler » instead of « ANNULER » |
| `lib/widgets/rename_song_dialog.dart` (2.3 harmonie) | Breeze 2.3: the empty-field message goes through `showToast(` instead of a raw `SnackBar` |
| `lib/utilities/flutter_bottom_sheet.dart` (2.3 harmonie) | Breeze 2.3: `showCustomBottomSheet` opens `showOndeaModalSheet` (`lib/ongaku/harmonie/glass_sheet.dart`): Settings' pickers are floating panes of glass (modal, root navigator, one handle, as before) |
| `lib/widgets/bottom_sheet_bar.dart` (2.3 harmonie) | Breeze 2.3: a picker row is a glass fill (`ondeaGlassFill(context)`), the chosen one in the accent colour, instead of opaque cards |
| `lib/screens/time_machine_page.dart` (2.3 harmonie) | Breeze 2.3: the songs sheet opens with `showOndeaModalSheet` (glass) |
| `lib/widgets/overflow_menu_button.dart` (2.3 harmonie) | Breeze 2.3: builds `OndeaGlassMenuButton<T>` (`lib/ongaku/harmonie/glass_menu.dart`): the same entries on a glass popover; « ⋯ » (`Icons.more_horiz_rounded`) as everywhere |
| `lib/widgets/popup_menu_item.dart` (2.3 harmonie) | Breeze 2.3: the label of `buildPopupMenuItem` is `Flexible(` (two lines at most, ellipsis) instead of overflowing |
| `lib/screens/settings_page.dart` (2.3 one home per setting) | Breeze 2.3 « reglages2 »: Son lists `ondeaSoundSettingsItems(context)` (`lib/ongaku/sound/ondea_sound_page.dart`: Qualité from `lib/ongaku/storage/quality_settings.dart`, Timbre, Volume, Transitions, Clips; the Son page shows the same list), in place of the « Qualité audio », « Son calibré » and « Son » rows; SponsorBlock row removed from Lecture (Son > Clips); « Recommandations externes » moved to Lecture > Recommandations as « Suggestions YouTube »; « Mode de thème » shown as « Clair ou sombre » with its value (`ondeaThemeModeName`), « Mises à jour auto » as « Vérifier au démarrage »; `_showAudioQualityPicker` and `_toggleSponsorBlock` kept unused; `cardValue: ondeaSettingsCardValue` for the root's cards |
| `lib/screens/time_machine_page.dart` (2.3 names) | Breeze 2.3: the shared recap images are named `breeze-<month>-recap.png` / `breeze-<year>-recap.png` (were `musify-...`) |
| `lib/screens/settings_page.dart` (Apparence: Widgets) | Breeze 2.3: one `OndeaSettingsItem` (`id: 'widgets'`, Android only, `breezeWidgetSettingsEntry`, `lib/ongaku/android/widget_settings.dart`) before « Langue »: a glass sheet with « Teinte de la pochette » (Hive `breezeWidgetTint`, on) and « Transparence » (Hive `breezeWidgetTransparency`, 0 to 2); one import line |
| `packages/youtube_music_explode_dart/lib/src/music_client.dart` (2.4 karaoke) | Breeze 2.4: `searchSongs(query, {limit})`, the whole « Songs » shelf of a YouTube Music search (upstream's `searchSong` only gives the first one), for the search by lyrics (`lib/ongaku/lyrics/lyrics_search.dart`) |
| `pubspec.yaml` (2.4 karaoke) | Breeze 2.4: `yaml` (pure Dart, already in the lock file through other packages): reads LRCLIB's Lyricsfile, the YAML document that carries the word times of lyrics (`lib/ongaku/lyrics/lyricsfile.dart`) |
| `lib/main.dart` | Breeze 2.4 « Couleurs de la pochette »: `build` returns `OndeaArtworkTheme(builder: _buildApp)` (`lib/ongaku/visuel/artwork_theme.dart`; the former `build` body is `_buildApp`), and `MaterialApp.router` takes `themeAnimationStyle: themeAnimation`: the app is built again 8 times in 480 ms when the cover's colour changes, never per frame |
| `lib/screens/settings_page.dart` | Breeze 2.4: `...breezeVisuelSettingsItems(context)` in the Apparence section, after « Noir pur » (« Couleurs de la pochette », « Pochette animée »; `lib/ongaku/visuel/visuel_settings.dart`) |
| `lib/screens/settings_page.dart` (2.4 paroles hors de l'app) | Breeze 2.4: two `OndeaSettingsItem`s in Lecture, group « Paroles »: `floatingLyrics` (`breezeFloatingLyricsEntry`, « Paroles flottantes » + its text size) and `lockScreenLyrics` (`breezeLockScreenLyricsEntry`); `lib/ongaku/bulle/` |
| `packages/audio_service` (2.4 paroles sur l'écran verrouillé) | Breeze 2.4: `BreezeLockLyrics.java` + marked lines in `AudioService.setMetadata`/`updateNotification` (`breezeRefreshLockLine`) and `AudioServicePlugin` (`BreezeLockLyrics.attach`): the lyric line replaces the session's artist only while the lock screen shows, never in car mode; see `packages/audio_service/ONDEA.md` |
| `lib/services/listening_stats_service.dart` (2.5 invité) | Breeze 2.5 « Mode invité »: `OndeaGuestMode.isGuest` (`lib/ongaku/invite/guest_mode.dart`) next to `wrappedEnabled` in `recordListeningTime`, `recordListening` (which also feed `ondeaMonthlyStats`) and `startListeningSession`: nothing a guest plays is counted; one import line |
| `lib/services/common_services.dart` (2.5 invité) | Breeze 2.5 « Mode invité »: `updateRecentlyPlayed` returns at once while `OndeaGuestMode.isGuest` (« Récemment écoutés » and Home's « Parce que vous avez écouté » stay the owner's); one import line |
| `lib/screens/settings_page.dart` (2.5 invité) | Breeze 2.5: one `OndeaSettingsItem` (`id: 'guestMode'`, group Recommandations of Lecture, `breezeGuestSettingsEntry`, `lib/ongaku/invite/guest_widgets.dart`); the « Invité » chip (Home, player) and the row on « Vous » are shortcuts to the same switch |
| `pubspec.yaml` (2.5 sauvegarde) | Breeze 2.5: `android_file_picker` (already in the lock file through `file_picker`, no new code): its `FilePickerAndroidOptions` ask the folder picker for a lasting read and write access (« Sauvegarde automatique ») |
| `packages/ongaku_android` (2.5 sauvegarde) | Breeze 2.5: `BackupFolderChannel.kt` (channel `ongaku_android/sauvegarde`: state, list, create/append/close, rename, copy, read, delete, release in a Storage Access Framework tree, on one background thread); two lines in `OngakuAndroidPlugin.kt` (`attach` / `detach`) |
| `lib/screens/settings_page.dart` (2.5 réveil) | Breeze 2.5: one `OndeaSettingsItem` `reveil` at the end of Lecture (`breezeReveilSettingsEntry`: « Réveil » with the next ring time; `lib/ongaku/reveil/`) |
| `lib/services/router_service.dart` (2.5 réveil) | Breeze 2.5: `...breezeReveilRoutes(_pushPage)` under `/settings` (`/settings/reveil`) |
| `packages/ongaku_android` (2.5 réveil) | Breeze 2.5: « Réveil » and the « Concentration » chime: `Reveil*.kt` + `FocusChime` (channel `ongaku_android/reveil`), receiver and ring service in the plugin manifest (exact alarm, boot, full-screen, `mediaPlayback` service), marked lines in `OngakuAndroidPlugin.kt` (channel attach/detach, `ActivityAware` for the lock screen). Pure logic checked by `scripts/test_reveil_logic.sh` |
| `lib/services/audio_service.dart` (`customAction`) | Breeze 2.5: `case breezeMediaKeyAction` tells `BreezeCasque` (`lib/ongaku/casque/`) which key the headphones sent (pause by the in-ear sensor of earbuds counts as a removal for « Reprise au retour ») |
| `pubspec.yaml` (assets) | Breeze 2.5: `assets/casque/`: AutoEq's list of models (gzip, 40 kB) and its MIT licence, for « Égaliseur automatique » |
| `packages/audio_service/.../AudioService.java` (`onMediaButtonEvent`) | Breeze 2.5: a real `KEYCODE_MEDIA_PLAY` / `KEYCODE_MEDIA_PAUSE` calls play / pause instead of toggling, after a `breezeMediaKey` custom action (see `packages/audio_service/ONDEA.md`) |
| `lib/screens/settings_page.dart` (2.5 routines) | Breeze 2.5: one `OndeaSettingsItem` (`id: 'routines'`, Android only, `breezeRoutinesEntry`) in Lecture after Android Auto: « Commandes vocales et routines » (`lib/ongaku/routines/routines_page.dart`) |
| `lib/services/router_service.dart` (2.5 routines) | Breeze 2.5: `...breezeRoutinesRoutes(_pushPage)` under `/settings` (`/settings/routines`) |
| `android/app/src/main/res/xml/shortcuts.xml` (2.5 routines) | Breeze 2.5: four static app shortcuts (Favoris, Mix du jour, Hors ligne, Reprendre) opening `breeze://play/...` and `breeze://control/play` (VIEW, no package: it changes with the flavour), icons `drawable/breeze_sc_*.xml` (+ `drawable-anydpi-v26`); handled by `BreezeLinkActivity` (`packages/ongaku_android`, `BreezeLinks.kt`), read again in Dart by `lib/ongaku/routines/routine_links.dart` |
| `packages/ongaku_sound/.../OndeaPlayerBridge.kt` (3.0 dj) | Breeze 3.0 « Mix DJ »: `audioEnvelope` takes an optional `lowHz`; with it the answer also holds `low`, the bass level of every window (mono, two one-pole low-pass filters, the same as `envelopeFromPcm` in `lib/ongaku/dj/beat_analysis.dart`). Without it nothing changes |
| `lib/services/audio_service.dart` (3.0 diffuser) | Breeze 3.0: « Diffuser » (`lib/ongaku/cast/`, `cast_binding.dart`): while a TV or speaker plays, `play`/`pause`/`seek`/`playAgain` go to it (`breezeCastPlay`, `breezeCastPause`, `breezeCastSeek`, `breezeCastRestart`, `null` when not casting), `stop()` pauses it, `playSong` sends the song to it after the optimistic loading state (`breezeCastLoad`), `_updatePlaybackState` wraps its `PlaybackState` in `breezeCastState` (the receiver's position and playing state), `positionDataStream`/`currentPositionData` give the receiver's position (`breezeCastPositions`, `breezeCastPositionData`, also used by `skipToPrevious`'s 3 s test), `androidSetRemoteVolume`/`androidAdjustRemoteVolume` (volume keys), `ondeaRefreshState` and `ondeaCastEnded` (the receiver's end of song runs the normal completed path); one import line |
| `packages/ongaku_android` (3.0 diffuser) | Breeze 3.0: `BreezeCastLocks.kt` (channel `ongaku_android/diffuser`: Wi-Fi multicast lock while searching, partial wake lock + Wi-Fi lock while casting, 6 h at most); two lines in `OngakuAndroidPlugin.kt` (`attach` / `detach`); Dart side `packages/ongaku_android/lib/diffuser.dart` |
| `lib/ongaku/lecteur/player_controls.dart`, `screens/ongaku_now_playing_page.dart`, `widgets/ongaku_mini_player.dart` (3.0 diffuser) | Breeze 3.0: the output button opens « Diffuser » (`showBreezeCastSwitcher`: Sur ce téléphone, Bluetooth et autres → Android's output picker, TVs and speakers found on the Wi-Fi), its icon and caption say « Sur Salon »; the volume bar drives the receiver (`breezeCastVolumes`, `breezeCastSetVolume`); the mini player's artist line becomes « Salon · Artiste » (`BreezeCastArtistLine`) |
| `lib/services/router_service.dart` (3.0 ensemble) | Breeze 3.0: `...breezeEnsembleRoutes(_pushPage)` (`/library/ensemble`, `lib/ongaku/ensemble/ensemble_routes.dart`) at the end of the Library branch; one import line |
| `lib/screens/settings_page.dart` (3.0 ensemble) | Breeze 3.0: one `OndeaSettingsItem` (`id: 'ensemble'`, `breezeEnsembleSettingsEntry`) at the end of Lecture: « Écouter ensemble » opens the one options sheet (name, guests control, adds per person, sound delay); one import line |
| `lib/main.dart` (3.0 ensemble) | Breeze 3.0: first line of `handleIncomingLink`: `if (breezeEnsembleLink(uri)) return;` takes `musify://ensemble/join?…` (checked by `EnsembleJoinTarget.parseAppLink`: local IPv4, port, key) and shared playlist links marked `?collab=1` (merged into the shared playlist of the same name, no duplicates); other links go on as before; one import line |
| `android/app/src/main/AndroidManifest.xml` (3.0 ensemble) | Breeze 3.0: one `intent-filter` for `musify://ensemble/join` (the web page's « Ouvrir dans Breeze »), beside Musify's playlist filter |
| `pubspec.yaml` (3.0 ensemble) | Breeze 3.0: `qr` (pure Dart, depends on `meta` only): draws the session's QR code; no camera library (friends scan with their camera app) |
| `lib/main.dart` (3.0 profils) | Breeze 3.0: `BreezeProfils.start()` right after Hive opens its boxes: finishes a profile switch cut short, creates the first profile on the first start of 3.0 (`lib/ongaku/profils/`) |
| `lib/services/common_services.dart` (3.0 profils) | Breeze 3.0: `_makeSongOffline` takes the file another profile already downloaded (`BreezeProfils.adoptSharedDownload`); `removeSongFromOffline` keeps a file another profile keeps (`BreezeProfils.keptByAnotherProfile`) |
| `lib/screens/settings_page.dart` (3.0 profils, synchro) | Breeze 3.0: « Profils » row at the end of the storage category (`breezeProfilsSettingsEntry`); Breeze 3.1: one « Synchro » row (`breezeSyncSettingsEntry`, `lib/ongaku/synchro/synchro_hub.dart`) instead of Musify's local sync row and « Synchro entre appareils » |
| `lib/services/router_service.dart` (3.0 synchro) | Breeze 3.0: `breezeSynchroRoutes(_pushPage)`: `/settings/synchro` |
| `lib/services/router_service.dart` (3.0 tv) | Breeze 3.0: Home and Library branch pages are `breezeTvOr(BreezeTvRoot.home/library, …)` (the TV pages only while `BreezeTv.active`); one import line |
| `lib/ongaku/navigation/ondea_routes.dart` (3.0 tv) | Breeze 3.0: Explore root is `breezeTvOr(BreezeTvRoot.explore, const OndeaExplorePage())` |
| `lib/screens/search_page.dart` (3.0 tv) | Breeze 3.0: `build` returns `breezeTvOr(BreezeTvRoot.search, OndeaUnifiedSearch(…))` |
| `lib/ongaku/screens/ongaku_now_playing_page.dart` (3.0 tv) | Breeze 3.0: first line of `openOngakuNowPlaying`: on a TV, `openBreezeTvPlayer` |
| `lib/ongaku/reglages/settings_browser.dart` (3.0 tv) | Breeze 3.0: first lines of `build`: on a TV, `BreezeTvSettings` (two columns) |
| `lib/ongaku/widgets/ongaku_settings_ui.dart` (3.0 tv) | Breeze 3.0: `OngakuSettingsRow` on a TV: bigger sizes, a switch row toggled by OK on the row (the switch in `ExcludeFocus`); phone sizes unchanged |
| `lib/ongaku/navigation/ondea_navigation.dart` (3.0 tv) | Breeze 3.0: `OndeaSettingsHost` without its back chevron on a TV |
| `lib/utilities/mediaitem.dart` (3.0.1 car) | Breeze 3.0.1: `mapToMediaItem` puts `breezeCarArtExtra(shownArt)` in the extras: the `content://` cover of the car's queue and player (`lib/ongaku/android/car_art.dart`) |
| `packages/audio_service` (3.0.1 car) | Breeze 3.0.1: `BreezeCarArt.java` + one marked line in `AudioServicePlugin.createMediaMetadata`: the session's art URI is the `breezeCarArt` extra when there is one; see `packages/audio_service/ONDEA.md` |
| `android/app/src/main/AndroidManifest.xml` (3.0.1 car) | Breeze 3.0.1: `com.google.android.gms.car.application.theme` meta-data → `@style/BreezeCarTheme` (`res/values/breeze_car.xml`, `values-night/`): the car's accent is Breeze's pink |
| `lib/main.dart` (3.0.2 car) | Breeze 3.0.2: `breezeCarArtInit()` before `AudioService.init` (the car cover of the song playing, `lib/ongaku/android/car_art.dart`) and `artDownscaleWidth/Height: 1024` in `AudioServiceConfig` (session covers decoded at about 1024 px instead of full size); one import line |
| `lib/services/audio_service_android_auto.dart` (3.0.2 car) | Breeze 3.0.2: `_mediaItemForResumption` passes `playable: true` (`copyWith(playable: null)` cleared the flag; the « recent » root of the system's and the car's resumption failed in Java) |
| `packages/audio_service` (3.0.2 car) | Breeze 3.0.2: `lib/breeze_now_playing_art.dart` (exported) runs `_observeMediaItem`: the session only names a cover already on the phone (waiting picture, then the downloaded file; YouTube fallbacks), app hooks `AudioService.breezeArtExtras` / `breezeArtFallbacks`; `suggestedRootId`; `BreezeRoots.java` (recent and suggested roots), `BreezeCarArt.METADATA` / `QUEUE` (one thread each for `setMediaItem` / `setQueue`, in order), null `playable` read as playable; see `packages/audio_service/ONDEA.md` |
| `lib/services/common_services.dart` (3.0.3 downloads by id) | Breeze 3.0.3: `getOfflineSongByYtid` reads `_offlineSongIndex`, the downloads by id made once per change of `userOfflineSongs` (same answers: a copy of the first entry with that id, an empty map otherwise); the scan of the whole list for every song row and queue entry (`mapToMediaItem`) froze the car's lists and long queues |
| `packages/audio_service` (3.0.3 metadata cache) | Breeze 3.0.3: `AudioService.mediaMetadataCache` is a `Collections.synchronizedMap` (it is written from `BreezeCarArt.METADATA`, `BreezeCarArt.QUEUE` and the main thread, and read on the main thread) |
| `lib/screens/settings_page.dart` (Lecture automatique) | Breeze 3.0.3: the row's description is `LecteurStrings.autoplayDesc` (« similar songs », as in the queue); Musify's text said « a random song » |
| `lib/localization/app_en.arb`, `app_fr.arb` (progress texts) | Breeze 3.0.3: « … » instead of « ... » in the 7 progress texts (Annulation…, Connexion…, Recherche d'appareils…), like Breeze's own texts; `test/breeze_strings_coherence_test.dart` checks it |
| `lib/main.dart` (3.0.3 léger) | Breeze 3.0.3: no `LicenseRegistry` entry for Paytone One: the font is no longer shipped (upstream's app bar title font, always replaced by Inter in `getOngakuTheme`); `lib/theme/app_themes.dart` still names it, harmlessly |
| `lib/main.dart` (3.0.3 desktop guards) | Breeze 3.0.3: `initializeWindowsMediaControls` / `initializeLinuxMediaControls` return early on `!Platform.isWindows` / `!Platform.isLinux` too (compile-time constants in release builds): the Android build leaves out `package:dbus` and the desktop media controls |
| `packages/dynamic_color` (3.0.3 léger, copy of 2.1.0, `pubspec.yaml` `dependency_overrides`) | Breeze 3.0.3: the Android side no longer depends on Material Components (and through it AppCompat...): its one call, `DynamicColors.isDynamicColorAvailable()`, is copied in `DynamicColorPlugin.kt`. See `packages/dynamic_color/BREEZE.md` |
| `lib/services/common_services.dart` (3.1 proxy switch) | Breeze 3.1: `_fetchStreamManifest` calls `breezeFetchStreamManifest` (`lib/ongaku/reseau/proxy_switch.dart`): « Utiliser un proxy » on asks `ProxyManager().getSongManifest` as before; off is a direct lookup only, its failure thrown as it is (Musify then went through public proxy lists: spys.me, geonode, proxyscrape...) |
| `lib/services/proxy_manager.dart` (3.1 proxy switch) | Breeze 3.1: `getSongManifestViaProxy` returns null with « Utiliser un proxy » off (it was the one path that fetched proxy lists and tried proxies with the switch off) |
| `lib/screens/settings_page.dart` (3.1 proxy row) | Breeze 3.1: the « Utiliser un proxy » row's description (and search terms) is `ReseauStrings.proxyDescription`: free public proxies Breeze does not run |
| `packages/audio_service` (3.1 caller trust) | Breeze 3.1: `OndeaCallerCheck.java` also trusts the known media clients signed with their maker's pinned release key (`PINNED`, the same table as `CarArtTrust.kt`: Android Auto from the store on Android 9 and older); system apps and Google-signed apps as before. `test/breeze_caller_trust_test.dart` fails when the two tables differ |
| `lib/services/update_manager.dart` (3.1 android) | Breeze 3.1: `getDownloadUrl` returns `ondeaUpdateApk(map)?.url` (the APK of the ABI the app runs as, from `apks` of check.json; empty when the release has none for this phone) instead of choosing `arm64url` / `url` with `uname -m`; `getCPUArchitecture` and the `dart:io` import are gone |
| `lib/theme/app_themes.dart` (3.1 android) | Breeze 3.1: the app bar title style no longer names the `paytoneOne` family (the font is not shipped since 3.0.3; the theme's own font applies, as it already did on screen) |
| `android/app/proguard-rules.pro` (3.1 android) | Breeze 3.1: Musify's `-keep class io.flutter.util.** { *; }` is gone (it was for path_provider_android 2.2.x's JNI calls to `PathUtils`; 2.3.x names framework classes only). `scripts/release_checks.sh` fails if a native library of the APK names an `io/flutter/util` class: then restore the rule. An upstream merge may bring the rule back: harmless, remove it again |
| `android/app/src/main/kotlin/com/gokadzev/musify/MainActivity.kt`, `android/app/src/main/res/values/colors.xml` (3.1 android) | Breeze 3.1: both removed (the manifest's activity is `com.ryanheise.audioservice.AudioServiceActivity`, so `MainActivity` was never started; `ic_launcher_background` was the only colour of the file and nothing reads it: the adaptive icons use `drawable/ondea_icon_bg_*`). An upstream merge may bring them back: delete them again |
| `lib/main.dart` (3.1 per-app language) | Breeze 3.1: `BreezeAppLanguage.start(...)` in `initState` (`lib/ongaku/android/app_language.dart`): Android 13+'s « Langue des applis » and the app's own language setting are one choice (see « Breeze 3.1: android ») |
| `lib/screens/settings_page.dart` (3.1 per-app language) | Breeze 3.1: the language picker calls `BreezeAppLanguage.pickedInApp(code)` after saving, which tells Android |
| `android/app/src/main/AndroidManifest.xml` (3.1 per-app language), `res/xml/locales_config.xml` | Breeze 3.1: `android:localeConfig="@xml/locales_config"` on `<application>`; the file lists exactly `appLanguages` (`test/breeze_app_language_test.dart` compares the two lists, with Android's old codes `iw`, `in`) |
| `packages/audio_service` (3.1 early foreground) | Breeze 3.1: `BreezeEarlyStart.java`; in `AudioService.java`, `onStartCommand` first asks `breezeEarlyCommand(intent)` (the service goes to the foreground before the first song, or gives that back), and `enterPlayingState` wraps upstream's body (now `breezeEnterPlayingState`) in a try: Android refusing the foreground no longer crashes, `breezeStartRefused()` pauses the player and tells `PlaybackRefusedReceiver` (`packages/ongaku_android`) |
| `android/app/src/main/res/raw/keep.xml` (3.1) | Breeze 3.1: also keeps `@string/breeze_start_preparing`, which `BreezeEarlyStart.java` reads by its name |
| `android/app/src/main/res/mipmap-xxxhdpi/ic_launcher_*.webp` (3.1 legacy tiles) | Breeze 3.1: the Android 7 launcher tiles (square and round, every theme) are lossy WebP at quality 90 with lossless alpha (`LEGACY_WEBP_QUALITY` in `scripts/make_ondea_icon.py`), 216 KB -> 94 KB; adaptive icons and `mipmap-xxxhdpi/ic_launcher.png` (the Windows icon's source) untouched |
| `lib/services/router_service.dart` (3.1 old settings routes) | Breeze 3.1: Musify's `/settings/equalizer` (`EqualizerPage`) and `/settings/import-spotify-playlist` (`ImportSpotifyPlaylistPage`) are no longer routed (nothing opened them; the files stay, we follow upstream): `breezeOldSettingsRedirects()` (`lib/ongaku/ongaku_routes.dart`) sends them, and Breeze's old `import-spotify`, `import-deezer-playlist`, `import-soundcloud-playlist`, to `/settings/audio/equalizer` or `/settings/transfer` |
| `lib/main.dart` (3.1 links ask first) | Breeze 3.1: in `handleIncomingLink`, before `decodeAndExpandPlaylist`: `if (!await breezeConfirmPlaylistLink(encodedPlaylist)) return;` (`lib/ongaku/ensemble/link_confirm.dart`): a `musify://playlist/custom/…` link shows « Ajouter la playlist « nom » ? (n titres) », read from the link alone; nothing is looked up or added before « Ajouter »; one import line. The join link and the `?collab=1` link ask the same way inside `breezeEnsembleLink` (`ensemble_routes.dart`, Breeze code) |
| `lib/services/common_services.dart` (3.1.1 lecture) | Breeze 3.1.1: `_fetchStreamManifest` goes through `breezeSharedManifest` (one lookup per song at a time, songs ahead in turn) and its direct lookup is `breezeResolveManifest(ytClient, id, phoneCeiling: _manifestTimeout)` (adaptive limits, slow client kept, watch page left out once when refused; `lib/ongaku/lecteur/stream_resolve.dart`) instead of `getManifestWithFallback`; `fetchBestAudioStream` calls `breezeNoteStream` (itag/container for the logs) |
| `lib/constants/clients.dart` (3.1.1 lecture) | Breeze 3.1.1: `rememberStreamClient(songId, client)`, so the Breeze lookup sets the client whose headers the stream needs (`streamPlaybackHeaders`); `getManifestWithFallback` unchanged (proxies) |
| `lib/services/audio_service.dart` (3.1.1 lecture) | Breeze 3.1.1: `_songTransitionTimeout` is `breezeTransitionTimeout(30 s)` (45 s on a TV or low-RAM device); the songs ahead loop to `breezePreloadLookahead(_queueLookahead)` (1 on such devices) and each lookup runs in `breezeBackgroundResolve` (waits its turn, shared with the song when it is asked for); `_ensureEqualizerConfigured` returns false when `BreezePlaybackDevice.equalizerMissing` |
| `packages/youtube_explode_dart` (3.1.1 lecture) | Breeze 3.1.1: `WatchPageUnavailableException` (a `VideoUnavailableException` with a `hint`: consent, bot-check, status=…, no-og-url), thrown by `WatchPage.get` when the page has no `og:url` |
| `packages/just_audio` (3.1.1 lecture) | Breeze 3.1.1: copy of just_audio 0.10.6 through `dependency_overrides`; `AudioPlayer.java` leaves out an audio effect the device cannot create and ignores calls on a missing one (the TV's `Equalizer.setBandLevel` on null); see `packages/just_audio/BREEZE.md` |
| `packages/ongaku_sound` (3.1.1 lecture) | Breeze 3.1.1: methods `equalizerAvailable` (an Equalizer listed and created on a fresh session, with bands) and `isLowRamDevice`; read by `lib/ongaku/lecteur/playback_device.dart` |
| `lib/services/router_service.dart` (3.1.1 TV transition) | Breeze 3.1.1: at the start of `getPage`, `if (BreezeTvMotion.lite)` returns `BreezeTvMotion.page<void>(key: state.pageKey, child: child)` (`lib/ongaku/tv/tv_motion.dart`, imported with a `// Breeze 3.1.1:` comment): on a TV every tab root and Settings page comes in with the TV's cheap transition (no cross-fade); phones unchanged |
| `android/app/src/main/res` (icons) | Ondéa "La vague": every launcher, round, adaptive, monochrome, notification and theme icon made by `scripts/make_ondea_icon.py`; adaptive backgrounds `drawable/ondea_icon_bg_<variant>.xml`, Ondéa Glass's `mipmap/ic_launcher_adaptive_back`; opening screen colours of Ondéa Glass |
| `lib/services/router_service.dart` (shell) | Ondéa: `StatefulShellRoute` with `OndeaBranchContainer` instead of `.indexedStack` (tab changes slide with the dock's lens since 2.1, Settings slides in) |
| `lib/services/router_service.dart` (home) | Ondéa: `OngakuHomePage` also offline (it shows downloads itself); `ondeaHomeRoutes` (mood, mix, offline) |
| `lib/services/router_service.dart` (settings) | Ondéa: Settings root wrapped in `OndeaSettingsHost` (back chevron); Settings is no longer a tab, `/settings/...` routes unchanged |
| `lib/services/router_service.dart` (explore) | Ondéa: branch 4 `ondeaExploreBranch` (`/explore`); `basePathFor` keeps pages opened from Explore in Explore |
| `lib/services/router_service.dart` (3.3 radios) | Breeze 3.3: branch 5 `breezeRadiosBranch(getPage)` (`/radios`, `ondea_routes.dart`), the TV's Radios; elsewhere the link redirects to `/explore/radio` |
| `lib/services/audio_service.dart` (Ondéa, player) | `...OndeaPlaybackEffects.forMainPlayer()` in the player's pipeline (even volume); `ondeaHandlePlaybackError(_lastError)` first in `_handlePlaybackError` (fresh stream once, then the next song with a banner); `_playFromQueue` keeps the failed song's index while `OndeaPlaybackRecovery.running` (Musify went back to it, so "next" retried it); `ondeaIsLoading` getter |
| `lib/services/router_service.dart` (settings) | `ondeaLecteurRoutes`: `/settings/audio` (Son) and `/settings/audio/equalizer` |
| `pubspec.yaml` (Stockage) | `flutter_cache_manager` (empty the artwork cache) and the local `packages/ondea_storage` plugin (network type, free space), both `# Ondéa` |
| `lib/main.dart` (start, Stockage) | `ondeaStartStorage(audioHandler)`: listening cache, downloads resumed after a restart, smart downloads |
| `lib/services/io_service.dart` | download paths under `ondeaDownloadsRoot()` (internal storage or memory card) |
| `lib/services/playlist_download_service.dart` | `ondeaRememberPlaylistDownload` / `ondeaForgetPlaylistDownload` (resume after a restart); "delete all downloads" uses `ondeaDownloadsRoot()` |
| `lib/services/common_services.dart` (Stockage) | `makeSongOffline` goes through `ondeaTrackedDownload` (queue, no duplicates, download quality); stream cache keys use `ondeaAudioQuality` |
| `lib/utilities/app_utils.dart` | stream chosen with `ondeaAudioQuality` (Wi-Fi, mobile data or download quality) |
| `lib/services/audio_service.dart` (Stockage) | `ondeaUseListenCache` plays songs kept in the listening cache; `ondeaShouldPreload` (data saver on mobile data); cache key uses `ondeaAudioQuality` |
| `lib/utilities/mediaitem.dart` (Stockage) | title and artist cleaned for display (`ondeaDisplayTitle` / `ondeaDisplayArtist`), stored ones kept in `ondeaRawTitle` / `ondeaRawArtist`; `ondeaArtUri` (real album cover for clips) |
| `lib/widgets/song_bar.dart` (Stockage) | `ondeaListArtworkUrl` (sized artwork, album cover for clips), `cacheHeight` on local files, cleaned title and artist |
| `lib/widgets/playlist_cube.dart` | `OndeaPlaylistCover`: a playlist without a picture shows a mosaic of its songs, or a gradient with its title |
| `lib/widgets/playlist_artwork.dart` | `ondeaSizedProvider`: artwork decoded at the size shown |
| `lib/services/audio_service.dart` (Android Auto) | `getChildren` passes the car's paging `options`, `playFromSearch` the assistant's `extras` (`// Ondéa:`) |
| `lib/widgets/song_artwork.dart` | Ondéa: web artwork goes through `OndeaArtworkImage` (clip thumbnails ladder, the song's own clip when the address is missing or fails) |
| `lib/services/audio_service.dart` (`skipToPrevious`) | Ondéa: past 3 s, or with nothing before, "previous" restarts the current song through `playAgain()` |
| `lib/services/audio_service_android_auto.dart` | optional `options` on `children` and `extras` on `playFromSearch` (`// Ondéa:`) |
| `pubspec.yaml` | `ongaku_android` local plugin: home screen widgets, Quick Settings tile, car artwork provider, car connection |
| `android/app/src/main/AndroidManifest.xml`, `res/values/strings.xml` | application label `@string/app_name` ("Breeze") |
| `lib/screens/library_page.dart` | Ondéa 2.0: `ongakuPlaylistsOnly` returns `OndeaPlaylistsPage` (folders, grid or list, create, move to a folder) |
| `lib/screens/playlist_folder_page.dart` | Ondéa 2.0: `ondeaFolderPages` opens `OndeaFolderPage` (cover mosaic, add playlists, rename, delete) |
| `lib/screens/playlist_page.dart`, `lib/screens/user_songs_page.dart` | Ondéa 2.0: multi-select, `.ondeaSongSelection(...)` on the `Scaffold` and `.ondeaSelectable(song)` on each `SongBar` (long press, action bar) |
| `lib/services/router_service.dart` | Ondéa 2.0: `ondeaRecapRoute()` ("Votre année en musique", top level) and `ondeaBackupRoute(_pushPage)` (Settings > Sauvegarde) |
| `lib/main.dart` (app builder) | Ondéa 2.0: `OndeaTransferHost` inside `OngakuSystemBars`: the music transfer's progress card above the app; listens to shared playlist links (`lib/ongaku/transfert/`) |
| `lib/services/router_service.dart` (settings) | Ondéa 2.0: `ondeaTransferRoutes(_pushPage)` (`/settings/transfer`, « Importer une playlist ») |
| `android/app/src/main/AndroidManifest.xml` (transfer) | Ondéa 2.0: `<queries>` naming the eight music app packages, and the `OndeaTransferInit` provider, which adds the transfer channel (`android/app/src/main/kotlin/dev/orikami/breeze/transfer/`) to audio_service's Flutter engine |
| `lib/services/audio_service.dart` (recommendations) | Ondéa: `ondeaWatchListening(this)` in the handler's constructor: listening signals for the recommendations (`lib/ongaku/reco/`), observed from the handler's streams |
| `lib/services/common_services.dart` (recommendations) | Ondéa: `getSimilarSong` walks `ondeaRankSimilar(relatedSongs, ...)`: the endless radio's next song ranked by the taste profile, songs set aside, skipped often or by a blocked artist left out |
| `android/app/src/main/res/xml/backup_rules.xml`, `data_extraction_rules.xml` | Ondéa: the `userNoBackup` exclusions name `app_flutter/Musify/` (Hive's real folder), so the Local Sync identity and pairing secrets stay out of cloud backups and device transfers; downloads (`tracks`, `artworks`) and local file copies (cloud only) stay out too (over 25 MB Android backs up nothing) |
| `packages/receive_sharing_intent` (`FileDirectory.kt`, `ReceiveSharingIntentPlugin.kt`) | Ondéa: a shared file's name is reduced to its last segment and copied into `cache/receive_sharing_intent/` (no `../` overwrite of app data); a bad shared file no longer crashes the app |
| `lib/services/io_service.dart` (`FilePaths`) | Ondéa: `ondeaSafeFileId(songId)` (`lib/ongaku/securite/safe_paths.dart`): a song id stays one file name, a `../` in it cannot reach a file outside `tracks/` or `artworks/` |
| `lib/screens/settings_page.dart` (Noir pur) | Ondéa: Musify's pure black switch is always shown as "Noir pur" ("Mode sombre OLED" until 2.3) and applies at once (no toast); `ongaku_theme.dart` turns every theme's night greys to black with it (`ondeaOledNight`) |
| `packages/audio_service` (copy of 0.18.19, `pubspec.yaml` `dependency_overrides`) | Ondéa: `OndeaCallerCheck.java`: only the app, the system, system apps (Android Auto, Automotive, media controls) and apps signed like Google Play services browse the library; other apps get an empty root and cannot edit the queue. See `packages/audio_service/ONDEA.md` |
| `android/app/build.gradle.kts` (léger) | Breeze 2.3: `isShrinkResources = true` in release (was `false` upstream), `androidResources.localeFilters` = the app's 21 languages (+ regional variants, he/iw, id/in), `packaging.jniLibs.excludes` for ABIs Flutter did not build (`-Ptarget-platform`). See « Breeze 2.3: léger » |
| `android/app/src/main/res/raw/keep.xml` | Breeze 2.3: keeps every `@drawable`, `@mipmap`, `@xml` for the resource shrinker (Dart names drawables at run time: audio_service actions, notification icon); upstream's `tools:discard="@drawable/audio_service_*"` is gone (Dart uses them) |
| `pubspec.yaml` (léger) | Breeze 2.3: About banners in WebP (`musify_banner.webp`, `ondea_banner.webp`), `musify_icon.png` no longer bundled (unused) |
| `lib/services/common_services.dart` (2.3 téléchargements fluides) | Breeze 2.3: `_makeSongOffline` saves `offlineSongs` through `ondeaSaveOfflineSongs()` (written every 2–8 s during a batch, at its end and when the app goes to the background) instead of `addOrUpdateData` per song; `_storeSponsorBlockSegments` stores the segments with `ondeaReplaceOfflineSongQuietly` (no new list, no notification), the old path stays as fallback |
| `lib/services/playlist_download_service.dart` (2.3 téléchargements fluides) | Breeze 2.3: `_processDownloadQueue` calls `makeSongOffline` inside `ondeaCancellableDownload(() => isCancelled, ...)`: the song waits for a free download slot (`DownloadSlots`), and does not start if the playlist download was cancelled meanwhile |
| `lib/screens/library_page.dart`, `lib/screens/user_songs_page.dart`, `lib/services/audio_service_android_auto.dart` (2.3 téléchargements fluides) | Breeze 2.3: listen to `ondeaOfflineSongsView` (storage_hooks.dart) instead of `userOfflineSongs`: same value, changes at most once every 2 s during a batch of downloads; one import line each |
| `lib/main.dart` (mises à jour) | Breeze 2.3: `BreezeUpdates.atStart(mayCheck: kReleaseMode)` after the first frame (quiet check, update pop-up, « Quoi de neuf »; `lib/ongaku/maj/`); Musify's `checkAppUpdates()` no longer runs at start. `ongakuEnableAutoUpdatesOnce()` now only sets the default (on) when no choice is stored |
| `lib/screens/settings_page.dart` (mises à jour) | Breeze 2.3: « Rechercher une mise à jour » is `BreezeCheckUpdateRow` (says « Breeze 2.4 disponible » with a dot when one waits; the tap still calls `ongakuCheckUpdatesNow`, now the pop-up); « Vérifier au démarrage » shows on when unset (`value ?? true`) |
| `lib/main.dart` (écrans) | Breeze 3.0: MaterialApp's `builder` wraps `OndeaTransferHost` in `BreezeTvLayer` (`lib/ongaku/tv/tv_focus.dart`): nothing on a phone; on a TV the 10-foot text, the remote's focus ring and its search key |
| `android/app/src/main/AndroidManifest.xml` (écrans) | Breeze 3.0: `uses-feature` leanback, touchscreen, wifi, bluetooth and microphone not required; `android:banner` on the application; MAIN + `LEANBACK_LAUNCHER` on one alias per theme (`dev.orikami.breeze.tv.*`, Breeze 3.3; phone launchers keep `dev.orikami.breeze.palette.*`) |
| `android/app/build.gradle.kts` (léger 3.0) | Breeze 3.0: `copyFlutterAssets*` tasks delete `packages/media_kit/assets/web/` (hls.js, web only) from their output (-108 KB) |
| `packages/ongaku_android/.../OngakuAndroidPlugin.kt` (écrans) | Breeze 3.0: `TvChannel.attach` / `detach` (channel `ongaku_android/tv`, `TvChannel.kt`) |

Everything else (playback, YouTube extraction, library, playlists, stats, proxy,
equalizer, downloads...) is untouched Musify code, so upstream bug fixes and API
updates arrive unchanged.

```
scripts/sync_upstream.sh   # fetch + merge Musify, then verify
scripts/verify.sh          # analyze + tests + checks that every hook is still present
```

Breeze 2.3: the repository has no GitHub Actions workflow (the daily sync and
Musify's release, F-Droid and desktop workflows were removed before the
repository went public). Run the two scripts by hand.

## Local files

Library > Local Files: add files, or a folder (scanned recursively, rescanned on
open). Tags and cover art are read from the files (MP3/ID3, M4A, FLAC, OGG, ...),
with `Artist - Title` file names and `cover.jpg` as fallbacks. Local songs are normal
Musify songs (`ytid` starting with `local_`, with an `audioPath`), so queue, likes,
playlists, shuffle and offline mode work with them.

## Paused

The video mode. (Android Auto is on: see "Android integrations (2.0)".)

## Android integrations (2.0)

* Android Auto (`lib/ongaku/services/ongaku_auto_browser.dart`, redone in
  Breeze 3.0.1 to match the phone): four tabs, the phone's dock: Accueil,
  Explorer, Bibliothèque, Radios (Recherche is the car's own button).
  * Accueil: the rows of the TV (Breeze 3.3, `big_screen_home.dart`, see
    « Breeze 3.3: one Accueil for the TV and the car »). Reprendre first
    when something is queued, else the mixes (3.0.2); no greeting.
    Accueil never waits for the network (3.0.2): the feed is the phone
    Home's, as last saved, asked again behind (20 s after the car opens
    it, every 30 min at most), and « Pour vous » stands in for the
    discoveries until there is one.
  * Dashboard (Breeze 3.0.2): Android Auto's media card suggests, when
    the app is not playing, the first playable items it finds from the
    top of the tree (Google: "the default logic is to pull
    recommendations from the top of the browse tree"). With Accueil
    waiting for « Pour vous », it went on to the Radios tab. Now: the
    queue (À suivre) or Mix du jour and Lecture aléatoire. Android Auto
    sends `EXTRA_SUGGESTED` on its browsing connection too (Pocket Casts'
    note), so it keeps the browsable root (`BreezeRoots.java`); other
    clients asking `EXTRA_SUGGESTED` (Android Automotive) get the root
    `suggested`: the queue from the song playing, Mix du jour, Lecture
    aléatoire, Titres favoris, playlists, 10 at most, all playable
    (`bz_playall:<list>` plays a list from its first song). `EXTRA_RECENT`:
    the root `recent`, the last song, resumable. Each root returns its key
    in its extras.
  * Explorer: Musique libre (catalogues switched on), the mood and genre
    tiles of the phone in their colours, each opens playlists of the
    catalogue (kept 30 min, offline too once loaded).
  * Bibliothèque: Playlists, Artistes, Albums, Titres (A to Z), Titres
    favoris, Téléchargés, Fichiers locaux, Écoutés récemment, Podcasts,
    Serveurs (albums and playlists of each server), as tinted icons.
  * Song rows are `bz:<len>:<list><song>` (`lib/ongaku/android/auto_ids.dart`):
    a tap plays that song even when the list changed, and `src:` songs
    (servers, podcasts, free music) play. A queue row jumps in the queue.
    Ids of 2.x (`song:`, `recent:`) still play (system resumption).
  * The network is waited for 8 s at most (`AutoSources`,
    `AutoNetCache`); an empty or failed list is one French sentence
    (« Connexion requise », « Chargement impossible. Réessayez plus
    tard. »), a song that cannot play puts one on the car's player.
  * Lists follow the library, Mix du jour, Sorties, podcasts, servers and
    the home layout (redrawn 300 ms after a change); a profile switch
    forgets what belonged to the other profile. Breeze 3.0.2: a new
    played song redraws Accueil and Écoutés récemment only, the queue the
    suggestions (Accueil when it starts or ends); nothing follows the
    playback position.
  * Pictures: `scripts/make_auto_art.py` (Material rounded glyphs out of
    Flutter's icon font, needs fontTools) writes `ic_breeze_auto_*` (white
    tab and row icons), `ic_breeze_action_*` (player buttons, a dimmed
    one when off), `breeze_auto_tile_*`, `breeze_auto_mood_*`,
    `breeze_auto_genre_*` (the phone's gradient tiles) and
    `breeze_auto_cover_*` (placeholders: an item is never blank).
    `scripts/auto_contact_sheet.py OUT.png` draws them all (headless
    Chrome). Covers reach the car as `content://` URIs (`CarArtProvider`:
    app files, https covers and the server covers' loopback proxy,
    downloaded once, served to known media clients only); the session's
    queue and player get theirs through `breezeCarArt` (hooks table).
    Breeze 3.0.2, the song playing (« certaines pochettes ne s'affichent
    pas, celle du titre précédent apparaît »): the session only names a
    picture already on the phone: `breeze_auto_cover_song` while the cover
    downloads, then the downloaded file as `content://…/f/<path>?v=<date-
    size>` (another picture is always another address; the car keeps what
    it drew for an address). Before, the car downloaded the cover itself
    while drawing the player: slow or missing (no `maxresdefault` for
    older YouTube clips) meant no cover or the previous one, and the same
    address sent again did not make it look again. YouTube frames fall
    back to `sddefault` then `hqdefault` (Dart and the provider);
    audio_service applied `setMediaItem` calls on a new thread each, so an
    older one could land last: one thread now (`BreezeCarArt.METADATA`).
    Tested in `test/breeze_car_cover_test.dart`.
  * Lists over 100 items are split into pages; the car's PAGE / PAGE_SIZE
    hints are honoured.
  * `BREEZE_AUTO_TREE=/tmp/tree.md flutter test test/ongaku_auto_browser_test.dart`
    writes the tree of a sample library as text.
* Radios: `radioStationsProvider` (`lib/ongaku/android/auto_radios.dart`)
  takes the favourites of the world radio directory, mapped to Musify's
  `RadioStation`; call `notifyRadioStationsChanged()` when they change.
  Null or failing: Musify's liked stations.
* Voice ("joue X sur Ondéa"): `lib/ongaku/android/auto_voice_search.dart`
  reads the query and the assistant's extras: liked songs, playlists,
  albums (liked, or local album tags), artists, radios, then song search.
* Media buttons (`services/ongaku_notification.dart`): J'aime, Aléatoire,
  Répéter and Enchaînement are session custom actions (Android 13+ media
  controls show the first two, Android Auto all of them). audio_service
  0.18 leaves custom actions out of the notification on Android 12 and
  older, which only shows previous / play / next.
* Widgets and tile: `packages/ongaku_android` (Kotlin, RemoteViews, no
  extra dependency). Breeze 2.3 redraws the home screen widgets as a glass
  family (`NowPlayingWidgets.kt`, layouts `breeze_widget_*`, drawables
  `breeze_w_*`): « Breeze · Lecteur compact » (the mini player pill, class
  `NowPlayingWidgetSmall` kept from 2.0), « Breeze · Lecteur » (2 x 2 to
  5 x 3, `NowPlayingWidgetLarge` kept) and « Breeze · Raccourcis »
  (`ShortcutsWidget`: Mix du jour, Favoris, Hors ligne, Reprendre).
  * Glass without blur: three tinted images (fill, top sheen, thin rim).
    The colours come from Dart (`lib/ongaku/android/widget_glass.dart`):
    the song's artwork while « Teinte de la pochette » is on, else the
    theme; a day and a night set, « Noir pur » honoured; the scrim rule
    raises the opacity until texts keep a contrast of 4.5 over a white and
    a black wallpaper. With « Clair ou sombre » on Système, Android 12+
    switches day and night by itself (`RemoteViews.setColorInt`).
  * Sizes: `WidgetLogic.kt` (no android import) lists the variants; on
    Android 12+ they go to the launcher as a size map (16 at most), before
    that `WidgetLogic.pick` applies the same rule. `bash
    scripts/test_widget_logic.sh` runs `WidgetLogicTest.kt` on a plain JVM.
  * Time row: a Chronometer while playing at normal speed, the exact
    position and a bar while paused, « EN DIRECT » for a radio; nothing is
    redrawn on a timer (`updatePeriodMillis` 0, updates on state changes).
  * Buttons go through `MediaCommandReceiver` to the media session
    (`MediaBrowser`), so they work with the app closed; the chips of
    Raccourcis open the app with a launch action
    (`WidgetLaunchActivity`, `lib/ongaku/android/widget_shortcuts.dart`).
  * Icons: `scripts/make_widget_icons.py` (Material rounded glyphs out of
    Flutter's icon font, needs fontTools). Mock-ups and the picker's
    preview images: `scripts/widget_mocks.py` reads the same XML as
    Android and draws it with headless Chrome (not device screenshots).
  * Quick Settings tile (play/pause, song as subtitle). Fed by
    `lib/ongaku/android/android_bridge.dart` (started by
    `ongakuWatchNotificationState`). With nothing loaded, the tile opens
    the app and asks it to play (no foreground service start from a tile).
* "Reprendre la lecture au branchement" (off by default, Hive
  `ondeaResumeOnCar`): `androidAutoSettingsEntry(context)` /
  `androidAutoSettingsGroup(context)` in `lib/ongaku/android/android_settings.dart`.
* Tests: `test/ongaku_auto_browser_test.dart`, `test/ondea_android_test.dart`,
  `test/breeze_widgets_test.dart`.

## Changing the name

Edit `appName` in `lib/ongaku/brand.dart` and `app_name` in
`android/app/src/main/res/values/strings.xml`, the Linux and Windows titles
(`linux/runner/my_application.cc`, `linux/install-linux-desktop.sh`,
`windows/runner/Runner.rc`, `windows/runner/main.cpp`), then run
`scripts/brand_strings.py` (it reads `appName`). Keep `applicationId` in
`android/app/build.gradle.kts`: changing it makes a different app that
cannot update the installed one.

## 2.0: Ondéa (brand)

* Name: Ondéa ("Anciennement Ongaku" on the About page), version 2.0, code
  2000. Updates read `orikami-dev/ondea` and download `Ondea.apk` (ASCII).
  Ongaku 1.3 reads `orikami-dev/ongaku`: rename the repository (GitHub
  redirects) or keep its `update` branch pointing at 2.0.
* Icon "La vague": a luminous wave in the aurora gradient (#FF7A3D,
  #FF2E7E, #7A3CFF) with a soft halo on a night tile (#1A1C2E to #07080D).
  `scripts/make_ondea_icon.py` draws every size from the 1024 reference:
  adaptive (wave within 29 dp of the 66 dp safe zone), monochrome (themed
  icons, Android 13+), legacy and round mipmaps, notification icon, the
  wave of each theme (Washi, Sumi, Ai, Matcha, Sakura, Kin) on a night
  tinted by it, theme previews, desktop icons, About banner (icon and
  "Ondéa" in Inter Display Bold).
* Ondéa theme (value `ongaku`, the default): off-white by day (#FAF9F6),
  slightly blue night (#0B0C13); accent of your choice, aurora pink
  #FF2E7E by default. "Noir pur" still gives true black. Became Ondéa Glass
  (see "Ondéa 2.0: Ondéa Glass").
* About: "Ondéa par ORIKAMI (Orikami), basé sur Musify de Valeri Gokadze",
  "Anciennement Ongaku · Musify <version>" (`MarqueStrings`).
* Settings: six sections and a search field (see the table). Settings is no
  longer a tab: it opens from Home and shows a back chevron.

## Layout, lyrics and lock screen (v3)

* `screens/ongaku_shell.dart`: 5 tabs (Home, New, Radio, Library, Search). Phone: mini player docked above the bar. Open foldable or tablet: tabs left, mini player right. `ongaku_routes.dart` adds branches 4 (New) and 5 (Radio) after upstream's four, so upstream indexes never move.
* `screens/ongaku_now_playing_page.dart`: full screen player on phones, right-hand panel on wide screens with lyrics filling the left side.
* `lyrics/synced_lyrics.dart`: .lrc next to a local file, then LRCLIB, then Musify's plain lyrics spread over the song.
* `theme/artwork_palette.dart` + `widgets/artwork_background.dart`: backgrounds take the colours of the current artwork.
* `services/ongaku_notification.dart`: lock screen buttons (favourite, previous, play, next, shuffle). Hooks in `audio_service.dart`: `_controls`, the three `androidCompactActionIndices` and `customAction`; one line in `main.dart`.
* Icon: `scripts/make_ongaku_icon.py` (replaced by `scripts/make_ondea_icon.py` in 2.0).

## v4

* Bar: Home, Library, Search, Settings. "You" is the round button on the Home title (route /home/you: stats + listening history). Recently played opens /home/recents as a pushed page.
* Settings are grouped by category (`settings_page.dart` `_buildCategories`); `CustomBar` and `SectionHeader` delegate to `widgets/ongaku_settings_ui.dart` and `ongaku_page_parts.dart`, so every list in the app shares the iOS look.
* Player: the old ⋯ menu is gone; its actions sit in the bottom row. The heart icon became a star everywhere (`FluentIcons.star_*`).
* Lyrics: wider LRCLIB search and a per-session timing nudge (± 0.5 s).

## v10: calibrated sound and Mode doux

* Settings > Lecture > Son calibré (Android 9+). One profile per output:
  phone speaker, each model of earbuds or headphones (Bluetooth or wired),
  car (Android Auto, detected through car mode). Applied with
  `DynamicsProcessing` (10 bands, 31 Hz to 16 kHz, limiter) on the
  player's audio session, switched automatically when the output changes.
* Phone speaker and car: acoustic test with the microphone (noise check,
  6 s exponential sweep, Farina deconvolution, octave levels, gentle
  correction that cuts more than it boosts).
* Earbuds and headphones: hearing test (beeps getting louder, 9 bands,
  staircase, half-gain rule); a microphone cannot measure inside the ear.
* Layers on top of the profile: Rock, Pop, Hip-hop, Électro, Classique,
  Jazz, Voix, and Auto, which listens to the music (Visualizer, needs the
  microphone permission) and blends to the matching layer over 2 s.
  Stereo widening (`Virtualizer`) on headphones. No head tracking.
* Mode doux (player chip and settings): off, Auto or a fixed 1 to 12 s.
  A second player finishes the ending song while Musify moves to the next
  one (fetched in advance by Musify), equal-power crossfade. Auto: 6 s
  (3 s for short songs), none between two songs of the same album, and an
  earlier start when the song already fades out. Never with repeat one,
  the end-of-song sleep timer, live streams or SponsorBlock-cut songs.
* Code: `packages/ongaku_sound` (Kotlin plugin), `lib/ongaku/sound/`
  (maths, settings, engine, crossfade), pages in `lib/ongaku/screens/`.
  The maths is tested on simulated signals (`test/ongaku_sound_test.dart`).
  Musify's own equalizer is hidden and kept off (v10.1).

## v12

- Player pulled up from the bottom on every screen, dragged down to close;
  on large screens the lyrics slide out of the panel into their own card
  beside it, on phones lyrics and queue rise from the controls. Layout and
  behaviour unchanged.
- Large-screen panel: with the big artwork, no header or mode chips, the
  title and star sit under the artwork (the artwork showed twice); header
  and chips come back with the queue.
- Mini player slides in when a song starts.
- Settings: the Thème row (palette icon) unfolds the theme cards, its arrow
  turns; the Couleur row is gone.
- `OngakuSystemBars`: the navigation bar takes the tab bar colour and the
  app's contrast (it was white on a dark app with the phone in day mode).
- Sumi accent is violet (#6A4BC4 day, #A993F5 night), as in Kamishibai.
- Version: Ongaku's own build number (`ongakuVersion` in brand.dart, pubspec 12.0.0+1200), shown in About with "Basé sur Musify 10.5.3" under it.
- `stopCorrectionCompare()`: the before/after sample stops when a test
  starts.

## v10.1

* Sound layers are accent pills (the chips could not be chosen on the
  phone).
* "Écouter la différence" on the test results and on the output card:
  play the demo loop of the current theme (rendered on the phone since 3.0.3 by
  `lib/ongaku/sound/demo_loop.dart`, the music of `scripts/make_demo_sample.py`) or the current song, switching between
  Avant (flat) and Après (the correction), via `OngakuSoundEngine.preview`.
* Musify's equalizer is gone from the settings and switched off at start,
  so it never stacks with the calibrated sound.
* Home ⋮ menu: Rafraîchir les recommandations, Historique d'écoute, Mix
  aléatoire (liked songs + local files, shuffled).
* Themes shared with Kamishibai (`lib/ongaku/theme/ongaku_palettes.dart`):
  Ongaku (iOS grays), Washi, Sumi (violet), Ai, Matcha,
  Sakura, Kin, each with day and night neutrals and its accent. Picked from
  cards at the top of Apparence (Couleur shows only for Ongaku). Each theme
  has its app icon (now `scripts/make_ondea_icon.py`): one launcher
  `activity-alias` per theme in the manifest, switched when the app goes
  to the background (`setLauncherIcon` in the `ongaku_sound` plugin).

## v9

* About: Ongaku's banner (replaced in 2.0 by `assets/icons/ondea_banner.webp`,
  made by `scripts/make_ondea_icon.py`) replaces the icon and name; Musify
  keeps only its banner.
* "Vous" is a Replay page: month chips, a gradient card with the minutes,
  songs, artists and plays of the month, top artists, top songs (tap to
  play) and minutes month by month. No listening history there any more
  (still under the home menu). Data: Musify's listening statistics
  (`lib/ongaku/home/you_stats.dart`).

## v8

* Round buttons (like, add, download, share, edit) above Play / Shuffle.
* Imports keep the source playlist's name and cover, for Spotify, Deezer and
  Apple Music. Apple Music reads every song through the web API
  (amp-api.music.apple.com, with the public token of the website's script);
  the page alone only holds the first songs. Spotify reads the link: name
  and cover from oEmbed, songs from the embed player and, for long
  playlists, the Web API with the embed's anonymous token; a CSV export is
  still accepted.
* Home laid out like Apple Music's Accueil: large title with the You button,
  a ⋮ menu (You, history, settings) and a small title once scrolled; "Pour
  vous", "Écoutés récemment" (favourite songs first), "Plus de : artist"
  shelves for the two artists heard most, Musify's playlists grouped by
  theme (`lib/ongaku/home/home_shelves.dart`), radios, your playlists,
  suggestions, albums and Replay cards.
* Settings: the audio quality badge row is gone, the dynamic accent colour
  switch moved into the Couleur picker, and the Couleur swatch shows the
  system colour when it is on.
* About: Ongaku's icon and name (Inter), Orikami with the GitHub link
  (`ongakuRepoUrl` in `brand.dart`, dimmed until set), the fork notice, then
  Musify's name, banner and author. "Financer le projet" lists Orikami
  (`ongakuSponsorUrl`) first, then Musify's creator.

## v7

* Choosing a theme mode (or a language, accent colour or audio quality) in
  Settings crashed the app: the picker is a sheet of the app shell, and
  `Navigator.pop(context)` from the settings page popped the settings page,
  the last page of its tab. `ongakuClosePicker` closes the sheet itself.
  Covered by the "theme mode picker" test of the screenshot harness.
* Playlist, album and artist covers are square with lightly rounded corners
  (upstream clipped them to an eight-pointed star).
* Texts say "Ongaku" instead of "Musify" (update question, offline mode,
  recap, Spotify import...), except the Crowdin translation link.
* Playlist import from Deezer and Apple Music (Settings), next to Musify's
  Spotify import, in `lib/ongaku/import/`. Deezer: public API from a share
  link (short links followed). Apple Music: the public page of a shared
  playlist (its `serialized-server-data`, then schema.org data), or a file
  exported from the Music app / iTunes (UTF-16 text) or a CSV. Songs are
  then found on YouTube Music like the Spotify import. Private playlists
  cannot be read. Tests: `test/ongaku_import_test.dart`.
* The confirm button of confirmation and rename dialogs had primary text on a
  primary or error background (invisible): its text now uses onPrimary/onError.

## v6

* Fixes: the notification buttons no longer read the global handler while it
  is being built (a `LateInitializationError` was logged at every start and
  broke upstream's desktop tests); the progress bar showed "LIVE" until a
  song's length was known; the player kept the previous song's colours when a
  song had no artwork; the times under the progress bar used the system font.
* Library and Search get the same large title as Home and Settings; long
  section titles shrink instead of being cut; the You page has a back chevron
  and a rounded history card; the accent colour swatch shows on every
  platform; local songs can be added to playlists from the player.
* `test/ongaku_screenshots_test.dart` renders every screen to PNG without a
  device (phone, open foldable, light and dark). Skipped by default:

  ```
  flutter test test/ongaku_screenshots_test.dart \
    --dart-define=ONGAKU_SHOTS=true --dart-define=ONGAKU_SHOTS_DIR=/tmp/shots
  ```

## Publication

Breeze is published at https://github.com/orikami-dev/breeze (Ondéa 2.0–2.2 at `orikami-dev/ondea`,
Ongaku up to 1.3 at `ongaku`). `README.md`, `NOTICE.md`, `CHANGELOG.md`, `docs/` and
`.github/FUNDING.yml` are Breeze's own: on an upstream merge, keep Breeze's version. Releases are
tagged `v<version>` (`v2.3.0`; 1.0.x upstream fixes, 1.x.0 new feature, x.0 redesign) with one asset
`Breeze.apk` (arm64) and, from 3.1, a second one `Breeze-armeabi-v7a.apk` (32-bit ARM phones; never
a universal APK). Release title `Breeze <version>`, notes from `docs/releases/<version>.md` (a
`## Français` and a `## English` section of `- ` bullets; ⭐ in the first heading marks a major
release), a line in `CHANGELOG.md` and in the README's major updates table.

**In-app updates.** The app reads `check.json` on the branch `update` of the same repository
(`updateCheckUrl` in `lib/ongaku/brand.dart`). The whole release build, from 3.1 (two APKs, the
checks, then the file; both builds write the same `app-github-release.apk`, so each is moved aside):

    flutter build apk --release --flavor github --target-platform android-arm64
    mv build/app/outputs/flutter-apk/app-github-release.apk build/Breeze.apk
    flutter build apk --release --flavor github --target-platform android-arm
    mv build/app/outputs/flutter-apk/app-github-release.apk build/Breeze-armeabi-v7a.apk
    scripts/make_check_json.sh build/Breeze.apk 3.1.0 docs/releases/3.1.0.md check.json build/Breeze-armeabi-v7a.apk
    scripts/release_checks.sh build/Breeze.apk build/Breeze-armeabi-v7a.apk --check check.json

`make_check_json.sh` refuses an arm64 file that is not arm64-only and a fifth argument that is not
armeabi-v7a-only; without the fifth argument it writes the one-APK file exactly as before 3.1.
`release_checks.sh` prints one PASS / FAIL / SKIP line per check and exits 1 on a FAIL: size and
ABI of each file (`apk_size.sh`), signature (not the debug key; `EXPECT_CERT_SHA256=<hex>` compares
the certificate), 16 KB alignment, package id and version against `pubspec.yaml` and `brand.dart`,
`check.json` against the files, and the dependency advisories of `pubspec.lock` (OSV, « non
vérifié (hors ligne) » without network; `OSV_ALLOW` accepts an advisory on purpose). Upload both
APKs under those two names, then commit `check.json` alone on the `update` branch (after the release and its asset are online,
so the link works when the app sees the new version). `docs/releases/check-2.3.0.json` is the
2.3.0 file with `__SHA256__` and `__SIZE__` to fill (`sed -e "s/__SHA256__/$(sha256sum Breeze.apk |
cut -d' ' -f1)/" -e "s/__SIZE__/$(stat -c %s Breeze.apk)/"`). Schema (everything but `version`
optional; unknown fields ignored, so old apps read new files and the app reads Ongaku's files):

| Field | Meaning |
| --- | --- |
| `version` | dotted numbers (`2.4.0`), compared with `ongakuVersion`; anything else refuses the file |
| `url`, `sha256`, `size` | the **arm64** APK, always: every version from 2.3.0 to 3.0.3 reads these (they are all arm64-only builds). `url`: https on `github.com`, `objects.githubusercontent.com`, `release-assets.githubusercontent.com` or `raw.githubusercontent.com`, else the file is refused. `sha256`: 64 hex characters; the downloaded APK must match (plus same package, higher versionCode, same signing key: `ongakuUpdateProblem`). `size`: bytes, shown as « 17 Mo »; without it the app asks the APK's size with a HEAD request (5 s) and hides it when unknown |
| `apks` (3.1) | one entry per ABI, `{"arm64-v8a": {"url", "sha256", "size"}, "armeabi-v7a": {…}}`: what 3.1 and later read, with the ABI the app itself runs as (`breezeCurrentAbi`, `dart:ffi`'s `Abi.current()`). No entry for the phone's ABI: on arm64 the three fields above; on any other ABI nothing is offered (« Pas encore disponible pour cet appareil » on a manual check), never another ABI's file. A link outside the hosts above refuses the whole file; at most 8 entries are read |
| `arm64url`, `arm64sha256` | no longer written (Musify's layout, where `url` was a universal APK). Still read from an old file |
| `date` | `yyyy-mm-dd`, shown as « Publiée le 24 déc. 2026 » |
| `major` | `true` shows « ⭐ Grande mise à jour » |
| `notes` | `{"fr": ["…"], "en": ["…"]}` short bullets (16 × 220 characters kept, markdown marks removed); a plain list or text counts as English |
| `notesurl` | a markdown file (same hosts) read like `docs/releases/<version>.md` when `notes` is absent; without both, the GitHub release `v<version>`'s body; nothing readable gives « Voir les nouveautés » (the release page) |
| `announcementurl` | Musify's announcement link (https) |

While the repository is private, `check.json` answers 404: the start check stays silent (one log
line, one request, no retry for 12 hours) and « Rechercher une mise à jour » says « Vérification
impossible ».

## Ondéa 2.0: navigation, Home, Explore

* Tabs: Accueil, Explorer, Bibliothèque, Recherche (Recherche hidden offline).
  Settings is the round button on the Home title (`OndeaSettingsButton`), on
  the side rail, and still lives at `/settings/...` (hidden branch 3, so deep
  links, Android Auto and other pages keep working). Back or the chevron
  returns to the last tab. Tapping the current tab again goes back to its
  first page, then scrolls it to the top.
* Phone: the mini player is a floating glass pill above the tab bar. Open
  foldable and tablet: side rail with the four tabs, pill under the content.
  The full-screen player keeps its own large-screen panel.
* Code: `lib/ongaku/navigation/` (shell parts, branch container, routes,
  Hive screen cache, skeletons), `lib/ongaku/home/` (feed, Reprendre grid,
  mixes), `lib/ongaku/explore/` (YouTube Music browse client and parser,
  pages), texts in `lib/ongaku/l10n/navigation_strings.dart`.
* Home: greeting by the hour, Reprendre (8 shortcuts from likes, playlists,
  top and recent songs), mood chips, Mixes pour vous (three daily mixes seeded
  by the month's top songs through Musify's recommendations), Nouveautés de
  vos artistes, Parce que vous avez écouté, Écouté récemment, Replay. The feed is
  shown at once from the Hive `cache` box (`ondea_home_feed_v1`) and
  refreshed in the background; offline it shows downloads and local files.
* Explore: charts by country (Top France, Top Monde, other countries),
  new releases, YouTube Music moods and genres as coloured tiles (static
  genres if the request fails), theme playlists. Each answer is validated
  (ids, https images) and cached 6 h. `// Ondéa: étagère radios` in
  `explore_page.dart` is where `OndeaRadioShelf` goes.
## Ondéa 2.0: player, sound, playback

Code in `lib/ongaku/lecteur/` and `lib/ongaku/sound/`, strings in
`lib/ongaku/l10n/lecteur_strings.dart`.

- Player: the row under the volume is Paroles, Sortie audio, Minuteur, Vitesse,
  File d'attente (`player_controls.dart`). Sortie audio opens Android's media
  output panel (`OndeaPlayerBridge.kt` in `packages/ongaku_sound`, channel
  `ondea_player`: `MediaRouter2` on Android 14+, the System UI dialog on 12–13,
  the Settings panel on 11, Bluetooth settings before); the output in use shows
  under the volume. Speed (0.5×–2×) and pitch (±6 semitones, Android) in a small
  sheet, kept across launches (`playback_rate.dart`, Hive `settings` /
  `ondeaPlaybackSpeed`, `ondeaPlaybackSemitones`). Shuffle, repeat and Mode doux sit above the
  queue; download, add to a playlist, "Partager en image" and sound settings
  under ⋯. Two lines of synced lyrics under the artwork (phones 700 dp and
  taller, tablets). The artwork flies from the mini player (`Hero`,
  `ondeaArtworkHeroTag`). The background rests while paused, follows reduced
  motion and repaints about 20 times a second.
- Queue (`queue_view.dart`): history, "À suivre" with Effacer, a visible
  "Lecture automatique" switch (Musify's `playNextSongAutomatically`), drag ≡ to
  move (tested in `test/ondea_queue_view_test.dart`), swipe to remove or like.
- Son page (`/settings/audio`, `ondea_sound_page.dart`): Son calibré, equalizer
  (Musify's `AndroidEqualizer`, no longer forced off at start), Volume homogène,
  Sauter les silences, Transitions intelligentes. `ondeaSoundSettingsEntry(context)`
  is the row for the settings page.
- Volume homogène is Android's `LoudnessEnhancer` (+6 dB target, its limiter holds
  loud songs back): YouTube's loudness value is not exposed by the vendored
  extractor, downloads and local files carry no ReplayGain, and measuring the
  music would need the microphone permission. Mode doux's second player mirrors
  it, the equalizer, speed and pitch.
- Transitions intelligentes: the native side measures the loudness of the last
  30 s and first 12 s of the songs (`MediaExtractor` + `MediaCodec`), Mode doux
  then fades on the music and starts the next song at its first sound
  (`music_bounds.dart`).
- Playback errors (`playback_recovery.dart`): a song that fails is retried once
  with a fresh stream URL, then skipped with a banner; after four songs given
  up in a row, playback stops with a message. Never a loop.
- Lyrics found for a downloaded song are kept with it (`userNoBackup`,
  `ondeaLyrics_<id>`) and read first, offline too (`offline_lyrics.dart`).
- Share card (`share_card.dart`): 1080×1920 PNG with the artwork, title, artist,
  the artwork's colours and the app icon, shared with `share_plus`.

## Ondéa 2.0: music transfer

Code in `lib/ongaku/transfert/`, strings in
`lib/ongaku/l10n/transfert_strings.dart`, Android side in
`android/app/src/main/kotlin/dev/orikami/breeze/transfer/OndeaTransfer.kt`.

- Android lets no app read another app's data, and Ondéa does not try. The
  transfer goes through the share sheet: the listener opens a playlist in
  their music app, then Partager > Ondéa. Nothing else is automated.
- Page « Importer une playlist » (`/settings/transfer`,
  `transfer_page.dart`), the only import page since Breeze 3.2: the link
  field, whose button is « Coller » while it is empty (a link pasted into
  the field starts at once, several links are several imports); the imports;
  the music apps found on the phone, each opened on its home screen (launch
  intent: no library deep link of these apps is documented well enough to
  rely on); the text or CSV file (`OndeaTransfer.submitFile`, in the same
  queue as the links).
- Ways in (Breeze 3.2): the library's « + » (`showOndeaAddMenu`), the empty
  Playlists page, Settings > Sources, the library card, and Search: a
  playlist link in the field shows `OndeaLinkCard` instead of being searched
  (`_takeLink` in `unified_search_view.dart`).
- Detection: channel `ondea/transfer` (`installed`, `open`), only for the
  eight packages declared in `<queries>` and allowed in the plugin; no
  `QUERY_ALL_PACKAGES`. `MusicAppDetector` returns nothing off Android.
- Links (`transfer_links.dart`): every share form of each service (short
  links followed over https, app URIs, with or without a country, `si=` and
  `utm_*` dropped, a sentence around the link) gives one key per playlist.
  A YouTube song shared from a playlist (`watch?v=…&list=…`) still plays
  (Musify) and the card asks about the whole playlist.
- Import (`transfer_queue.dart`): shared playlists go in line and are
  imported one after the other with the existing readers
  (`lib/ongaku/import/playlist_sources.dart`) and `matchTracks`; YouTube
  playlists are copied as they are. The same playlist shared twice is
  imported once; one imported before offers "Mettre à jour" (adds its new
  songs, keeps the playlist's name and edits). TIDAL, Amazon Music and
  Qobuz are read from their public page's schema.org data, when it has
  some; otherwise the message suggests a CSV export.
- Card above the app (`OndeaTransferHost`, `transfer_progress.dart`): each
  import with songs found out of the total, open for 6 s then folded into
  one line; Ouvrir, copy the missing songs, Réessayer, Mettre à jour.
  Hidden while the assistant is open.
- Clipboard: a playlist link just copied starts by itself
  (`OndeaTransfer.importCopied`) when the import page opens or comes back to
  the front, never elsewhere (Android 12+ shows a notice at each read), once
  per link; « Tout voir » opens the page without it (`?view=imports`).
- Hive: `user` / `ondeaTransferImports` (source key → playlist made, kept
  in backups), `userNoBackup` / `ondeaTransferOffered` (last 50 links
  started or pasted), `settings` / `ondeaTransferCardHidden`.
- For the integrator: `ondeaTransferSettingsEntry(context)` (and
  `ondeaTransferSettingsTerms(context)`) for Réglages > Sources;
  `OndeaTransferCard()` (« Importez vos playlists Spotify ») for the Library or Home: it takes no space unless an app is found,
  nothing was transferred and it was not closed.
- Tests: `test/ondea_transfer_links_test.dart`, `test/ondea_transfer_test.dart`.
## Ondéa 2.0: recommendations

Code in `lib/ongaku/reco/`, strings in `lib/ongaku/l10n/reco_strings.dart`.
Everything is computed on the phone; nothing is sent anywhere.

- Signals (`taste_signals.dart`, `reco_recorder.dart`): for each play, the
  song, its artists (guests split), its source (YouTube, download, file,
  never radios), hour and weekday, share heard, natural end or by hand
  ("skip": by hand before 30 s or 40 %; the last 15 % count as the end, so
  Mode doux's early switch is not a skip), repeat; likes, unlikes and adds
  to a playlist (changes of more than three songs at once, imports and
  restores, are ignored). Observed from the handler's `mediaItem` and
  player state, `userLikedSongsList` and `userCustomPlaylists`: Musify's
  statistics keep the counts and minutes, the signals only one small line
  per play.
- Storage (`taste_store.dart`): Hive box `ondea_reco`, at most 2,500
  signals (oldest out), plus "Moins comme ça" songs and artists no longer
  recommended. Registered for backups (`registerOndeaBackupBox`), reloaded
  after a restore.
- Profile (`taste_profile.dart`, pure): scores per song and artist with a
  30-day half-life (full listen +1, repeat +0.6, like +2, playlist +1.5,
  skip −1, unlike −2, "Moins comme ça" −3), favourites and the month's top
  songs as a start, "skipped often", and how each artist is heard by part
  of the day (morning 5–12, afternoon 12–18, evening 18–23, night) and in
  the week or at the weekend.
- Uses (`reco_engine.dart`, pure): "Mixes pour vous" seeded by the profile
  for the moment, 70 % familiar / 30 % discoveries (setting), never more
  than two songs of an artist in a row, without songs heard in the last 4 h,
  skipped often, set aside or by a blocked artist; mixes change with the
  part of the day. "Découvertes de la semaine" (new shelf under the mixes):
  made each Monday from Musify's related songs for the favourite artists,
  30 songs by artists heard little or not at all, two at most per artist.
  Endless radio (`getSimilarSong` hook). "Reprendre" in the order of the
  moment. Home code: `home_feed.dart` (`HomeReco`, `HomeDiscoveries`),
  `ongaku_home_page.dart`, `reco_home.dart`.
- Control: "Personnaliser mes recommandations" (on by default; off: nothing
  recorded, nothing ranked by taste). Listening statistics off: nothing
  recorded either. "Vos goûts" page (`taste_page.dart`): the switch,
  favourite artists found with when they are heard, the familiar /
  discovery slider, what was set aside, "Réinitialiser mes goûts".
  `ondeaTasteSettingsEntry(context)` (row for Réglages > Lecture),
  `ondeaTasteSettingsTerms(context)`, `ondeaRecoRoutes(pushPage)`
  (`/settings/taste`).
- Song actions (`taste_actions.dart`): "Moins comme ça" and "Ne plus
  recommander <artiste>" with an undo: `ondeaRecoMenuItems` /
  `ondeaHandleRecoMenuAction` for Musify's song menu, `showOndeaTasteActions`
  on a long press of a Home song or of a mix's song.
- Tests: `test/ondea_reco_test.dart`, `test/ondea_reco_home_test.dart`,
  `test/ondea_taste_page_test.dart`.

## Ondéa 2.0: Ondéa Glass

* One look, glass, for every theme. **Ondéa Glass** (value `ongaku`, kept
  for the settings, backups and the launcher alias; first, the default) is
  the clear glass on an airy cool white by day (#F5F6FA) and a deep night
  (#08090D, also the opening screen); accent of your choice. Washi, Sumi,
  Ai, Matcha, Sakura and Kin are its **variants**: same glass bars, lens
  and panels, tinted by their accent, on their own day and night. The
  separate "Liquid Glass" theme of the first 2.0 builds is gone: a saved
  `glass` (or any unknown value) reads as Ondéa Glass and is saved again
  as `ongaku` (`OngakuPalette.fromName`, `ongakuReloadPalette`, also after
  a backup is restored). `lib/ongaku/theme/ongaku_palettes.dart`.
* Settings > Apparence > Thème: the Ondéa Glass card ("Par défaut",
  wider) then a "Variantes" group; each card shows its day and night, a
  glass tab bar with its lens and its app icon.
* The glass (`GlassSurface`, `lib/ongaku/widgets/glass.dart`): blur 28 and
  saturation ×1.5 of what is behind, under a tint of the page's card colour
  (white at 74 % by day, the night's card at 66 % by night, plus 6–10 % of
  a variant's accent), a sheen on the upper part, a dark hairline outside
  (it outlines a white glass on a white page) and a bright rim inside, a
  close and a soft shadow. Texts and icons on it get a faint halo
  (`GlassSurface.halo`); the other tabs are 66 % gray. The lens under the
  chosen tab is denser than the bar, so the accent stays readable. A scrim
  of the page's colour rises behind the bars (`OndeaGlassScrim`). Checked
  over a white page, a red page and a photo, by day and by night (the
  "liquid glass" screenshots, `*-over-white|red|photo`).
* The pages run under the bars in every theme: phone `extendBody: true`,
  landscape a `Stack` (tab pill at the top, mini player at the bottom, the
  page's insets are theirs). The page's bottom inset is the bars' height:
  pages end with `OndeaBottomInset` or Musify's `MiniPlayerBottomSpace`
  (never both), plain lists pad by it. The Android navigation bar is clear.
* Icon of Ondéa Glass, the app's main icon: the wave in frosted glass, a
  translucent tube refracting the aurora that glows behind it on the night,
  bright rim, specular streak, warm caustic, soft shadow
  (`scripts/make_ondea_icon.py`, NumPy; adaptive background
  `mipmap/ic_launcher_adaptive_back`, foreground with the refraction baked
  in). `--preview DIR` draws a board of it next to the variants' icons.

## Ondéa 2.0: round 3 (2026-12-08)

* The default theme is named "Ondéa" (value `ongaku`). Sumi's night is
  grey like the other variants; true black is the "Mode sombre OLED"
  switch (Musify's `usePureBlackColor`), for every theme, live.
* Every variant's icon is the frosted glass wave in its colours
  (`scripts/make_ondea_icon.py`, bitmap `ic_launcher_<variant>_back`).
* Motion: tab switch = fade + scale only (no page blur), 180 ms; glass
  blur 20; the glass bars share one backdrop (`BackdropGroup` in
  `OngakuSystemBars`, `BackdropFilter.grouped` in `GlassSurface`).
* Clips: the picture follows the music by a small speed change (±8 %),
  a seek only past 1.2 s, reading the video's real position; a "Clip"
  chip on the artwork offers the video; the full screen opens once and
  shows the whole picture without the frame's buttons.
* Player volume bar: the phone's `VOLUME_CHANGED_ACTION` broadcast
  (settings observer kept as fallback), so the bar follows the keys.
* Lyrics: the timing pill is replaced by "Traduire" (shown when the
  lyrics look written in another language than the app's,
  `lib/ongaku/lyrics/lyrics_translation.dart`): the lines go to Google
  Translate's public endpoint, the translation shows under each line and
  is kept with the song.

Round 4 (2026-12-08): "Reprendre" shows a playlist once (same name or
same songs under another id); the mini player shows the artist under the
title; with the theme mode on Système the launcher alias is
`<theme>_auto`, whose icon is a white tile by day and the night tile by
night (`mipmap-<dpi>` / `mipmap-night-<dpi>`, made by
`scripts/make_ondea_icon.py`); the Apple Music token search also reads
the chunks the scripts load and the website's home page; the second
player of the transitions retries without the equalizer when its native
effect is missing.

## Ondéa 2.0: music videos and radio live video

Asked by Orikami: tapping the artwork of a song that comes from a YouTube
clip shows its video, without ads; once on, the video follows the music in
the mini player, the open player and full screen, from song to song.

- `lib/ongaku/video/clip_video.dart`: `OndeaClipVideo` (video mode, off at
  start). Muted video-only stream (`video_player`, `mixWithOthers`), the
  music stays the master: it follows play/pause, speed and seeks, corrects
  drifts over 250 ms (at most every 2 s), pauses when no surface shows it
  or the app is in background. Setting `ondeaClipVideos` (on by default).
- `clip_streams.dart`: pure choice of the stream (H.264 first, 720p Wi-Fi,
  480p mobile data, 360p data saver) and of the drift correction.
- `clip_video_view.dart`: `OndeaClipFrame` (artwork or video; cropped in the
  mini player, framed 16:9 with "artwork" and "full screen" glass buttons in
  the player), the full screen page (turns with the phone, restores the
  portrait rule on close) and the live video page.
- SponsorBlock is Musify's own (`sponsorBlockSupport`, segments cut from the
  audio source); Ondéa shows it in Son > Clips. The video reads the song's
  own timeline (clip start + position).
- `radio_live.dart`: a station's live on its own YouTube channel (search
  with the live filter, strict name match, session cache, a miss kept 30
  min). `OndeaLiveVideoButton` on the station page and in the player opens
  it with its own sound; the radio pauses meanwhile and plays again after.

Motion (Ondéa Glass): `OngakuMotion.glass` (a soft settle past the mark),
`ondeaSheetAnimation` for every bottom sheet (`flutter_bottom_sheet.dart`
hook), `OndeaGlassReveal` (things come into focus: a fade and a light scale),
popovers grow from their button with the glass curve, the dock's lens is a
spring that stretches with speed and follows a held finger.

## Breeze 2.1: motion

One set of tokens in `lib/ongaku/theme/ongaku_motion.dart`: `fast` 120 ms
(press), `quick` 180 (small things), `medium` 300 / `glassPanel` 320
(panels, sheets, dialogs), `slow` 420 (player parts), `morph` 460 / 380
(the player); curves `curve`/`curveIn` (ease out/in cubic), `glass` (small
glass things settle a touch past their mark), `settle`/`settleBack` (big
surfaces, no overshoot), `lensSpring` (the dock's lens and the tab pages).
`OngakuMotion.reduced(context)` / `of(context, d)`: "remove animations"
turns motion into a short fade. `ondeaSheetAnimation`, `ondeaDialogAnimation`
(`showOndeaDialog`), `ondeaMenuAnimation`, `ongakuToastAnimation`.

- `lib/ongaku/lecteur/player_morph.dart`: `OndeaPlayerRoute` (transparent;
  `covering` hides the mini player pill while it is there; a finger drives
  its controller: `dragStart/Update/End`, linear under the finger) and
  `OndeaPlayerMorph`: the frame goes from the pill's rect and corners to
  full screen (phones, tabletop) or to the side panel (wide; its edge
  facing the middle rounded 34, a rim of light, a soft shadow), the pill's
  glass gives way to the artwork colours, the player (laid out once at
  full size, only scaled) fades in, and the artwork, title and artist fly
  from the pill (`OndeaMorphAnchor`) to the player (`OndeaMorphTarget`,
  hidden while its copy flies). Only transforms, opacities and clips per
  frame; no animated blur. The former Hero is gone.
- `OndeaBranchContainer` (`ondea_navigation.dart`): see "Breeze 2.2:
  fluidity" below (the 2.1 slide of 72 points with a cross-fade is gone).
- Video full screen (`clip_video_view.dart`, `ondeaVideoRoute`): the player
  and the video cross-fade both ways; for 2.5 s after it opens a tap
  anywhere goes back (hint « Touchez ou glissez vers le bas pour revenir »,
  `lib/ongaku/l10n/motion_strings.dart`); controls show on a tap and hide
  after 3 s; a back arrow and an exit button stay with them; swipe down or
  the system back close it.
- Captures: `flutter test test/ongaku_screenshots_test.dart --plain-name
  'Breeze 2.1 motion' --dart-define=ONGAKU_SHOTS=true`.

## Breeze 2.2: fluidity

What made 2.1 heavier than 2.0, and what replaced it (tests:
`test/breeze_motion_test.dart`, `test/ondea_dock_test.dart`):

- Tabs (`OndeaBranchContainer`): the pages stand side by side in the
  dock's order and one position (`_page`, in tabs) scrolls them; a tap
  scrolls one page (a far tab is shown next to the one left) with a
  critically damped spring (`pageSpring`: lands without going past, then
  sits exactly on the pixel). Every page keeps the same widgets around it
  (translation, opacity, offstage, ticker mode: only values change), so a
  change of tab never moves a page in the tree nor rebuilds it; 2.1 changed
  the wrappers at the start and the end of each change, which re-activated
  the whole page twice, and put both pages in a full-page `Opacity` layer.
  Only the pages in view are laid out and painted; only the lit one ticks.
- Dock (`OndeaPillDock`): held 220 ms the lens comes under the finger;
  slid sideways at once it moves with the finger from where it is; the
  pages scroll with it (`ondeaLensDrag`, the lens's place in tabs), the
  nearest tab opens on release, a flick goes one tab further. A hold
  without a slide is a slow tap. A tab not opened yet (the router builds a
  tab at its first visit) shows an outline (`ondeaTabPlaceholder`). The
  springs stop within a fraction of a pixel instead of ticking on.
- Player (`OndeaPlayerMorph`): the frame has one blur of the page at a
  constant strength (`backdropBlur`) under layers that only fade
  (`GlassSurface(blur: false)`, `ArtworkBackground(blur: false)`); 2.1 had
  two blurs inside fading layers. The player inside is one scaled picture
  while the frame moves (`SnapshotWidget`), not every text rendered again
  at each size. Open full screen, the dock under it stops blurring
  (`OndeaPlayerRoute.hidesBars`).
- Rules: no `Opacity`/`ShaderMask`/blur around a page or the player while
  it moves; a blur never inside a fading layer; a widget above a page never
  changes type; a spring gets a tolerance and lands on an exact value.

## Ondéa 2.0: network audit

- `lib/ongaku/reseau/net_guards.dart`: `ondeaHttpsUri` (https, a host, no
  credentials), `ondeaSafeCoverUrl` (covers named by a service or a web
  page: Musify shows `/...` and `file://` pictures from the phone and
  decodes `data:` pictures), `ondeaSafeSharedPlaylist` (a
  `musify://playlist/custom/` link: name, https cover, video ids only).
- Updates (`ongaku_updates.dart`): `ondeaValidUpdateCheck` (check.json),
  `ondeaDownloadUpdate` (https, 200 MB at most, idle and total time
  limits, `.part` renamed once complete), one update offer at a time.
- Playlist import: `timeLimitedImportClient` (20 s per request and per
  pause in an answer); no song title or artist in the journal.
- Log export: synced devices' names and the search history are filtered
  like titles and artists.
- Local sync (Musify 10.7) was read and left as it is: private addresses
  only, PIN shown on the receiving device, cooldowns, size limits, ids
  checked. `test/local_sync/discovery_spoofing_test.dart` ("a flood of
  answers...") needs UDP broadcast, which a sandbox without network
  refuses.
- Tests: `test/ondea_update_safety_test.dart`, `test/ondea_net_guards_test.dart`.

## Breeze 2.1: Reprendre la lecture

- `lib/ongaku/reprise/`: the queue (300 songs at most, a window around
  the current one), the order before shuffle, the current entry and its
  position are kept in the Hive box `ondea_resume` (not in the app's
  Sauvegarde file, which takes `user` and `settings`). The queue is written when it changes, the small position
  record on a song change, on pause or stop, every 10 s of playback and
  when the app leaves the screen. Shuffle and repeat are Musify's own
  settings (`shuffleEnabled`, `repeatMode`).
- At the next start the queue comes back paused; with the app on screen
  the song loads paused at its position (nothing fetched when Android
  starts the app in the background). Play (app, notification, headphones,
  car, tile, the system's "recent" card) goes on from there. A song that
  cannot load (offline, file deleted) plays the usual way when the user
  presses play. Radios are not kept.
- No play counted for the restore: no `updateRecentlyPlayed`, no taste
  signal (nothing heard), and a song resumed past its counting point is
  not counted again by the listening statistics.
- Setting: Réglages > Lecture > « Reprendre la lecture » (on by default,
  Hive `ondeaResumeSession`).
- Tests: `test/breeze_resume_test.dart`, `test/breeze_resume_handler_test.dart`.

## Breeze 2.2: Stockage « Optimiser »

Code in `lib/ongaku/storage/optimiser/`; choices are pure functions in
`download_selection.dart` (tests: `test/ondea_storage_optimiser_test.dart`).

* Usage data: plays and last play come from the listening history
  (`recentlyPlayedSongs`, 100 songs), this year's statistics
  (`wrappedListeningStats`) and, from 2.2 on, `ondeaDownloadPlays` in
  `userNoBackup` (each play of a downloaded song). Highest count and latest
  date win. A song never heard counts from its download date (`dateAdded`).
* Spared by the size cap and the automatic cleanup: liked songs, songs of a
  pinned downloaded playlist (`pinnedPlaylistIds`; the app has no other
  "keep" mark), phone files, the song playing and songs in the download
  queue. A song downloaded less than a day ago is not removed by the cap.
* Order of removal: fewest plays, then unused for the longest, then the
  biggest. Removal always goes through `removeSongFromOfflineAndResync`.
* Settings (Hive `settings`): `ondeaDownloadCapBytes` (0 = off),
  `ondeaAutoCleanupMonths` (0/1/3/6), `ondeaDownloadQuality` may be `eco`.
  `userNoBackup`: `ondeaLastAutoCleanup`, `ondeaLightenJob`.
* « Alléger les téléchargements »: one song at a time on unmetered Wi-Fi,
  new file written to `<audio>.light.part`, renamed over the old one only
  when complete, smaller and long enough; never the song playing.
* « Économiser les données » (`ondeaDataSaver`, read through
  `ondeaDataMode` in `data_mode.dart`): on a metered network, low stream
  quality, no clip or live radio video (`ondeaClipVideos` untouched), no HD
  artwork, no preloading.

## Breeze 2.3: filtres

`lib/ongaku/filtres/`. One pure filter, `SongFilter` (`song_filter.dart`):
a song is blocked by its id or by its MAIN artist (`mainArtistKey`: "A feat.
B", "A, B", "A & B" count as A only), and hidden while « Masquer les titres
explicites » is on when it carries `explicit: true`.

- « Ne plus proposer ce titre » is new (box `ondea_filtres`, in backups);
  « Ne plus proposer cet artiste » uses the artists of « Vos goûts »
  (`OndeaReco.store.blockedArtists`), so the reco page and « Titres et
  artistes masqués » (`/settings/hidden`) show the same list. « Moins comme
  ça » stays the soft action. In the menus the artist row replaced « Ne plus
  recommander ». Recommendations keep their older, wider rule (any artist of
  the song); everything else uses the main artist only.
- Where it applies (proposed content): `TasteProfile.isExcluded` (autoplay's
  related songs, daily mixes, discoveries, « Créer un mix »),
  `OndeaReco.visible` (Home lists made before the choice), Musify's
  `getRecommendedSongs*`, the shuffle mix, Explore's mood mixes, the offline
  radio. Not in search, artist pages, albums, playlists, likes: a hidden song
  inside a playlist played in order still plays.
- Explicit: read from YouTube Music's `MUSIC_EXPLICIT_BADGE` (`badges`,
  `subtitleBadges`) by the Explore parser only. Musify's search, album and
  playlist pages come from youtube_explode, which has no such flag; phone
  files, servers, free music and old data count as not explicit. With the
  switch on, a flagged row is greyed and not played (SongBar), Explore hides
  it, a list put in the queue leaves it out.
- « Radio hors ligne » (`offline_radio.dart`, pure and seedable): downloads
  and phone files only, no network; the card shows on Home without a
  network and in the Library; the song menu offers it from a downloaded
  song. `OfflineRadio` adds 12 songs whenever fewer than 4 are left, and ends
  when something else plays. Autoplay without a network asks the same picker.
## Breeze 2.3: statistics

Code in `lib/ongaku/stats/`, strings in `lib/ongaku/l10n/stats_strings.dart`.

* Month by month store (`monthly_store.dart`, `monthly_service.dart`):
  Hive `user` key `ondeaMonthlyStats` (in backups). Fed by two hooks in
  `listening_stats_service.dart`, so it follows the statistics switch and
  counts what Musify counts. Per month (24 kept): seconds, per song
  `[plays, seconds]` (2,000 songs at most), seconds by hour and by day of
  the month; once per song its title, artist, album, artwork and first
  play; once per artist (5,000) its name and first play. Local time.
  Recorded from 2.3 on: the first month is partial (« Depuis le … »), it
  has no discovery count and is not compared with the month before.
* Aggregation (`stats_aggregates.dart`, pure): `OndeaMonthRecap`,
  `rankSongs` / `rankArtists` (seconds, then plays, then name),
  `artistListening` (artists matched with `artistKey`, guests included,
  any source), `monthToAnnounce` (first 7 days of a month).
* « Récap du mois »: `OndeaStoryPage` (the year recap's page, made
  generic in `recap_page.dart`) with `OndeaRecapFrame` and the card parts
  of `recap_cards.dart`; home card `OndeaMonthRecapBanner` in the
  « Votre année en musique » slot, hidden once opened or closed (Hive
  `settings` `ondeaMonthRecapSeen`); entry on Statistiques d'écoute.
* « Vos écoutes »: block on the artist page; « Vos artistes »
  (`/home/you/artists`) and one artist (`/home/you/artist?name=`) under the
  statistics page (`ongaku_routes.dart`).
* « Importer depuis Last.fm » (`/settings/lastfm-import`, rows on the
  Scrobbling page and on « Vos goûts »): `lastfm_import_client.dart`,
  unsigned GETs only (`user.getTopArtists`, `user.getTopTracks` 12 months
  then all time, `user.getLovedTracks`), 200 / 500 / 500 at most, 350 ms
  between requests, error 29 and 5xx retried twice; the user's own API key
  from Scrobbling, never logged nor in the URL of a log. The result is an
  `ImportedTaste` in the `ondea_reco` box (key `imported`), turned into
  scores by `importedWeights` (`lib/ongaku/reco/imported_taste.dart`,
  capped, half-life 90 days) and added by `TasteProfile.build`;
  « Retirer l'import » deletes it. The loved tracks playlist uses the
  transfer assistant's `matchTracks` and `MusifyTransferLibrary`.
* Tests: `test/breeze_stats_monthly_test.dart`,
  `test/breeze_stats_widgets_test.dart`, `test/breeze_lastfm_import_test.dart`,
  `test/breeze_lastfm_import_page_test.dart`.

## Breeze 2.3: téléchargements fluides

Orikami: « L'app ralentit pas mal quand plusieurs titres sont en cours de
téléchargement » (library downloaded again after the app id change).
`lib/ongaku/storage/download_flow.dart`:

* `DownloadSlots`: every download (song menu, playlist, selection, travel
  mode, smart downloads, resume) waits for one of 3 slots, first come first
  served; 2 while a song streams, 1 on mobile data or with the data saver
  (`downloadConcurrency`, re-read when the network, the data saver or
  playback change). Before: 3 per playlist download, plus 2 per selection,
  plus travel / smart / resume, without any shared limit.
* `CoalescedSave`: Musify's `offlineSongs` list (the whole list, encoded on
  the UI thread, appended to Hive's file) was written twice per song
  (download + SponsorBlock): now once every 2 s (8 s at most), at the end of
  a batch (slots idle) and on pause / hide / detach. A song finished but
  not written yet stays in the resume queue (`DownloadTracker.holdDone`,
  released after the write): after a crash it is downloaded again rather
  than lost.
* `CoalescedValueListenable` (`ondeaOfflineSongsView`, `pendingView`):
  Library tab, All songs, Home « Téléchargés », Downloads page, old Library
  page, Android Auto trees, the smart playlists pool, the offline radio
  card and the Stockage page follow the list at most every 2 s (1 s for
  Stockage) instead of at every finished song. Song rows keep their own
  per-song status (they never rebuilt for other songs).
* Test: `test/breeze_download_flow_test.dart`.

## Breeze 2.3: léger

Release APK (`flutter build apk --release --flavor github --target-platform
android-arm64`): 20.9 MB in 2.2 -> 17.4 MB. `scripts/apk_size.sh` prints
the breakdown and fails above the budget (17 MB) or when a native library
of another ABI slips in: run it after every release build.

* Icons (`scripts/make_ondea_icon.py`): the adaptive layers are flat, so
  the foreground is one VectorDrawable per theme (`drawable/ic_launcher_*_fore.xml`,
  gradient as `aapt:attr`, API 24+) and the background a colour
  (`values/ic_launcher_tiles.xml`, `values-night/` for the "_auto" icons);
  monochrome is a vector too. Legacy tiles (Android 7 only) are lossless
  WebP; `mipmap-xxxhdpi/ic_launcher.png` stays PNG (it is the Windows icon,
  byte for byte). No `mipmap-night-*` bitmaps: night outranks density and
  version, they used to beat `mipmap-anydpi-v26` in dark mode.
* Android: resources shrunk in release (`raw/keep.xml`), resources only in
  the app's languages, no stray ABIs. Native libraries stay compressed
  (`useLegacyPackaging = true`): 17.4 MB to download and about 45 MB on the
  phone, against 32.8 MB for both when stored; every update downloads the
  whole APK, so the download wins.
* Not done (decided against, or for later): `--split-debug-info` (-1.2 MB,
  -2.3 MB on the phone; `--obfuscate` only 0.08 MB more) makes the stack
  traces of exported logs unreadable without the build's symbols file and
  `flutter symbolize`; demo loops in Opus (about -0.6 MB at 64 kbit/s, but
  they are for hearing a correction); Inter as one variable font or subset
  (needs fontTools and a visual check); `media_kit`'s web `hls.js` (108 KB,
  package asset, cannot be excluded). The last three were done in 3.0 (see
  « Breeze 3.0: écrans »).

What keeps Breeze light:
* No new dependency (pub or Gradle) without building the APK before and
  after and writing the difference in the commit.
* Images: vector (XML or Flutter widgets) when flat, else WebP (lossless for
  drawn art); no PNG over a few KB, no image bigger than it is shown.
* Icons from `fluentui_system_icons` as `const` (tree shaking keeps the font
  at ~12 KB); no `IconData` built at run time.
* New Android strings or resources only in the app's languages; names that
  Dart passes at run time go in `res/raw/keep.xml`.
* Sounds and fonts are the biggest assets: add one only with a reason, the
  smallest codec or weight that does the job.
* Run `scripts/apk_size.sh` on every release build; raise its budget only on
  purpose.

## Breeze 2.3: mises à jour

`lib/ongaku/maj/` (strings `lib/ongaku/l10n/maj_strings.dart`), on top of Ongaku's updater
(`lib/ongaku/services/ongaku_updates.dart`, whose checks stay: https, size cap, same package,
higher versionCode, same signing key, SHA-256).

* Start (`BreezeUpdates.atStart`, release builds, not F-Droid): « Vérifier au démarrage » on by
  default (only the default changed: a switch turned off stays off), at most one check in 12 hours,
  none offline nor while « Économiser les données » saves data on a metered network. Silent when
  nothing is new, offline or 404. A newer version opens the pop-up 3 s after the first frame, once no
  dialog or sheet is on the root navigator (`_freeContext`: the first-launch import offer and the
  crash logs offer go first); pop-ups and « Quoi de neuf » are queued one after the other.
* Pop-up (`update_popup.dart`, `showOndeaDialog`): « Breeze 2.4 est disponible », `2.3 → 2.4 · 17 Mo
  · Publiée le …`, ⭐, « Nouveautés » (scrolls, 240 dp at most) or « Voir les nouveautés ».
  « Mettre à jour » on mobile data first asks « Télécharger quand même » / « Attendre le Wi-Fi »
  (the size when known). The download shows in the pop-up (bar, « 8,7 Mo sur 17 Mo », « Annuler »)
  and, when Android already allows the app's notifications, in a « Mises à jour » notification
  (never asks for the permission). It continues a broken download (`Range`, `<file>.part` kept
  after a cancel or a failure; « Réessayer »). Closing the pop-up does not stop it; once verified
  the pop-up comes back with « Installer ». « Plus tard »: « Ce soir » (20:00, hidden after 20:00),
  « Demain » (9:00), « Dans une semaine », « Ignorer cette version » (a newer one asks again);
  closing without a choice waits for the next check (12 h).
* « Attendre le Wi-Fi »: downloaded quietly the next time the app is open on a free network (or as
  soon as it gets one while open), then « Prête à installer » / « Installer » at the next start.
* State: Hive `userNoBackup` key `breezeUpdate` (`BreezeUpdateState`): last check, last release
  found, ignored and snoozed versions, Wi-Fi wait, file ready, version last run. Deliberately not in
  `settings`: it is this phone's (a downloaded file, an ignored version) and must not travel in a
  `.breeze` backup or Android's backup to another phone.
* « Quoi de neuf dans la 2.4 » (`whats_new.dart`): a glass sheet, once, at the first start of a new
  version when a previous version ran here (never on a fresh install). Its bullets are a Dart map
  (`breezeBundledNotes`, `breezeBundledNotesVersion`): copy them from `docs/releases/<version>.md`
  at each release (a test checks the 2.3.0 ones against the file).
* Paramètres > À propos: « Rechercher une mise à jour » (pop-up, or « Breeze est à jour »; it shows
  an ignored or snoozed version too) and « Vérifier au démarrage ». A dot on the settings button and
  on that row while a version waits (`breezeUpdatePending`).
* Notification taps share the « Sorties » plugin instance: `AndroidSortiesNotifier.payloadActions`
  routes the payload `breeze:update` to the pop-up.
* Tests: `test/breeze_updates_test.dart`.

## Breeze 2.4: karaoke (paroles mot à mot, carte de paroles, recherche par paroles)

Code: `lib/ongaku/lyrics/` and `lib/ongaku/widgets/synced_lyrics_view.dart`; strings
`lib/ongaku/l10n/karaoke_strings.dart`.

* **Mot à mot.** The line being sung lights up word by word (`KaraokeText`,
  `lyrics/karaoke_text.dart`): sung words bright, coming ones dim, a soft edge through the word
  being sung. Word times (`LyricLine.words`, `lyricWordSpans`):
  * real ones from enhanced LRC (A2 tags `<mm:ss.xx>`, read by `parseLrc`, written by `toLrc`, so
    they survive the cache and downloads) and from LRCLIB's Lyricsfile (`lyricsfile.dart`: the
    record's `lyricsfile` YAML when `hasWordSync` is true, see https://lrclib.net/docs);
  * otherwise estimated (`word_timing.dart`: syllable-ish weights, short holds after punctuation,
    a line before a long gap is not stretched over it). Pause lines light their three dots.
  * Lyrics without times (plain text spread over the song) keep the whole-line highlight.
* **Frame budget.** One `Ticker` in `OndeaLyricsLinesState` moves `_playhead` (a
  `ValueNotifier<int>`, evened out by `SmoothPlayhead`, playback speed included); only the current
  line's `KaraokeText` listens, and only repaints (its own `RepaintBoundary`; the text is laid out
  once). No `setState` between two lines. The ticker stops when playback is paused, when the view
  is hidden (`SyncedLyricsView.active`, the open Fold's kept lyrics card) and with the app in the
  background. « Animations réduites »: the whole line lights up, as before.
* **One setting**: « Mot à mot » (on by default, Hive `settings` key `breezeLyricsWordByWord`), in
  the ⋯ pill of the lyrics view, next to « Partager des paroles ». Not in Paramètres.
* **Carte de paroles** (`lyrics_card.dart`, `lyrics_card_sheet.dart`): a long press on a line, or
  ⋯ > « Partager des paroles », opens a glass sheet to pick 1 to 5 lines in a row
  (`tapLyricLine`), « Carré » (1080×1080) or « Story » (1080×1920), then the system share sheet.
  Drawn off screen with the story card's pieces (`lecteur/share_card.dart`:
  `paintShareCardBackdrop`, `paintShareCardArtwork`, `paintShareCardFooter`).
* **Recherche par paroles** (`lyrics_search.dart`, `lyrics_search_view.dart`): the Search tab shows
  a « Paroles » chip after « Tout » when the query has three words or more. LRCLIB cannot search
  inside lyrics (its `q` matches title, artist and album only), so the candidates are YouTube
  Music's « Songs » for the phrase (`searchSongs`, which matches lyrics) and LRCLIB confirms the
  first six, one request at a time (`/api/get`): confirmed songs come first with the line found
  (« Avec ces paroles »), the others stay under « Peut-être ». Nothing is asked before the chip is
  chosen.
* Tests: `test/breeze_karaoke_timing_test.dart`, `breeze_karaoke_view_test.dart`,
  `breeze_lyrics_card_test.dart`, `breeze_lyrics_search_test.dart`; captures with
  `test/breeze_karaoke_screenshots_test.dart` (`--plain-name 'Breeze 2.4, karaoke'`,
  `--dart-define=ONGAKU_SHOTS=true`).
## Breeze 2.4: visuel (pochette animée, couleurs de la pochette)

Code in `lib/ongaku/visuel/`, strings in `lib/ongaku/l10n/visuel_strings.dart`, two rows in
Paramètres > Apparence (`visuel_settings.dart`).

* « Couleurs de la pochette » (`breezeArtworkColors`, off by default). `artwork_seed.dart` takes
  one colour from the 32 x 32 pixels `theme/artwork_palette.dart` already reads (same cache, no
  second decode; `ArtworkPalette.seed`): the heaviest hue sector, pixels weighing by their chroma.
  A grey, near-white or near-black cover gives none and the theme keeps its own accent.
  `artwork_accent.dart` turns the seed into the accent: the cover's hue, a lively saturation, the
  lightness moved until it holds 4.5:1 on the page and its cards and 3:1 on the fills, by day, by
  night and in « Noir pur »; black or white on it, whichever reads best (always above 4.5:1).
  `artwork_colors.dart` (`ondeaArtworkColors`) follows the song: a new cover waits 700 ms and for
  the finger to leave the screen (5 s at most), a seed the eye cannot tell from the one in use
  changes nothing. `getOngakuColorScheme` asks it for the accent; the glass (`GlassSurface.tintOf`)
  takes its tint. Only the accent colours change: neutrals, light or dark, « Noir pur » and the
  glass stay the theme's.
* One fade, in steps (`artwork_theme.dart`, `OndeaArtworkTheme` at the app's root): the root is
  built again 8 times in 480 ms, each step applied at once (`themeAnimationStyle` of zero duration
  for those builds only). `MaterialApp`'s own theme fade would build everything that uses the theme
  on every frame (measured: 51 builds in 400 ms at 120 Hz; its `ThemeData`s never compare equal, so
  a stepped curve does not help). Tests count the builds: 8 per song change, 0 for what does not
  use the theme, 0 with the option off.
* « Pochette animée » (`breezeAnimatedArtwork`: `never`, `wifi` (default), `always`).
  `animated_artwork_rules.dart` is the whole decision (`animatedArtworkState`: off, hold, run) and
  the choice of the part to loop (10 s from 35 % of the clip, stepping over SponsorBlock's
  non-music parts). `OndeaAnimatedArtworkFrame` (`animated_artwork.dart`) wraps the big artwork's
  still cover in `_BigArtwork`: it reads the conditions (setting, a YouTube song only, player
  route's opening ended and on top, app resumed, playing, clip mode off, network, data saver,
  offline mode, "remove animations") and tells `OndeaAnimatedArtworkEngine`, which owns the one
  loop: nothing for 350 ms after the conditions hold, the official clip from
  `OndeaClipResolver` (the same strict matching as the clip button), then the loop. Pause: the
  picture freezes, the decoder is released after 12 s. Anything else that stops holding releases
  it at once. Nothing is loaded for the next song; the newest artwork widget owns the loop.
* The loop is a small file, not a stream (`loop_slice.dart`, `animated_artwork_player.dart`):
  YouTube's video-only MP4 (H.264, 360p; 240p on a counted network) is `ftyp moov sidx` then
  `moof+mdat` pieces of about 5 s. The head and index are fetched with one `Range` request (4 kB),
  the two or three pieces of the loop with another (about 0.5 MB, 3 MB at most), their `tfdt`
  set back to zero, and the result written to `<temp>/breeze_loops/<video id>.mp4` (the last 8
  kept). `video_player` loops that file, muted, `mixWithOthers`: no network and no seek while it
  plays, the audio pipeline is never touched. The cover hides only once the video's position is
  seen to move.
* Not done: the phone's battery saver is not read (it needs native code; the probe has the slot
  `batterySaver`).
* Tests: `test/breeze_visuel_*_test.dart`; captures with
  `test/ongaku_screenshots_test.dart --plain-name 'visuel'`.

## Breeze 2.5: commandes vocales et routines

* Links (`lib/ongaku/routines/routine_links.dart`, pure Dart, tested): `breeze://play/favorites|mix|offline`,
  `breeze://play/playlist/<name or id>`, `breeze://control/play|pause|next|previous`,
  `breeze://sleep/<1-480>` (more is capped). Only playback actions. 300 characters at most; a user,
  password or port, control characters, a bad escape or anything unknown is ignored.
* Native side (`packages/ongaku_android`, `BreezeLinks.kt`): `BreezeLinkActivity` is exported (VIEW
  `breeze://` and `MEDIA_PLAY_FROM_SEARCH`, never BROWSABLE, `Theme.NoDisplay`, finished at once).
  `control/*` goes straight to the running player's media session (MediaBrowser); `play/*`,
  `sleep/*` and the assistant's request are left as a launch action (`link:` / `search:` + JSON of
  the known extras), the same `NowPlayingStore` path as the « Raccourcis » widget; the widget's
  `WidgetLaunchActivity` stays private. Dart reads everything again (`routine_runner.dart`).
* App shortcuts: four static ones in `res/xml/shortcuts.xml`; up to four dynamic ones for the
  playlists heard most (`routine_shortcuts.dart`, the « Reprendre » ranking of the home page),
  sent on channel `breeze/routines` at most every 30 s and only when the list changed; ids
  `breeze_pl_<hash of the playlist id>` stay stable so a pinned one keeps working.
* « Mets X sur Breeze » (`voice_best_result.dart`): when `resolveVoicePlan` finds no playlist,
  album, artist or radio of the library, the unified search's sources (library and phone files,
  servers, YouTube Music with its artist fallback) give the songs, the best match first; offline,
  the library only. Used by Android Auto's voice search too.
* Limits (checked in Dec 2026): Gemini does not hand « play X on <app> » to apps that are not its
  partners; the classic Google Assistant and Android Auto do. Samsung « Modes et routines » lists
  an app's shortcuts under its « app action »; Google's routines cannot open them.
* Page: Paramètres > Lecture > « Commandes vocales et routines » (`routines_page.dart`). Tests:
  `test/breeze_routines_test.dart` (captures: `--plain-name 'Breeze 2.5, routines captures'`).

## Breeze 3.0: écrans (TV, montre, léger)

TV (`lib/ongaku/tv/`, strings `lib/ongaku/l10n/tv_strings.dart`):

* The same APK. `BreezeTv.detect()` (from `ondeaWireZones`) asks `TvChannel.kt` (UiModeManager TV
  mode, or `FEATURE_LEANBACK`); `BreezeTv.active` switches `OngakuShell` to `BreezeTvShell` and turns
  `BreezeTvLayer` on. Phones, foldables and tablets never see any of it (`a phone keeps its dock`).
* Breeze 3.0 « TV à la télécommande » (tv10): on a TV every tab has a page of its own, made for the
  remote at 3 m, over the same data as the phone (home feed, Explore client, library, search). Phones,
  Fold and tablets keep their pages: `breezeTvOr(root, page)` (`tv_pages.dart`) picks the TV page only
  while `BreezeTv.active`.
* `BreezeTvShell` (`tv_shell.dart`): a slim glass rail of icons (84 dp) that widens with its labels
  (272 dp, opaque backing, the page dimmed beside it) only while it has the remote; Accueil, Explorer,
  Bibliothèque, Radios (3.3), Recherche, « À l'écoute » while something plays, Paramètres. A rail rather than tabs at
  the top: the hero and the rows keep the whole width and height, the rail never scrolls away, and it
  is what Google TV and YouTube do on a TV. No mini player pill (« À l'écoute » and the media keys).
* Pages (`tv_widgets.dart`): `BreezeTvPage` (vertical list of rows) and `BreezeTvRow` (shelf of large
  cards, lazy). The page handles the arrows itself: Left/Right in the row (Left on the first card goes
  to the rail, Right stops at the end), Up/Down to the next row on screen, back on the card it had
  last (row memory); the row in focus is scrolled to a fixed band near the top (the first row leaves
  the page at its start), the card in focus to the left. `BreezeTvCard`: scale 1.1, outer halo and a
  3 dp rim (white at night, theme colour by day), the others dimmed, the title only under the card in
  focus. Empty shelves take no room. `BreezeTvPressable`: OK plays/opens; OK held 550 ms or the menu
  key opens `showBreezeTvActions` (`tv_actions.dart`, a glass sheet with big buttons: Lire, Lire
  ensuite, Ajouter à la file, Favori, Aller à l'artiste; Back closes it, focus back on the card).
* Accueil (`tv_home.dart`): a hero (now playing with Lire/Pause and « Ouvrir le lecteur », else the
  first mix), then the rows shared with the car (Breeze 3.3, below), Téléchargés offline and
  « Personnaliser l'accueil ». Explorer (`tv_explore.dart`): hero of the first release, Nouveautés,
  Classements, Humeurs et moments, Genres (`tv_tiles.dart`), YouTube Music's list, theme rows. Bibliothèque (`tv_library.dart`): Collections (the categories of the
  phone, in their order), Épinglés, Playlists, Ajoutés récemment, Favoris, Téléchargés. Recherche
  (`tv_search.dart`): « Parler » first (the search key too), then the field (OK to type with the
  system keyboard, Up/Down to leave it and search), results as rows Titres, Artistes, Albums,
  Playlists, Radios (3.3); before a search, recent searches and genres.
* Lecteur (`tv_player.dart`, from `openOngakuNowPlaying` on a TV). Breeze 3.1.1 (lot lecteur): a
  10-foot layout inside the TV safe area (5 % of each side, `tv_player_layout.dart`): the player column
  on the left (cover, title, artist, progress bar with Left/Right ±10 s, one row of round buttons:
  précédent, lecture/pause with the remote at start, suivant, Favori, Paroles, File d'attente, the
  label under the button in focus) and the lyrics and the queue on the right, both at once by default,
  one above the other at 960 dp, side by side from about 1280 dp; Paroles and File d'attente show or
  hide each (kept in 'settings': `breezeTvPlayerLyrics`, `breezeTvPlayerQueue`); neither: cover and
  song centred. Remote: Right from the last button into the panels; lyrics Up/Down scroll by lines
  (Down at the end or Right: the queue), they follow the song otherwise; queue (the song playing and
  those after it, lazy, whole rows) Up/Down, OK plays, OK held or menu: Lire, Monter, Descendre,
  Retirer de la file, favoris, artiste; Left back to the buttons; Back: panel → buttons → closes. Cheap
  on a TV GPU (`tv_player_panels.dart`): no blur (the backdrop is the cover decoded at 24 px and
  stretched), covers decoded at their size (`BreezeTvArt`), lyrics lit by colour and weight only (no
  shader mask, no per-word fill, no ticker), no shadows; 140 ms fade in, plain cut out.
  `BreezeTvTransport` is the one door to the player, its song, state and position (tests replace it);
  `breezeTvLyricsLoader` finds the lyrics (tests replace it). Tests `test/breeze_tv_player_test.dart`.
* Paramètres (`tv_settings.dart`, from `OndeaSettingsBrowser` on a TV): two columns, categories on the
  left, their rows on the right (Left/Back go back to the categories); a switch row is toggled by OK on
  the row (`OngakuSettingsRow`, the switch itself out of focus), every row is a bigger target on a TV.
  `OndeaSettingsHost` has no back chevron on a TV. Breeze 3.1.1: what a TV hides is ONE list,
  `breezeSettingHiddenOnTv(id)` (`tv_hidden_settings.dart`, applied by
  `OndeaSettingsSection.visibleItems` and a few page rows), partly from what Android says the TV can
  open (`tv_capabilities.dart`, `TvChannel.capabilities`: file picker, folder picker, browser, share
  sheet) and `breezeEqualizerAvailable` (`lib/ongaku/sound/equalizer_availability.dart`); Left in the
  rows moves along a line (theme cards, segments) before going back to the categories.
* `BreezeTvLayer` (MaterialApp builder): text × 1.12, `NavigationMode.directional`, media keys
  everywhere (play/pause, play, pause, stop, next, previous, fast-forward/rewind ±10 s), and one glass
  ring around `FocusManager.primaryFocus` for the widgets that do not draw their own focus (cards and
  TV buttons draw theirs, `breezeTvMarkSelfDrawn`); a dialog or sheet that opens without a focused
  widget gets its first one.
* Back: a panel or a page's own step first (`BreezeTvBack`), Settings closes, then the remote goes
  back to the rail, then Accueil, then the app closes; pages pushed in a tab and the player go back
  first, as on a phone. Pages pushed from a TV page: see « Breeze 3.1 » below.
* Search key of the remote (KEYCODE_SEARCH): Android's speech recognition (`OndeaVoiceSearch`), then
  the words in Search; without a recognition service, Search alone. « Ok Google, mets X sur Breeze »
  goes through `BreezeLinkActivity`'s `MEDIA_PLAY_FROM_SEARCH` (2.5) and the media session.
* Manifest: `LEANBACK_LAUNCHER` (on an alias per theme since 3.3), banner `drawable-xhdpi/breeze_tv_banner.webp`
  (3.1.1: 640 x 360 px = 320 x 180 dp, a card, `scripts/make_tv_banner.py`; « Breeze » is the same word in every language), leanback, touchscreen,
  Wi-Fi, Bluetooth and microphone not required (RECORD_AUDIO comes from `ongaku_sound`).
* Tests: `test/breeze_tv_test.dart` (960 x 540 and 1920 x 1080: TV pages, rows with memory, rail
  open/close, OK held and menu key, player focus/seek/panels, media keys on every page, Settings with
  OK, Back down to closing the app, no focus trap on any page, a phone keeps its dock, manifest);
  captures with `--dart-define=ONGAKU_SHOTS=true` (`captures-3.0/tv/`).
* Breeze 3.1 (lot tv): the pages opened from the TV pages are TV pages too. `ongakuPushPage`
  (`ongaku_routes.dart`, every pushed page of every tab) asks `breezeTvPushed` (`tv_routes.dart`):
  on a TV, by the page's type, PlaylistPage (playlist, album, an artist's songs) →
  `BreezeTvPlaylistPage`, ArtistPage → `BreezeTvArtistPage`, UserSongsPage (favoris, téléchargés,
  historique) → `BreezeTvUserSongsPage`, Library Playlists / OngakuCollectionPage (artistes, albums)
  → `BreezeTvLibraryGridPage`, OngakuAllSongsPage, LocalFilesPage, ExploreBrowsePage (Voir tout,
  classement, genre, ambiance, catégorie) → `BreezeTvBrowsePage`; `OndeaSongListPage` (mixes, Mix du
  jour, smart playlists, song mix, catalogues) switches in its own build (`BreezeTvMixPage`). Same
  ids, same loaders as the phone (`getPlaylistInfoForWidget`, `getArtistProfile` and
  `getArtistCatalogFromProfile`, the user lists, `ExploreLoader` and `exploreBrowseSongs`, shared
  with the phone's play button). Shapes: `BreezeTvSongsView` (`tv_lists.dart`: header with Lire,
  Aléatoire, Favori/Suivre, Télécharger, the remote on Lire; one `BreezeTvSongRow` per song, built
  lazily: `BreezeTvPage.lazyCount`/`lazyBuilder`), the artist (header, Populaires as rows, shelves
  Albums, Singles et EP, artists), `BreezeTvGridView` (`tv_grid.dart`: lines of cards,
  `BreezeTvRow.custom(grid: true)`: Up/Down keep the column). `BreezeTvPage.keepStart` keeps the
  header in view while the row in focus fits under it; Up/Down in a row of buttons on two lines go
  to the line below/above first. Lire/Aléatoire go through `BreezeTvTransport.playAll`. Still phone
  pages on a TV: radios, podcasts and a show, servers, travel, Ensemble, a playlist folder, Sorties,
  stats. Tests `test/breeze_tv_pages_test.dart` (captures `captures-3.1/tv/`).
* Breeze 3.1.1 (lot fluidité, from Orikami's TV: Mali-G52 at 1080p, ~550 MB free, Impeller redraws
  the whole screen each frame of an animation): one switch, `BreezeTvMotion.lite`
  (`lib/ongaku/tv/tv_motion.dart`, = `BreezeTv.active`). Every page on a TV comes in the same way
  (`BreezeTvMotion.transition`): the page under it is not drawn from the first frame (`Offstage`,
  also through `delegatedTransition` for a MaterialPageRoute under an iOS route), the new page is
  whole under a veil of the background colour that clears in 120 ms (a `CustomPainter`, no Opacity
  layer); Back is a cut. Used by the router (`getPage`, `ongakuPushPage`), the theme
  (`BreezePageTransitionsBuilder`), `BreezePageRoute` (instead of `CupertinoPageRoute` in every
  Breeze page), the TV player and the tabs (`OndeaBranchContainer` jumps). Off on a TV: glass blur
  and shadows (`GlassSurface`, glass dialogs, popovers, toasts: opaque), the cover colour animation
  (`ArtworkTheme` at once), the focus ring's blur, card and button shadows, the hero's glow;
  `MediaQuery.disableAnimations` (the app's reduced-motion paths). Covers decoded at their shown size
  (`OngakuCoverImage` + `breezeTvDecodeSize`), image cache 48 MB / 160 pictures. Safe area: 5 % on
  each side (`BreezeTvLayer.safeInsets`, given to the app as `MediaQuery.padding`); the shell keeps
  the rail and every page inside it and cuts them there; text × 1 (was 1.12), smaller cards (124 /
  196 dp) and rail (72 / 224 dp). A TV page with nothing selected takes the remote (first row, first
  control, else the rail). The launcher-icon switch closed the app on its first launch on a TV: off
  there in 3.1.1, back in 3.3 with a card per theme (« the TV's card follows the theme » below). Banner: one full-bleed card 640 x 360 px (`scripts/make_tv_banner.py`), on
  the application and, since 3.3, each TV alias. Tests `test/breeze_tv_motion_test.dart`, the
  safe-area test in `test/breeze_tv_pages_test.dart`, « the remote is never lost » in
  `test/breeze_tv_test.dart`; captures `captures-3.1.1/fluidite/`.

Montre (`lib/ongaku/montre/montre_actions.dart`): Wear OS shows Breeze in its system « Media
controls » from the phone's media session, nothing to install on the watch: title, artist, cover,
play/pause, previous/next, volume with the crown, the custom actions (J'aime first, then Aléatoire,
Répéter, Mode doux) behind « ⋯ », and « À suivre » from the session's queue (Wear Media 1.6+). A live
radio now keeps J'aime only (shuffle, repeat and transitions mean nothing there), on every surface.
A Wear app of our own was not made: a Wear module needs Google Play services' Data Layer on the phone
(heavier APK) and a second app to publish, for what the system already shows. Tests:
`test/breeze_montre_test.dart`.

Léger 3.0 (release APK, arm64, measured build by build): 18 178 430 -> 16 858 484 bytes.

| Change | Saved in the APK |
| --- | --- |
| Demo loops in Opus 64 kb/s, same `.ogg` names (`scripts/make_demo_sample.py`, was Vorbis q4 ≈ 90 kb/s) | 533 KB |
| Legacy launcher bitmaps (Android 7 only) at xxxhdpi only (`LEGACY_DENSITIES` in `make_ondea_icon.py`) | 399 KB |
| Inter subset (`scripts/subset_inter.sh`: Latin + Vietnamese, Greek, Cyrillic, symbols; kerning, ligatures, `tnum`, `case`, `zero` kept) | 283 KB |
| `media_kit`'s web `hls.js` taken out after Flutter's asset copy (`build.gradle.kts`) | 111 KB |
| TV banner, TV code (added) | +20 KB |

Still not done: `--split-debug-info` (refused: readable logs), dropping Dart packages (the biggest
optional ones, `html`+`csslib` ≈ 240 KB and `dbus` ≈ 100 KB of AOT code before compression, are
used).

Léger 3.0.3 (release APK, arm64, measured): 17 371 044 -> 15 668 776 bytes (-1.70 MB).

| Change | Saved in the APK |
| --- | --- |
| Demo loops of « Avant / après » made on the phone (`lib/ongaku/sound/demo_loop.dart`, same samples as `scripts/make_demo_sample.py` noise apart, one WAV at a time in the cache) instead of 7 Opus files | 1 105 KB (+9 KB of code) |
| `dynamic_color` copy without Material Components (`packages/dynamic_color/BREEZE.md`): no AppCompat/Material code nor their resources | 319 KB |
| `raw/keep.xml` keeps only the app's drawables (was `@drawable/*`, every library drawable) | 99 KB |
| `Platform.isLinux` / `isWindows` guards (constants in AOT): no `dbus` nor desktop media controls in Android (146 KB of AOT code) | ≈ 60 KB |
| Paytone One (upstream's app bar font, never shown) and its licence | 56 KB |
| Kotlin builtins, `META-INF/*.version`, androidx licence copies, `DebugProbesKt.bin` | 35 KB |
| Theme previews and the wave glyph in lossless WebP | 35 KB |

`dbus` above was in fact Linux-only. Still possible (see the 3.0.3 report): framework strings of
~80 locales (`material_ui`/`cupertino_ui`/`flutter_localizations`, ≈ 245 KB of AOT code) for the
app's 21 languages, `path_provider_android` 2.3 brings `package:jni` (`libdartjni.so` + an FFI
trampoline page), Inter as one variable font.
## Breeze 3.0: Mix DJ

* « Mix DJ » is the fourth mode of « Enchaînement » (`CrossfadeMode.dj`, same Hive key
  `ongakuCrossfadeMode`): Paramètres > Son, the player's Enchaînement panel, and a switch in the
  queue's header (`lib/ongaku/dj/dj_widgets.dart`, back to the mode chosen before). Off-Android it
  stays Auto.
* Measure (`dj_mix.dart`): 90 s before a song ends, the crossfade asks for the last 30 s of the song
  playing and the first 30 s of the next one, through the native `audioEnvelope` (10 ms windows, bass
  under 150 Hz). Files and HTTPS only; skipped with the data saver on mobile data. Analysis in an
  isolate (`beat_analysis.dart`, pure Dart: log-energy flux, autocorrelation 58-185 BPM, the fastest
  period whose midpoints also carry onsets, comb refinement, steadiness over three thirds, downbeat
  from the bass accent or the first/last strong beat). Kept in Hive `cache` (`breezeDj1:h|t:<id>` +
  `_date`), so a song is measured once; the same measure gives the smart crossfade its music bounds.
* Decision (`dj_plan.dart`): both confidences ≥ 0.5, tempos within 8 % (half/double tempo allowed),
  not live/classical/speech/radio/podcast, 1 to 15 min. Mix on 16 beats (8 when 16 last over 14 s),
  ending on the last downbeat before the music ends (or 8 beats into the song's own fade out), the
  incoming song's first downbeat on a downbeat of the outgoing one, its pickup (≤ 3 beats) in time.
* Run (`dj_engine.dart`, fake two-player tests): seek aimed at where the song must be once the seek is
  done (its delay measured, 3 tries), then a phase lock (speed nudges, ±12 % while muted, ±4 % after,
  pitch kept), volumes by beat, bass swap at the middle when the user's equalizer is on (else volume
  curves only), speed back to the user's over 8 beats. Not lined up at the downbeat, or the user
  seeks: a plain crossfade; paused/skipped: speed, bass and gain back at once.
* Hooks inside Breeze code: `crossfade.dart` (`_prepareDj`, `_mixDj`, `_DjMainDeck`, `_auto`),
  `sound_engine.dart` (dj counts as Auto), `queue_view.dart` (switch + `DjMixGap`),
  `player_controls.dart` and `screens/ongaku_sound_page.dart` (the fourth choice).
* Tests: `test/breeze_dj_beats_test.dart`, `test/breeze_dj_plan_test.dart`,
  `test/breeze_dj_widgets_test.dart` (captures: `--plain-name 'Breeze 3.0, dj captures'`).
## Breeze 3.0: diffuser (Google Cast et DLNA)

* Pure Dart, no Google Cast SDK (proprietary, needs Play services, the fdroid flavour has none), no
  new package, no new permission (targetSdk 36: local network access comes with `INTERNET`;
  `WAKE_LOCK` and `CHANGE_WIFI_MULTICAST_STATE` were already declared). `lib/ongaku/cast/`:
  `mdns_protocol.dart` (`_googlecast._tcp`, legacy unicast query + port 5353), `dlna_protocol.dart`
  (SSDP `MediaRenderer:1`, description, SOAP AVTransport/RenderingControl, DIDL-Lite),
  `castv2_protocol.dart` (CASTV2 frames written by hand, Default Media Receiver `CC1AD845`).
  Answers are size-capped, LAN senders only, the description's control URLs stay on its host.
* Every song goes through the phone's relay (`cast_proxy.dart`): YouTube addresses need the app's
  client headers and are signed for the phone, a TV cannot open them. The relay listens on the
  Wi-Fi address only while casting, behind a fresh 128-bit key (`http://<phone>:<port>/<key>/<n>`),
  GET/HEAD only, 8 items, 6 connections, Range forwarded; a 403/410 from YouTube asks a fresh
  address once. Phone files go through it too. DLNA gets an MP4 stream when YouTube's is WebM.
* `cast_controller.dart` (`BreezeCast`): connecting pauses the phone and starts the song at its
  position on the receiver; the phone stays the remote and keeps the queue (the receiver's end of
  song runs the handler's normal "completed" path). Receiver lost: back to the phone, paused, with
  a banner; three songs refused in a row: back to the phone. Volume keys drive the receiver
  (`RemoteAndroidPlaybackInfo`, 20 steps). Searching (multicast lock) only while « Diffuser » is
  open; while casting a partial wake lock (`BreezeCastLocks.kt`) keeps the relay alive.
* Tests: `test/breeze_cast_*_test.dart` (captures: `test/breeze_cast_switcher_test.dart
  --plain-name 'Breeze 3.0, cast captures' --dart-define=ONGAKU_SHOTS=true`).
## Breeze 3.0: Ensemble (écouter ensemble, mode soirée, playlists partagées)

Everything lives in `lib/ongaku/ensemble/` (strings in
`lib/ongaku/l10n/ensemble_strings.dart`). Nothing runs until a session is
started from the Ensemble page (Library > Ensemble, the player's « Ensemble »
button beside the audio output) or a join link; everything stops with it.

- **Écouter ensemble.** The host's queue is the session. The host listens on
  a TCP port (one JSON message per line, `protocol.dart`, at most 16 KB a
  line, 20 messages a second, local IPv4 peers only, 3 connections per
  address, hello within 5 s) and answers discovery on UDP 53532
  (`ensemble_discovery.dart`, read as hostile like local sync's). A guest
  joins from the nearby list (the host accepts or refuses in a glass dialog;
  refused 3 times = not asked again) or with the QR code's key (no
  approval). Each phone plays the song itself: only ids, names, https covers
  and positions travel. Clock: NTP-like pings (`clock_sync.dart`, best
  quarter of 16 samples by round trip); drift (`drift.dart`): ±4 % speed
  nudges under 700 ms, a seek above (aimed ahead by a learnt lead, at most
  every 2.5 s). A guest's local pause holds until the host changes song
  (with « Les invités pilotent », it pauses everyone). A phone file, server
  or `src:` song is shown, not played, on guests. Wi-Fi blip: the guest
  reconnects for 20 s with its ticket, finding the host again by session id
  at a new address; then it ends calmly: the guest's own queue comes back,
  paused (`ensemble_player.dart` snapshot). Guests record nothing
  (`OndeaGuestMode.borrowed`, read through `isGuest` by every recorder;
  guest mode's own switch and row stay off).
- **Mode soirée.** The host phone serves a page (`party_server.dart`,
  `party_page.dart`) at `http://<ip>:<port>/s/<128-bit token>/` (the QR
  code): plain HTTP on the local network only, `Host` header must be the
  phone's IPv4 (no DNS rebinding), wrong tokens counted and blocked, CSP
  `default-src 'none'` with a nonce, images only from i.ytimg.com,
  `no-referrer`, 1 KB bodies, rate limits (90 requests and 15 searches a
  minute per address, 2 searches at once), adds take ids from the server's
  own search results only, JSON only (no cross-site form posts). The
  « File de la soirée » (`party_queue.dart`): adds per person (1, 3, 5, no
  limit), pause adds, remove; songs go after the other party songs in the
  host's queue. « Nouveau code » renews the token and the key.
- **Playlists partagées.** A playlist marked shared (`CollabStore`, Hive
  `user` › `breezeCollabPlaylists`): guests on the same Wi-Fi add the song
  playing, live. Elsewhere: Musify's playlist link with `?collab=1`; the copy
  that comes back is merged into the shared playlist of the same name
  (`collab_merge.dart`: in order, no duplicates, 5,000 songs at most).
  Removals do not travel (said on the page).

- **Weight.** One small pure Dart dependency, `qr` (draws the QR code; no
  camera library: friends scan with their camera app). Release APK
  (github, arm64) with the whole feature: 18.30 MB (18 303 714 bytes),
  about +0.12 MB. No new Android permission. Captures:
  `test/ensemble/ensemble_screenshots_test.dart` (the page in its three
  states, and the web page in headless Chrome).
## Breeze 3.1: Ensemble (protocol 2, links that ask, trusted Wi-Fi)

- **Links ask first** (`link_confirm.dart`). `musify://ensemble/join?…` shows
  « Rejoindre l'écoute de <nom> ? » with the host's address (a phone of the
  local network); `musify://playlist/custom/…`, with or without `?collab=1`,
  shows « Ajouter la playlist « <nom> » ? » and the number of songs, read
  from the link alone. Until the answer: no connection, no YouTube lookup,
  no change. One question at a time (links that arrive meanwhile are
  dropped). A tap in the nearby list is a choice made in the app: no
  question. `breeze://` links (play, control, sleep) are the listener's own
  routines and stay as they were. Tests:
  `test/ensemble/ensemble_link_confirm_test.dart`.
- **Protocol 2** (`handshake.dart`, `protocol.dart`). The QR code's key and
  the ticket are never sent. Hello (guest: name, device id, `auth: key` or
  `ticket`, a fresh nonce) → challenge (host: session id, its nonce, its
  proof) → auth (guest: its proof) → welcome. A proof is
  HMAC-SHA256(secret, label, role, kind, session id, device id, guest nonce,
  host nonce), compared in constant time. From the same HMAC, with other
  labels: the ticket (never sent either; kept by both sides after a join
  with the key) and the key that signs every later line of the connection
  (`EnsembleSeal`: `<signature> <json>`, covering the sender, the line's
  rank and its text), so a phone in between can pass the proofs along but
  cannot add, change, replay or reorder a message. Nothing is encrypted.
  A guest coming back believes nothing from a host that has not proved the
  ticket: it may be looked for at a new address by session id (public), the
  proof decides. A phone accepted without the code holds no secret: no
  ticket, it comes back to the same address only and the host is asked
  again. A wrong proof ends the connection; an out-of-date code ends the
  join with « Ce code QR ne marche plus ».
- **The key left the web page.** The page is plain HTTP, so « Ouvrir dans
  Breeze » no longer carries the key: the QR code's address ends with
  `#k=<key>` (a browser never sends what follows `#`) and the page's script
  adds it to the link. The address shown under the code is without it.
- **Breeze 3.0 phones** speak protocol 1 and are refused with
  `EndReason.version` in both directions: a 3.1 guest and a 3.1 host say
  « Mettez Breeze à jour sur les deux téléphones pour écouter ensemble »
  (toast and the page's ending line); a 3.0 guest shows its own « Mettez
  Breeze à jour sur les deux téléphones. », a 3.0 host shows nothing. A 3.0
  phone that sends a 3.1 session's key in clear makes that key change at
  once (the QR code follows). Discovery is unchanged, so 3.0 and 3.1 phones
  still see each other in the nearby list.
- **« À utiliser sur un Wi-Fi de confiance »**: under Mode soirée on the
  hosting screen and under the devices of « Diffuser » (the cast relay is
  plain HTTP behind a random key too).
- Tests: `test/ensemble/ensemble_v2_test.dart` (join and rejoin with a tap
  on the wire, wrong key, replay, fake host, phone in the middle, removed
  guest, Breeze 3.0 both ways), `ensemble_core_test.dart` (proofs, signed
  lines), `party_server_test.dart` (the key after `#`, in headless Chrome
  when installed). Captures: `ensemble_31_screenshots_test.dart`.

## Breeze 3.0: profils et synchro entre appareils

* Profils (`lib/ongaku/profils/`): the app keeps reading its usual boxes, which always hold the
  profile in use. The others wait as snapshots: `breeze_profils` (in backups) has `registry` and
  `library:<id>` (whole boxes `user`, `ondea_reco`, `ondea_filtres`, `ondea_podcasts`,
  `ondea_resume`, `breezeDecouverte`, plus the personal keys of `settings`);
  `userNoBackup` has `breezeProfil:<id>` (downloads list, download queue, smart downloads,
  scrobbling, Local Sync document; never in a backup), `breezeProfilsLive` and the journal
  `breezeProfilsSwitch`. The split is `profils_data.dart`: theme, colours, layouts, sound and
  playback modes per profile; language, storage, quality, updates, servers, catalogues keys,
  Local Sync pairing, automatic backup folder, alarms, audio devices, routines stay with the
  device.
* Switch (`ProfilsEngine.switchTo`): the profile in use is saved whole, the switch is noted, the
  next one is put in place (idempotent), then marked in use; `BreezeProfils.start()` (main.dart,
  before anything reads the boxes) finishes one cut short. Before it: resume point written and its
  controller stopped, player stopped and queue cleared, statistics, downloads list, scrobbles,
  Local Sync and the synchro written or waited for. After it: the reload of a backup import
  (`ondeaReloadAfterRestore`), the device-side lists, the next profile's resume point. Refused
  during guest mode or while songs download.
* The first profile (`main`) is the library as it was before 3.0: no data moves on update.
* Downloads: one file per song (`FilePaths`), shared; a profile that downloads a song another one
  has takes its file; a file stays while a profile keeps it (deleting a profile frees only the
  others). The next profile's list is checked against the files at each switch.
* Backups: a `.breeze` (manual or automatic) holds the whole family (`breeze_profils` is a backup
  box); importing it brings every profile back. A backup made before 3.0 goes into the profile in
  use. The device-side keys follow the profile in use after an import (`ProfilsEngine.recover`).
* Synchro (`lib/ongaku/synchro/`): a folder picked with the system picker (the 2.5 automatic
  backup's SAF channel, `BackupFolderChannel.kt`, no new native code); each device writes
  `breeze-sync-<profile name folded>-<12 hex of its Local Sync id>.json` (written as `.part`,
  then renamed) and reads the others' of the same profile name, merged with Local Sync's rules
  (`LibraryMergeService.mergeLibrary`: records per item, tombstones, counters rather than clocks).
  At start (+20 s), when the app leaves the screen or comes back, after a switch; at most every
  5 min; « Synchroniser maintenant ». Files over 16 MB, damaged, of a newer version, or whose name
  and inside disagree are left aside; JSON is read and written off the UI thread.
* Tests: `test/breeze_profils_*_test.dart`, `test/breeze_synchro_test.dart`; captures with
  `test/breeze_profils_captures_test.dart --dart-define=ONGAKU_SHOTS=true`.

## Breeze 3.0.2: À propos

* Orikami: « T'as mis à propos dans à propos ? Mets tout en une seule page ». Paramètres ›
  « À propos et aide » is one page (`/settings/section/about`, same large title as the other
  categories, right pane from 660 dp); no « À propos » row opening another page. Top to bottom:
  `OngakuAboutHeader` (banner at most 560 dp wide, chip `v3.0.2`, « Une app de musique légère,
  sans pub ni compte. », through the browser's `header:`), then the rows in groups
  (`ReglagesStrings`): « Mises à jour » (« Quoi de neuf » opens `showBreezeWhatsNew` for
  `ongakuVersion`; « Vérifier les mises à jour » and « Vérifier au démarrage » where they exist:
  Android outside F-Droid), « Aide » (« Code source », « Toutes les versions », « Signaler un
  problème » open GitHub with `OngakuAboutLinkRow`, links in `brand.dart`; « Exporter les
  journaux », « Licences »), then through `footer:` `OngakuAboutCredits` (« Crédits »: Orikami's
  card, « Breeze est un fork de Musify 10.7.2… », Musify's banner and author) and, online only,
  « Soutenir le projet » (same small caption as the groups, `OngakuSettingsCaption`).
* `/settings/about` redirects to the page. The search: every row is found by its words, and the
  search-only row « Breeze · Version 3.0.2 » (`OndeaSettingsItem.searchOnly`, id `aboutPage`) comes
  for « À propos », « GitHub », « version », « licences », « journaux », « Orikami », « Musify »…
  and opens the page (`OndeaSettingsBrowser.openSection`: its own page, or the right pane with
  the search cleared). On a TV the banner and credits frame the rows the same way.
* No « bientôt » anywhere: a null `ongakuRepoUrl` / `ongakuSponsorUrl` hides its row or card. The
  old credit line (« Breeze par ORIKAMI… ») and « Anciennement Ongaku » are gone.
* Fix found on the way: the outline of the chosen category card is drawn over it
  (`foregroundDecoration`), so it takes no room (it overflowed by 0.4 dp at 130 % text in two
  panes once « À propos et aide » was chosen).
* Tests: « « À propos et aide », one page » group of `test/breeze_credits_test.dart` (344 dp at
  100 and 130 %, order, offline, English, links, notes, old link, search, two panes),
  `breeze_settings_duplicates_test`, `ondea_navigation_test` (the redirect), `ondea_layout_test`
  (visits `/settings/section/about`); captures `about`, `about-middle`, `about-bottom`,
  `about-two-panes(-bottom)` in the « theme mode picker (real app widget) » test of
  `test/ongaku_screenshots_test.dart`.

## Breeze 3.0.3: sécurité

Audit of the 3.0 surface (local network servers, exported Android components, files from
outside, updater, secrets, logs). No hook in an upstream file. What changed:

* **Artwork provider** (`CarArtProvider`, exported for Android Auto): files outside the app's
  storage and downloads were served to any caller whose package *name* was on the list; a name
  that is free on the phone can be taken by any app. A known client must now be the real one:
  part of the system image, or signed with its maker's published release key (`CarArtTrust.kt`,
  keys of Android's `allowed_media_browser_callers.xml`; `scripts/test_car_art_trust.sh`).
  Covers inside the app's own storage are still served to everyone, as before.
* **Cast** (`lib/ongaku/cast/`): a renderer's description and SOAP answers are asked for without
  following redirects, a SOAP answer is read up to 64 KB and no further, the device list stops
  at `CastDiscovery.maxDevices` (48). Tests: `test/breeze_cast_hardening_test.dart`.
* **Écouter ensemble** (`EnsembleHost`): join requests refused are also counted per address
  (six), so a phone that changes its id cannot make the host's phone ask for ever.
* **Exporter les journaux** (`OngakuScrubber`): the user's music servers (host, name →
  `<serveur>`) and account names (servers, Last.fm, ListenBrainz, profiles → `<compte>`, whole
  words only) are removed too.
* **Files from outside**: a playlist file to import is refused above `playlistFileMaxBytes`
  (32 MB) and a `.lrc` next to a song above `ondeaLrcFileMaxBytes` (1 MB), both measured before
  they are read. Tests: `test/breeze_hostile_files_test.dart`.

## Breeze 3.1: Android Auto

No hook in an upstream Musify file (one in the audio_service fork, see the table).

* **Small covers in the car's lists**: rows (browse, search results, queue) carry a cover of
  about 300 px (`breezeCarRowArtPixels`, `carArtUri(..., thumb:)` in
  `lib/ongaku/android/car_art.dart`): YouTube's 320 px frame (`mqdefault`, made for every video),
  album art resized by its server (`=w300-h300`, `300x300bb`), else `?s=300` and the artwork
  provider makes a small copy itself (`CarArtProvider.small`, `CarArtSize.kt`: decoded with
  `inSampleSize`, JPEG or PNG when transparent, `cache/ongaku_car_thumbs`, 600 files at most,
  the original served when no copy can be made). The song playing keeps its full-size downloaded
  file (`breezeNowPlayingCarArt`, unchanged). Tests: `test/breeze_car_cover_test.dart`,
  `test/ongaku_auto_browser_test.dart`, `scripts/test_car_art_trust.sh` (JVM).
* **Timing in the journal** (`lib/ongaku/services/auto_timing.dart`): lists, search, row taps
  and voice requests of the car as `Car timing: <request> <kind> rows=N ms=M [slow]`, the kind
  of list only (`autoRequestKind`), one line per kind every 10 s (the others folded into the
  next one), slow ones (800 ms or more) at once, six a minute at most. The provider notes slow
  covers in logcat only (`BreezeCarArt`, kind and time). Tests:
  `test/breeze_auto_timing_test.dart`.
* **One caller-trust rule**: the media browser (`OndeaCallerCheck.java`) and the artwork
  provider (`CarArtTrust.kt`) keep the same table of known clients and release keys; the
  browser also trusts system apps and Google-signed apps, the provider only the known clients
  (part of the system or signed with their key). Every caller the provider serves is trusted by
  the browser.
* **Library merged once per change** (`_computeAllSongs`): kept while the four lists it comes
  from are the same objects, forgotten on a library change or a profile switch.
## Breeze 3.1: android

Hooks: the ten `(3.1 …)` rows of the table. No new permission, no new dependency.

**Two APKs.** `Breeze.apk` (arm64-v8a) and `Breeze-armeabi-v7a.apk`, same version code, built one
after the other (see « Publication »). `check.json` stays readable by every published version:

| App | How it chooses | Fields read | Downloads |
| --- | --- | --- | --- |
| 2.3.0 to 3.0.2 (arm64 builds) | `uname -m` | `arm64url ?? url` on aarch64, `url` otherwise; `sha256`, `size` | `Breeze.apk` (arm64) |
| 3.0.3 (arm64 build) | `Abi.current()` | the same fields | `Breeze.apk` (arm64) |
| 3.1+ on arm64 | `Abi.current()` | `apks["arm64-v8a"]`, else the fields above | `Breeze.apk` |
| 3.1+ on 32-bit ARM | `Abi.current()` | `apks["armeabi-v7a"]` only | `Breeze-armeabi-v7a.apk`, or nothing |

Proof: `test/breeze_check_json_compat_test.dart` runs `scripts/make_check_json.sh` and reads its
output with the parsers of the published versions, frozen in `test/legacy_updaters/` (compared with
the git history's blobs when git is there); `test/breeze_update_abi_test.dart` for 3.1's own choice.
The pop-up shows the size of the file this phone downloads. Musify's own update dialog (only
reachable when « Vérifier au démarrage » was never set) goes through the same choice
(`ondeaUpdateApk`). `scripts/apk_size.sh [apk] [abi]` reads the ABI from the APK and has one
budget per ABI.

**Playback asked from outside the app** (`PlaybackStart.kt`, `PlaybackStartLogic.kt` in
`packages/ongaku_android`; `BreezeEarlyStart.java` in the audio_service fork). Two platform rules
(developer.android.com, read on 2026-12-19: « Restrictions on starting a foreground service from
the background », « Behavior changes: Apps targeting Android 15 », « Manage audio focus »):
Android 12+ refuses a foreground service to an app in the background unless a listed exemption
holds (the app is visible, the user acts on a widget or a notification, battery use is « Non
restreinte »...; a Bluetooth connection broadcast and a Quick Settings tile are NOT listed), and
Android 15+ refuses audio focus to an app that is neither the top app nor running a foreground
service (the player then stays paused, silently). So the media playback service goes to the
foreground BEFORE the player is told to play:

| Entry point | Before playing | Android refuses |
| --- | --- | --- |
| widget button (`MediaCommandReceiver`) | service to the foreground at the tap (listed exemption) | notification « Touchez pour lancer la lecture » |
| Quick Settings tile | the same (not listed: may be refused) | the app is opened and plays |
| `breeze://control/play` (`BreezeLinkActivity`) | the same (an activity: listed) | the app is opened and plays |
| Bluetooth connection, « Même app fermée » (`CasqueConnectReceiver`) | the same, tried when the broadcast arrives (not listed: allowed with « Batterie non restreinte », and on phones that allow it for a few seconds) | the notification, once the Dart side knows the device has something to play (`CasqueChannel.prepareToPlay`) |

Nothing is asked of Android when Breeze is on screen, when the service is already in the
foreground, or before Android 12 (`PlaybackStartLogic.plan`, tested by
`scripts/test_playback_start_logic.sh`: entry point x API level x app state). The early foreground
shows a plain deferred notification (« Préparation de la lecture… », usually never seen) and is
given back when nothing plays: at once when the device's rule starts nothing
(`releasePlayStart`), after 30 s otherwise. `enterPlayingState` no longer crashes when Android
refuses the foreground at the moment a song starts: the player is paused and the notification
shown. Tapping the notification opens Breeze, which plays the connected device's rule (launch
action `connect`, `BreezeCasque.playForConnected`) or resumes (`play`). Paramètres > Son >
Appareils audio shows « Batterie non restreinte » (« Autoriser » opens Breeze's page in Android's
settings, as the alarm's rows do) while « Même app fermée » is on, on Android 12+, until the user
has chosen it (`PlaybackStartLogic.batteryHint`). Dart tests: `test/breeze_casque_logic_test.dart`,
`test/breeze_casque_pages_test.dart`. The service is exported (media browsers): the two actions
carry no data, and the notification's line is the app's own string.

**Per-app language** (`lib/ongaku/android/app_language.dart`, `AppLanguage.kt`; Android 13+).
Breeze appears in Paramètres Android > Langues > Langues des applis with exactly its 21 languages.
One choice, two places: a language picked in Breeze is pushed to Android
(`LocaleManager.setApplicationLocales`, no AppCompat); a language picked in Android is adopted by
Breeze at once (and when the app comes back); « Langue du système » chosen in Android after a
language makes Breeze follow the phone again. A language chosen in Breeze before 3.1 is pushed once
(the app wins). The last value seen from Android is kept in `userNoBackup`
(`breezeAppLanguageSeen`) so that the two cases « never chosen » and « reset » are told apart.

**Release checks**: `scripts/release_checks.sh` (see « Publication »); its advisory part is tested
with saved answers (`test/breeze_release_checks_test.dart`, `test/release_checks/`).
## Breeze 3.1: accueil

* **Synchro** (`lib/ongaku/synchro/synchro_hub.dart`, `/settings/sync`): one row of Paramètres
  (Stockage) for Musify's Wi-Fi sync and Breeze's cloud folder sync. The page says when to use
  each and how each stands (on or off, last sync). `/settings/local-sync` and `/settings/synchro`
  still open their pages; the settings search finds the row by either way's words. Tests and
  captures: `test/breeze_sync_hub_test.dart`.
* **Nouveautés de vos artistes** (`lib/ongaku/home/artist_news.dart`): Home's one shelf for the
  followed artists' releases (« Sorties ») and those of the artists heard most (Home's feed), one
  card per release, newest first. A saved 3.0 layout moves to it (`HomeLayout.read`: place of the
  first shown of the two, hidden only if both were). Sorties notifications are unchanged. Tests:
  `test/breeze_artist_news_test.dart`, `test/ondea_home_layout_test.dart`.
* **Empty states**: seven private empty widgets use `OndeaEmptyMessage`
  (`test/breeze_empty_states_test.dart`); unknown routes show `OndeaNotFoundPage`.
* **Apostrophes**: French texts use the straight `'` only; rule in
  `test/breeze_strings_coherence_test.dart` (l10n maps, other French maps, `app_fr.arb`,
  `values-fr`, Kotlin).
* **Inter**: one subset variable font (`assets/fonts/inter/Inter-Variable.ttf`, weights 400 to
  800, `scripts/subset_inter.sh`) instead of five static files; `test/breeze_inter_weights_test.dart`.
* **Old settings routes** (`breezeOldSettingsPaths` in `lib/ongaku/ongaku_routes.dart`):
  `/settings/equalizer` goes to Breeze's equalizer, the Spotify, Deezer and SoundCloud import
  links go to the import page. Their pages, unreachable, are removed; the file and Apple Music
  one (`import-apple-music-playlist`) too since Breeze 3.2.

## Breeze 3.2

* **Songs from SoundCloud** (`lib/ongaku/catalogues/soundcloud_source.dart`): an imported SoundCloud
  playlist keeps each track's SoundCloud song (`ImportedTrack.fallback`); `matchTracks` uses it when
  YouTube has no match. Only what SoundCloud plays in full to anyone (no extract, no encrypted
  stream). Addresses are kept 20 minutes; hook: `invalidateSongStreamCache` calls
  `ondeaSourceForget` for `src:` ids. `lib/widgets/song_bar.dart`: `soundCloudArtistLine`.
* **Galaxie** (`lib/ongaku/galaxie/`, `/library/galaxy`, Library > Galaxie, hidden on a TV):
  `galaxy_model.dart` (pure: a star per main artist, groups by Louvain's method from playlists and
  duets, a loop-free figure per group, 3D layout), `galaxy_camera.dart` (pure: turn, zoom, fly,
  project, hit test), `galaxy_scene.dart` (what moves, and the painter: one glow picture drawn with
  `drawAtlas`), `galaxy_page.dart`. It wears the app's colours (`GalaxyLook`): the page's
  background, tones close to the accent for the constellations, the large title, the round buttons.
  It turns by itself for 40 s after the last touch, then draws nothing more; « remove animations »
  keeps it still. Test and captures: `test/breeze_galaxie_test.dart`.

## Breeze 3.3: one Accueil for the TV and the car

Android Auto draws the car's screen itself from a list of rows, the TV shows
Breeze's own pages: they cannot be one page. What they show is decided once.

* `lib/ongaku/home/big_screen_home.dart`: `bigScreenHome(layout, resumeFirst:,
  offline:)` gives the rows, top to bottom: Mixes pour vous and Reprendre
  (the other way round in a car with a queue), then the order of
  « Personnaliser l'accueil » without its hidden sections; Votre année and
  Replay are pages of the phone. Offline, the rows that need the network are
  left out. `bigScreenTitle`, `bigScreenResume`, `bigScreenPlaylists` (« Vos
  playlists », those Reprendre does not show), `bigScreenReleases` and
  `bigScreenFeed` give the titles and the content. Used by `tv_home.dart` and
  `ongaku_auto_browser.dart`: a row added to one goes there, for both.
* « Personnaliser l'accueil » on a TV (`tv_home_layout.dart`, the same route
  and the same `OndeaHomeLayout` as the phone): OK on a name shows or hides
  the row, OK on its arrows moves it one place, the remote stays on the arrow.
* Radios (`tv_radio.dart`): an entry of the TV's rail (`breezeTvTabs`, branch
  `OndeaBranch.radios`, hidden offline), and what `OndeaRadioPage` is on a TV
  wherever it is opened (`breezeTvPageFor`). Favourites, recent stations,
  genres, the country's, « Choisir un pays », the world's; without the
  directory, the built-in stations and « Réessayer ».
* Moods and genres: colours and icons are in `explore_tiles.dart` only
  (`OndeaGenre.icon` since 3.3); the TV draws them (`tv_tiles.dart`), the
  car's tiles are made from there (`scripts/make_auto_art.py`).
* Tests: `test/breeze_big_screen_home_test.dart`, `test/breeze_tv_test.dart`
  (« Personnaliser l'accueil », Radios), `test/ongaku_auto_browser_test.dart`.

## Breeze 3.3: a fast TV, and few requests to YouTube

Measured on a real TV (Android 11, 32-bit, 960 x 540 dp): the screen froze
28 s at every opening, then no song played.

* **Format**: `main()` waits for `BreezeTv.detect()` (2 s at most) before
  `runApp`. The first picture was the phone layout, which locks portrait
  under 600 dp: the screen turned twice before the TV layout came.
* **Related songs**: `BreezeRelated.of(id)` (`lib/ongaku/reco/related_songs.dart`)
  is the one door (Accueil's mixes and discoveries, the endless queue,
  « Créer un mix »). It asks `next` (about 50 KB, `VideoClient.getRelated`)
  and reads it in another isolate; the watch page (1 MB) is only the
  fallback. Two at a time on a slow device, five elsewhere, 10 s each, kept
  30 min; `first: true` for a song somebody waits for. Do not call
  `getRelatedVideos` from the app: a test forbids it.
* **Watch pages**: `WatchSession` (youtube_explode) keeps what the player API
  needs from one page (visitor id, cookies, timestamp) for 2 h, so songs do
  not ask for a page each. A kept session that YouTube no longer takes, or a
  403 on the stream, gets a new page.
* **Limits** (`RequestLimitExceededException`, HTTP 429, or a watch page that
  asks to prove « not a bot »): never asked again at once (`retry.dart`; it
  was up to 18 requests for one song). A refused
  watch page (`WatchPageRefusedException`) leaves pages alone for 10 min and
  the player API is asked without one, with each client.
  `BreezeYoutubeCalm` stops Accueil's requests and the songs ahead for 5 min,
  until a song is served. The recovery (`LoadFailureKind.refused`) tries the
  same song once more after 15 s, then stops and says that YouTube limits
  the requests: it said « Connexion lente » and went through the queue.
* **Sound on a TV** (Orikami, 2026-12-26): no calibrated sound nor acoustic
  test (the only microphone is the remote's, and it gave full-scale noise in
  a silent room): `calibratedSound` is in `breezeTvHiddenSettings`, and
  `playerGains` leaves the profile out. « Couche sonore » is a setting of
  its own there (`lib/ongaku/sound/sound_layer_row.dart`, Son > Timbre): it
  plays alone, whatever « Son calibré » says. Auto asks for the microphone
  permission (Android's visualizer needs it); refused, the layer stays.
* **The player opens by itself on a TV** (Orikami, 2026-12-26):
  `breezePlaybackChosen()` (`tv_player.dart`), called by the audio handler
  when a new queue or a station starts, so every page gets it. Not for the
  next song of a queue, an addition to the queue, nor in the background.
* **Opening screen of a TV**: Breeze on a dark background from the first
  moment (it was the phone's plain day colour: a white screen), in the
  colours of the theme (Orikami, 2026-12-26: « accorder le logo Breeze au
  démarrage avec le thème »). Android draws it before the app runs, with the
  theme the manifest gives to the entry opened; an activity-alias has its
  target's. So the TV's launcher entries are small activities
  (`BreezeTvOpening.kt`, `values/breeze_tv_launch.xml`): each shows the app
  and ends before drawing anything, and Android keeps its opening screen
  until the app's first picture. Opened otherwise (a link from Cirrus), the
  app shows the same logo in white: `values-television/styles.xml`. Phones
  keep the plain colour of the day or the night.
* **The TV's card follows the theme** (Orikami, 2026-12-26), like a phone's
  icon: entries `dev.orikami.breeze.tv.<theme>` (LEANBACK_LAUNCHER only, one
  enabled) with their own banner, `breeze_tv_banner[_<theme>].webp`.
  `setLauncherIcon` switches the family of the device (phone icons or TV
  cards), only when the app is hidden and only if the theme changed. About
  1 s later (10 s before Android 11) Android closes the task that was started
  from the alias now disabled, and tells the audio service that the task is
  gone. So: `ondeaTaskClosedByIcon` keeps the music on in `onTaskRemoved`
  (phones too: it would have stopped), and `keepLauncherIcon` puts the alias
  back if the app returns to the front before that.
* **Cirrus** (Orikami, 2026-12-26: « faire un lien atoll, breeze et cirrus »,
  « la partie clip de breeze viendrait de cirrus »), a TV only:
  `lib/ongaku/tv/tv_cirrus.dart`.
  - « Clip » in the player, with Cirrus installed (`BreezeTvCapabilities
    .clips`, `TvChannel.kt`). The video is looked for on the press only,
    never while YouTube limits the requests, and also with a cut that cannot
    follow the song's clock (`resolve(anyCut: true)`, `ClipMatch.inStep`):
    Cirrus plays its own sound. The link goes to `dev.orikami.cirrus` alone
    (`watch?v=ID&t=Ns`, extra `finish_on_ended`). Breeze pauses itself, and
    plays again when it is back within 20 min, on the same song. The
    launcher entry does not change behind a clip (`ondeaBehindClip`): Android
    would close the task that Back leads to.
  - « Écouter dans Breeze » in Cirrus sends a YouTube link:
    `breezeTvPlayLink` plays it as a queue of one, which opens the player.
    `takeOpeningLink` (receive_sharing_intent) gives the link that started
    the app once, not when Android makes the activity again.
* **À propos et aide on a TV**: the launcher's card of the theme
  (`assets/icons/tv/<theme>.webp`). The cards and the opening logo come from
  `scripts/make_tv_banner.py`.
