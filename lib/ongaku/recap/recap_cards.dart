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
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/brand.dart';
import 'package:musify/ongaku/l10n/bibliotheque_strings.dart';
import 'package:musify/ongaku/recap/year_recap.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart' show ongakuFontFamily;
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart'
    show OngakuCoverImage;

/// Cards are drawn at this size and scaled to the screen, so they look the
/// same everywhere and share as a 9:16 image.
const ondeaRecapCardSize = Size(360, 640);

/// Width in pixels of a shared card (1080 x 1920).
const ondeaRecapShareWidth = 1080.0;

/// Width of a card's text column, inside its margins.
const _contentWidth = 304.0;

/// Backgrounds. Every colour keeps white text readable (contrast of at
/// least 4.5:1).
const _replay = [Color(0xFF5A1430), Color(0xFFE8264F), Color(0xFF6E44E8)];
const _gradients = <OndeaRecapCard, List<Color>>{
  OndeaRecapCard.intro: _replay,
  OndeaRecapCard.minutes: [
    Color(0xFF1B1446),
    Color(0xFF6E44E8),
    Color(0xFFE8264F),
  ],
  OndeaRecapCard.topSong: [
    Color(0xFF0E2A47),
    Color(0xFF1F6FB2),
    Color(0xFF0F7A6C),
  ],
  OndeaRecapCard.topSongs: [
    Color(0xFF2A0F3D),
    Color(0xFF7C3AED),
    Color(0xFFDB2777),
  ],
  OndeaRecapCard.topArtists: [
    Color(0xFF3A1208),
    Color(0xFFC2410C),
    Color(0xFFDB2777),
  ],
  OndeaRecapCard.discoveries: [
    Color(0xFF062A25),
    Color(0xFF0F7A6C),
    Color(0xFF1F6FB2),
  ],
  OndeaRecapCard.genre: [
    Color(0xFF1A1033),
    Color(0xFF7C3AED),
    Color(0xFFDB2777),
  ],
  OndeaRecapCard.outro: [
    Color(0xFF6E44E8),
    Color(0xFFE8264F),
    Color(0xFF5A1430),
  ],
  OndeaRecapCard.notEnough: [
    Color(0xFF1C1C1E),
    Color(0xFF2C2C2E),
    Color(0xFF5A1430),
  ],
};
const _momentGradients = <OndeaPartOfDay, List<Color>>{
  OndeaPartOfDay.morning: [
    Color(0xFF3A1C0B),
    Color(0xFFB45309),
    Color(0xFFC2410C),
  ],
  OndeaPartOfDay.afternoon: [
    Color(0xFF0E3B43),
    Color(0xFF0F766E),
    Color(0xFF1F6FB2),
  ],
  OndeaPartOfDay.evening: [
    Color(0xFF2B1036),
    Color(0xFFB33771),
    Color(0xFFC2410C),
  ],
  OndeaPartOfDay.night: [
    Color(0xFF070B1F),
    Color(0xFF283C86),
    Color(0xFF6E44E8),
  ],
};

/// The text styles of the recap cards (white text on the gradients).
abstract final class OndeaRecapStyles {
  static const title = TextStyle(
    fontSize: 38,
    height: 1.08,
    fontWeight: FontWeight.w800,
    letterSpacing: -1.2,
  );
  static const huge = TextStyle(
    fontSize: 84,
    height: 1,
    fontWeight: FontWeight.w800,
    letterSpacing: -3.5,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const lead = TextStyle(
    fontSize: 22,
    height: 1.2,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.4,
  );
  static final body = TextStyle(
    fontSize: 17,
    fontWeight: FontWeight.w500,
    color: Colors.white.withValues(alpha: 0.85),
  );
}

/// The small capitals above a card's big number.
Widget ondeaRecapLabel(String text) => Text(
  text.toUpperCase(),
  style: TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w800,
    letterSpacing: 1.2,
    color: Colors.white.withValues(alpha: 0.8),
  ),
);

