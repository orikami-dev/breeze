/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageRoute;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/catalogues/catalogue_keys.dart';
import 'package:musify/ongaku/catalogues/catalogue_models.dart';
import 'package:musify/ongaku/catalogues/catalogue_settings.dart';
import 'package:musify/ongaku/catalogues/catalogue_widgets.dart';
import 'package:musify/ongaku/catalogues/free_music.dart';
import 'package:musify/ongaku/catalogues/jamendo_client.dart';
import 'package:musify/ongaku/l10n/catalogue_strings.dart';
import 'package:musify/ongaku/widgets/ongaku_key_editor.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';

/// Words that find the « Musique libre » row in the settings search.
List<String> freeMusicSettingsTerms(BuildContext context) => [
  CatalogueStrings.of(context).freeMusic,
  'musique libre',
  'free music',
  'creative commons',
  for (final c in FreeMusicSettings.offered) c.label,
];

/// Settings > Sources: the « Musique libre » row; it opens a page with
/// one switch per catalogue and the Jamendo Client ID.
Widget freeMusicSettingsEntry(BuildContext context) =>
    const FreeMusicSettingsRow();

class FreeMusicSettingsRow extends StatelessWidget {
  const FreeMusicSettingsRow({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = CatalogueStrings.of(context);
    return ListenableBuilder(
      listenable: FreeMusicSettings.changes,
      builder: (context, _) {
        final on = FreeMusicSettings.enabled;
        return OngakuSettingsRow(
          key: const ValueKey('ondea-free-music-settings'),
          title: strings.freeMusic,
          icon: FluentIcons.music_note_2_24_regular,
          description: on.isEmpty
              ? strings.off
              : on.map((c) => c.label).join(', '),
          onTap: () => Navigator.of(context).push(
            CupertinoPageRoute<void>(
              builder: (_) => const FreeMusicSettingsPage(),
            ),
          ),
        );
      },
    );
  }
}

/// Settings > Sources > Musique libre: one switch per catalogue the app
/// offers, then Jamendo's Client ID (Jamendo shows up once it is saved).
class FreeMusicSettingsPage extends StatelessWidget {
  const FreeMusicSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = CatalogueStrings.of(context);
    final margin = ongakuPageMargin(context);
    return Scaffold(
      body: ListenableBuilder(
        listenable: FreeMusicSettings.changes,
        builder: (context, _) => CustomScrollView(
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          slivers: [
            SliverToBoxAdapter(
              child: OngakuLargeTitle(title: strings.freeMusic, showBack: true),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(margin, 16, margin, 0),
              sliver: SliverToBoxAdapter(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: const Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [FreeMusicSwitches(), JamendoKeySettings()],
                    ),
                  ),
                ),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
            const SliverMiniPlayerBottomSpace(),
          ],
        ),
      ),
    );
  }
}

/// One switch per catalogue the app offers (Jamendo needs a client id).
class FreeMusicSwitches extends StatelessWidget {
  const FreeMusicSwitches({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = CatalogueStrings.of(context);
    return ListenableBuilder(
      listenable: FreeMusicSettings.changes,
      builder: (context, _) => OngakuSettingsGroup(
        title: '',
        tint: catalogueColors(FreeCatalogue.audius).first,
        children: [
          for (final catalogue in FreeMusicSettings.offered)
            OngakuSettingsRow(
              key: ValueKey('ondea-free-switch-${catalogue.id}'),
              title: catalogue.label,
              icon: FluentIcons.music_note_2_24_regular,
              iconColor: catalogueColors(catalogue).first,
              description: catalogueAbout(strings, catalogue),
              trailing: Switch(
                value: FreeMusicSettings.switchOf(catalogue).value,
                onChanged: (v) => FreeMusicSettings.setEnabled(catalogue, v),
              ),
              onTap: () => FreeMusicSettings.setEnabled(
                catalogue,
                !FreeMusicSettings.switchOf(catalogue).value,
              ),
            ),
        ],
      ),
    );
  }
}

/// Jamendo's Client ID: the editor (help, link, field, « Tester »,
/// « Enregistrer ») until one is saved, then the masked id with
/// « Modifier » and « Supprimer ».
class JamendoKeySettings extends StatefulWidget {
  const JamendoKeySettings({super.key});

