/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.5: Settings > Son > Appareils audio, and the page of one
/// device (what plays when it connects, its profile, forget it).
library;

import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/casque/audio_device.dart';
import 'package:musify/ongaku/casque/casque_binding.dart';
import 'package:musify/ongaku/casque/casque_store.dart';
import 'package:musify/ongaku/casque/casque_widgets.dart';
import 'package:musify/ongaku/casque/connect_player.dart';
import 'package:musify/ongaku/harmonie/glass_parts.dart';
import 'package:musify/ongaku/harmonie/glass_sheet.dart';
import 'package:musify/ongaku/l10n/casque_strings.dart';
import 'package:musify/ongaku/l10n/reveil_strings.dart';
import 'package:musify/ongaku/reveil/reveil_service.dart';
import 'package:musify/ongaku/sound/ondea_sound_page.dart' show ondeaSoundTint;
import 'package:musify/ongaku/sound/sound_engine.dart';
import 'package:musify/ongaku/widgets/glass_motion.dart' show showOndeaDialog;
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';
import 'package:ongaku_sound/ongaku_sound.dart';

Color _muted(BuildContext context, [double alpha = 0.55]) =>
    Theme.of(context).colorScheme.onSurface.withValues(alpha: alpha);

/// A value before a row's chevron, cut rather than pushing the title out.
class _Value extends StatelessWidget {
  const _Value(this.text, {this.chevron = true});

  final String text;
  final bool chevron;

  @override
  Widget build(BuildContext context) {
    final muted = _muted(context, 0.5);
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: MediaQuery.sizeOf(context).width * 0.34,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              text,
              maxLines: 2,
              textAlign: TextAlign.end,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 15, color: muted),
            ),
          ),
          if (chevron)
            Icon(Icons.chevron_right_rounded, size: 22, color: muted),
        ],
      ),
    );
  }
}

class _Page extends StatelessWidget {
  const _Page({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final margin = ongakuPageMargin(context);
    return Scaffold(
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        slivers: [
          SliverToBoxAdapter(
            child: OngakuLargeTitle(title: title, showBack: true),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(margin, 16, margin, 0),
            sliver: SliverList.list(children: children),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
          const SliverMiniPlayerBottomSpace(),
        ],
      ),
    );
  }
}

/// The one sentence before Android's permission. True: « Continuer ».
Future<bool> showBreezeBluetoothExplanation(BuildContext context) async {
  final strings = CasqueStrings.of(context);
  final go = await showOndeaDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      icon: Icon(
        Icons.bluetooth_audio_rounded,
        color: Theme.of(dialogContext).colorScheme.primary,
      ),
      title: Text(strings.permissionTitle),
      content: Text(strings.permissionBody, textAlign: TextAlign.center),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(strings.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(strings.continueLabel),
        ),
      ],
    ),
  );
  return go ?? false;
}

/// « Même app fermée »: on only with Android's « Appareils à proximité »,
/// asked here, after one sentence, and nowhere else.
Future<void> breezeToggleBackgroundConnect(
  BuildContext context, {
  required bool on,
}) async {
  if (!on) {
    casqueBackgroundConnect.value = false;
    return;
  }
  final channel = BreezeCasque.channel;
  final strings = CasqueStrings.of(context);
  BreezeCasque.asking = true;
  try {
    var allowed = false;
    try {
      allowed = await channel.bluetoothAllowed();
    } catch (_) {}
    if (!allowed) {
      if (!context.mounted || !await showBreezeBluetoothExplanation(context)) {
        return;
      }
      try {
        allowed = await channel.requestBluetooth();
      } catch (_) {}
    }
    if (allowed) {
      casqueBackgroundConnect.value = true;
    } else if (context.mounted) {
      showToast(
        context,
        strings.permissionDenied,
        icon: Icons.error_outline_rounded,
      );
    }
  } finally {
    BreezeCasque.asking = false;
  }
}

/// What a device does, in a few words, for its row in the list.
String _summary(
  CasqueStrings strings,
  CasqueDevice device, {
  required bool connected,
}) {
  final parts = [
    if (connected) strings.connected,
    if (device.rule.action.plays) strings.ruleLabel(device.rule),
    if (device.activeProfile != null) device.profile!.model,
  ];
  if (parts.isEmpty) {
    return device.type == OutputType.wired ? strings.wired : strings.bluetooth;
  }
  return parts.join(' · ');
}

