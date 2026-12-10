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
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/brand.dart' show appName;
import 'package:musify/ongaku/l10n/stats_strings.dart';
import 'package:musify/ongaku/recap/recap_cards.dart';
import 'package:musify/ongaku/recap/recap_page.dart' show OndeaStoryPage;
import 'package:musify/ongaku/recap/year_recap.dart'
    show OndeaPartOfDay, OndeaRecapCard;
import 'package:musify/ongaku/stats/monthly_service.dart';
import 'package:musify/ongaku/stats/monthly_store.dart';
import 'package:musify/ongaku/stats/stats_aggregates.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart'
    show OngakuCoverImage;

/// Opens « Récap du mois » of [monthKey] above the tabs and the mini
/// player (as the year recap).
Future<void> openOndeaMonthRecap(BuildContext context, String monthKey) =>
    Navigator.of(context, rootNavigator: true).push(
      PageRouteBuilder<void>(
        fullscreenDialog: true,
        transitionDuration: OngakuMotion.slow,
        pageBuilder: (_, _, _) => OndeaMonthRecapPage(monthKey: monthKey),
        transitionsBuilder: (context, animation, _, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: OngakuMotion.curve,
            reverseCurve: OngakuMotion.curveIn,
          );
          return FadeTransition(
            opacity: curved,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.94, end: 1).animate(curved),
              child: child,
            ),
          );
        },
      ),
    );

/// « Votre mois de novembre »: the year recap's story cards for one month.
class OndeaMonthRecapPage extends StatefulWidget {
  const OndeaMonthRecapPage({
    super.key,
    required this.monthKey,
    this.recap,
    this.autoAdvance = const Duration(seconds: 7),
  });

  final String monthKey;

  /// The recap (tests); the app's store when null.
  final OndeaMonthRecap? recap;
  final Duration? autoAdvance;

  @override
  State<OndeaMonthRecapPage> createState() => _OndeaMonthRecapPageState();
}

class _OndeaMonthRecapPageState extends State<OndeaMonthRecapPage> {
  late final OndeaMonthRecap _recap =
      widget.recap ??
      OndeaMonthRecap.of(
        ondeaMonthlyStats.data,
        widget.monthKey,
        now: DateTime.now(),
      );
  late final List<MonthRecapCard> _cards = monthRecapCards(_recap);

  @override
  Widget build(BuildContext context) {
    final strings = StatsStrings.of(context);
    final locale = Localizations.maybeLocaleOf(context)?.toString() ?? 'en';
    final month = monthName(_recap.month, locale);
    return OndeaStoryPage(
      count: _cards.length,
      autoAdvance: widget.autoAdvance,
      canShare: (i) => _cards[i] != MonthRecapCard.notEnough,
      shareName: (i) => 'month-in-music-${_recap.monthKey}-${i + 1}.png',
      shareText: strings.shareText(month),
      cardBuilder: (context, i, reveal) => OndeaMonthRecapCardView(
        card: _cards[i],
        recap: _recap,
        reveal: reveal,
      ),
    );
  }
}

/// The month's name in [locale] ("novembre"), English when the locale's
/// data is not loaded.
String monthName(DateTime month, String locale) =>
    _format(DateFormat.MMMM, locale).format(month);

T _format<T>(T Function([String? locale]) make, String locale) {
  try {
    return make(locale);
  } catch (_) {
    return make('en');
  }
}

/// One card of the month recap, at [ondeaRecapCardSize].
class OndeaMonthRecapCardView extends StatelessWidget {
  const OndeaMonthRecapCardView({
    super.key,
    required this.card,
    required this.recap,
    this.reveal = const AlwaysStoppedAnimation(1),
  });

  final MonthRecapCard card;
  final OndeaMonthRecap recap;
  final Animation<double> reveal;