/// The background of [card] (and of the moment card at [part]).
List<Color> ondeaRecapColors(OndeaRecapCard card, {OndeaPartOfDay? part}) =>
    card == OndeaRecapCard.moment
    ? _momentGradients[part ?? OndeaPartOfDay.evening]!
    : _gradients[card]!;

/// One card of the recap, at [ondeaRecapCardSize]. [reveal] runs from 0
/// to 1 as the card comes in: its lines fade and rise one after the other
/// and the big numbers count up.
class OndeaRecapCardView extends StatelessWidget {
  const OndeaRecapCardView({
    super.key,
    required this.card,
    required this.recap,
    this.reveal = const AlwaysStoppedAnimation(1),
    this.statsEnabled = true,
  });

  final OndeaRecapCard card;
  final OndeaYearRecap recap;
  final Animation<double> reveal;
  final bool statsEnabled;

  @override
  Widget build(BuildContext context) {
    final strings = BibliothequeStrings.of(context);
    final locale = Localizations.maybeLocaleOf(context)?.toString() ?? 'en';
    final colors = card == OndeaRecapCard.moment
        ? _momentGradients[recap.partOfDay ?? OndeaPartOfDay.evening]!
        : _gradients[card]!;
    final content = _CardContent(
      card: card,
      recap: recap,
      reveal: reveal,
      strings: strings,
      locale: locale,
      statsEnabled: statsEnabled,
    );
    return OndeaRecapFrame(
      colors: colors,
      brand: '${appName.toUpperCase()}  ·  ${recap.year}',
      child: content,
    );
  }
}

/// The look of a recap card, at [ondeaRecapCardSize]: [colors] as a
/// diagonal gradient with two soft discs, [brand] at the top (so a shared
/// image says where it comes from), [child] centred in the text column.
class OndeaRecapFrame extends StatelessWidget {
  const OndeaRecapFrame({
    super.key,
    required this.colors,
    required this.brand,
    required this.child,
  });

