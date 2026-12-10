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
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/l10n/playlists_strings.dart';
import 'package:musify/ongaku/playlists/library_pool.dart';
import 'package:musify/ongaku/playlists/playlists_store.dart';
import 'package:musify/ongaku/playlists/smart_rules.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';

/// Breeze 2.3: the editor of a smart playlist. A name, ready-made
/// templates (new playlists), the rules as rows of chips (ALL or ANY), the
/// limit and the order, and how many songs it holds now (« 42 titres »).
/// Pops with the saved playlist, or null.
class OndeaSmartEditorPage extends StatefulWidget {
  const OndeaSmartEditorPage({super.key, this.initial, this.pool});

  /// The playlist edited; null for a new one.
  final SmartPlaylist? initial;

  /// The songs counted in the preview ([currentLibraryPool] by default).
  final List<LibrarySong>? pool;

  @override
  State<OndeaSmartEditorPage> createState() => _OndeaSmartEditorPageState();
}

class _OndeaSmartEditorPageState extends State<OndeaSmartEditorPage> {
  late SmartPlaylist _playlist =
      widget.initial ??
      SmartPlaylist(
        id: newSmartPlaylistId(),
        name: '',
        rules: const [SmartRule(SmartField.liked)],
        createdAt: DateTime.now().millisecondsSinceEpoch,
      );
  late final _name = TextEditingController(text: widget.initial?.name ?? '');

  /// One controller per text rule, by position.
  final _texts = <int, TextEditingController>{};

  late final List<LibrarySong> _pool = widget.pool ?? currentLibraryPool();

  bool get _isNew => widget.initial == null;