  @override
  Widget build(BuildContext context) {
    final strings = StatsStrings.of(context);
    final locale = Localizations.maybeLocaleOf(context)?.toString() ?? 'en';
    final colors = ondeaRecapColors(switch (card) {
      MonthRecapCard.intro => OndeaRecapCard.intro,
      MonthRecapCard.minutes => OndeaRecapCard.minutes,
      MonthRecapCard.topSong => OndeaRecapCard.topSong,
      MonthRecapCard.topSongs => OndeaRecapCard.topSongs,
      MonthRecapCard.topArtists => OndeaRecapCard.topArtists,
      MonthRecapCard.topAlbum => OndeaRecapCard.genre,
      MonthRecapCard.moment => OndeaRecapCard.moment,
      MonthRecapCard.discoveries => OndeaRecapCard.discoveries,
      MonthRecapCard.outro => OndeaRecapCard.outro,
      MonthRecapCard.notEnough => OndeaRecapCard.notEnough,
    }, part: recap.partOfDay);
    final brandMonth = _format(
      DateFormat.yMMMM,
      locale,
    ).format(recap.month).toUpperCase();
    return OndeaRecapFrame(
      colors: colors,
      brand: '${appName.toUpperCase()}  ·  $brandMonth',
      child: _Content(
        card: card,
        recap: recap,
        reveal: reveal,
        strings: strings,
        locale: locale,
      ),
    );
  }
}

class _Content extends StatelessWidget {
  const _Content({
    required this.card,
    required this.recap,
    required this.reveal,
    required this.strings,
    required this.locale,
  });

  final MonthRecapCard card;
  final OndeaMonthRecap recap;
  final Animation<double> reveal;
  final StatsStrings strings;
  final String locale;

  static const _title = OndeaRecapStyles.title;
  static const _lead = OndeaRecapStyles.lead;
  static final _body = OndeaRecapStyles.body;

  NumberFormat get _number => _format(NumberFormat.decimalPattern, locale);

  String get _month => monthName(recap.month, locale);

  Widget _in(int order, Widget child) =>
      OndeaRecapReveal(animation: reveal, order: order, child: child);