  final List<Color> colors;
  final String brand;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SizedBox.fromSize(
      size: ondeaRecapCardSize,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: colors,
            stops: const [0, 0.6, 1],
          ),
        ),
        child: DefaultTextStyle(
          style: const TextStyle(
            fontFamily: ongakuFontFamily,
            color: Colors.white,
            fontSize: 17,
            height: 1.25,
            decoration: TextDecoration.none,
          ),
          child: Stack(
            children: [
              // Two soft discs give the flat gradient some depth.
              const Positioned(
                top: -90,
                right: -110,
                child: _Disc(size: 300, alpha: 0.10),
              ),
              const Positioned(
                bottom: -130,
                left: -90,
                child: _Disc(size: 340, alpha: 0.07),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(28, 40, 28, 28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _Brand(text: brand),
                    Expanded(
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: SizedBox(width: _contentWidth, child: child),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Disc extends StatelessWidget {
  const _Disc({required this.size, required this.alpha});

  final double size;
  final double alpha;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: Colors.white.withValues(alpha: alpha),
    ),
  );
}

/// "ONDÉA · 2026" at the top of each card, so a shared image says where
/// it comes from.
class _Brand extends StatelessWidget {
  const _Brand({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.6,
        color: Colors.white.withValues(alpha: 0.85),
      ),
    );
  }
}

class _CardContent extends StatelessWidget {
  const _CardContent({
    required this.card,
    required this.recap,
    required this.reveal,
    required this.strings,
    required this.locale,
    required this.statsEnabled,
  });

  final OndeaRecapCard card;
  final OndeaYearRecap recap;
  final Animation<double> reveal;
  final BibliothequeStrings strings;
  final String locale;
  final bool statsEnabled;

  static const _title = OndeaRecapStyles.title;
  static const _huge = OndeaRecapStyles.huge;
  static const _lead = OndeaRecapStyles.lead;
  static final _body = OndeaRecapStyles.body;

  NumberFormat get _number => _format(NumberFormat.decimalPattern, locale);

  /// Line [order] of the card, coming in after the ones before it.
  Widget _in(int order, Widget child) =>
      OndeaRecapReveal(animation: reveal, order: order, child: child);

  @override
  Widget build(BuildContext context) {
    final children = switch (card) {
      OndeaRecapCard.intro => _intro(),
      OndeaRecapCard.minutes => _minutes(),
      OndeaRecapCard.topSong => _topSong(),
      OndeaRecapCard.topSongs => _topSongs(),
      OndeaRecapCard.topArtists => _topArtists(),
      OndeaRecapCard.moment => _moment(),
      OndeaRecapCard.discoveries => _discoveries(),
      OndeaRecapCard.genre => _genre(),
      OndeaRecapCard.outro => _outro(),
      OndeaRecapCard.notEnough => _notEnough(),
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: card == OndeaRecapCard.topSong
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: children,
    );
  }

  Widget _label(String text) => ondeaRecapLabel(text);

  List<Widget> _intro() => [
    _in(0, const Icon(FluentIcons.sparkle_48_filled, size: 44)),
    const SizedBox(height: 20),
    _in(1, Text(strings.recapTitle(recap.year), style: _title)),
    const SizedBox(height: 16),
    _in(2, Text(strings.recapIntroBody, style: _body)),
    if (recap.yearRunning) ...[
      const SizedBox(height: 24),
      _in(3, OndeaRecapPill(strings.recapSoFar)),
    ],
  ];

  List<Widget> _minutes() {
    final monthKey = recap.topMonthKey;
    return [
      _in(0, _label(strings.recapMinutesTitle)),
      const SizedBox(height: 14),
      _in(
        1,
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: OndeaRecapCountUp(
            value: recap.minutes,
            animation: reveal,
            format: _number,
            style: _huge,
          ),
        ),
      ),
      const SizedBox(height: 14),
      _in(
        2,
        Text(
          recap.days >= 1
              ? strings.recapMinutesDays(recap.days)
              : strings.recapMinutesHours(recap.hours),
          style: _lead,
        ),
      ),
      if (recap.minutesByMonth.length >= 2) ...[
        const SizedBox(height: 28),
        _in(3, _MonthBars(recap: recap, locale: locale)),
      ],
      if (monthKey != null) ...[
        const SizedBox(height: 16),
        _in(
          4,
          Text(strings.recapBestMonth(_monthName(monthKey)), style: _body),
        ),
      ],
    ];
  }

  List<Widget> _topSong() {
    final song = recap.topSong!;
    final plays = _int(song['playCount']);
    return [
      _in(0, _label(strings.recapTopSongTitle)),
      const SizedBox(height: 22),
      _in(
        1,
        DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            boxShadow: const [
              BoxShadow(
                color: Color(0x40000000),
                blurRadius: 28,
                offset: Offset(0, 12),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: SizedBox.square(
              dimension: 236,
              child: OngakuCoverImage(song['image']?.toString()),
            ),
          ),
        ),
      ),
      const SizedBox(height: 24),
      _in(
        2,
        Text(
          _text(song['title']),
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: _title.copyWith(fontSize: 30),
        ),
      ),
      const SizedBox(height: 6),
      _in(
        2,
        Text(
          _text(song['artist']),
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _body.copyWith(fontSize: 19),
        ),
      ),
      if (plays > 0) ...[
        const SizedBox(height: 18),
        _in(3, OndeaRecapPill(strings.recapPlayedTimes(plays))),
      ],
    ];
  }

  List<Widget> _topSongs() => [
    _in(0, Text(strings.recapTopSongsTitle, style: _title)),
    const SizedBox(height: 22),
    for (final (i, song) in recap.topSongs.indexed) ...[
      if (i > 0) const SizedBox(height: 12),
      _in(
        1 + i,
        OndeaRecapRankRow(
          rank: i + 1,
          image: song['image']?.toString(),
          title: _text(song['title']),
          subtitle: _text(song['artist']),
        ),
      ),
    ],
  ];

  List<Widget> _topArtists() => [
    _in(0, Text(strings.recapTopArtistsTitle, style: _title)),
    const SizedBox(height: 22),
    for (final (i, artist) in recap.topArtists.indexed) ...[
      if (i > 0) const SizedBox(height: 12),
      _in(
        1 + i,
        OndeaRecapRankRow(
          rank: i + 1,
          image: artist.song['image']?.toString(),
          round: true,
          title: artist.name,
          subtitle: strings.recapMinutes(
            (artist.seconds / Duration.secondsPerMinute).ceil(),
          ),
        ),
      ),
    ],
  ];

  List<Widget> _moment() {
    final part = recap.partOfDay ?? OndeaPartOfDay.evening;
    final day = _format(
      DateFormat.EEEE,
      locale,
    ).format(DateTime(2024, 1, recap.favoriteWeekday!));
    final hour = _format(
      DateFormat.j,
      locale,
    ).format(DateTime(2024, 1, 1, recap.favoriteHour!));
    return [
      _in(0, _label(strings.recapMomentTitle)),
      const SizedBox(height: 22),
      _in(
        1,
        Icon(switch (part) {
          OndeaPartOfDay.morning => FluentIcons.weather_sunny_low_24_regular,
          OndeaPartOfDay.afternoon => FluentIcons.weather_sunny_24_regular,
          OndeaPartOfDay.evening =>
            FluentIcons.weather_partly_cloudy_day_24_regular,
          OndeaPartOfDay.night => FluentIcons.weather_moon_24_filled,
        }, size: 48),
      ),
      const SizedBox(height: 16),
      _in(2, Text(strings.recapMoment(day, hour), style: _title)),
      const SizedBox(height: 16),
      _in(3, Text(strings.recapPartOfDay(part.name), style: _lead)),
      const SizedBox(height: 20),
      _in(
        4,
        Text(
          strings.recapMomentNote,
          style: _body.copyWith(
            fontSize: 14,
            color: Colors.white.withValues(alpha: 0.7),
          ),
        ),
      ),
    ];
  }

  List<Widget> _discoveries() => [
    _in(0, _label(strings.recapDiscoveriesTitle)),
    const SizedBox(height: 18),
    _in(
      1,
      Text(
        strings.recapDistinctSongs(recap.distinctSongs),
        style: _title.copyWith(fontSize: 46),
      ),
    ),
    if (recap.distinctArtists > 0) ...[
      const SizedBox(height: 12),
      _in(
        2,
        Text(strings.recapDistinctArtists(recap.distinctArtists), style: _lead),
      ),
    ],
  ];

  List<Widget> _genre() => [
    _in(0, _label(strings.recapGenreTitle)),
    const SizedBox(height: 18),
    _in(
      1,
      Text(
        recap.topGenre!,
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
        style: _title.copyWith(fontSize: 56, letterSpacing: -2),
      ),
    ),
  ];

  List<Widget> _outro() {
    final top = recap.topSong;
    return [
      _in(0, Text(strings.recapOutroTitle, style: _title)),
      const SizedBox(height: 26),
      _in(
        1,
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: OndeaRecapStat(
                _number.format(recap.minutes),
                strings.recapStatMinutes,
              ),
            ),
            Expanded(
              child: OndeaRecapStat(
                _number.format(recap.distinctSongs),
                strings.recapStatSongs,
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 18),
      _in(
        2,
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: OndeaRecapStat(
                _number.format(recap.distinctArtists),
                strings.recapStatArtists,
              ),
            ),
            Expanded(
              child: top == null
                  ? const SizedBox.shrink()
                  : OndeaRecapStat(
                      _text(top['title']),
                      strings.recapStatTopSong,
                      small: true,
                    ),
            ),
          ],
        ),
      ),
      if (recap.isThin) ...[
        const SizedBox(height: 26),
        _in(3, Text(strings.recapOutroThin, style: _body)),
      ],
    ];
  }

  List<Widget> _notEnough() => [
    _in(0, const Icon(FluentIcons.music_note_2_24_filled, size: 44)),
    const SizedBox(height: 20),
    _in(1, Text(strings.recapNotEnoughTitle, style: _title)),
    const SizedBox(height: 16),
    _in(
      2,
      Text(
        statsEnabled
            ? strings.recapNotEnoughBody(recap.year)
            : strings.recapStatsOff,
        style: _body,
      ),
    ),
  ];

  String _monthName(String key) {
    final month = int.tryParse(key.split('-').last) ?? 1;
    final name = _format(
      DateFormat.MMMM,
      locale,
    ).format(DateTime(recap.year, month));
    return name.isEmpty ? key : name;
  }
}

