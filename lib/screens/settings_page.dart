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

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/constants/app_constants.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/ongaku/android/android_settings.dart';
import 'package:musify/ongaku/android/app_language.dart'; // Breeze 3.1
import 'package:musify/ongaku/android/widget_settings.dart';
import 'package:musify/ongaku/bibliotheque/backup_page.dart';
import 'package:musify/ongaku/brand.dart';
import 'package:musify/ongaku/bulle/bulle_settings_rows.dart'; // Breeze 2.4: lyrics outside the app
import 'package:musify/ongaku/catalogues/catalogue_settings_entry.dart';
import 'package:musify/ongaku/decouverte/sorties_page.dart'; // Breeze 2.3
import 'package:musify/ongaku/ensemble/ensemble_widgets.dart'; // Breeze 3.0
import 'package:musify/ongaku/filtres/hidden_page.dart'; // Breeze 2.3
import 'package:musify/ongaku/gestes/gesture_settings.dart'; // Breeze 2.2: gestures
import 'package:musify/ongaku/invite/guest_widgets.dart'; // Breeze 2.5
import 'package:musify/ongaku/l10n/bulle_strings.dart'; // Breeze 2.4
import 'package:musify/ongaku/l10n/lecteur_strings.dart'; // Breeze 3.0.3
import 'package:musify/ongaku/l10n/marque_strings.dart';
import 'package:musify/ongaku/l10n/ongaku_strings.dart';
import 'package:musify/ongaku/l10n/reglages_strings.dart'; // Breeze 2.3: groups
import 'package:musify/ongaku/l10n/reseau_strings.dart'; // Breeze 3.1
import 'package:musify/ongaku/maj/update_widgets.dart'; // Breeze 2.3
import 'package:musify/ongaku/marque/settings_search.dart';
import 'package:musify/ongaku/profils/profils_sheet.dart'; // Breeze 3.0
import 'package:musify/ongaku/reco/taste_page.dart';
import 'package:musify/ongaku/reglages/settings_browser.dart'; // Breeze 2.3
import 'package:musify/ongaku/reglages/settings_routes.dart'; // Breeze 2.3
import 'package:musify/ongaku/reglages/settings_values.dart'; // Breeze 2.3
import 'package:musify/ongaku/reprise/resume_settings.dart';
import 'package:musify/ongaku/reveil/reveil_page.dart'; // Breeze 2.5: Réveil
import 'package:musify/ongaku/routines/routines_page.dart'; // Breeze 2.5
import 'package:musify/ongaku/screens/ongaku_logs_page.dart';
import 'package:musify/ongaku/scrobble/scrobble_page.dart';
import 'package:musify/ongaku/serveurs/servers_settings_page.dart';
import 'package:musify/ongaku/services/ongaku_updates.dart';
import 'package:musify/ongaku/sound/ondea_sound_page.dart';
import 'package:musify/ongaku/storage/quality_settings.dart'; // Breeze 2.3
import 'package:musify/ongaku/storage/storage_page.dart';
import 'package:musify/ongaku/synchro/synchro_page.dart'; // Breeze 3.0
import 'package:musify/ongaku/theme/ongaku_palettes.dart';
import 'package:musify/ongaku/transfert/transfer_entry.dart';
import 'package:musify/ongaku/visuel/visuel_settings.dart'; // Breeze 2.4
import 'package:musify/ongaku/widgets/glass_motion.dart'; // Breeze 2.1: dialogs settle like glass
import 'package:musify/ongaku/widgets/ongaku_credits.dart';
import 'package:musify/ongaku/widgets/ongaku_palette_picker.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/services/data_manager.dart';
import 'package:musify/services/local_sync_service.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/theme/app_colors.dart';
import 'package:musify/theme/app_themes.dart';
import 'package:musify/utilities/flutter_bottom_sheet.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/utilities/language_utils.dart';
import 'package:musify/utilities/platform_utils.dart';
import 'package:musify/widgets/bottom_sheet_bar.dart';
import 'package:musify/widgets/custom_bar.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, this.section});

  /// Breeze 2.3: the page of one category (`/settings/section/<id>`);
  /// null for the root, the list of categories.
  final String? section;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

