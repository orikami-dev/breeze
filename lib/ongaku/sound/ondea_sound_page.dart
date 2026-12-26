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
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/casque/casque_widgets.dart'
    show breezeAudioDevicesItem;
import 'package:musify/ongaku/l10n/clip_strings.dart';
import 'package:musify/ongaku/l10n/lecteur_strings.dart';
import 'package:musify/ongaku/l10n/lecture_strings.dart';
import 'package:musify/ongaku/l10n/ongaku_strings.dart';
import 'package:musify/ongaku/lecteur/player_fader.dart' show ondeaPauseFades;
import 'package:musify/ongaku/marque/settings_search.dart';
import 'package:musify/ongaku/screens/ongaku_sound_page.dart'
    show CrossfadeControls;
import 'package:musify/ongaku/sound/sound_engine.dart';
import 'package:musify/ongaku/sound/sound_layer_row.dart';
import 'package:musify/ongaku/sound/sound_math.dart' show SoundLayer;
import 'package:musify/ongaku/sound/sound_settings.dart';
import 'package:musify/ongaku/storage/quality_settings.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/tv/tv_mode.dart';
import 'package:musify/ongaku/video/clip_video.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/services/data_manager.dart' show addOrUpdateData;
import 'package:musify/services/settings_manager.dart'
    show equalizerEnabled, sponsorBlockSupport;
import 'package:musify/widgets/mini_player_bottom_space.dart';

/// Path of the Son page, under the settings tab.
const ondeaSoundPath = '/settings/audio';

/// Path of the equalizer, under the Son page.
const ondeaEqualizerPath = '/settings/audio/equalizer';

/// Path of the calibrated sound (existing Ongaku page).
const _calibratedPath = '/settings/sound';

bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// Tint of the Son category (Settings) and of its page.
const ondeaSoundTint = Color(0xFF5856D6);

