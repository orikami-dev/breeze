/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/l10n/routines_strings.dart';
import 'package:musify/ongaku/ongaku_routes.dart' show PushPageBuilder;
import 'package:musify/ongaku/routines/routine_links.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/utilities/flutter_toast.dart';

/// Breeze 2.5: Paramètres > Lecture > « Commandes vocales et routines ».
const breezeRoutinesPath = '/settings/routines';

List<GoRoute> breezeRoutinesRoutes(PushPageBuilder pushPage) => [
  GoRoute(
    path: 'routines',
    pageBuilder: (context, state) =>
        pushPage(child: const BreezeRoutinesPage(), state: state),
  ),
];

/// Search words of the settings row (for `OndeaSettingsItem.terms`).
List<String> breezeRoutinesTerms(BuildContext context) {
  final s = RoutinesStrings.of(context);
  return [
    s.title,
    s.entryDescription,
    'routines',
    'raccourcis',
    'shortcuts',
    'Google Assistant',
    'Assistant Google',
    'Gemini',
    'Bixby',
    'Modes et routines',
    'voix',
    'voice',
    'Tasker',
  ];
}

/// The row of the Lecture section.
Widget breezeRoutinesEntry(BuildContext context) {
  final s = RoutinesStrings.of(context);
  return OngakuSettingsRow(
    title: s.title,
    description: s.entryDescription,
    icon: Icons.record_voice_over_rounded,
    onTap: () => context.push(breezeRoutinesPath),
  );
}

const _tint = Color(0xFF5856D6);

/// The links, each with « Copier », then three lines on where to use them.
class BreezeRoutinesPage extends StatelessWidget {
  const BreezeRoutinesPage({super.key});

  static IconData _icon(BreezeLink link) => switch (link) {
    BreezePlayLink(target: BreezePlayTarget.favorites) => Icons.star_rounded,
    BreezePlayLink(target: BreezePlayTarget.mix) => Icons.auto_awesome_rounded,
    BreezePlayLink(target: BreezePlayTarget.offline) => Icons.radio_rounded,
    BreezePlaylistLink() => Icons.queue_music_rounded,
    BreezeControlLink(command: BreezeControl.play) => Icons.play_arrow_rounded,
    BreezeControlLink(command: BreezeControl.pause) => Icons.pause_rounded,
    BreezeControlLink(command: BreezeControl.next) => Icons.skip_next_rounded,
    BreezeControlLink(command: BreezeControl.previous) =>
      Icons.skip_previous_rounded,
    BreezeSleepLink() => Icons.bedtime_rounded,
  };

  Future<void> _copy(BuildContext context, String uri) async {
    await Clipboard.setData(ClipboardData(text: uri));
    if (context.mounted) showToast(context, RoutinesStrings.of(context).copied);
  }

  Widget _row(BuildContext context, BreezeLink link, String label) {
    final s = RoutinesStrings.of(context);
    final uri = link.uri;
    return Semantics(
      label: '$label, $uri',
      excludeSemantics: true,
      child: OngakuSettingsRow(
        title: label,
        description: uri,
        icon: _icon(link),
        onLongPress: () => _copy(context, uri),
        trailing: TextButton(
          onPressed: () => _copy(context, uri),
          child: Text(s.copy, semanticsLabel: '${s.copy} $label'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = RoutinesStrings.of(context);
    final margin = ongakuPageMargin(context);
    final colorScheme = Theme.of(context).colorScheme;
    final muted = TextStyle(
      fontSize: 13.5,
      height: 1.35,
      color: colorScheme.onSurface.withValues(alpha: 0.65),
    );
    final playlist = BreezePlaylistLink(s.playlistName);
    return Scaffold(
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        slivers: [
          SliverToBoxAdapter(
            child: OngakuLargeTitle(title: s.pageTitle, showBack: true),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(margin, 12, margin, 32),
            sliver: SliverToBoxAdapter(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
                        child: Text(s.intro, style: muted),
                      ),
                      OngakuSettingsGroup(
                        title: s.groupLinks,
                        tint: _tint,
                        children: [
                          for (final link in breezeListedLinks)
                            _row(context, link, s.label(link)),
                          _row(context, playlist, s.playlist),
                        ],
                      ),
                      OngakuSettingsGroup(
                        title: s.groupHow,
                        tint: _tint,
                        children: [
                          for (final (icon, text) in [
                            (Icons.phone_android_rounded, s.howSamsung),
                            (Icons.mic_rounded, s.howAssistant),
                            (Icons.link_rounded, s.howApps),
                          ])
                            OngakuSettingsRow(title: text, icon: icon),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