/// Settings > Son > Appareils audio.
class BreezeAudioDevicesPage extends StatelessWidget {
  const BreezeAudioDevicesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = CasqueStrings.of(context);
    return _Page(
      title: strings.title,
      children: [
        OngakuSettingsGroup(
          title: strings.groupRemoval,
          tint: ondeaSoundTint,
          children: [
            OngakuSettingsRow(
              title: strings.pauseTitle,
              description: strings.pauseDescription,
              icon: Icons.pause_rounded,
              trailing: _Value(strings.always, chevron: false),
            ),
            ValueListenableBuilder<bool>(
              valueListenable: casqueResumeOnReturn,
              builder: (context, on, _) => OngakuSettingsRow(
                title: strings.resumeTitle,
                description: strings.resumeDescription,
                icon: Icons.play_arrow_rounded,
                onTap: () => casqueResumeOnReturn.value = !on,
                trailing: Switch(
                  key: const ValueKey('casque-resume-switch'),
                  value: on,
                  onChanged: (value) => casqueResumeOnReturn.value = value,
                ),
              ),
            ),
          ],
        ),
        ListenableBuilder(
          listenable: Listenable.merge([
            casqueDevices,
            OngakuSoundEngine.route,
          ]),
          builder: (context, _) {
            final connectedId = OngakuSoundEngine.route.value.id;
            final devices = casqueSorted(
              casqueDevices.value,
              connectedId: connectedId,
            );
            return OngakuSettingsGroup(
              title: strings.groupDevices,
              tint: ondeaSoundTint,
              children: [
                if (devices.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      strings.noDevices,
                      style: TextStyle(
                        fontSize: 14.5,
                        height: 1.35,
                        color: _muted(context, 0.7),
                      ),
                    ),
                  ),
                for (final device in devices)
                  OngakuSettingsRow(
                    key: ValueKey('casque-device-${device.id}'),
                    title: strings.deviceName(device.type, device.name),
                    description: _summary(
                      strings,
                      device,
                      connected: device.id == connectedId,
                    ),
                    icon: casqueKindIcon(device.shownKind),
                    onTap: () => context.push(breezeAudioDevicePath(device.id)),
                  ),
              ],
            );
          },
        ),
        OngakuSettingsGroup(
          title: strings.groupConnect,
          tint: ondeaSoundTint,
          children: [
            ValueListenableBuilder<bool>(
              valueListenable: casqueBackgroundConnect,
              builder: (context, on, _) => OngakuSettingsRow(
                title: strings.backgroundTitle,
                description: strings.backgroundDescription,
                icon: Icons.bluetooth_audio_rounded,
                onTap: () =>
                    unawaited(breezeToggleBackgroundConnect(context, on: !on)),
                trailing: Switch(
                  key: const ValueKey('casque-background-switch'),
                  value: on,
                  onChanged: (value) => unawaited(
                    breezeToggleBackgroundConnect(context, on: value),
                  ),
                ),
              ),
            ),
            // Breeze 3.1: Android 12+ may refuse a start with the app
            // closed; the way out, as on the alarm's page (« Autoriser »
            // opens Breeze's page in Android's settings).
            ValueListenableBuilder<bool>(
              valueListenable: BreezeCasque.batteryHint,
              builder: (context, show, _) => !show
                  ? const SizedBox.shrink()
                  : OngakuSettingsRow(
                      key: const ValueKey('casque-battery-hint'),
                      title: strings.batteryTitle,
                      description: strings.batteryBody,
                      icon: Icons.battery_saver_rounded,
                      onTap: () async {
                        await BreezeReveil.channel.openSettings('app');
                        await BreezeCasque.syncBatteryHint();
                      },
                      // « Autoriser », as on the alarm's page; with very
                      // large text the row keeps its width for the words
                      // (the chevron says it opens).
                      trailing: MediaQuery.textScalerOf(context).scale(10) > 13
                          ? null
                          : Text(
                              ReveilStrings.of(context).allow,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                            ),
                    ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Transform.translate(
            offset: const Offset(0, -12),
            child: ValueListenableBuilder<bool>(
              valueListenable: BreezeCasque.batteryHint,
              builder: (context, hint, _) => Text(
                // Breeze 3.1: with the hint, where the setting is, and the
                // alarm's own advice for Samsung phones.
                hint
                    ? '${strings.connectNote}\n\n${strings.batteryNote} '
                          '${ReveilStrings.of(context).tipsBattery}'
                    : strings.connectNote,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.35,
                  color: _muted(context),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// One device: « À la connexion », « Égaliseur automatique », its type,
/// « Oublier ».
class BreezeAudioDevicePage extends StatelessWidget {
  const BreezeAudioDevicePage({super.key, required this.id});

  final String id;

  Future<void> _forget(BuildContext context) async {
    final strings = CasqueStrings.of(context);
    final go = await showOndeaDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(strings.forgetQuestion),
        content: Text(strings.forgetBody, textAlign: TextAlign.center),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(strings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(strings.forget),
          ),
        ],
      ),
    );
    if (go != true || !context.mounted) return;
    // The page first: it shows the device it is about to lose.
    if (context.canPop()) context.pop();
    casqueForgetDevice(id);
    BreezeCasque.clearProposal(id);
  }

  @override
  Widget build(BuildContext context) {
    final strings = CasqueStrings.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([
        casqueDevices,
        OngakuSoundEngine.route,
        OngakuSoundEngine.supported,
        BreezeCasque.proposals,
      ]),
      builder: (context, _) {
        final device = casqueDevices.value[id];
        if (device == null) {
          return _Page(
            title: strings.title,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  strings.unknownDevice,
                  style: TextStyle(color: _muted(context, 0.7)),
                ),
              ),
            ],
          );
        }
        final connected = OngakuSoundEngine.route.value.id == id;
        final proposal = BreezeCasque.proposals.value[id];
        final profile = device.profile;
        final supported = OngakuSoundEngine.supported.value;
        return _Page(
          title: strings.deviceName(device.type, device.name),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
              child: Text(
                [
                  if (device.type == OutputType.wired)
                    strings.wired
                  else
                    strings.bluetooth,
                  if (connected) strings.connected,
                ].join(' · '),
                style: TextStyle(fontSize: 14.5, color: _muted(context, 0.6)),
              ),
            ),
            if (proposal != null && supported)
              OngakuSettingsGroup(
                title: strings.proposalTitle,
                tint: ondeaSoundTint,
                children: [
                  Builder(
                    builder: (rowContext) => OngakuSettingsRow(
                      key: const ValueKey('casque-proposal-row'),
                      title: proposal.name,
                      description: strings.form(proposal.form),
                      icon: Icons.auto_awesome_rounded,
                      onTap: () => unawaited(
                        showBreezeProposalSheet(
                          context,
                          id: id,
                          entry: proposal,
                          anchor: rowContext,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            OngakuSettingsGroup(
              title: '',
              tint: ondeaSoundTint,
              children: [
                Builder(
                  builder: (rowContext) => OngakuSettingsRow(
                    key: const ValueKey('casque-on-connect'),
                    title: strings.onConnect,
                    icon: Icons.play_circle_outline_rounded,
                    trailing: _Value(strings.ruleLabel(device.rule)),
                    onTap: () => unawaited(
                      showOndeaGlassSheet<void>(
                        context,
                        anchor: rowContext,
                        builder: (_) => BreezeConnectRuleSheet(id: id),
                      ),
                    ),
                  ),
                ),
                if (device.rule.canShuffle)
                  OngakuSettingsRow(
                    title: strings.shuffle,
                    icon: Icons.shuffle_rounded,
                    onTap: () => _setShuffle(!device.rule.shuffle),
                    trailing: Switch(
                      key: const ValueKey('casque-shuffle-switch'),
                      value: device.rule.shuffle,
                      onChanged: _setShuffle,
                    ),
                  ),
                OngakuSettingsRow(
                  key: const ValueKey('casque-auto-eq'),
                  title: strings.autoEq,
                  description: !supported
                      ? strings.needsAndroid9
                      : profile?.model,
                  icon: Icons.graphic_eq_rounded,
                  onTap: supported
                      ? () => context.push(breezeAutoEqPickerPath(id))
                      : null,
                  trailing: !supported
                      ? const SizedBox.shrink()
                      : profile == null
                      ? _Value(strings.none)
                      : Switch(
                          key: const ValueKey('casque-profile-switch'),
                          value: profile.enabled,
                          onChanged: (value) => casqueUpdateDevice(
                            id,
                            (d) => d.copyWith(
                              profile: profile.copyWith(enabled: value),
                            ),
                          ),
                        ),
                ),
                Builder(
                  builder: (rowContext) => OngakuSettingsRow(
                    key: const ValueKey('casque-kind'),
                    title: strings.kindTitle,
                    icon: casqueKindIcon(device.shownKind),
                    trailing: _Value(strings.kind(device.shownKind)),
                    onTap: () => unawaited(
                      showOndeaGlassSheet<void>(
                        context,
                        anchor: rowContext,
                        builder: (_) => _KindSheet(id: id),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            OngakuSettingsGroup(
              title: '',
              tint: Theme.of(context).colorScheme.error,
              children: [
                OngakuSettingsRow(
                  key: const ValueKey('casque-forget'),
                  title: strings.forget,
                  icon: Icons.delete_outline_rounded,
                  textColor: Theme.of(context).colorScheme.error,
                  trailing: const SizedBox.shrink(),
                  onTap: () => unawaited(_forget(context)),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  void _setShuffle(bool value) => casqueUpdateDevice(
    id,
    (d) => d.copyWith(rule: d.rule.copyWith(shuffle: value)),
  );
}

/// « À la connexion »: nothing, resume, the favourites, the day's mix, the
/// downloads, or one of the user's playlists (a second list).
class BreezeConnectRuleSheet extends StatefulWidget {
  const BreezeConnectRuleSheet({super.key, required this.id});

  final String id;

  @override
  State<BreezeConnectRuleSheet> createState() => _BreezeConnectRuleSheetState();
}

class _BreezeConnectRuleSheetState extends State<BreezeConnectRuleSheet> {
  bool _playlists = false;

  void _choose(ConnectRule rule) {
    casqueUpdateDevice(
      widget.id,
      (d) => d.copyWith(
        rule: ConnectRule(
          action: rule.action,
          playlistId: rule.playlistId,
          playlistTitle: rule.playlistTitle,
          // The choice made before stays for what can be shuffled.
          shuffle:
              d.rule.shuffle &&
              rule.action != ConnectAction.nothing &&
              rule.action != ConnectAction.resume,
        ),
      ),
    );
    Navigator.of(context).pop();
  }

  static IconData _icon(ConnectAction action) => switch (action) {
    ConnectAction.nothing => Icons.block_rounded,
    ConnectAction.resume => Icons.play_arrow_rounded,
    ConnectAction.playlist => Icons.queue_music_rounded,
    ConnectAction.favorites => Icons.star_rounded,
    ConnectAction.dailyMix => Icons.auto_awesome_rounded,
    ConnectAction.downloads => Icons.download_done_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final strings = CasqueStrings.of(context);
    return ValueListenableBuilder<Map<String, CasqueDevice>>(
      valueListenable: casqueDevices,
      builder: (context, devices, _) {
        final rule = devices[widget.id]?.rule ?? const ConnectRule();
        if (_playlists) {
          final playlists = breezeConnectPlaylists();
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OndeaSheetTitle(strings.choosePlaylist),
              if (playlists.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
                  child: Text(
                    strings.noPlaylists,
                    style: TextStyle(color: _muted(context, 0.7)),
                  ),
                ),
              OndeaMenuList(
                children: [
                  for (final playlist in playlists)
                    OndeaMenuRow(
                      key: ValueKey('casque-playlist-${playlist.id}'),
                      icon: Icons.queue_music_rounded,
                      label: playlist.title,
                      selected:
                          rule.action == ConnectAction.playlist &&
                          rule.playlistId == playlist.id,
                      onTap: () => _choose(
                        ConnectRule(
                          action: ConnectAction.playlist,
                          playlistId: playlist.id,
                          playlistTitle: playlist.title,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OndeaSheetTitle(strings.onConnect),
            OndeaMenuList(
              children: [
                for (final action in const [
                  ConnectAction.nothing,
                  ConnectAction.resume,
                  ConnectAction.favorites,
                  ConnectAction.dailyMix,
                  ConnectAction.downloads,
                ])
                  OndeaMenuRow(
                    key: ValueKey('casque-action-${action.name}'),
                    icon: _icon(action),
                    label: strings.action(action),
                    selected: rule.action == action,
                    onTap: () => _choose(ConnectRule(action: action)),
                  ),
                OndeaMenuRow(
                  key: const ValueKey('casque-action-playlist'),
                  icon: _icon(ConnectAction.playlist),
                  label: strings.choosePlaylist,
                  subtitle: rule.action == ConnectAction.playlist
                      ? rule.playlistTitle
                      : null,
                  selected: rule.action == ConnectAction.playlist,
                  onTap: () => setState(() => _playlists = true),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// Casque, Écouteurs, Enceinte, Voiture.
class _KindSheet extends StatelessWidget {
  const _KindSheet({required this.id});

  final String id;

  @override
  Widget build(BuildContext context) {
    final strings = CasqueStrings.of(context);
    return ValueListenableBuilder<Map<String, CasqueDevice>>(
      valueListenable: casqueDevices,
      builder: (context, devices, _) {
        final current = devices[id]?.shownKind;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OndeaSheetTitle(strings.kindTitle),
            OndeaMenuList(
              children: [
                for (final kind in CasqueKind.values)
                  OndeaMenuRow(
                    key: ValueKey('casque-kind-${kind.name}'),
                    icon: casqueKindIcon(kind),
                    label: strings.kind(kind),
                    selected: kind == current,
                    onTap: () {
                      casqueUpdateDevice(id, (d) => d.copyWith(kind: kind));
                      Navigator.of(context).pop();
                    },
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}