  @override
  State<JamendoKeySettings> createState() => _JamendoKeySettingsState();
}

class _JamendoKeySettingsState extends State<JamendoKeySettings> {
  bool _editing = false;

  String? _message(CatalogueStrings strings, JamendoIdCheck check) =>
      switch (check) {
        JamendoIdCheck.ok => null,
        JamendoIdCheck.invalid => strings.keyInvalid,
        JamendoIdCheck.refused => strings.keyRefused,
        JamendoIdCheck.busy => strings.keyBusy,
        JamendoIdCheck.network => strings.keyNetwork,
      };

  Future<String?> _test(List<String> values) async {
    final strings = CatalogueStrings.of(context);
    final check = await FreeMusic.instance.jamendo.checkClientId(values.first);
    return _message(strings, check);
  }

  Future<String?> _save(List<String> values) async {
    final strings = CatalogueStrings.of(context);
    final check = await FreeMusic.instance.jamendo.checkClientId(values.first);
    if (check != JamendoIdCheck.ok) return _message(strings, check);
    await CatalogueKeys.saveJamendo(values.first);
    if (mounted) setState(() => _editing = false);
    return null;
  }

  Future<void> _remove() async {
    final strings = CatalogueStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(strings.keyRemoveQuestion),
        content: Text(strings.keyRemoveBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(strings.keyCancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colorScheme.error,
              foregroundColor: colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(strings.keyRemove),
          ),
        ],
      ),
    );
    if (confirmed == true) await CatalogueKeys.removeJamendo();
  }

  @override
  Widget build(BuildContext context) {
    final strings = CatalogueStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder<String?>(
      valueListenable: CatalogueKeys.jamendoUserId,
      builder: (context, saved, _) {
        final hasBuildId = jamendoBuildClientId.isNotEmpty;
        final showEditor = _editing || (saved == null && !hasBuildId);
        return OngakuSettingsGroup(
          title: FreeCatalogue.jamendo.label,
          tint: catalogueColors(FreeCatalogue.jamendo).first,
          children: [
            if (showEditor)
              OngakuKeyEditor(
                key: const ValueKey('ondea-jamendo-key-editor'),
                help: strings.jamendoKeyHelp,
                linkLabel: strings.jamendoKeyLink,
                linkUrl: jamendoDevPortalUrl,
                fields: [
                  OngakuKeyField(
                    label: strings.clientId,
                    id: 'jamendo',
                    maxLength: 64,
                  ),
                ],
                labels: OngakuKeyEditorLabels(
                  test: strings.keyTest,
                  save: strings.keySave,
                  cancel: strings.keyCancel,
                ),
                okText: strings.keyValid,
                onTest: _test,
                onSave: _save,
                onCancel: saved != null || hasBuildId
                    ? () => setState(() => _editing = false)
                    : null,
              )
            else ...[
              OngakuSettingsRow(
                key: const ValueKey('ondea-jamendo-key'),
                title: strings.clientId,
                icon: Icons.key_rounded,
                description: saved == null
                    ? strings.keyBuild
                    : maskApiKey(saved),
                trailing: _action(context, strings.keyEdit),
                onTap: () => setState(() => _editing = true),
              ),
              if (saved != null)
                OngakuSettingsRow(
                  key: const ValueKey('ondea-jamendo-key-remove'),
                  title: strings.keyRemove,
                  icon: Icons.delete_outline_rounded,
                  textColor: colorScheme.error,
                  onTap: _remove,
                ),
            ],
          ],
        );
      },
    );
  }

  Widget _action(BuildContext context, String text) => Text(
    text,
    style: TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w600,
      color: Theme.of(context).colorScheme.primary,
    ),
  );
}