/// Breeze 2.3: the rows of Settings > Son, in their small groups: Qualité,
/// Timbre (calibrated sound, equalizer), Volume, Transitions, Clips. The
/// Son category of the Settings shows them, and so does [OndeaSoundPage]
/// (opened from the player): one list, so a setting has one home.
List<OndeaSettingsItem> ondeaSoundSettingsItems(BuildContext context) {
  final strings = LecteurStrings.of(context);
  final clips = ClipStrings.of(context);
  final lecture = LectureStrings.of(context);
  return [
    ...ondeaQualitySettingsItems(context),
    if (_android)
      OndeaSettingsItem(
        id: 'calibratedSound',
        group: strings.groupTone,
        terms: [
          strings.calibrated,
          strings.calibratedDesc,
          OngakuStrings.of(context).soundRowDesc,
          'casque',
          'headphones',
          'mode doux',
        ],
        builder: (context) => ListenableBuilder(
          listenable: Listenable.merge([
            soundEnabled,
            OngakuSoundEngine.supported,
          ]),
          builder: (context, _) => OngakuSettingsRow(
            title: strings.calibrated,
            icon: Icons.hearing_rounded,
            description: strings.calibratedDesc,
            trailing: _State(
              on: soundEnabled.value && OngakuSoundEngine.supported.value,
            ),
            onTap: () => context.push(_calibratedPath),
          ),
        ),
      ),
    // Breeze 3.3: a TV has no calibrated sound; its layer stands alone.
    if (_android && BreezeTv.active.value)
      OndeaSettingsItem(
        id: 'soundLayer',
        group: strings.groupTone,
        terms: [
          OngakuStrings.of(context).soundLayer,
          OngakuStrings.of(context).soundLayerDesc,
          for (final layer in SoundLayer.values)
            OngakuStrings.of(context).layerName(layer),
        ],
        builder: (context) => const BreezeSoundLayerRow(),
      ),
    OndeaSettingsItem(
      id: 'equalizer',
      group: strings.groupTone,
      terms: [strings.equalizer, strings.equalizerDesc, 'equalizer', 'EQ'],
      builder: (context) => ValueListenableBuilder<bool>(
        valueListenable: equalizerEnabled,
        builder: (context, on, _) => OngakuSettingsRow(
          title: strings.equalizer,
          icon: Icons.tune_rounded,
          description: strings.equalizerDesc,
          trailing: _State(on: on),
          onTap: () => context.push(ondeaEqualizerPath),
        ),
      ),
    ),
    // Breeze 2.5: pause at removal, play on connection, a profile per
    // headphone model (lib/ongaku/casque/).
    if (_android) breezeAudioDevicesItem(context),
    OndeaSettingsItem(
      id: 'evenVolume',
      group: strings.groupVolume,
      terms: [
        strings.normalize,
        strings.normalizeDesc,
        'normalisation',
        'volume',
      ],
      builder: (context) => ValueListenableBuilder<bool>(
        valueListenable: evenVolume,
        builder: (context, on, _) => OngakuSettingsRow(
          title: strings.normalize,
          icon: Icons.equalizer_rounded,
          description: _android ? strings.normalizeDesc : strings.androidOnly,
          trailing: Switch(
            value: on,
            onChanged: _android ? (v) => evenVolume.value = v : null,
          ),
        ),
      ),
    ),
    OndeaSettingsItem(
      id: 'crossfade',
      group: strings.groupTransitions,
      terms: [
        OngakuStrings.of(context).crossfade,
        'fondu',
        'crossfade',
        'enchaînement',
      ],
      builder: (context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              OngakuStrings.of(context).crossfade,
              style: const TextStyle(fontSize: 16),
            ),
            const SizedBox(height: 10),
            const CrossfadeControls(),
          ],
        ),
      ),
    ),
    OndeaSettingsItem(
      id: 'smartFade',
      group: strings.groupTransitions,
      terms: [strings.smartFade, strings.smartFadeDesc],
      builder: (context) => ListenableBuilder(
        listenable: Listenable.merge([smartTransitions, crossfadeMode]),
        builder: (context, _) => AnimatedOpacity(
          duration: OngakuMotion.quick,
          opacity: crossfadeMode.value != CrossfadeMode.off ? 1 : 0.5,
          child: OngakuSettingsRow(
            title: strings.smartFade,
            icon: Icons.auto_awesome_rounded,
            description: strings.smartFadeDesc,
            trailing: Switch(
              value: smartTransitions.value,
              onChanged: (v) => smartTransitions.value = v,
            ),
          ),
        ),
      ),
    ),
    // Breeze 2.2: « Fondu pause/reprise ».
    OndeaSettingsItem(
      id: 'pauseFades',
      group: strings.groupTransitions,
      terms: [lecture.pauseFades, lecture.pauseFadesDescription, 'pause'],
      builder: (context) => ValueListenableBuilder<bool>(
        valueListenable: ondeaPauseFades,
        builder: (context, on, _) => OngakuSettingsRow(
          title: lecture.pauseFades,
          icon: Icons.volume_down_rounded,
          description: lecture.pauseFadesDescription,
          trailing: Switch(
            value: on,
            onChanged: (v) => ondeaPauseFades.value = v,
          ),
        ),
      ),
    ),
    OndeaSettingsItem(
      id: 'skipSilence',
      group: strings.groupTransitions,
      terms: [strings.skipSilence, strings.skipSilenceDesc, 'silences'],
      builder: (context) => ValueListenableBuilder<bool>(
        valueListenable: skipSilence,
        builder: (context, on, _) => OngakuSettingsRow(
          title: strings.skipSilence,
          icon: Icons.fast_forward_rounded,
          description: _android ? strings.skipSilenceDesc : strings.androidOnly,
          trailing: Switch(
            value: on,
            onChanged: _android ? (v) => skipSilence.value = v : null,
          ),
        ),
      ),
    ),
    // Ondéa: music videos and SponsorBlock (Orikami). Breeze 2.3: the only
    // SponsorBlock switch (Lecture had a second one).
    OndeaSettingsItem(
      id: 'clipVideos',
      group: clips.groupClips,
      terms: [clips.clipVideos, clips.clipVideosDesc, 'vidéo', 'video'],
      builder: (context) => ValueListenableBuilder<bool>(
        valueListenable: ondeaClipVideos,
        builder: (context, on, _) => OngakuSettingsRow(
          title: clips.clipVideos,
          icon: Icons.smart_display_rounded,
          description: clips.clipVideosDesc,
          trailing: Switch(
            value: on,
            onChanged: (v) {
              ondeaClipVideos.value = v;
              if (!v) OndeaClipVideo.instance.stop();
            },
          ),
        ),
      ),
    ),
    OndeaSettingsItem(
      id: 'sponsorBlock',
      group: clips.groupClips,
      terms: [
        clips.skipSegments,
        clips.skipSegmentsDesc,
        'SponsorBlock',
        'sponsor',
        'pub',
      ],
      builder: (context) => ValueListenableBuilder<bool>(
        valueListenable: sponsorBlockSupport,
        builder: (context, on, _) => OngakuSettingsRow(
          title: clips.skipSegments,
          icon: Icons.content_cut_rounded,
          description: clips.skipSegmentsDesc,
          trailing: Switch(
            value: on,
            onChanged: (v) {
              sponsorBlockSupport.value = v;
              addOrUpdateData<bool>('settings', 'sponsorBlockSupport', v);
            },
          ),
        ),
      ),
    ),
  ];
}

/// Settings > Son, as a page of its own (opened from the player): the same
/// rows as the Son category of the Settings.
class OndeaSoundPage extends StatelessWidget {
  const OndeaSoundPage({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = LecteurStrings.of(context);
    final margin = ongakuPageMargin(context);
    final section = OndeaSettingsSection(
      title: strings.soundTitle,
      tint: ondeaSoundTint,
      items: ondeaSoundSettingsItems(context),
    );
    return Scaffold(
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        slivers: [
          SliverToBoxAdapter(
            child: OngakuLargeTitle(title: strings.soundTitle, showBack: true),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(margin, 16, margin, 0),
            sliver: SliverList.list(
              children: [
                for (final (caption, items) in section.groups())
                  OngakuSettingsGroup(
                    title: caption,
                    tint: section.tint,
                    children: [
                      for (final item in items)
                        KeyedSubtree(
                          key: ValueKey(item.id),
                          child: item.builder(context),
                        ),
                    ],
                  ),
              ],
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
          const SliverMiniPlayerBottomSpace(),
        ],
      ),
    );
  }
}

/// "Activé" or "Désactivé" before a row's chevron.
class _State extends StatelessWidget {
  const _State({required this.on});

  final bool on;

  @override
  Widget build(BuildContext context) {
    final strings = LecteurStrings.of(context);
    final muted = Theme.of(context).colorScheme.onSurface
        .withValues(alpha: 0.45);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          on ? strings.on : strings.off,
          style: TextStyle(fontSize: 15, color: muted),
        ),
        Icon(Icons.chevron_right_rounded, size: 22, color: muted),
      ],
    );
  }
}