/// Fades and lifts a line in, after the lines before it.
class OndeaRecapReveal extends StatelessWidget {
  const OndeaRecapReveal({
    super.key,
    required this.animation,
    required this.order,
    required this.child,
  });

  final Animation<double> animation;
  final int order;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final start = (order * 0.1).clamp(0.0, 0.6);
    final curved = CurvedAnimation(
      parent: animation,
      curve: Interval(start, start + 0.4, curve: Curves.easeOutCubic),
    );
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0, 0.25),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      ),
    );
  }
}

class OndeaRecapCountUp extends StatelessWidget {
  const OndeaRecapCountUp({
    super.key,
    required this.value,
    required this.animation,
    required this.format,
    required this.style,
  });

  final int value;
  final Animation<double> animation;
  final NumberFormat format;
  final TextStyle style;

  static const _curve = Interval(0.1, 0.85, curve: Curves.easeOutCubic);

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: format.format(value),
      child: ExcludeSemantics(
        child: AnimatedBuilder(
          animation: animation,
          builder: (context, _) => Text(
            format.format((value * _curve.transform(animation.value)).round()),
            style: style,
          ),
        ),
      ),
    );
  }
}

class OndeaRecapPill extends StatelessWidget {
  const OndeaRecapPill(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        child: Text(
          text,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}

class OndeaRecapRankRow extends StatelessWidget {
  const OndeaRecapRankRow({
    super.key,
    required this.rank,
    required this.image,
    required this.title,
    required this.subtitle,
    this.round = false,
  });

  final int rank;
  final String? image;
  final String title;
  final String subtitle;
  final bool round;

  @override
  Widget build(BuildContext context) {
    final cover = SizedBox.square(
      dimension: 54,
      child: OngakuCoverImage(image),
    );
    return Row(
      children: [
        SizedBox(
          width: 30,
          child: Text(
            '$rank',
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
        if (round)
          ClipOval(child: cover)
        else
          ClipRRect(borderRadius: BorderRadius.circular(8), child: cover),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                ),
              ),
              if (subtitle.isNotEmpty)
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    color: Colors.white.withValues(alpha: 0.78),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class OndeaRecapStat extends StatelessWidget {
  const OndeaRecapStat(this.value, this.label, {super.key, this.small = false});

  final String value;
  final String label;
  final bool small;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: small ? 20 : 34,
              height: 1.1,
              fontWeight: FontWeight.w800,
              letterSpacing: small ? -0.3 : -1,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: Colors.white.withValues(alpha: 0.78),
            ),
          ),
        ],
      ),
    );
  }
}