  @override
  void dispose() {
    _name.dispose();
    for (final c in _texts.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _update(SmartPlaylist next) => setState(() => _playlist = next);

  void _setRule(int index, SmartRule rule) {
    if (_playlist.rules[index].field != rule.field) {
      _texts.remove(index)?.dispose();
    }
    final rules = [..._playlist.rules];
    rules[index] = rule;
    _update(_playlist.copyWith(rules: rules));
  }

  void _removeRule(int index) {
    final rules = [..._playlist.rules]..removeAt(index);
    for (final c in _texts.values) {
      c.dispose();
    }
    _texts.clear();
    _update(_playlist.copyWith(rules: rules));
  }

  void _useTemplate(SmartTemplate template) {
    final strings = PlaylistsStrings.of(context);
    final made = smartTemplate(
      template,
      id: _playlist.id,
      name: strings.template(template),
      createdAt: _playlist.createdAt,
    );
    for (final c in _texts.values) {
      c.dispose();
    }
    _texts.clear();
    _name.text = made.name;
    HapticFeedback.selectionClick().ignore();
    _update(made);
  }

  Future<void> _addRule() async {
    final field = await _pickField(context);
    if (field == null || !mounted) return;
    if (_playlist.rules.length >= smartMaxRules) return;
    _update(
      _playlist.copyWith(rules: [..._playlist.rules, SmartRule.initial(field)]),
    );
  }

  void _save() {
    final strings = PlaylistsStrings.of(context);
    var name = _name.text.trim();
    if (name.isEmpty) name = strings.defaultName;
    if (name.length > 60) name = name.substring(0, 60).trim();
    final saved = _playlist.copyWith(name: name);
    saveSmartPlaylist(saved);
    HapticFeedback.lightImpact().ignore();
    Navigator.of(context).pop(saved);
  }

  @override
  Widget build(BuildContext context) {
    final strings = PlaylistsStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final margin = ongakuPageMargin(context);
    final count = evaluateSmartPlaylist(_playlist, _pool).length;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(margin - 8, 4, margin - 8, 0),
              child: Row(
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    child: Text(strings.cancel),
                  ),
                  Expanded(
                    child: Text(
                      _isNew ? strings.newSmart : strings.editRules,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TextButton(
                    key: const ValueKey('breeze-smart-save'),
                    onPressed: _save,
                    child: Text(
                      strings.save,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  margin,
                  8,
                  margin,
                  40 + MediaQuery.paddingOf(context).bottom,
                ),
                children: [
                  TextField(
                    key: const ValueKey('breeze-smart-name'),
                    controller: _name,
                    maxLength: 60,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      labelText: strings.name,
                      hintText: strings.defaultName,
                      counterText: '',
                    ),
                  ),
                  const SizedBox(height: 14),
                  Center(child: _CountBadge(count: count)),
                  if (_isNew) ...[
                    _Caption(strings.templates),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final t in SmartTemplate.values) ...[
                            ActionChip(
                              key: ValueKey('breeze-smart-template-${t.name}'),
                              avatar: Icon(
                                _templateIcon(t),
                                size: 18,
                                color: colorScheme.primary,
                              ),
                              label: Text(strings.template(t)),
                              onPressed: () => _useTemplate(t),
                            ),
                            const SizedBox(width: 8),
                          ],
                        ],
                      ),
                    ),
                  ],
                  _Caption(strings.rules),
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(value: true, label: Text(strings.matchAll)),
                      ButtonSegment(
                        value: false,
                        label: Text(strings.matchAny),
                      ),
                    ],
                    selected: {_playlist.matchAll},
                    onSelectionChanged: (v) =>
                        _update(_playlist.copyWith(matchAll: v.first)),
                  ),
                  const SizedBox(height: 10),
                  _Card(
                    children: [
                      if (_playlist.rules.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            strings.noRule,
                            style: TextStyle(
                              color: colorScheme.onSurface.withValues(
                                alpha: 0.6,
                              ),
                            ),
                          ),
                        ),
                      for (final (i, rule) in _playlist.rules.indexed)
                        _RuleRow(
                          key: ValueKey('breeze-smart-rule-$i'),
                          rule: rule,
                          text: smartTextFields.contains(rule.field)
                              ? _texts.putIfAbsent(
                                  i,
                                  () => TextEditingController(text: rule.text),
                                )
                              : null,
                          onChanged: (r) => _setRule(i, r),
                          onRemove: () => _removeRule(i),
                        ),
                      if (_playlist.rules.length < smartMaxRules)
                        ListTile(
                          key: const ValueKey('breeze-smart-add-rule'),
                          leading: Icon(
                            Icons.add_circle_rounded,
                            color: colorScheme.primary,
                          ),
                          title: Text(
                            strings.addRule,
                            style: TextStyle(color: colorScheme.primary),
                          ),
                          onTap: _addRule,
                        ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  _Card(
                    children: [
                      ListTile(
                        key: const ValueKey('breeze-smart-limit'),
                        leading: const Icon(Icons.format_list_numbered_rounded),
                        title: Text(strings.limit),
                        trailing: _Value(
                          _playlist.limit == null
                              ? strings.noLimit
                              : strings.songsLimit(_playlist.limit!),
                        ),
                        onTap: () async {
                          final value = await _pickOption<int>(
                            context,
                            strings.limit,
                            [
                              (0, strings.noLimit),
                              for (final n in const [10, 25, 50, 100, 250])
                                (n, strings.songsLimit(n)),
                            ],
                            _playlist.limit ?? 0,
                          );
                          if (value == null) return;
                          _update(
                            _playlist.copyWith(
                              limit: () => value == 0 ? null : value,
                            ),
                          );
                        },
                      ),
                      ListTile(
                        key: const ValueKey('breeze-smart-order'),
                        leading: const Icon(Icons.sort_rounded),
                        title: Text(strings.order),
                        trailing: _Value(strings.orderName(_playlist.order)),
                        onTap: () async {
                          final value = await _pickOption<SmartOrder>(
                            context,
                            strings.order,
                            [
                              for (final o in SmartOrder.values)
                                (o, strings.orderName(o)),
                            ],
                            _playlist.order,
                          );
                          if (value != null) {
                            _update(_playlist.copyWith(order: value));
                          }
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

IconData _templateIcon(SmartTemplate t) => switch (t) {
  SmartTemplate.neverPlayed => Icons.fiber_new_rounded,
  SmartTemplate.mostPlayed => Icons.local_fire_department_rounded,
  SmartTemplate.recentlyAdded => Icons.schedule_rounded,
  SmartTemplate.forgotten => Icons.history_rounded,
};

/// « 42 titres », updated as the rules change.
class _CountBadge extends StatelessWidget {
  const _CountBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return AnimatedContainer(
      duration: OngakuMotion.quick,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: colorScheme.primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        PlaylistsStrings.of(context).songCount(count),
        key: const ValueKey('breeze-smart-count'),
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: colorScheme.primary,
        ),
      ),
    );
  }
}

class _Caption extends StatelessWidget {
  const _Caption(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 22, 4, 8),
    child: Text(
      text.toUpperCase(),
      style: TextStyle(
        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.5),
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.4,
      ),
    ),
  );
}

/// A rounded card with hairlines between its rows.
class _Card extends StatelessWidget {
  const _Card({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return ClipRSuperellipse(
      borderRadius: BorderRadius.circular(14),
      child: Material(
        color: colorScheme.surfaceContainerLow,
        child: Column(
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0)
                Divider(
                  height: 0.5,
                  thickness: 0.5,
                  indent: 16,
                  color: colorScheme.onSurface.withValues(alpha: 0.1),
                ),
              children[i],
            ],
          ],
        ),
      ),
    );
  }
}