  @override
  Widget build(BuildContext context) {
    final children = switch (card) {
      MonthRecapCard.intro => _intro(),
      MonthRecapCard.minutes => _minutes(),
      MonthRecapCard.topSong => _topSong(),
      MonthRecapCard.topSongs => _topSongs(),
      MonthRecapCard.topArtists => _topArtists(),
      MonthRecapCard.topAlbum => _topAlbum(),
      MonthRecapCard.moment => _moment(),
      MonthRecapCard.discoveries => _discoveries(),
      MonthRecapCard.outro => _outro(),
      MonthRecapCard.notEnough => _notEnough(),
    };
    final centred =
        card == MonthRecapCard.topSong || card == MonthRecapCard.topAlbum;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: centred
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: children,
    );
  }

  List<Widget> _intro() {
    final since = recap.partialSince;
    final pill = since != null
        ? strings.partialSince(_format(DateFormat.MMMMd, locale).format(since))
        : recap.running
        ? strings.running
        : null;
    return [
      _in(0, const Icon(FluentIcons.calendar_star_24_filled, size: 44)),
      const SizedBox(height: 20),
      _in(1, Text(strings.monthTitle(_month), style: _title)),
      if (pill != null) ...[
        const SizedBox(height: 24),
        _in(2, OndeaRecapPill(pill)),
      ],
    ];
  }

  List<Widget> _minutes() {
    final change = recap.changePercent;
    final before = monthName(
      monthOfKey(previousMonthKey(recap.monthKey))!,
      locale,
    );
    return [
      _in(0, ondeaRecapLabel(strings.minutesTitle)),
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
            style: OndeaRecapStyles.huge,
          ),
        ),
      ),
      if (change != null) ...[
        const SizedBox(height: 18),
        _in(2, OndeaRecapPill(strings.change(change, before))),
      ],
    ];
  }

  List<Widget> _topSong() {
    final top = recap.topSongs.first;
    return [
      _in(0, ondeaRecapLabel(strings.topSongTitle)),
      const SizedBox(height: 22),
      _in(1, _Cover(image: _image(top.song), size: 220)),
      const SizedBox(height: 24),
      _in(
        2,
        Text(
          _text(top.song['title']),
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
          _text(top.song['artist']),
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _body.copyWith(fontSize: 19),
        ),
      ),
      if (top.plays > 0) ...[
        const SizedBox(height: 18),
        _in(3, OndeaRecapPill(strings.plays(top.plays))),
      ],
    ];
  }

  List<Widget> _topSongs() => [
    _in(0, Text(strings.topSongsTitle, style: _title)),
    const SizedBox(height: 22),
    for (final (i, song) in recap.topSongs.indexed) ...[
      if (i > 0) const SizedBox(height: 12),
      _in(
        1 + i,
        OndeaRecapRankRow(
          rank: i + 1,
          image: _image(song.song),
          title: _text(song.song['title']),
          subtitle: _text(song.song['artist']),
        ),
      ),
    ],
  ];

  List<Widget> _topArtists() => [
    _in(0, Text(strings.topArtistsTitle, style: _title)),
    const SizedBox(height: 22),
    for (final (i, artist) in recap.topArtists.indexed) ...[
      if (i > 0) const SizedBox(height: 12),
      _in(
        1 + i,
        OndeaRecapRankRow(
          rank: i + 1,
          image: _image(artist.song),
          round: true,
          title: artist.name,
          subtitle: strings.duration(artist.seconds),
        ),
      ),
    ],
  ];

  List<Widget> _topAlbum() {
    final album = recap.topAlbum!;
    return [
      _in(0, ondeaRecapLabel(strings.topAlbumTitle)),
      const SizedBox(height: 22),
      _in(1, _Cover(image: _image(album.song), size: 200)),
      const SizedBox(height: 22),
      _in(
        2,
        Text(
          album.name,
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
          album.artist,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _body.copyWith(fontSize: 19),
        ),
      ),
      const SizedBox(height: 18),
      _in(3, OndeaRecapPill(strings.duration(album.seconds))),
    ];
  }

  List<Widget> _moment() {
    final part = recap.partOfDay ?? OndeaPartOfDay.evening;
    final day = _format(DateFormat.MMMMEEEEd, locale).format(recap.busiestDay!);
    return [
      _in(0, ondeaRecapLabel(strings.momentTitle)),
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
      _in(2, Text(strings.partOfDay(part.name), style: _title)),
      const SizedBox(height: 16),
      _in(3, Text(strings.busiestDay(day), style: _lead)),
    ];
  }

  List<Widget> _discoveries() => [
    _in(0, ondeaRecapLabel(strings.discoveriesTitle)),
    const SizedBox(height: 18),
    _in(
      1,
      Text(
        strings.newSongs(recap.newSongs!),
        style: _title.copyWith(fontSize: 46),
      ),
    ),
    if ((recap.newArtists ?? 0) > 0) ...[
      const SizedBox(height: 12),
      _in(2, Text(strings.newArtists(recap.newArtists!), style: _lead)),
    ],
  ];

  List<Widget> _outro() {
    final top = recap.topSong;
    return [
      _in(0, Text(strings.outroTitle, style: _title)),
      const SizedBox(height: 26),
      _in(
        1,
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: OndeaRecapStat(
                _number.format(recap.minutes),
                strings.statMinutes,
              ),
            ),
            Expanded(
              child: OndeaRecapStat(
                _number.format(recap.distinctSongs),
                strings.statSongs,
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
                strings.statArtists,
              ),
            ),
            Expanded(
              child: top == null
                  ? const SizedBox.shrink()
                  : OndeaRecapStat(
                      _text(top['title']),
                      strings.statTopSong,
                      small: true,
                    ),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _notEnough() => [
    _in(0, const Icon(FluentIcons.music_note_2_24_filled, size: 44)),
    const SizedBox(height: 20),
    _in(1, Text(strings.notEnoughTitle, style: _title)),
    const SizedBox(height: 16),
    _in(2, Text(strings.notEnoughBody, style: _body)),
  ];
}

class _Cover extends StatelessWidget {
  const _Cover({required this.image, required this.size});

  final String? image;
  final double size;

  @override
  Widget build(BuildContext context) => DecoratedBox(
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
      child: SizedBox.square(dimension: size, child: OngakuCoverImage(image)),
    ),
  );
}

/// The song's artwork: the file's on the phone, else its image.
String? _image(Map<String, dynamic> song) {
  for (final key in const ['artworkPath', 'image', 'lowResImage']) {
    final value = song[key]?.toString() ?? '';
    if (value.isNotEmpty) return value;
  }
  return null;
}

String _text(dynamic value) => value?.toString().trim() ?? '';
