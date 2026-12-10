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

import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/credits/credits_model.dart';
import 'package:musify/ongaku/credits/credits_service.dart';
import 'package:musify/ongaku/credits/search_request.dart';
import 'package:musify/ongaku/harmonie/glass_parts.dart';
import 'package:musify/ongaku/harmonie/glass_sheet.dart';
import 'package:musify/ongaku/harmonie/song_menu.dart' show OndeaSongMenuHeader;
import 'package:musify/ongaku/l10n/credits_strings.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;

/// Icon of the « Crédits » entry, in every menu.
const ondeaCreditsIcon = Icons.groups_rounded;

/// Closes the player and its sheets and searches [name] in the app.
void ondeaSearchName(BuildContext context, String name) {
  final query = name.trim();
  if (query.isEmpty) return;
  Navigator.of(context, rootNavigator: true).popUntil((route) => route.isFirst);
  ondeaSearchRequest.value = query;
  try {
    NavigationManager.router.go(NavigationManager.searchPath);
  } catch (_) {}
}

/// Opens « Crédits » for [song] (a Musify song map): a glass sheet on
/// phones, a popover by [anchor] on wide screens.
Future<void> showOndeaCredits(
  BuildContext context,
  Map song, {
  BuildContext? anchor,
  OndeaCredits? service,
}) async {
  final tint = ondeaArtworkTint(_artUri(song));
  await showOndeaGlassSheet<void>(
    context,
    anchor: anchor,
    tint: tint,
    width: 400,
    builder: (sheet) =>
        OndeaCreditsView(song: song, service: service ?? ondeaCredits),
  );
  Future<void>.delayed(const Duration(seconds: 1), tint.dispose).ignore();
}

Uri? _artUri(Map song) {
  for (final key in ['artworkPath', 'artWorkPath']) {
    final path = song[key]?.toString() ?? '';
    if (path.startsWith('/')) return Uri.file(path);
  }
  for (final key in ['lowResImage', 'image', 'highResImage']) {
    final url = song[key]?.toString() ?? '';
    if (url.startsWith('https://')) return Uri.tryParse(url);
  }
  return null;
}

/// The content of the sheet: the song, then who made it, then its album,
/// date, label and duration.
class OndeaCreditsView extends StatefulWidget {
  const OndeaCreditsView({
    super.key,
    required this.song,
    required this.service,
    this.onSearch,
  });

  final Map song;
  final OndeaCredits service;

  /// A name was tapped; by default [ondeaSearchName].
  final ValueChanged<String>? onSearch;

  @override
  State<OndeaCreditsView> createState() => _OndeaCreditsViewState();
}

class _OndeaCreditsViewState extends State<OndeaCreditsView> {
  late Future<CreditsResult> _result = _load();

  Future<CreditsResult> _load() => widget.service.load(
    CreditsQuery.fromSong(widget.song),
    online: !offlineMode.value,
  );

  void _search(String name) {
    final onSearch = widget.onSearch;
    if (onSearch != null) {
      onSearch(name);
    } else {
      ondeaSearchName(context, name);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = CreditsStrings.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OndeaSheetTitle(s.credits),
        OndeaSongMenuHeader(song: widget.song),
        const SizedBox(height: 10),
        FutureBuilder<CreditsResult>(
          future: _result,
          builder: (context, snapshot) {
            final Widget child;
            if (snapshot.connectionState != ConnectionState.done) {
              child = _Loading(key: const ValueKey('loading'), text: s.loading);
            } else {
              final result = snapshot.data ?? const CreditsResult.unavailable();
              final credits = result.credits;
              child = credits != null && result.status == CreditsStatus.found
                  ? _Credits(
                      key: const ValueKey('found'),
                      credits: credits,
                      onSearch: _search,
                    )
                  : _Missing(
                      key: const ValueKey('missing'),
                      song: widget.song,
                      unavailable: result.status == CreditsStatus.unavailable,
                      onRetry: () => setState(() {
                        _result = _load();
                      }),
                    );
            }
            return AnimatedSize(
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: child,
              ),
            );
          },
        ),
      ],
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 18),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: onSurface.withValues(alpha: 0.6),
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              text,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 14,
                color: onSurface.withValues(alpha: 0.7),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A small section heading (« Écrit par »).
class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(6, 14, 6, 2),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: 13,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.2,
          color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6),
        ),
      ),
    ),
  );
}

class _Credits extends StatelessWidget {
  const _Credits({super.key, required this.credits, required this.onSearch});

  final SongCredits credits;
  final ValueChanged<String> onSearch;