// Ondéa: six sections in this order (Lecture, Son, Stockage, Apparence,
// Sources, À propos et aide) under "Rechercher dans les réglages", which
// filters the rows (lib/ongaku/marque/settings_search.dart). The pages of
// the other zones come in as OndeaSettingsItem rows, each with the words it
// is found by (scripts/verify.sh checks they are all still here).
// Breeze 2.3: the root lists the sections, each opens its own page (two
// panes on wide screens): lib/ongaku/reglages/settings_browser.dart.
class _SettingsPageState extends State<SettingsPage> {
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _openSection(String id) {
    if (GoRouter.maybeOf(context) != null) {
      context.push(ondeaSettingsSectionPath(id));
      return;
    }
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => SettingsPage(section: id)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ValueListenableBuilder<bool>(
        valueListenable: offlineMode,
        builder: (context, isOffline, _) {
          final sections = _buildSections(context);
          return OndeaSettingsBrowser(
            title: context.l10n!.settings,
            // Ondéa: Settings is pushed from a button on Home (no longer a
            // tab): a back chevron whenever there is a page below it.
            showBack: ModalRoute.of(context)?.canPop ?? false,
            sections: sections,
            sectionId: widget.section,
            query: _query,
            searchField: OndeaSettingsSearchField(
              controller: _searchController,
              onChanged: (value) => setState(() => _query = value),
            ),
            searchResults: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OndeaSettingsSections(sections: sections, query: _query),
                if (!isOffline && _sponsorMatches(context))
                  _buildSponsorSection(context),
              ],
            ),
            // Breeze 3.0.2: « À propos et aide » is one page: Breeze's
            // banner above its rows, the credits and the sponsors below.
            header: (context, id) =>
                id == 'about' ? const OngakuAboutHeader() : null,
            footer: (context, id) => id == 'about'
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      OngakuAboutCredits(
                        caption: ReglagesStrings.of(context).groupCredits,
                      ),
                      if (!isOffline) _buildSponsorSection(context),
                    ],
                  )
                : null,
            onOpenSection: _openSection,
            cardValue: ondeaSettingsCardValue, // Breeze 2.3: live values
            maxContentWidth: isDesktopPlatform ? 880 : null,
          );
        },
      ),
    );
  }

  List<OndeaSettingsSection> _buildSections(BuildContext context) {
    final l10n = context.l10n!;
    final strings = OngakuStrings.of(context);
    final marque = MarqueStrings.of(context);
    final reglages = ReglagesStrings.of(context); // Breeze 2.3: groups
    final online = !offlineMode.value;
    const repo = ongakuRepoUrl; // Breeze 3.0.2: null until it is online

    return [
      OndeaSettingsSection(
        title: marque.catPlayback,
        id: 'playback', // Breeze 2.3: /settings/section/playback
        tint: const Color(0xFFFF2D55),
        items: [
          // Ondéa: Tes goûts (personal recommendations).
          OndeaSettingsItem(
            id: 'taste',
            group: reglages.groupRecommendations,
            terms: ondeaTasteSettingsTerms(context),
            builder: ondeaTasteSettingsEntry,
          ),
          // Breeze 2.3: « Titres et artistes masqués », explicit switch.
          OndeaSettingsItem(
            id: 'hiddenSongs',
            group: reglages.groupRecommendations, // Breeze 2.3
            terms: ondeaHiddenSettingsTerms(context),
            builder: ondeaHiddenSettingsEntry,
          ),
          OndeaSettingsItem(
            id: 'hideExplicit',
            group: reglages.groupRecommendations, // Breeze 2.3
            terms: ondeaExplicitSettingsTerms(context),
            builder: ondeaExplicitSettingsEntry,
          ),
          // Breeze 2.3: next to « Vos goûts », renamed « Suggestions
          // YouTube » (it sounded like « Recommandations personnalisées »).
          if (online)
            OndeaSettingsItem(
              id: 'externalRecommendations',
              group: reglages.groupRecommendations,
              terms: [
                reglages.youtubeSuggestions,
                reglages.youtubeSuggestionsDesc,
                'YouTube',
                l10n.externalRecommendations,
                l10n.externalRecommendationsDescription,
                'recommandations',
                'recommendations',
              ],
              builder: (context) => ValueListenableBuilder<bool>(
                valueListenable: externalRecommendations,
                builder: (_, value, __) {
                  return CustomBar(
                    reglages.youtubeSuggestions,
                    FluentIcons.channel_share_24_regular,
                    description: reglages.youtubeSuggestionsDesc,
                    trailing: Switch(
                      value: value,
                      onChanged: (value) =>
                          _toggleExternalRecommendations(context, value),
                    ),
                  );
                },
              ),
            ),
          // Breeze 2.5: « Mode invité » (lib/ongaku/invite/).
          OndeaSettingsItem(
            id: 'guestMode',
            group: reglages.groupRecommendations,
            terms: breezeGuestSettingsTerms(context),
            builder: breezeGuestSettingsEntry,
          ),
          // Ondéa: Android Auto options.
          if (isAndroidPlatform)
            const OndeaSettingsItem(
              id: 'androidAuto',
              terms: ['Android Auto', 'voiture', 'car', 'auto'],
              builder: androidAutoSettingsEntry,
            ),
          // Breeze 2.5: « Commandes vocales et routines » (lib/ongaku/routines/).
          if (isAndroidPlatform)
            OndeaSettingsItem(
              id: 'routines',
              terms: breezeRoutinesTerms(context),
              builder: breezeRoutinesEntry,
            ),
          // Breeze 2.1: Reprendre la lecture (lib/ongaku/reprise/).
          if (isMobilePlatform)
            OndeaSettingsItem(
              id: 'resumeSession',
              terms: ondeaResumeSettingsTerms(context),
              builder: ondeaResumeSettingsEntry,
            ),
          // Breeze 2.2: Gestes (double tap to like, shake to skip).
          OndeaSettingsItem(
            id: 'doubleTapLike',
            group: reglages.groupGestures,
            terms: ondeaDoubleTapSettingsTerms(context),
            builder: ondeaDoubleTapSettingsEntry,
          ),
          if (isMobilePlatform) // Breeze 2.2: shake to skip.
            OndeaSettingsItem(
              id: 'shakeToSkip',
              group: reglages.groupGestures,
              terms: ondeaShakeSettingsTerms(context),
              builder: ondeaShakeSettingsEntry,
            ),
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
                    // Breeze 3.0.3: similar songs, as in the queue (not
                    // Musify's « random song »).
                    description: LecteurStrings.of(context).autoplayDesc,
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
          // Breeze 2.4: « Paroles flottantes » (lib/ongaku/bulle/).
          if (isAndroidPlatform)
            OndeaSettingsItem(
              id: 'floatingLyrics',
              group: BulleStrings.of(context).groupLyrics,
              terms: breezeFloatingLyricsTerms(context),
              builder: breezeFloatingLyricsEntry,
            ),
          // Breeze 2.4: « Paroles sur l'écran verrouillé » (lib/ongaku/bulle/).
          if (isAndroidPlatform)
            OndeaSettingsItem(
              id: 'lockScreenLyrics',
              group: BulleStrings.of(context).groupLyrics,
              terms: breezeLockScreenLyricsTerms(context),
              builder: breezeLockScreenLyricsEntry,
            ),
          // Breeze 2.3: SponsorBlock lives in Son > Clips only.
          // Breeze 2.5: « Réveil », the music alarm (lib/ongaku/reveil/).
          OndeaSettingsItem(
            id: 'reveil',
            terms: breezeReveilSettingsTerms(context),
            builder: breezeReveilSettingsEntry,
          ),
          // Breeze 3.0: « Écouter ensemble » (lib/ongaku/ensemble/).
          OndeaSettingsItem(
            id: 'ensemble',
            terms: breezeEnsembleSettingsTerms(context),
            builder: breezeEnsembleSettingsEntry,
          ),
        ],
      ),
      OndeaSettingsSection(
        title: marque.catSound,
        id: 'sound', // Breeze 2.3: /settings/section/sound
        tint: ondeaSoundTint,
        // Breeze 2.3: the Son page's rows themselves (lib/ongaku/sound/), with
        // the listening quality (one home: no more « Qualité audio » here
        // and « Qualité en Wi-Fi » on Stockage). Ongaku: no audio quality
        // badge row; Musify's equalizer is replaced by Son calibré
        // (/settings/sound, from the Timbre group).
        items: ondeaSoundSettingsItems(context),
      ),
      OndeaSettingsSection(
        title: marque.catStorage,
        id: 'storage', // Breeze 2.3: /settings/section/storage
        tint: const Color(0xFFFF9500),
        items: [
          // Ondéa: Stockage page (space, cache size, downloads, data saver).
          const OndeaSettingsItem(
            id: 'storagePage',
            terms: [
              'stockage',
              'storage',
              'cache',
              'espace',
              'téléchargements',
              'downloads',
              'carte SD',
              'données',
            ],
            builder: ondeaStorageSettingsEntry,
          ),
          // Ondéa: Sauvegarde page (export / import the whole library).
          // Breeze 2.3: its « Depuis l'ancienne app » group is the old app
          // import (the separate row was a second way to the same page).
          const OndeaSettingsItem(
            id: 'backupPage',
            terms: [
              'sauvegarde',
              'backup',
              'restaurer',
              'restore',
              'ongaku',
              'importer',
              'ancienne app',
              'old app',
              'migrer',
            ],
            builder: ondeaBackupSettingsEntry,
          ),
          // Ongaku: the listening statistics switch, "clear play history"
          // and "clear statistics" live on the Statistiques d'écoute page,
          // "clear search history" on the Search tab.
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
          // Breeze 3.0: « Profils » and « Synchro entre appareils »
          // (lib/ongaku/profils/, lib/ongaku/synchro/).
          OndeaSettingsItem(
            id: 'profiles',
            terms: breezeProfilsSettingsTerms(context),
            builder: breezeProfilsSettingsEntry,
          ),
          if (isAndroidPlatform)
            OndeaSettingsItem(
              id: 'driveSync',
              terms: breezeSynchroSettingsTerms(context),
              builder: breezeSynchroSettingsEntry,
            ),
        ],
      ),
      OndeaSettingsSection(
        title: marque.catAppearance,
        id: 'appearance', // Breeze 2.3: /settings/section/appearance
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
              reglages.lightOrDark,
              l10n.themeMode,
              l10n.themeModeLight,
              l10n.themeModeDark,
              'sombre',
              'dark',
            ],
            // Breeze 2.3: « Clair ou sombre » (« Mode de thème » read like
            // « Thème »), with the mode in use.
            builder: (context) => CustomBar(
              reglages.lightOrDark,
              FluentIcons.weather_sunny_28_regular,
              trailing: OndeaSettingValue(ondeaThemeModeName(context)),
              onTap: () => _showThemeModePicker(context),
            ),
          ),
          // Ondéa: "Noir pur" (OLED), always shown (it applies whenever the
          // app is dark, system mode included) and live.
          OndeaSettingsItem(
            id: 'pureBlack',
            terms: [
              strings.oledTitle,
              strings.oledHint,
              l10n.pureBlackTheme,
              'oled',
              'noir',
              'black',
            ],
            builder: (context) => ValueListenableBuilder<bool>(
              valueListenable: usePureBlackColor,
              builder: (context, oled, _) => CustomBar(
                strings.oledTitle,
                FluentIcons.color_background_24_regular,
                description: strings.oledHint,
                trailing: Switch(
                  value: oled,
                  onChanged: (value) => _togglePureBlack(context, value),
                ),
              ),
            ),
          ),
          // Breeze 2.4: « Couleurs de la pochette », « Pochette animée ».
          ...breezeVisuelSettingsItems(context),
          // Breeze 2.3: « Widgets » (artwork tint, transparency).
          if (isAndroidPlatform)
            OndeaSettingsItem(
              id: 'widgets',
              terms: breezeWidgetSettingsTerms(context),
              builder: breezeWidgetSettingsEntry,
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
        id: 'sources', // Breeze 2.3: /settings/section/sources
        tint: const Color(0xFF007AFF),
        items: [
          // Ondéa: Transférer ta musique (assistant).
          OndeaSettingsItem(
            id: 'transfer',
            terms: ondeaTransferSettingsTerms(context),
            builder: ondeaTransferSettingsEntry,
          ),
          // Breeze 2.1: Scrobbling (ListenBrainz, Last.fm).
          OndeaSettingsItem(
            id: 'scrobbling',
            terms: ondeaScrobbleSettingsTerms(context),
            builder: ondeaScrobbleSettingsEntry,
          ),
          // Breeze 2.1: Serveurs (Jellyfin, Navidrome / Subsonic).
          OndeaSettingsItem(
            id: 'servers',
            terms: breezeServersSettingsTerms(context),
            builder: breezeServersSettingsEntry,
          ),
          // Breeze 2.3: Notifier les sorties (lib/ongaku/decouverte/).
          if (isAndroidPlatform)
            OndeaSettingsItem(
              id: 'notifySorties',
              terms: breezeSortiesSettingsTerms(context),
              builder: breezeSortiesSettingsEntry,
            ),
          OndeaSettingsItem(
            id: 'offlineMode',
            group: reglages.groupConnection,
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
          // Breeze 2.1: Musique libre (Audius, Jamendo switches).
          OndeaSettingsItem(
            id: 'freeMusic',
            terms: freeMusicSettingsTerms(context),
            builder: freeMusicSettingsEntry,
          ),
          // Ondéa: the Spotify, Deezer, Apple Music and SoundCloud import
          // rows are gone: "Transférer votre musique" covers them (links,
          // and files through its "Depuis un fichier" button). Their pages
          // stay routed for that button and old links.
          OndeaSettingsItem(
            id: 'useProxy',
            group: reglages.groupConnection,
            // Breeze 3.1: the description says what the switch does.
            terms: [
              l10n.useProxy,
              ReseauStrings.of(context).proxyDescription,
              'proxy',
            ],
            builder: (context) => ValueListenableBuilder<bool>(
              valueListenable: useProxy,
              builder: (_, value, __) {
                return CustomBar(
                  l10n.useProxy,
                  FluentIcons.shield_24_regular,
                  description: ReseauStrings.of(context).proxyDescription,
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
        ],
      ),
      OndeaSettingsSection(
        title: marque.catAboutHelp,
        id: 'about', // Breeze 2.3: /settings/section/about
        tint: const Color(0xFF8E8E93),
        // Breeze 3.0.2 (Orikami: « Mets tout en une seule page »): no
        // « À propos » row opening another page; its content is here, in
        // groups, with Breeze's banner above (header:) and the credits
        // below (footer:). /settings/about leads here.
        items: [
          OndeaSettingsItem(
            id: 'whatsNew',
            group: reglages.groupUpdates,
            terms: [
              marque.aboutWhatsNew,
              'nouveautés',
              'notes',
              'version',
              "what's new",
            ],
            builder: (context) => const OngakuWhatsNewRow(),
          ),
          if (online && !isFdroidBuild && isMobilePlatform)
            // Ongaku: says whether there is an update or not.
            OndeaSettingsItem(
              id: 'checkUpdate',
              group: reglages.groupUpdates,
              terms: [strings.checkUpdate, 'mise à jour', 'update', 'version'],
              // Breeze 2.3: says « Breeze 2.4 disponible » when one waits.
              builder: (context) => BreezeCheckUpdateRow(
                title: strings.checkUpdate,
                onTap: () => ongakuCheckUpdatesNow(context),
              ),
            ),
          if (!isFdroidBuild && isMobilePlatform)
            OndeaSettingsItem(
              id: 'automaticUpdateChecks',
              group: reglages.groupUpdates,
              terms: [
                reglages.updatesAtStart,
                l10n.automaticUpdateChecks,
                l10n.automaticUpdateChecksDescription,
                'mise à jour',
                'update',
              ],
              builder: (context) => ValueListenableBuilder<bool?>(
                valueListenable: shouldWeCheckUpdates,
                builder: (_, value, __) {
                  // Breeze 2.3: « Vérifier au démarrage », told apart from
                  // « Vérifier les mises à jour » just above.
                  return CustomBar(
                    reglages.updatesAtStart,
                    FluentIcons.arrow_clockwise_24_regular,
                    description: reglages.updatesAtStartDesc,
                    trailing: Switch(
                      value: value ?? true, // Breeze 2.3: on by default
                      onChanged: (value) =>
                          _toggleAutomaticUpdateChecks(context, value),
                    ),
                  );
                },
              ),
            ),
          // Breeze 3.0.2: the public repository (links in brand.dart).
          if (repo != null)
            OndeaSettingsItem(
              id: 'sourceCode',
              group: reglages.groupHelp,
              terms: [marque.aboutSourceCode, 'GitHub', 'code'],
              builder: (context) => OngakuAboutLinkRow(
                key: const ValueKey('about-source'),
                title: marque.aboutSourceCode,
                icon: FluentIcons.code_24_regular,
                url: repo,
              ),
            ),
          OndeaSettingsItem(
            id: 'allReleases',
            group: reglages.groupHelp,
            terms: [marque.aboutAllReleases, 'GitHub', 'version', 'releases'],
            builder: (context) => OngakuAboutLinkRow(
              key: const ValueKey('about-releases'),
              title: marque.aboutAllReleases,
              icon: FluentIcons.tag_24_regular,
              url: ongakuReleasesUrl,
            ),
          ),
          OndeaSettingsItem(
            id: 'reportIssue',
            group: reglages.groupHelp,
            terms: [marque.aboutReportIssue, 'GitHub', 'bug', 'issue'],
            builder: (context) => OngakuAboutLinkRow(
              key: const ValueKey('about-issue'),
              title: marque.aboutReportIssue,
              icon: FluentIcons.bug_24_regular,
              url: ongakuNewIssueUrl,
            ),
          ),
          // Ongaku: "Exporter les journaux" (filtered, read before sending)
          // replaces Musify's "Copy logs" row.
          OndeaSettingsItem(
            id: 'logs',
            group: reglages.groupHelp,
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
          // Breeze: no "Traduire" row (Musify's Crowdin), Orikami 2026-12-08.
          OndeaSettingsItem(
            id: 'licenses',
            group: reglages.groupHelp,
            terms: [l10n.licenses, 'licence', 'license', 'GPL'],
            builder: (context) => CustomBar(
              l10n.licenses,
              FluentIcons.document_24_regular,
              onTap: () => context.push('/settings/license'),
            ),
          ),
          // A search hit only: « Orikami », « Musify », « version »... open
          // this page (the right pane in two panes).
          OndeaSettingsItem(
            id: 'aboutPage',
            searchOnly: true,
            terms: [
              l10n.about,
              appName,
              formerAppName,
              upstreamName,
              ongakuAuthor,
              upstreamAuthor,
              reglages.groupCredits,
              'credits',
              'version',
              'GitHub',
              'fork',
              l10n.licenses,
              strings.logsExport,
              'logs',
            ],
            builder: (context) => CustomBar(
              appName,
              FluentIcons.info_24_regular,
              description: reglages.version(ongakuVersion),
              onTap: () => _openAboutFromSearch(context),
            ),
          ),
        ],
      ),
    ];
  }

  /// The search hit « Breeze »: opens « À propos et aide »; in two panes
  /// the search is cleared so the right pane shows it.
  void _openAboutFromSearch(BuildContext rowContext) {
    FocusScope.of(context).unfocus();
    if (!OndeaSettingsBrowser.openSection(rowContext, 'about')) return;
    _searchController.clear();
    setState(() => _query = '');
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

  Widget _buildSponsorSection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Breeze 3.0.2: the small caption of the groups above it.
        OngakuSettingsCaption(context.l10n!.sponsorProject),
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
        // Breeze 3.1: Android 13+'s « Langue des applis » follows.
        BreezeAppLanguage.pickedInApp(newLocaleFullCode);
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

  // Breeze 2.3: kept from Musify; the quality rows are in Son > Qualité.
  // ignore: unused_element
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
    showOndeaDialog<void>(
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
    Musify.updateAppState(context); // Ondéa: applies at once, no toast
  }

  void _toggleOfflineMode(BuildContext context, bool value) {
    addOrUpdateData<bool>('settings', 'offlineMode', value);
    offlineMode.value = value;

    // Trigger router refresh and notify about the change
    NavigationManager.refreshRouter();

    showToast(context, context.l10n!.settingChangedMsg);
  }

  // Breeze 2.3: kept from Musify; SponsorBlock is in Son > Clips.
  // ignore: unused_element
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
}
