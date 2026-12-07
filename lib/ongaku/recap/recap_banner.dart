/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/l10n/bibliotheque_strings.dart';
import 'package:musify/ongaku/recap/year_recap.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart' show ongakuFontFamily;
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/services/settings_manager.dart' show wrappedEnabled;

/// Path of "Ton année en musique", a full-screen page above the tabs.
const ondeaRecapPath = '/recap';

/// Opens "Ton année en musique".
void openOndeaRecap(BuildContext context) => context.push(ondeaRecapPath);

const _colors = [Color(0xFF5A1430), Color(0xFFE8264F), Color(0xFF6E44E8)];

/// The "Ton année 2026" card. On the home page, use it as is: it only
/// shows in December and January, when listening statistics are on and
/// the year has some listening. [OndeaRecapBanner.stats] always shows (the
/// statistics page's entry).
class OndeaRecapBanner extends StatefulWidget {
  const OndeaRecapBanner({super.key, this.now, this.recap}) : _always = false;

  /// For the listening statistics page: shown all year long.
  const OndeaRecapBanner.stats({super.key, this.now, this.recap})
    : _always = true;

  /// Today, for tests.
  final DateTime? now;

  /// The recap, for tests; the app's statistics when null.
  final OndeaYearRecap? recap;

  final bool _always;

  @override
  State<OndeaRecapBanner> createState() => _OndeaRecapBannerState();
}

class _OndeaRecapBannerState extends State<OndeaRecapBanner> {
  OndeaYearRecap? _recap;

  DateTime get _now => widget.now ?? DateTime.now();

  OndeaYearRecap get _loaded =>
      _recap ??= widget.recap ?? OndeaYearRecap.load(now: _now);

  @override
  void didUpdateWidget(OndeaRecapBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.recap != oldWidget.recap || widget.now != oldWidget.now) {
      _recap = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget._always) return _Banner(recap: _loaded, stats: true);
    if (!ondeaRecapSeason(_now)) return const SizedBox.shrink();
    return ValueListenableBuilder<bool>(
      valueListenable: wrappedEnabled,
      builder: (context, enabled, _) {
        if (!enabled || _loaded.isEmpty) return const SizedBox.shrink();
        return _Banner(recap: _loaded, stats: false);
      },
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.recap, required this.stats});

  final OndeaYearRecap recap;
  final bool stats;

  @override
  Widget build(BuildContext context) {
    final strings = BibliothequeStrings.of(context);
    final margin = ongakuPageMargin(context);
    final title = stats
        ? strings.recapYouRow
        : strings.recapBannerTitle(recap.year);
    final body = stats
        ? strings.recapYouRowBody(recap.year)
        : strings.recapBannerBody;
    final number = NumberFormat.decimalPattern(
      Localizations.maybeLocaleOf(context)?.toString(),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(margin, 16, margin, 0),
      child: Semantics(
        button: true,
        label: '$title. $body',
        excludeSemantics: true,
        onTap: () => openOndeaRecap(context),
        child: OngakuPressable(
          onTap: () => openOndeaRecap(context),
          child: ClipRSuperellipse(
            borderRadius: BorderRadius.circular(20),
            child: DecoratedBox(
              decoration: BoxDecoration(
                // On the statistics page, the other way round from the
                // month's Replay card just below.
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: stats ? _colors.reversed.toList() : _colors,
                  stops: const [0, 0.6, 1],
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 16, 18),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                FluentIcons.sparkle_20_filled,
                                color: Colors.white,
                                size: 18,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  title,
                                  style: const TextStyle(
                                    fontFamily: ongakuFontFamily,
                                    color: Colors.white,
                                    fontSize: 22,
                                    height: 1.15,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.6,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            body,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.85),
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          if (!recap.isEmpty) ...[
                            const SizedBox(height: 10),
                            Text(
                              strings
                                  .recapMinutes(recap.minutes)
                                  .replaceAll(
                                    '${recap.minutes}',
                                    number.format(recap.minutes),
                                  ),
                              style: const TextStyle(
                                fontFamily: ongakuFontFamily,
                                color: Colors.white,
                                fontSize: 28,
                                height: 1,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -1,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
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
                          strings.recapBannerCta,
                          style: const TextStyle(
                            color: Color(0xFF5A1430),
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
