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
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/constants/app_constants.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/ongaku/brand.dart';
import 'package:musify/ongaku/l10n/marque_strings.dart';
import 'package:musify/ongaku/l10n/ongaku_strings.dart';
import 'package:musify/ongaku/marque/settings_search.dart';
import 'package:musify/ongaku/screens/ongaku_logs_page.dart';
import 'package:musify/ongaku/services/ongaku_updates.dart';
import 'package:musify/ongaku/theme/ongaku_palettes.dart';
import 'package:musify/ongaku/widgets/ongaku_credits.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/ongaku/widgets/ongaku_palette_picker.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/screens/search_page.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/data_manager.dart';
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/services/local_sync_service.dart';
import 'package:musify/services/playlist_download_service.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/theme/app_colors.dart';
import 'package:musify/theme/app_themes.dart';
import 'package:musify/utilities/flutter_bottom_sheet.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/utilities/language_utils.dart';
import 'package:musify/utilities/platform_utils.dart';
import 'package:musify/utilities/url_launcher.dart';
import 'package:musify/widgets/bottom_sheet_bar.dart';
import 'package:musify/widgets/confirmation_dialog.dart';
import 'package:musify/widgets/custom_bar.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';
import 'package:musify/widgets/section_header.dart';
import 'package:simple_icons/simple_icons.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