/// The year month by month, the best month in full white.
class _MonthBars extends StatelessWidget {
  const _MonthBars({required this.recap, required this.locale});

  final OndeaYearRecap recap;
  final String locale;

  @override
  Widget build(BuildContext context) {
    final values = [
      for (var m = 1; m <= 12; m++)
        recap.minutesByMonth['${recap.year}-${m.toString().padLeft(2, '0')}'] ??
            0,
    ];
    final highest = values.fold(1, (a, b) => b > a ? b : a);
    final letters = _format(([l]) => DateFormat('MMMMM', l), locale);
    return ExcludeSemantics(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var m = 0; m < 12; m++)
            Expanded(
              child: Column(
                children: [
                  Container(
                    height: 4 + 60 * values[m] / highest,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(
                        alpha: values[m] == highest ? 1 : 0.38,
                      ),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    letters.format(DateTime(recap.year, m + 1)),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Colors.white.withValues(alpha: 0.7),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// A date or number format in [locale], in English when the locale's data
/// is not loaded.
T _format<T>(T Function([String? locale]) make, String locale) {
  try {
    return make(locale);
  } catch (_) {
    return make('en');
  }
}

String _text(dynamic value) => value?.toString().trim() ?? '';

int _int(dynamic value) =>
    value is int ? value : int.tryParse(value?.toString() ?? '') ?? 0;
