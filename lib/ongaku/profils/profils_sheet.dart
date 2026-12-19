/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/harmonie/glass_parts.dart';
import 'package:musify/ongaku/harmonie/glass_sheet.dart';
import 'package:musify/ongaku/l10n/ongaku_strings.dart';
import 'package:musify/ongaku/l10n/profils_strings.dart';
import 'package:musify/ongaku/profils/profil.dart';
import 'package:musify/ongaku/profils/profils_engine.dart';
import 'package:musify/ongaku/profils/profils_service.dart';
import 'package:musify/ongaku/tv/tv_focus.dart' show BreezeTvFocusable;
import 'package:musify/ongaku/widgets/glass_motion.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/utilities/flutter_toast.dart';

/// Breeze 3.0 « Profils »: the round avatar next to Home's title (in place
/// of the « Vous » clock), the sheet that lists the profiles and switches,
/// and the sheet that adds or edits one.

/// A profile's round picture: its emoji, or its initial, on its colour.
class BreezeProfilAvatar extends StatelessWidget {
  const BreezeProfilAvatar({super.key, required this.profil, this.size = 44});

  final BreezeProfil profil;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = Color(
      profilColors[profil.color.clamp(0, profilColors.length - 1)],
    );
    final emoji = profil.emoji.isNotEmpty;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color.lerp(color, Colors.white, 0.18)!, color],
          ),
        ),
        child: FittedBox(
          child: Padding(
            padding: EdgeInsets.all(size * 0.18),
            child: Text(
              profil.badge,
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                fontFamily: emoji ? null : 'Inter',
                fontSize: size * (emoji ? 0.5 : 0.44),
                height: 1,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// « Vous »: the profile in use, next to Home's title. Opens the profiles
/// sheet (the listening statistics are one row of it).
class BreezeProfilButton extends StatelessWidget {
  const BreezeProfilButton({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = ProfilsStrings.of(context);
    return ValueListenableBuilder<ProfilsRegistry?>(
      valueListenable: BreezeProfils.registry,
      builder: (context, registry, _) {
        final profil = registry?.current;
        final label = profil == null
            ? strings.button
            : '${strings.button}, ${profil.name}';
        return Tooltip(
          message: strings.button,
          child: Semantics(
            button: true,
            label: label,
            child: Builder(
              builder: (anchor) => OngakuPressable(
                key: const ValueKey('breeze-profil-button'),
                onTap: () {
                  HapticFeedback.selectionClick().ignore();
                  unawaited(showBreezeProfilsSheet(context, anchor: anchor));
                },
                child: profil == null
                    ? const _PlainYou()
                    : BreezeProfilAvatar(profil: profil),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PlainYou extends StatelessWidget {
  const _PlainYou();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: colorScheme.primary.withValues(alpha: 0.16),
      ),
      child: Icon(
        FluentIcons.person_24_regular,
        size: 24,
        color: colorScheme.primary,
      ),
    );
  }
}

/// The profiles: tap one to switch, the pencil to edit it.
Future<void> showBreezeProfilsSheet(
  BuildContext context, {
  BuildContext? anchor,
}) => showOndeaGlassSheet<void>(
  context,
  anchor: anchor,
  builder: (sheetContext) => _ProfilsSheet(host: context),
);

class _ProfilsSheet extends StatelessWidget {
  const _ProfilsSheet({required this.host});

  /// The page the sheet opened from: it stays when the sheet closes.
  final BuildContext host;

  @override
  Widget build(BuildContext context) {
    final strings = ProfilsStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder<ProfilsRegistry?>(
      valueListenable: BreezeProfils.registry,
      builder: (context, registry, _) {
        final profiles = registry?.profiles ?? const <BreezeProfil>[];
        final full = profiles.length >= BreezeProfil.maxCount;
        return Column(
          key: const ValueKey('breeze-profils-sheet'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OndeaSheetTitle(strings.title),
            OndeaMenuList(
              children: [
                for (final profil in profiles)
                  _ProfilRow(
                    profil: profil,
                    inUse: profil.id == registry?.active,
                    onTap: () => _switch(context, profil),
                    onEdit: () => _edit(context, profil),
                  ),
                OndeaMenuRow(
                  key: const ValueKey('breeze-profil-add'),
                  icon: FluentIcons.person_add_24_regular,
                  label: strings.add,
                  subtitle: full ? strings.full : null,
                  onTap: full ? null : () => _add(context),
                ),
                OndeaMenuRow(
                  key: const ValueKey('breeze-profil-stats'),
                  icon: FluentIcons.clock_24_regular,
                  label: OngakuStrings.of(context).statsTitle,
                  onTap: () {
                    Navigator.of(context).pop();
                    if (host.mounted) unawaited(host.push('/home/you'));
                  },
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 10, 6, 2),
              child: Text(
                strings.note,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.3,
                  color: colorScheme.onSurface.withValues(alpha: 0.6),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _switch(BuildContext sheet, BreezeProfil profil) async {
    final strings = ProfilsStrings.of(sheet);
    if (profil.id == BreezeProfils.registry.value?.active) {
      Navigator.of(sheet).pop();
      return;
    }
    final block = BreezeProfils.switchBlock();
    if (block != null) {
      showToast(sheet, _blockText(strings, block));
      return;
    }
    Navigator.of(sheet).pop();
    if (!host.mounted) return;
    unawaited(
      showOndeaDialog<void>(
        context: host,
        barrierDismissible: false,
        builder: (_) => const _SwitchingDialog(),
      ),
    );
    try {
      final refused = await BreezeProfils.switchTo(host, profil.id);
      if (!host.mounted) return;
      showToast(
        host,
        refused == null
            ? strings.switched(profil.name)
            : _blockText(strings, refused),
      );
    } catch (_) {
      if (host.mounted) showToast(host, strings.failed);
    }
  }

  void _add(BuildContext sheet) {
    Navigator.of(sheet).pop();
    if (host.mounted) unawaited(showBreezeProfilEditor(host));
  }

  void _edit(BuildContext sheet, BreezeProfil profil) {
    Navigator.of(sheet).pop();
    if (host.mounted) unawaited(showBreezeProfilEditor(host, profil: profil));
  }
}

String _blockText(ProfilsStrings strings, ProfilSwitchBlock block) =>
    switch (block) {
      ProfilSwitchBlock.guest => strings.blockedGuest,
      ProfilSwitchBlock.downloads => strings.blockedDownloads,
      ProfilSwitchBlock.busy => strings.blockedBusy,
    };

class _ProfilRow extends StatelessWidget {
  const _ProfilRow({
    required this.profil,
    required this.inUse,
    required this.onTap,
    required this.onEdit,
  });

  final BreezeProfil profil;
  final bool inUse;
  final VoidCallback onTap;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final strings = ProfilsStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: inUse,
      child: InkWell(
        key: ValueKey('breeze-profil-${profil.id}'),
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          HapticFeedback.selectionClick().ignore();
          onTap();
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 6, 0, 6),
            child: Row(
              children: [
                BreezeProfilAvatar(profil: profil, size: 38),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        profil.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 15.5,
                          fontWeight: inUse ? FontWeight.w700 : FontWeight.w500,
                          color: colorScheme.onSurface,
                        ),
                      ),
                      if (inUse)
                        Text(
                          strings.current,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: colorScheme.primary,
                          ),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  key: ValueKey('breeze-profil-edit-${profil.id}'),
                  tooltip: strings.edit,
                  onPressed: onEdit,
                  icon: Icon(
                    FluentIcons.edit_24_regular,
                    size: 20,
                    color: colorScheme.onSurface.withValues(alpha: 0.7),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Shown while the profiles change places; closes itself.
class _SwitchingDialog extends StatefulWidget {
  const _SwitchingDialog();

  @override
  State<_SwitchingDialog> createState() => _SwitchingDialogState();
}

class _SwitchingDialogState extends State<_SwitchingDialog> {
  @override
  void initState() {
    super.initState();
    BreezeProfils.switching.addListener(_changed);
    // The switch may already be over (a refusal).
    WidgetsBinding.instance.addPostFrameCallback((_) => _changed());
  }

  @override
  void dispose() {
    BreezeProfils.switching.removeListener(_changed);
    super.dispose();
  }

  bool _closed = false;

  void _changed() {
    if (_closed || BreezeProfils.switching.value || !mounted) return;
    _closed = true;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final strings = ProfilsStrings.of(context);
    return Dialog(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.4),
            ),
            const SizedBox(width: 16),
            Flexible(
              child: Text(
                strings.switching,
                style: const TextStyle(fontSize: 15),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Adds a profile, or edits [profil]: name, colour, picture; deletes it
/// (not the one in use).
Future<void> showBreezeProfilEditor(
  BuildContext context, {
  BreezeProfil? profil,
}) => showOndeaGlassSheet<void>(
  context,
  builder: (sheetContext) => _ProfilEditor(host: context, profil: profil),
);

class _ProfilEditor extends StatefulWidget {
  const _ProfilEditor({required this.host, this.profil});

  final BuildContext host;
  final BreezeProfil? profil;

  @override
  State<_ProfilEditor> createState() => _ProfilEditorState();
}

class _ProfilEditorState extends State<_ProfilEditor> {
  late final _name = TextEditingController(text: widget.profil?.name ?? '');
  late int _color =
      widget.profil?.color ??
      (BreezeProfils.registry.value?.profiles.length ?? 0) %
          profilColors.length;
  late String _emoji = widget.profil?.emoji ?? '';
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  BreezeProfil get _preview => BreezeProfil(
    id: widget.profil?.id ?? 'new',
    name: cleanProfilName(_name.text).isEmpty ? '?' : _name.text,
    color: _color,
    emoji: _emoji,
  );

  Future<void> _save() async {
    final name = cleanProfilName(_name.text);
    if (name.isEmpty || _saving) return;
    setState(() => _saving = true);
    final existing = widget.profil;
    if (existing == null) {
      await BreezeProfils.add(name: name, color: _color, emoji: _emoji);
    } else {
      await BreezeProfils.update(
        existing.id,
        name: name,
        color: _color,
        emoji: _emoji,
      );
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final profil = widget.profil;
    if (profil == null) return;
    final strings = ProfilsStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final confirmed = await showOndeaDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: Icon(FluentIcons.delete_24_regular, color: colorScheme.error),
        title: Text(strings.deleteQuestion(profil.name)),
        content: Text(strings.deleteBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(strings.cancel),
          ),
          FilledButton(
            key: const ValueKey('breeze-profil-delete-confirm'),
            style: FilledButton.styleFrom(
              backgroundColor: colorScheme.error,
              foregroundColor: colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(strings.delete),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await BreezeProfils.delete(profil.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final strings = ProfilsStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final editing = widget.profil;
    final inUse =
        editing != null && editing.id == BreezeProfils.registry.value?.active;
    final label = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      color: colorScheme.onSurface.withValues(alpha: 0.7),
    );
    return Column(
      key: const ValueKey('breeze-profil-editor'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OndeaSheetTitle(editing == null ? strings.add : strings.edit),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            children: [
              BreezeProfilAvatar(profil: _preview, size: 52),
              const SizedBox(width: 14),
              Expanded(
                child: TextField(
                  key: const ValueKey('breeze-profil-name'),
                  controller: _name,
                  autofocus: editing == null,
                  maxLength: BreezeProfil.maxName,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.done,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _save(),
                  decoration: InputDecoration(
                    labelText: strings.name,
                    counterText: '',
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 16, 6, 8),
          child: Text(strings.color, style: label),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (var i = 0; i < profilColors.length; i++)
                _Swatch(
                  key: ValueKey('breeze-profil-color-$i'),
                  color: Color(profilColors[i]),
                  selected: i == _color,
                  onTap: () => setState(() => _color = i),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 16, 6, 8),
          child: Text(strings.emoji, style: label),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _EmojiChoice(
                key: const ValueKey('breeze-profil-emoji-none'),
                text: strings.initial,
                selected: _emoji.isEmpty,
                onTap: () => setState(() => _emoji = ''),
              ),
              for (final emoji in profilEmojis)
                _EmojiChoice(
                  text: emoji,
                  emoji: true,
                  selected: emoji == _emoji,
                  onTap: () => setState(() => _emoji = emoji),
                ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        FilledButton(
          key: const ValueKey('breeze-profil-save'),
          style: FilledButton.styleFrom(
            backgroundColor: colorScheme.primary,
            foregroundColor: colorScheme.onPrimary,
            minimumSize: const Size.fromHeight(48),
            shape: const StadiumBorder(),
            textStyle: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          onPressed: cleanProfilName(_name.text).isEmpty || _saving
              ? null
              : _save,
          child: Text(editing == null ? strings.create : strings.save),
        ),
        if (editing != null) ...[
          const SizedBox(height: 6),
          if (inUse)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
              child: Text(
                strings.deleteActive,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  color: colorScheme.onSurface.withValues(alpha: 0.55),
                ),
              ),
            )
          else
            TextButton(
              key: const ValueKey('breeze-profil-delete'),
              style: TextButton.styleFrom(
                foregroundColor: colorScheme.error,
                minimumSize: const Size.fromHeight(44),
              ),
              onPressed: _delete,
              child: Text(strings.delete),
            ),
        ],
      ],
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    super.key,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ring = Theme.of(context).colorScheme.onSurface;
    // Breeze 3.1.1: a remote stop on a TV (OK picks the colour).
    return Semantics(
      button: true,
      selected: selected,
      child: BreezeTvFocusable(
        onTap: onTap,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            width: 36,
            height: 36,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? ring : Colors.transparent,
                width: 2,
              ),
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(shape: BoxShape.circle, color: color),
            ),
          ),
        ),
      ),
    );
  }
}

class _EmojiChoice extends StatelessWidget {
  const _EmojiChoice({
    super.key,
    required this.text,
    required this.selected,
    required this.onTap,
    this.emoji = false,
  });

  final String text;
  final bool selected;
  final bool emoji;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected
            ? colorScheme.primary.withValues(alpha: 0.18)
            : ondeaGlassFill(context, strength: 0.6),
        shape: StadiumBorder(
          side: BorderSide(
            color: selected ? colorScheme.primary : ondeaGlassHairline(context),
            width: selected ? 1.4 : 0.6,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 40, minHeight: 36),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Center(
                widthFactor: 1,
                child: Text(
                  text,
                  style: TextStyle(
                    fontSize: emoji ? 18 : 13.5,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Words the settings search finds the row by.
List<String> breezeProfilsSettingsTerms(BuildContext context) {
  final strings = ProfilsStrings.of(context);
  return [strings.title, strings.settingsDesc, ...strings.terms];
}

/// « Profils », the settings row: opens the same sheet as the avatar.
Widget breezeProfilsSettingsEntry(BuildContext context) =>
    const _ProfilsSettingsRow();

class _ProfilsSettingsRow extends StatelessWidget {
  const _ProfilsSettingsRow();

  @override
  Widget build(BuildContext context) {
    final strings = ProfilsStrings.of(context);
    return ValueListenableBuilder<ProfilsRegistry?>(
      valueListenable: BreezeProfils.registry,
      builder: (context, registry, _) => Builder(
        builder: (anchor) => OngakuSettingsRow(
          key: const ValueKey('breeze-profils-row'),
          title: strings.title,
          icon: FluentIcons.people_24_regular,
          description: registry == null || registry.profiles.length < 2
              ? strings.settingsDesc
              : strings.settingsCount(
                  registry.profiles.length,
                  registry.current.name,
                ),
          onTap: () => showBreezeProfilsSheet(context, anchor: anchor),
        ),
      ),
    );
  }
}