  @override
  Widget build(BuildContext context) {
    final s = CreditsStrings.of(context);
    Widget person(String name, List<String> roles) => Semantics(
      hint: s.searchFor(name),
      child: OndeaMenuRow(
        icon: Icons.search_rounded,
        label: name,
        subtitle: roles.isEmpty ? null : roles.map(s.role).join(', '),
        onTap: () => onSearch(name),
      ),
    );
    List<Widget> section(String title, List<CreditPerson> people) => [
      if (people.isNotEmpty) ...[
        _Heading(title),
        OndeaMenuList(
          children: [for (final p in people) person(p.name, p.roles)],
        ),
      ],
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (credits.artists.isNotEmpty) ...[
          _Heading(s.performedBy),
          OndeaMenuList(
            children: [for (final a in credits.artists) person(a, const [])],
          ),
        ],
        ...section(s.writtenBy, credits.writers),
        ...section(s.producedBy, credits.producers),
        ...section(s.musicians, credits.performers),
        ..._details(context, credits),
        _Source(credits.source == 'tags' ? s.fromTags : s.fromMusicBrainz),
      ],
    );
  }
}

/// Album, release date, label, duration: the lines that are known.
List<Widget> _details(BuildContext context, SongCredits credits) {
  final s = CreditsStrings.of(context);
  final rows = <(String, String)>[
    if (credits.album != null) (s.album, credits.album!),
    if (credits.releaseDate != null)
      (s.released, formatCreditsDate(credits.releaseDate!, s.code)),
    if (credits.label != null) (s.label, credits.label!),
    if (credits.duration != null)
      (s.duration, formatCreditsDuration(credits.duration!)),
  ];
  if (rows.isEmpty) return const [];
  return [
    _Heading(s.details),
    OndeaMenuList(
      children: [for (final (k, v) in rows) _InfoRow(label: k, value: v)],
    ),
  ];
}

/// « 17 mai 2019 », « mai 2019 », « 2019 ».
String formatCreditsDate(String date, String language) {
  final parts = date.split('-');
  const fr = [
    'janvier', 'février', 'mars', 'avril', 'mai', 'juin', //
    'juillet', 'août', 'septembre', 'octobre', 'novembre', 'décembre',
  ];
  const en = [
    'January', 'February', 'March', 'April', 'May', 'June', //
    'July', 'August', 'September', 'October', 'November', 'December',
  ];
  if (parts.length < 2) return parts.first;
  final m = int.tryParse(parts[1]) ?? 0;
  if (m < 1 || m > 12) return parts.first;
  final month = (language == 'fr' ? fr : en)[m - 1];
  if (parts.length < 3) return '$month ${parts[0]}';
  final d = int.tryParse(parts[2]) ?? 0;
  if (d < 1 || d > 31) return '$month ${parts[0]}';
  return language == 'fr' ? '$d $month ${parts[0]}' : '$month $d, ${parts[0]}';
}

/// « 3:20 », « 1:02:05 ».
String formatCreditsDuration(int seconds) {
  final h = seconds ~/ 3600;
  final m = (seconds % 3600) ~/ 60;
  final sec = (seconds % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$sec' : '$m:$sec';
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return MergeSemantics(
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 42),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 14,
                  color: onSurface.withValues(alpha: 0.62),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  value,
                  textAlign: TextAlign.end,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: onSurface,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Source extends StatelessWidget {
  const _Source(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(6, 12, 6, 2),
    child: Text(
      text,
      style: TextStyle(
        fontFamily: 'Inter',
        fontSize: 12,
        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.5),
      ),
    ),
  );
}

/// « Crédits introuvables », calmly, with what the song itself tells.
class _Missing extends StatelessWidget {
  const _Missing({
    super.key,
    required this.song,
    required this.unavailable,
    required this.onRetry,
  });

  final Map song;
  final bool unavailable;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final s = CreditsStrings.of(context);
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final q = CreditsQuery.fromSong(song);
    final own = SongCredits(album: q.album, duration: q.duration);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 14),
        Icon(
          Icons.groups_outlined,
          size: 34,
          color: onSurface.withValues(alpha: 0.45),
        ),
        const SizedBox(height: 8),
        Text(
          s.notFound,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: onSurface,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          unavailable ? s.unavailableHint : s.notFoundHint,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 13.5,
            color: onSurface.withValues(alpha: 0.62),
          ),
        ),
        if (unavailable && !offlineMode.value) ...[
          const SizedBox(height: 10),
          Center(
            child: OndeaActionChip(
              icon: Icons.refresh_rounded,
              label: s.retry,
              onTap: onRetry,
            ),
          ),
        ],
        ..._details(context, own),
      ],
    );
  }
}

/// Keeps `unawaited` in reach for callers that open the sheet.
void openOndeaCredits(BuildContext context, Map song, {BuildContext? anchor}) =>
    unawaited(showOndeaCredits(context, song, anchor: anchor));