// Ondéa: six sections in this order (Lecture, Son, Stockage, Apparence,
// Sources, À propos et aide) under "Rechercher dans les réglages", which
// filters the rows (lib/ongaku/marque/settings_search.dart). Each section
// has a commented place, "Ondéa: entrée <zone>", for the pages of the other
// zones: add an OndeaSettingsItem there with the words it is found by.
class _SettingsPageState extends State<SettingsPage> {
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final content = ValueListenableBuilder<bool>(
      valueListenable: offlineMode,
      builder: (context, isOffline, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          OndeaSettingsSearchField(
            controller: _searchController,
            onChanged: (value) => setState(() => _query = value),
          ),
          const SizedBox(height: 22),
          OndeaSettingsSections(
            sections: _buildSections(context),
            query: _query,
          ),
          if (!isOffline && _sponsorMatches(context))
            _buildSponsorSection(context),
          const SizedBox(height: 20),
          const MiniPlayerBottomSpace(),
        ],
      ),
    );

    return Scaffold(
      body: Column(
        children: [
          // Ondéa: Settings is pushed from a button on Home (no longer a
          // tab): a back chevron whenever there is a page below it.
          OngakuLargeTitle(
            title: context.l10n!.settings,
            showBack: ModalRoute.of(context)?.canPop ?? false,
          ),
          Expanded(
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.symmetric(
                horizontal: ongakuPageMargin(context),
                vertical: 20,
              ),
              child: isDesktopPlatform
                  ? Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 880),
                        child: content,
                      ),
                    )
                  : content,
            ),
          ),
        ],
      ),
    );
  }

  List<OndeaSettingsSection> _buildSections(BuildContext context) {
    final l10n = context.l10n!;
    final strings = OngakuStrings.of(context);
    final marque = MarqueStrings.of(context);
    final online = !offlineMode.value;

    return [
      OndeaSettingsSection(
        title: marque.catPlayback,
        tint: const Color(0xFFFF2D55),
        items: [
          // Ondéa: entrée lecture automatique (zone lecteur), for example
          //   OndeaSettingsItem(id: 'autoplay', terms: [...],
          //       builder: autoplaySettingsEntry),
          if (online)
            OndeaSettingsItem(
              id: 'autoPlayNext',
              terms: [
                l10n.automaticSongPicker,
                l10n.automaticSongPickerDescription,
                'autoplay',
                'lecture automatique',
              ],
              builder: (context) => ValueListenableBuilder<bool>(
                valueListenable: playNextSongAutomatically,
                builder: (_, value, __) {
                  return CustomBar(
                    l10n.automaticSongPicker,
                    FluentIcons.music_note_2_play_20_regular,
                    description: l10n.automaticSongPickerDescription,
                    trailing: Switch(
                      value: value,
                      onChanged: (value) {
                        _toggleAutoPlayNext(context, value);
                        showToast(context, l10n.settingChangedMsg);
                      },
                    ),
                  );
                },
              ),
            ),
          if (online)
            OndeaSettingsItem(
              id: 'sponsorBlock',
              terms: [
                'SponsorBlock',
                l10n.sponsorBlockDescription,
                'sponsor',
                'pub',
              ],
              builder: (context) => ValueListenableBuilder<bool>(
                valueListenable: sponsorBlockSupport,
                builder: (_, value, __) {
                  return CustomBar(
                    'SponsorBlock',
                    FluentIcons.cut_24_regular,
                    description: l10n.sponsorBlockDescription,
                    trailing: Switch(
                      value: value,
                      onChanged: (value) => _toggleSponsorBlock(context, value),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
      OndeaSettingsSection(
        title: marque.catSound,
        tint: const Color(0xFF5856D6),
        items: [
          OndeaSettingsItem(
            id: 'audioQuality',
            terms: [l10n.audioQuality, 'qualité', 'quality', 'débit'],
            builder: (context) => CustomBar(
              l10n.audioQuality,
              FluentIcons.music_note_1_24_regular,
              onTap: () => _showAudioQualityPicker(context),
            ),
          ),
          // Ongaku: no audio quality badge row.
          // Ongaku: Musify's equalizer is replaced by Son calibré.
          // Ongaku: calibrated sound (profiles per output, layers, mode doux).
          if (isAndroidPlatform)
            OndeaSettingsItem(
              id: 'calibratedSound',
              terms: [
                strings.soundTitle,
                strings.soundRowDesc,
                'mode doux',
                'fondu',
                'crossfade',
                'casque',
                'headphones',
              ],
              builder: (context) => CustomBar(
                strings.soundTitle,
                FluentIcons.headphones_sound_wave_24_regular,
                description: strings.soundRowDesc,
                onTap: () => context.push('/settings/sound'),
              ),
            ),
          // Ondéa: entrée égaliseur (zone lecteur)
          // Ondéa: entrée normalisation (zone lecteur)
          // Ondéa: entrée saut des silences (zone lecteur)
        ],
      ),
      OndeaSettingsSection(
        title: marque.catStorage,
        tint: const Color(0xFFFF9500),
        items: [
          // Ondéa: entrée stockage (zone stockage: the Stockage page)
          if (online)
            OndeaSettingsItem(
              id: 'clearCache',
              terms: [l10n.clearCache, 'cache', 'espace', 'space'],
              builder: (context) => CustomBar(
                l10n.clearCache,
                FluentIcons.broom_24_regular,
                onTap: () async {
                  final cleared = await clearCache();
                  if (!context.mounted) return;
                  showToast(
                    context,
                    cleared ? '${l10n.cacheMsg}!' : l10n.error,
                  );
                },
              ),
            ),
          if (online)
            OndeaSettingsItem(
              id: 'deleteDownloads',
              terms: [l10n.deleteDownloads, 'téléchargements', 'downloads'],
              builder: (context) => CustomBar(
                l10n.deleteDownloads,
                FluentIcons.delete_24_regular,
                onTap: () => _showConfirmationDialog(
                  context: context,
                  confirmationMessage: l10n.deleteDownloadsQuestion,
                  submitMessage: l10n.delete,
                  isDangerous: true,
                  onSubmit: () async {
                    try {
                      await offlinePlaylistService.deleteAllDownloads();
                      if (context.mounted) {
                        showToast(context, l10n.downloadsDeleted);
                      }
                    } catch (e) {
                      if (context.mounted) {
                        showToast(context, l10n.error);
                      }
                    }
                  },
                ),
              ),
            ),
          // Ongaku: the listening statistics switch, "clear play history"
          // and "clear statistics" live on the Statistiques d'écoute page,
          // "clear search history" on the Search tab.
          if (online)
            OndeaSettingsItem(
              id: 'backup',
              terms: [l10n.backupUserData, 'sauvegarde', 'backup', 'export'],
              builder: (context) => CustomBar(
                l10n.backupUserData,
                FluentIcons.cloud_sync_24_regular,
                onTap: () => _backupUserData(context),
              ),
            ),
          if (online)
            OndeaSettingsItem(
              id: 'restore',
              terms: [l10n.restoreUserData, 'restaurer', 'restore', 'import'],
              builder: (context) => CustomBar(
                l10n.restoreUserData,
                FluentIcons.cloud_add_24_regular,
                onTap: () => _restoreUserData(context),
              ),
            ),
          // Ondéa: Musify's local sync (10.7), opening its page.
          if (LocalSyncService.instance.isSupportedPlatform)
            OndeaSettingsItem(
              id: 'localSync',
              terms: [
                l10n.syncTitle,
                l10n.syncOverNetwork,
                l10n.syncOffDescription,
                'sync',
                'wi-fi',
              ],
              builder: (context) => ValueListenableBuilder<bool>(
                valueListenable: localSyncEnabled,
                builder: (context, enabled, _) => CustomBar(
                  l10n.syncOverNetwork,
                  FluentIcons.phone_desktop_24_regular,
                  description: enabled ? l10n.syncVisible : l10n.syncIsOff,
                  onTap: () => context.push('/settings/local-sync'),
                ),
              ),
            ),
        ],
      ),
      OndeaSettingsSection(
        title: marque.catAppearance,
        tint: const Color(0xFFAF52DE),
        items: [
          // Ongaku: the Thème row (shared with Kamishibai) replaces Couleur.
          OndeaSettingsItem(
            id: 'palette',
            terms: [
              strings.paletteTitle,
              strings.paletteHint,
              for (final palette in OngakuPalette.values) palette.label,
              'couleur',
              'colour',
              'color',
              'icône',
              'icon',
            ],
            builder: (context) => const OngakuPalettePicker(),
          ),
          OndeaSettingsItem(
            id: 'themeMode',
            terms: [
              l10n.themeMode,
              l10n.themeModeLight,
              l10n.themeModeDark,
              'sombre',
              'dark',
            ],
            builder: (context) => CustomBar(
              l10n.themeMode,
              FluentIcons.weather_sunny_28_regular,
              onTap: () => _showThemeModePicker(context),
            ),
          ),
          if (themeMode == ThemeMode.dark)
            OndeaSettingsItem(
              id: 'pureBlack',
              terms: [
                l10n.pureBlackTheme,
                l10n.pureBlackThemeDescription,
                'oled',
              ],
              builder: (context) => CustomBar(
                l10n.pureBlackTheme,
                FluentIcons.color_background_24_regular,
                description: l10n.pureBlackThemeDescription,
                trailing: Switch(
                  value: usePureBlackColor.value,
                  onChanged: (value) => _togglePureBlack(context, value),
                ),
              ),
            ),
          // Ongaku: no dynamic colour switch, the themes set the colours.
          OndeaSettingsItem(
            id: 'language',
            terms: [l10n.language, 'langue', 'language'],
            builder: (context) => CustomBar(
              l10n.language,
              FluentIcons.translate_24_regular,
              onTap: () => _showLanguagePicker(context),
            ),
          ),
        ],
      ),
      OndeaSettingsSection(
        title: marque.catSources,
        tint: const Color(0xFF007AFF),
        items: [
          // Ondéa: entrée sources (zone sources)
          // Ondéa: entrée radios (zone sources)
          OndeaSettingsItem(
            id: 'offlineMode',
            terms: [
              l10n.offlineMode,
              l10n.offlineModeDescription,
              'hors ligne',
              'offline',
            ],
            builder: (context) => ValueListenableBuilder<bool>(
              valueListenable: offlineMode,
              builder: (_, value, __) {
                return CustomBar(
                  l10n.offlineMode,
                  FluentIcons.cloud_off_24_regular,
                  description: l10n.offlineModeDescription,
                  trailing: Switch(
                    value: value,
                    onChanged: (value) => _toggleOfflineMode(context, value),
                  ),
                );
              },
            ),
          ),
          // Ongaku: link import with name and cover (CSV still offered),
          // then Deezer, Apple Music and SoundCloud imports, each with its
          // service's logo.
          if (online)
            OndeaSettingsItem(
              id: 'importSpotify',
              terms: [l10n.importSpotifyPlaylist, 'Spotify', 'import'],
              builder: (context) => CustomBar(
                l10n.importSpotifyPlaylist,
                SimpleIcons.spotify,
                iconColor: const Color(0xFF1DB954),
                onTap: () => context.push('/settings/import-spotify'),
              ),
            ),
          if (online)
            OndeaSettingsItem(
              id: 'importDeezer',
              terms: [strings.importDeezer, 'Deezer', 'import'],
              builder: (context) => CustomBar(
                strings.importDeezer,
                SimpleIcons.deezer,
                iconColor: SimpleIconColors.deezer,
                onTap: () => context.push('/settings/import-deezer-playlist'),
              ),
            ),
          if (online)
            OndeaSettingsItem(
              id: 'importApple',
              terms: [strings.importApple, 'Apple Music', 'import'],
              builder: (context) => CustomBar(
                strings.importApple,
                SimpleIcons.applemusic,
                iconColor: SimpleIconColors.applemusic,
                onTap: () =>
                    context.push('/settings/import-apple-music-playlist'),
              ),
            ),
          if (online)
            OndeaSettingsItem(
              id: 'importSoundCloud',
              terms: [strings.importSoundCloud, 'SoundCloud', 'import'],
              builder: (context) => CustomBar(
                strings.importSoundCloud,
                SimpleIcons.soundcloud,
                iconColor: SimpleIconColors.soundcloud,
                onTap: () =>
                    context.push('/settings/import-soundcloud-playlist'),
              ),
            ),
          OndeaSettingsItem(
            id: 'useProxy',
            terms: [l10n.useProxy, l10n.useProxyDescription, 'proxy'],
            builder: (context) => ValueListenableBuilder<bool>(
              valueListenable: useProxy,
              builder: (_, value, __) {
                return CustomBar(
                  l10n.useProxy,
                  FluentIcons.shield_24_regular,
                  description: l10n.useProxyDescription,
                  trailing: Switch(
                    value: value,
                    onChanged: (value) {
                      useProxy.value = value;
                      addOrUpdateData<bool>('settings', 'useProxy', value);
                      showToast(context, l10n.settingChangedMsg);
                    },
                  ),
                );
              },
            ),
          ),
          if (online)
            OndeaSettingsItem(
              id: 'externalRecommendations',
              terms: [
                l10n.externalRecommendations,
                l10n.externalRecommendationsDescription,
                'recommandations',
                'recommendations',
              ],
              builder: (context) => ValueListenableBuilder<bool>(
                valueListenable: externalRecommendations,
                builder: (_, value, __) {
                  return CustomBar(
                    l10n.externalRecommendations,
                    FluentIcons.channel_share_24_regular,
                    description: l10n.externalRecommendationsDescription,
                    trailing: Switch(
                      value: value,
                      onChanged: (value) =>
                          _toggleExternalRecommendations(context, value),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
      OndeaSettingsSection(
        title: marque.catAboutHelp,
        tint: const Color(0xFF8E8E93),
        items: [
          if (online && !isFdroidBuild && isMobilePlatform)
            // Ongaku: says whether there is an update or not.
            OndeaSettingsItem(
              id: 'checkUpdate',
              terms: [strings.checkUpdate, 'mise à jour', 'update', 'version'],
              builder: (context) => CustomBar(
                strings.checkUpdate,
                FluentIcons.arrow_sync_24_regular,
                onTap: () => ongakuCheckUpdatesNow(context),
              ),
            ),
          if (!isFdroidBuild && isMobilePlatform)
            OndeaSettingsItem(
              id: 'automaticUpdateChecks',
              terms: [
                l10n.automaticUpdateChecks,
                l10n.automaticUpdateChecksDescription,
                'mise à jour',
                'update',
              ],
              builder: (context) => ValueListenableBuilder<bool?>(
                valueListenable: shouldWeCheckUpdates,
                builder: (_, value, __) {
                  return CustomBar(
                    l10n.automaticUpdateChecks,
                    FluentIcons.arrow_clockwise_24_regular,
                    description: l10n.automaticUpdateChecksDescription,
                    trailing: Switch(
                      value: value ?? false,
                      onChanged: (value) =>
                          _toggleAutomaticUpdateChecks(context, value),
                    ),
                  );
                },
              ),
            ),
          // Ongaku: "Exporter les journaux" (filtered, read before sending)
          // replaces Musify's "Copy logs" row.
          OndeaSettingsItem(
            id: 'logs',
            terms: [
              strings.logsExport,
              strings.catHelp,
              'journaux',
              'logs',
              'bug',
            ],
            builder: (context) => ValueListenableBuilder<int>(
              valueListenable: logger.logCount,
              builder: (context, logCount, _) => CustomBar(
                '${strings.logsExport} ($logCount)',
                FluentIcons.error_circle_24_regular,
                onTap: () => context.push(logsPath),
              ),
            ),
          ),
          OndeaSettingsItem(
            id: 'translate',
            terms: [l10n.translate, l10n.translateDescription, 'Crowdin'],
            builder: (context) => CustomBar(
              l10n.translate,
              FluentIcons.local_language_24_regular,
              description: l10n.translateDescription,
              onTap: () =>
                  launchURL(Uri.parse('https://crowdin.com/project/musify')),
            ),
          ),
          OndeaSettingsItem(
            id: 'licenses',
            terms: [l10n.licenses, 'licence', 'license', 'GPL'],
            builder: (context) => CustomBar(
              l10n.licenses,
              FluentIcons.document_24_regular,
              onTap: () => context.push('/settings/license'),
            ),
          ),
          OndeaSettingsItem(
            id: 'about',
            terms: [
              l10n.about,
              appName,
              formerAppName,
              upstreamName,
              ongakuAuthor,
              'version',
            ],
            builder: (context) => CustomBar(
              l10n.about,
              FluentIcons.book_information_24_regular,
              onTap: () => context.push('/settings/about'),
            ),
          ),
        ],
      ),
    ];
  }

  /// The sponsor cards show with every row, or when a search names them.
  bool _sponsorMatches(BuildContext context) {
    final words = ondeaSearchWords(_query);
    if (words.isEmpty) return true;
    final haystack = ondeaFold(
      [
        context.l10n!.sponsorProject,
        ongakuAuthor,
        upstreamName,
        upstreamAuthor,
        'sponsor don donate',
      ].join(' '),
    );
    return words.every(haystack.contains);
  }

  Future<void> _restoreUserData(BuildContext context) async {
    try {
      final result = await restoreData(context);
      if (result.success) {
        reloadSettingsFromStorage();
        reloadSongLibraryStateFromStorage();
        reloadPlaylistLibraryStateFromStorage();
        reloadSearchHistoryFromStorage();
        listeningStatsService.reload();
        await audioHandler.setShuffleMode(
          shuffleNotifier.value
              ? AudioServiceShuffleMode.all
              : AudioServiceShuffleMode.none,
        );
        await audioHandler.setRepeatMode(repeatNotifier.value);
        themeMode = getThemeMode(themeModeSetting);
        brightness = getBrightnessFromThemeMode(themeMode);
        if (context.mounted) {
          await Musify.updateAppState(
            context,
            newThemeMode: themeMode,
            newLocale: languageSetting,
            newAccentColor: primaryColorSetting,
            useSystemColor: useSystemColor.value,
          );
          NavigationManager.refreshRouter();
        }
      }
      if (context.mounted) {
        showToast(
          context,
          result.message,
          icon: result.success ? null : FluentIcons.error_circle_24_regular,
        );
      }
    } catch (e, str) {
      logger.log('Error restoring data', error: e, stackTrace: str);
      if (context.mounted) {
        showToast(
          context,
          context.l10n!.error,
          icon: FluentIcons.error_circle_24_regular,
        );
      }
    }
  }

  Widget _buildSponsorSection(BuildContext context) {
    return Column(
      children: [
        SectionHeader(
          title: context.l10n!.sponsorProject,
          icon: FluentIcons.star_24_filled,
        ),
        // Ongaku: Orikami first, then Musify's creator.
        const OngakuSponsorCards(),
      ],
    );
  }

  // Ongaku: kept from Musify, the Thème row replaces its Couleur row.
  // ignore: unused_element
  void _showAccentColorPicker(BuildContext context) {
    if (isDesktopPlatform) {
      _showPickerDialog(
        context,
        title: context.l10n!.accentColor,
        content: GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 10,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
          ),
          itemCount: availableColors.length,
          itemBuilder: (context, index) {
            final color = availableColors[index];
            final isSelected = color == primaryColorSetting;

            return InkWell(
              customBorder: const CircleBorder(),
              onTap: () => _selectAccentColor(context, color),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                  border: isSelected
                      ? Border.all(
                          color: Theme.of(context).colorScheme.onSurface,
                          width: 3,
                        )
                      : null,
                ),
                child: isSelected
                    ? Icon(
                        FluentIcons.checkmark_20_filled,
                        color: color.computeLuminance() > 0.5
                            ? Colors.black
                            : Colors.white,
                        size: 20,
                      )
                    : null,
              ),
            );
          },
        ),
      );
      return;
    }

    final colorScheme = Theme.of(context).colorScheme;
    final dynamicOn = isAndroidPlatform && useSystemColor.value;

    showCustomBottomSheet(
      context,
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        // Ongaku: the dynamic colour switch sits above the colours.
        child: ongakuAccentSheet(
          context,
          dynamicColor: isAndroidPlatform
              ? CustomBar(
                  context.l10n!.dynamicColor,
                  FluentIcons.toggle_left_24_regular,
                  description: context.l10n!.dynamicColorDescription,
                  trailing: Switch(
                    value: useSystemColor.value,
                    onChanged: (value) {
                      _toggleSystemColor(context, value);
                      ongakuClosePicker(context);
                    },
                  ),
                )
              : null,
          colors: GridView.builder(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 5,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
            ),
            shrinkWrap: true,
            physics: const BouncingScrollPhysics(),
            itemCount: availableColors.length,
            itemBuilder: (context, index) {
              final color = availableColors[index];
              final isSelected = !dynamicOn && color == primaryColorSetting;

              return GestureDetector(
                onTap: () => _selectAccentColor(context, color),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    border: isSelected
                        ? Border.all(color: colorScheme.onSurface, width: 3)
                        : null,
                  ),
                  child: isSelected
                      ? Icon(
                          FluentIcons.checkmark_20_filled,
                          color: color.computeLuminance() > 0.5
                              ? Colors.black
                              : Colors.white,
                          size: 24,
                        )
                      : null,
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  void _selectAccentColor(BuildContext context, Color color) {
    addOrUpdateData<int>('settings', 'accentColor', color.toARGB32());
    Musify.updateAppState(
      context,
      newAccentColor: color,
      useSystemColor: false,
    );
    showToast(context, context.l10n!.accentChangeMsg);
    ongakuClosePicker(context);
  }

  void _showThemeModePicker(BuildContext context) {
    final availableModes = [ThemeMode.system, ThemeMode.light, ThemeMode.dark];
    final modeIcons = [
      if (isDesktopPlatform)
        FluentIcons.desktop_24_regular
      else
        FluentIcons.phone_24_regular,
      FluentIcons.weather_sunny_24_regular,
      FluentIcons.weather_moon_24_regular,
    ];
    final modeNames = [
      context.l10n!.themeModeSystem,
      context.l10n!.themeModeLight,
      context.l10n!.themeModeDark,
    ];

    Widget buildModeBar(int index) {
      final mode = availableModes[index];

      return BottomSheetBar(
        modeNames[index],
        () {
          addOrUpdateData<int>('settings', 'themeIndex', mode.index);
          Musify.updateAppState(context, newThemeMode: mode);
          ongakuClosePicker(context);
        },
        themeMode == mode,
        icon: modeIcons[index],
      );
    }

    if (isDesktopPlatform) {
      _showPickerDialog(
        context,
        title: context.l10n!.themeMode,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var index = 0; index < availableModes.length; index++)
              buildModeBar(index),
          ],
        ),
      );
      return;
    }

    showCustomBottomSheet(
      context,
      ListView.builder(
        shrinkWrap: true,
        physics: const BouncingScrollPhysics(),
        padding: commonListViewBottomPadding,
        itemCount: availableModes.length,
        itemBuilder: (context, index) => buildModeBar(index),
      ),
    );
  }

  void _showLanguagePicker(BuildContext context) {
    final availableLanguages = appLanguages.toList();
    final activeLanguageCode = Localizations.localeOf(context).languageCode;
    final activeScriptCode = Localizations.localeOf(context).scriptCode;
    final activeLanguageFullCode = activeScriptCode != null
        ? '$activeLanguageCode-$activeScriptCode'
        : activeLanguageCode;

    Widget buildLanguageBar(int index) {
      final language = availableLanguages[index];
      final newLocale = getLocaleFromLanguageCode(language);
      final newLocaleFullCode = newLocale.scriptCode != null
          ? '${newLocale.languageCode}-${newLocale.scriptCode}'
          : newLocale.languageCode;

      return BottomSheetBar(getLanguageDisplayName(context, language), () {
        addOrUpdateData<String>('settings', 'languageCode', newLocaleFullCode);
        Musify.updateAppState(context, newLocale: newLocale);
        showToast(context, context.l10n!.languageMsg);
        ongakuClosePicker(context);
      }, activeLanguageFullCode == newLocaleFullCode);
    }

    if (isDesktopPlatform) {
      _showPickerDialog(
        context,
        title: context.l10n!.language,
        height: 460,
        content: ListView.builder(
          padding: commonListViewBottomPadding,
          itemCount: availableLanguages.length,
          itemBuilder: (context, index) => buildLanguageBar(index),
        ),
      );
      return;
    }

    showCustomBottomSheet(
      context,
      ListView.builder(
        shrinkWrap: true,
        physics: const BouncingScrollPhysics(),
        padding: commonListViewBottomPadding,
        itemCount: availableLanguages.length,
        itemBuilder: (context, index) => buildLanguageBar(index),
      ),
    );
  }

  void _showAudioQualityPicker(BuildContext context) {
    final availableQualities = ['low', 'medium', 'high'];
    final qualityNames = [
      context.l10n!.audioQualityLow,
      context.l10n!.audioQualityMedium,
      context.l10n!.audioQualityHigh,
    ];
    const qualityIcons = [
      FluentIcons.speaker_1_24_regular,
      FluentIcons.speaker_2_24_regular,
      FluentIcons.speaker_2_24_filled,
    ];

    Widget buildQualityBar(int index) {
      final quality = availableQualities[index];

      return BottomSheetBar(
        qualityNames[index],
        () {
          addOrUpdateData<String>('settings', 'audioQuality', quality);
          audioQualitySetting.value = quality;
          showToast(context, context.l10n!.audioQualityMsg);
          ongakuClosePicker(context);
        },
        audioQualitySetting.value == quality,
        icon: qualityIcons[index],
      );
    }

    if (isDesktopPlatform) {
      _showPickerDialog(
        context,
        title: context.l10n!.audioQuality,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var index = 0; index < availableQualities.length; index++)
              buildQualityBar(index),
          ],
        ),
      );
      return;
    }

    showCustomBottomSheet(
      context,
      ListView.builder(
        shrinkWrap: true,
        physics: const BouncingScrollPhysics(),
        padding: commonListViewBottomPadding,
        itemCount: availableQualities.length,
        itemBuilder: (context, index) => buildQualityBar(index),
      ),
    );
  }

  void _showPickerDialog(
    BuildContext context, {
    required String title,
    required Widget content,
    double? height,
  }) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(title),
          contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          content: SizedBox(width: 420, height: height, child: content),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(
                MaterialLocalizations.of(dialogContext).cancelButtonLabel,
              ),
            ),
          ],
        );
      },
    );
  }

  void _toggleSystemColor(BuildContext context, bool value) {
    addOrUpdateData<bool>('settings', 'useSystemColor', value);
    useSystemColor.value = value;
    Musify.updateAppState(
      context,
      newAccentColor: primaryColorSetting,
      useSystemColor: value,
    );
    showToast(context, context.l10n!.settingChangedMsg);
  }

  void _togglePureBlack(BuildContext context, bool value) {
    addOrUpdateData<bool>('settings', 'usePureBlackColor', value);
    usePureBlackColor.value = value;
    Musify.updateAppState(context);
    showToast(context, context.l10n!.settingChangedMsg);
  }

  void _toggleOfflineMode(BuildContext context, bool value) {
    addOrUpdateData<bool>('settings', 'offlineMode', value);
    offlineMode.value = value;

    // Trigger router refresh and notify about the change
    NavigationManager.refreshRouter();

    showToast(context, context.l10n!.settingChangedMsg);
  }

  void _toggleSponsorBlock(BuildContext context, bool value) {
    addOrUpdateData<bool>('settings', 'sponsorBlockSupport', value);
    sponsorBlockSupport.value = value;
    showToast(context, context.l10n!.settingChangedMsg);
  }

  void _toggleAutoPlayNext(BuildContext context, bool value) {
    addOrUpdateData<bool>('settings', 'playNextSongAutomatically', value);
    playNextSongAutomatically.value = value;
    showToast(context, context.l10n!.settingChangedMsg);
  }

  void _toggleAutomaticUpdateChecks(BuildContext context, bool value) {
    addOrUpdateData<bool>('settings', 'shouldWeCheckUpdates', value);
    shouldWeCheckUpdates.value = value;
    showToast(context, context.l10n!.settingChangedMsg);
  }

  void _toggleExternalRecommendations(BuildContext context, bool value) {
    addOrUpdateData<bool>('settings', 'externalRecommendations', value);
    externalRecommendations.value = value;
    showToast(context, context.l10n!.settingChangedMsg);
  }

  void _showConfirmationDialog({
    required BuildContext context,
    required String confirmationMessage,
    required VoidCallback onSubmit,
    String? submitMessage,
    bool isDangerous = false,
  }) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return ConfirmationDialog(
          submitMessage: submitMessage ?? context.l10n!.clear,
          confirmationMessage: confirmationMessage,
          isDangerous: isDangerous,
          onCancel: () => Navigator.of(context).pop(),
          onSubmit: () {
            Navigator.of(context).pop();
            onSubmit();
          },
        );
      },
    );
  }

  Future<void> _backupUserData(BuildContext context) async {
    try {
      final result = await backupData(context);
      if (context.mounted) {
        showToast(
          context,
          result.message,
          icon: result.success ? null : FluentIcons.error_circle_24_regular,
        );
      }
    } catch (e, stackTrace) {
      logger.log('Error backing up data', error: e, stackTrace: stackTrace);
      if (context.mounted) {
        showToast(
          context,
          context.l10n!.error,
          icon: FluentIcons.error_circle_24_regular,
        );
      }
    }
  }
}