class _Value extends StatelessWidget {
  const _Value(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          text,
          style: TextStyle(color: colorScheme.onSurface.withValues(alpha: 0.6)),
        ),
        Icon(
          Icons.unfold_more_rounded,
          size: 18,
          color: colorScheme.onSurface.withValues(alpha: 0.4),
        ),
      ],
    );
  }
}

/// One rule: its field (a chip that changes it), its value, a remove
/// button.
class _RuleRow extends StatelessWidget {
  const _RuleRow({
    super.key,
    required this.rule,
    required this.text,
    required this.onChanged,
    required this.onRemove,
  });

  final SmartRule rule;
  final TextEditingController? text;
  final ValueChanged<SmartRule> onChanged;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final strings = PlaylistsStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    Widget? value;
    if (text != null) {
      value = SizedBox(
        width: 150,
        child: TextField(
          controller: text,
          maxLength: smartMaxText,
          decoration: InputDecoration(
            isDense: true,
            hintText: strings.text,
            counterText: '',
          ),
          onChanged: (t) => onChanged(rule.copyWith(text: t)),
        ),
      );
    } else if (smartNumberFields.contains(rule.field)) {
      value = _ChipButton(
        label: strings.ruleValue(rule),
        onTap: () async {
          final n = await _pickOption<int>(context, strings.field(rule.field), [
            for (final n in _presets(rule.field))
              (n, strings.ruleValue(rule.copyWith(number: n))),
          ], rule.number);
          if (n != null) onChanged(rule.copyWith(number: n));
        },
      );
    } else if (smartFlagFields.contains(rule.field)) {
      value = _ChipButton(
        label: strings.ruleValue(rule),
        onTap: () => onChanged(rule.copyWith(flag: !rule.flag)),
      );
    } else if (rule.field == SmartField.source) {
      value = _ChipButton(
        label: strings.ruleValue(rule),
        onTap: () async {
          final origin = await _pickOption<SongOrigin>(
            context,
            strings.field(rule.field),
            [
              for (final o in SongOrigin.values)
                if (o != SongOrigin.other) (o, strings.origin(o)),
            ],
            rule.origin,
          );
          if (origin != null) onChanged(rule.copyWith(origin: origin));
        },
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 6,
        children: [
          _ChipButton(
            label: strings.field(rule.field),
            strong: true,
            onTap: () async {
              final field = await _pickField(context, selected: rule.field);
              if (field != null && field != rule.field) {
                onChanged(
                  SmartRule.initial(field).copyWith(
                    text: smartTextFields.contains(field) ? rule.text : '',
                  ),
                );
              }
            },
          ),
          ?value,
          IconButton(
            tooltip: strings.removeRule,
            visualDensity: VisualDensity.compact,
            onPressed: onRemove,
            icon: Icon(
              Icons.remove_circle_outline_rounded,
              color: colorScheme.error,
            ),
          ),
        ],
      ),
    );
  }
}

List<int> _presets(SmartField field) => switch (field) {
  SmartField.addedWithin ||
  SmartField.notPlayedFor => const [1, 3, 7, 14, 30, 60, 90, 180, 365],
  SmartField.playsAtLeast ||
  SmartField.playsAtMost => const [0, 1, 2, 3, 5, 10, 20, 50],
  _ => const [1, 2, 3, 4, 5, 6, 8, 10, 15],
};

class _ChipButton extends StatelessWidget {
  const _ChipButton({
    required this.label,
    required this.onTap,
    this.strong = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      child: OngakuPressable(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 36),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: strong
                ? colorScheme.primary.withValues(alpha: 0.12)
                : colorScheme.onSurface.withValues(alpha: 0.07),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: strong ? colorScheme.primary : colorScheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}

/// The rule fields, in a sheet.
Future<SmartField?> _pickField(BuildContext context, {SmartField? selected}) {
  final strings = PlaylistsStrings.of(context);
  return _pickOption<SmartField>(context, strings.addRule, [
    for (final f in SmartField.values) (f, strings.field(f)),
  ], selected);
}

/// A list of choices in a sheet; the chosen value, or null.
Future<T?> _pickOption<T>(
  BuildContext context,
  String title,
  List<(T, String)> options,
  T? selected,
) => showModalBottomSheet<T>(
  context: context,
  useRootNavigator: true,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (sheetContext) {
    final colorScheme = Theme.of(sheetContext).colorScheme;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.7,
        ),
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                title,
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            for (final (value, label) in options)
              ListTile(
                title: Text(label),
                trailing: value == selected
                    ? Icon(Icons.check_rounded, color: colorScheme.primary)
                    : null,
                onTap: () => Navigator.of(sheetContext).pop(value),
              ),
          ],
        ),
      ),
    );
  },
);
