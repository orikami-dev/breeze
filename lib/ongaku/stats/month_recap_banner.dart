/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/l10n/stats_strings.dart';
import 'package:musify/ongaku/stats/month_recap_page.dart';
import 'package:musify/ongaku/stats/monthly_service.dart';
import 'package:musify/ongaku/stats/monthly_store.dart';
import 'package:musify/ongaku/stats/stats_aggregates.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart' show ongakuFontFamily;
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/services/settings_manager.dart' show wrappedEnabled;

/// Hive `settings` key: the month whose home card was opened or hidden.
const _seenKey = 'ondeaMonthRecapSeen';

const _colors = [Color(0xFF0E2A47), Color(0xFF1F6FB2), Color(0xFF6E44E8)];

String? _readSeen() {
  try {
    final value = Hive.box('settings').get(_seenKey);
    return value is String ? value : null;
  } catch (_) {
    return null;
  }
}

void _writeSeen(String key) {
  try {
    Hive.box('settings').put(_seenKey, key).ignore();
  } catch (_) {}
}

/// « Votre mois de novembre » on Home: in the first days of a month, about
/// the month just ended, until opened or hidden (once per month).
class OndeaMonthRecapBanner extends StatefulWidget {
  const OndeaMonthRecapBanner({super.key, this.now, this.stats});

  /// Today (tests).
  final DateTime? now;

  /// The data (tests); the app's store when null.
  final MonthlyStats? stats;

  @override
  State<OndeaMonthRecapBanner> createState() => _OndeaMonthRecapBannerState();
}

class _OndeaMonthRecapBannerState extends State<OndeaMonthRecapBanner> {
  late final String? _monthKey = monthToAnnounce(
    widget.stats ?? ondeaMonthlyStats.data,
    widget.now ?? DateTime.now(),
  );
  late bool _hidden = _monthKey == null || _readSeen() == _monthKey;

  void _close() {
    final key = _monthKey;
    if (key != null) _writeSeen(key);
    setState(() => _hidden = true);
  }

  @override
  Widget build(BuildContext context) {
    if (_hidden) return const SizedBox.shrink();
    return ValueListenableBuilder<bool>(
      valueListenable: wrappedEnabled,
      builder: (context, enabled, _) {
        if (!enabled) return const SizedBox.shrink();
        final key = _monthKey!;
        final strings = StatsStrings.of(context);
        final locale = Localizations.maybeLocaleOf(context)?.toString() ?? 'en';
        return OndeaMonthCard(
          title: strings.monthTitle(monthName(monthOfKey(key)!, locale)),
          body: strings.monthEntryBody,
          onTap: () {
            _close();
            openOndeaMonthRecap(context, key);
          },
          onClose: _close,
        );
      },
    );
  }
}

/// The gradient card of the month recap (Home and statistics page).
class OndeaMonthCard extends StatelessWidget {
  const OndeaMonthCard({
    super.key,
    required this.title,
    required this.body,
    required this.onTap,
    this.onClose,
    this.footnote,
  });

  final String title;
  final String body;
  final VoidCallback onTap;

  /// Shows a close button (Home).
  final VoidCallback? onClose;

  /// A small line under the card.
  final String? footnote;

  @override
  Widget build(BuildContext context) {
    final strings = StatsStrings.of(context);
    final margin = ongakuPageMargin(context);
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(margin, 16, margin, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            button: true,
            label: '$title. $body',
            excludeSemantics: true,
            onTap: onTap,
            child: OngakuPressable(
              onTap: onTap,
              child: ClipRSuperellipse(
                borderRadius: BorderRadius.circular(20),
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: _colors,
                      stops: [0, 0.6, 1],
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 8, 18),
                    child: Row(
                      children: [
                        const Icon(
                          FluentIcons.calendar_star_24_filled,
                          color: Colors.white,
                          size: 28,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                style: const TextStyle(
                                  fontFamily: ongakuFontFamily,
                                  color: Colors.white,
                                  fontSize: 20,
                                  height: 1.15,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.5,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                body,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.85),
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            child: Text(
                              strings.view,
                              style: const TextStyle(
                                color: Color(0xFF0E2A47),
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                        if (onClose != null)
                          IconButton(
                            tooltip: strings.hide,
                            color: Colors.white,
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(FluentIcons.dismiss_20_regular),
                            onPressed: onClose,
                          )
                        else
                          const SizedBox(width: 8),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (footnote != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
              child: Text(
                footnote!,
                style: TextStyle(
                  fontSize: 12.5,
                  color: colorScheme.onSurface.withValues(alpha: 0.5),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The statistics page's entry: the recap of [monthKey] when it was
/// recorded (from 2.3), else of the latest month recorded; nothing when no
/// month was.
class OndeaMonthRecapEntry extends StatelessWidget {
  const OndeaMonthRecapEntry({super.key, required this.monthKey, this.stats});

  final String monthKey;
  final MonthlyStats? stats;

  @override
  Widget build(BuildContext context) {
    final data = stats ?? ondeaMonthlyStats.data;
    final keys = recordedMonthKeys(data);
    if (keys.isEmpty) return const SizedBox.shrink();
    final key = keys.contains(monthKey) ? monthKey : keys.first;
    final strings = StatsStrings.of(context);
    final locale = Localizations.maybeLocaleOf(context)?.toString() ?? 'en';
    return OndeaMonthCard(
      title: strings.monthEntry,
      body: strings.monthTitle(monthName(monthOfKey(key)!, locale)),
      footnote: strings.sinceVersion,
      onTap: () => openOndeaMonthRecap(context, key),
    );
  }
}
