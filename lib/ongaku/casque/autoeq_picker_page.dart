/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.5 « Égaliseur automatique »: the model picker of one device.
/// A search in the bundled list (nothing leaves the phone while typing),
/// the model its Bluetooth name suggests first, « Aucun profil », and
/// AutoEq's credit. Only the chosen model's file is fetched.
library;

import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/casque/audio_device.dart';
import 'package:musify/ongaku/casque/autoeq_client.dart';
import 'package:musify/ongaku/casque/autoeq_index.dart';
import 'package:musify/ongaku/casque/autoeq_library.dart';
import 'package:musify/ongaku/casque/casque_store.dart';
import 'package:musify/ongaku/casque/casque_widgets.dart';
import 'package:musify/ongaku/l10n/casque_strings.dart';
import 'package:musify/ongaku/search/search_field.dart';
import 'package:musify/ongaku/sound/ondea_sound_page.dart' show ondeaSoundTint;
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';

class BreezeAutoEqPickerPage extends StatefulWidget {
  const BreezeAutoEqPickerPage({super.key, required this.id});

  /// The device's output id.
  final String id;

  @override
  State<BreezeAutoEqPickerPage> createState() => _BreezeAutoEqPickerPageState();
}

class _BreezeAutoEqPickerPageState extends State<BreezeAutoEqPickerPage> {
  final _query = TextEditingController();
  List<AutoEqEntry> _entries = const [];
  bool _loading = true;
  AutoEqEntry? _fetching;
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final entries = await AutoEqLibrary.entries();
    if (!mounted) return;
    setState(() {
      _entries = entries;
      _loading = false;
    });
  }

  Future<void> _refresh() async {
    if (_refreshing) return;
    final strings = CasqueStrings.of(context);
    setState(() => _refreshing = true);
    try {
      final entries = await AutoEqLibrary.refresh();
      if (!mounted) return;
      setState(() => _entries = entries);
      showToast(context, strings.listRefreshed);
    } on AutoEqException {
      if (mounted) {
        showToast(
          context,
          strings.listFailed,
          icon: Icons.error_outline_rounded,
        );
      }
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<void> _choose(AutoEqEntry entry) async {
    if (_fetching != null) return;
    setState(() => _fetching = entry);
    final applied = await breezeApplyModel(context, widget.id, entry);
    if (!mounted) return;
    setState(() => _fetching = null);
    if (applied && context.canPop()) context.pop();
  }

  void _removeProfile() {
    casqueUpdateDevice(widget.id, (d) => d.copyWith(clearProfile: true));
    if (context.canPop()) context.pop();
  }

  Widget _row(
    CasqueStrings strings,
    AutoEqEntry entry,
    DeviceProfile? profile,
  ) {
    final current =
        profile != null &&
        profile.model == entry.name &&
        profile.folder == entry.folder;
    final fetching = _fetching == entry;
    return OngakuSettingsRow(
      key: ValueKey('casque-model-${entry.folder}/${entry.name}'),
      title: entry.name,
      description: '${strings.form(entry.form)} · ${entry.source}',
      icon: entry.form == AutoEqForm.overEar
          ? Icons.headphones_rounded
          : Icons.earbuds_rounded,
      onTap: () => unawaited(_choose(entry)),
      trailing: fetching
          ? const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            )
          : current
          ? Icon(
              Icons.check_rounded,
              color: Theme.of(context).colorScheme.primary,
            )
          : const SizedBox.shrink(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = CasqueStrings.of(context);
    final margin = ongakuPageMargin(context);
    final muted = Theme.of(context).colorScheme.onSurface;
    return Scaffold(
      body: ValueListenableBuilder<Map<String, CasqueDevice>>(
        valueListenable: casqueDevices,
        builder: (context, devices, _) {
          final device = devices[widget.id];
          final profile = device?.profile;
          return ValueListenableBuilder<TextEditingValue>(
            valueListenable: _query,
            builder: (context, query, _) {
              final text = query.text.trim();
              // Typed nothing yet: the model the device's name suggests.
              final suggested = text.isEmpty && device != null
                  ? matchAutoEqModel(device.name, _entries)
                  : null;
              final results = text.isEmpty
                  ? <AutoEqEntry>[
                      if (suggested != null &&
                          (suggested.name != profile?.model ||
                              suggested.folder != profile?.folder))
                        suggested,
                    ]
                  : searchAutoEq(_entries, text);
              return CustomScrollView(
                physics: const BouncingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  SliverToBoxAdapter(
                    child: OngakuLargeTitle(
                      title: strings.pickerTitle,
                      showBack: true,
                      trailing: OngakuCircleButton(
                        icon: Icons.refresh_rounded,
                        tooltip: strings.refreshList,
                        onTap: () => unawaited(_refresh()),
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(margin, 12, margin, 0),
                    sliver: SliverList.list(
                      children: [
                        OndeaSearchField(
                          key: const ValueKey('casque-model-search'),
                          controller: _query,
                          hint: strings.searchHint,
                        ),
                        const SizedBox(height: 18),
                        if (profile != null && text.isEmpty)
                          OngakuSettingsGroup(
                            title: '',
                            tint: ondeaSoundTint,
                            children: [
                              _row(
                                strings,
                                AutoEqEntry(
                                  name: profile.model,
                                  folder: profile.folder,
                                ),
                                profile,
                              ),
                              OngakuSettingsRow(
                                key: const ValueKey('casque-model-none'),
                                title: strings.noProfile,
                                icon: Icons.block_rounded,
                                trailing: const SizedBox.shrink(),
                                onTap: _removeProfile,
                              ),
                            ],
                          ),
                        if (_loading || _refreshing)
                          const Padding(
                            padding: EdgeInsets.all(32),
                            child: Center(child: CircularProgressIndicator()),
                          )
                        else if (results.isNotEmpty)
                          OngakuSettingsGroup(
                            title: text.isEmpty ? strings.proposalTitle : '',
                            tint: ondeaSoundTint,
                            children: [
                              for (final entry in results)
                                _row(strings, entry, profile),
                            ],
                          )
                        else if (text.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                            child: Text(
                              strings.noModel,
                              style: TextStyle(
                                fontSize: 15,
                                color: muted.withValues(alpha: 0.6),
                              ),
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                          child: Text(
                            strings.credit,
                            key: const ValueKey('casque-autoeq-credit'),
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.35,
                              color: muted.withValues(alpha: 0.55),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SliverToBoxAdapter(child: SizedBox(height: 24)),
                  const SliverMiniPlayerBottomSpace(),
                ],
              );
            },
          );
        },
      ),
    );
  }
}
