/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:material_ui/material_ui.dart';
import 'package:musify/utilities/url_launcher.dart';

/// A key shown after it is saved: only its last characters (4 of a long
/// key, 2 of a short one such as Jamendo's 8), enough to recognise it.
String maskApiKey(String key) {
  final text = key.trim();
  if (text.length < 6) return '••••';
  final shown = text.length >= 16 ? 4 : 2;
  return '•••• ${text.substring(text.length - shown)}';
}

/// One field of an [OngakuKeyEditor].
class OngakuKeyField {
  const OngakuKeyField({
    required this.label,
    required this.id,
    this.maxLength = 64,
    this.hidden = false,
  });

  final String label;

  /// Its widget key: `ValueKey('ondea-key-<id>')`.
  final String id;
  final int maxLength;

  /// Typed text hidden (a secret).
  final bool hidden;
}

/// Labels of an [OngakuKeyEditor], from the feature's strings.
class OngakuKeyEditorLabels {
  const OngakuKeyEditorLabels({
    required this.test,
    required this.save,
    required this.cancel,
  });

  final String test;
  final String save;
  final String cancel;
}

/// Breeze 2.1: API keys typed by the user, inside a settings group. A short
/// help line, a link to where the keys are made, the fields, then
/// « Tester » (checks only) and « Enregistrer » (checks, then keeps).
///
/// [onTest] and [onSave] return null when it worked, else the message to
/// show. [okText] is shown after a good test. Nothing typed is logged; the
/// fields are not offered to the keyboard's suggestions.
class OngakuKeyEditor extends StatefulWidget {
  const OngakuKeyEditor({
    super.key,
    required this.help,
    required this.linkLabel,
    required this.linkUrl,
    required this.fields,
    required this.labels,
    required this.okText,
    required this.onTest,
    required this.onSave,
    this.onCancel,
  });

  final String help;
  final String linkLabel;
  final String linkUrl;
  final List<OngakuKeyField> fields;
  final OngakuKeyEditorLabels labels;
  final String okText;
  final Future<String?> Function(List<String> values) onTest;
  final Future<String?> Function(List<String> values) onSave;

  /// Shown as « Annuler » when a key is already saved.
  final VoidCallback? onCancel;

  @override
  State<OngakuKeyEditor> createState() => _OngakuKeyEditorState();
}

class _OngakuKeyEditorState extends State<OngakuKeyEditor> {
  late final List<TextEditingController> _controllers = [
    for (final _ in widget.fields) TextEditingController(),
  ];
  bool _busy = false;
  String? _message;
  bool _ok = false;

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  List<String> get _values => [for (final c in _controllers) c.text];

  Future<void> _run(Future<String?> Function(List<String>) action) async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _message = null;
    });
    final error = await action(_values);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _ok = error == null;
      _message = error ?? widget.okText;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final link = Uri.tryParse(widget.linkUrl);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.help,
            style: TextStyle(
              fontSize: 13.5,
              height: 1.3,
              color: colorScheme.onSurface.withValues(alpha: 0.7),
            ),
          ),
          if (link != null)
            TextButton.icon(
              key: const ValueKey('ondea-key-link'),
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
              ),
              onPressed: () => launchURL(link),
              icon: const Icon(Icons.open_in_new_rounded, size: 16),
              label: Text(widget.linkLabel),
            ),
          for (final (i, field) in widget.fields.indexed)
            TextField(
              key: ValueKey('ondea-key-${field.id}'),
              controller: _controllers[i],
              enabled: !_busy,
              obscureText: field.hidden,
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: TextInputType.visiblePassword,
              maxLength: field.maxLength,
              textInputAction: i == widget.fields.length - 1
                  ? TextInputAction.done
                  : TextInputAction.next,
              onChanged: (_) {
                if (_message != null) setState(() => _message = null);
              },
              decoration: InputDecoration(
                labelText: field.label,
                counterText: '',
              ),
            ),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _message!,
                key: const ValueKey('ondea-key-message'),
                style: TextStyle(
                  fontSize: 13,
                  color: _ok ? colorScheme.primary : colorScheme.error,
                ),
              ),
            ),
          const SizedBox(height: 12),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (widget.onCancel != null)
                  TextButton(
                    onPressed: _busy ? null : widget.onCancel,
                    child: Text(widget.labels.cancel),
                  ),
                OutlinedButton(
                  key: const ValueKey('ondea-key-test'),
                  onPressed: _busy ? null : () => _run(widget.onTest),
                  child: Text(widget.labels.test),
                ),
                FilledButton(
                  key: const ValueKey('ondea-key-save'),
                  onPressed: _busy ? null : () => _run(widget.onSave),
                  child: _busy
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(widget.labels.save),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
