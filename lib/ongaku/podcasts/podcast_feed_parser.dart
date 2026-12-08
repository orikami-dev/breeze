/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:html/parser.dart' as html;
import 'package:musify/ongaku/podcasts/podcast_models.dart';
import 'package:musify/ongaku/reseau/net_guards.dart' show ondeaSafeCoverUrl;
import 'package:xml/xml.dart';

/// Reads a podcast's RSS feed (RSS 2.0 with Apple's `itunes:` tags and the
/// Podcasting 2.0 `podcast:` tags).
///
/// * Everything is checked: text cleaned and cut, pictures https only,
///   audio http(s) only, never this phone; an episode without playable
///   audio is left out; a broken field leaves the field out, not the feed.
/// * HTML in descriptions becomes plain text (parsed, never shown as HTML).
/// * package:xml does not load external entities or DTDs and does not
///   expand entities declared in the feed, so a feed cannot read files or
///   blow up in memory. The caller limits the size ([truncated] feeds are
///   cut after their last complete episode).
/// * At most [maxEpisodes] episodes, the newest.
///
/// Throws [FormatException] when it is not a podcast feed.
PodcastFeed parsePodcastFeed(
  String text, {
  required String feedUrl,
  bool truncated = false,
  int maxEpisodes = podcastMaxEpisodes,
}) {
  XmlDocument document;
  var cut = false;
  try {
    document = XmlDocument.parse(_stripBom(text));
  } on XmlException {
    if (!truncated) throw const FormatException('not XML');
    final repaired = repairTruncatedFeed(text);
    if (repaired == null) throw const FormatException('not XML');
    try {
      document = XmlDocument.parse(_stripBom(repaired));
      cut = true;
    } on XmlException {
      throw const FormatException('not XML');
    }
  }

  final root = document.rootElement;
  if (root.name.local.toLowerCase() != 'rss') {
    throw const FormatException('not an RSS feed');
  }
  final channel = _child(root, 'channel');
  if (channel == null) throw const FormatException('no channel');

  final show = _readShow(channel, feedUrl);
  final seen = <String>{};
  final episodes = <PodcastEpisode>[];
  var index = 0;
  for (final item in channel.childElements) {
    if (item.name.local != 'item' || item.name.prefix != null) continue;
    // A feed of 100,000 items: the first ones are enough (feeds list the
    // newest first), and the count bounds the work.
    if (index++ >= maxEpisodes * 4) break;
    final episode = _readEpisode(item, feedUrl);
    if (episode == null || !seen.add(episode.key)) continue;
    episodes.add(episode);
  }
  // Newest first; undated ones keep their order after the dated ones.
  final order = {for (var i = 0; i < episodes.length; i++) episodes[i].key: i};
  episodes.sort((a, b) {
    final da = a.published;
    final db = b.published;
    if (da != null && db != null && da != db) return db.compareTo(da);
    if (da == null && db != null) return 1;
    if (da != null && db == null) return -1;
    return order[a.key]!.compareTo(order[b.key]!);
  });
  return PodcastFeed(
    show: show,
    episodes: List.unmodifiable(episodes.take(maxEpisodes)),
    truncated: cut || truncated || episodes.length > maxEpisodes,
  );
}

/// [text] cut after its last complete `</item>`, with the channel and the
/// feed closed again; null when not even one episode is complete.
String? repairTruncatedFeed(String text) {
  final end = text.lastIndexOf('</item>');
  if (end < 0) return null;
  return '${text.substring(0, end + '</item>'.length)}</channel></rss>';
}

String _stripBom(String text) =>
    text.startsWith('\uFEFF') ? text.substring(1) : text;

// ------------------------------------------------------------ namespaces

const _itunes = {
  'http://www.itunes.com/dtds/podcast-1.0.dtd',
  'https://www.itunes.com/dtds/podcast-1.0.dtd',
};
const _podcast = {
  'https://podcastindex.org/namespace/1.0',
  'http://podcastindex.org/namespace/1.0',
  'https://github.com/podcastindex-org/podcast-namespace/blob/main/docs/1.0.md',
};
const _content = {'http://purl.org/rss/1.0/modules/content/'};
const _media = {
  'http://search.yahoo.com/mrss/',
  'http://search.yahoo.com/mrss',
};

/// The namespace of a prefixed name, by its address, or by the usual
/// prefix when the feed forgot to declare it.
bool _inNamespace(XmlName name, Set<String> uris, String usualPrefix) {
  final uri = name.namespaceUri?.toLowerCase();
  if (uri != null && uris.contains(uri)) return true;
  return name.prefix?.toLowerCase() == usualPrefix;
}

/// First child named [local]: plain RSS when [uris] is null.
XmlElement? _child(
  XmlElement parent,
  String local, {
  Set<String>? uris,
  String? prefix,
}) {
  for (final element in parent.childElements) {
    final name = element.name;
    if (name.local != local) continue;
    if (uris == null) {
      if (name.prefix == null) return element;
    } else if (_inNamespace(name, uris, prefix!)) {
      return element;
    }
  }
  return null;
}

XmlElement? _itunesChild(XmlElement parent, String local) =>
    _child(parent, local, uris: _itunes, prefix: 'itunes');

XmlElement? _podcastChild(XmlElement parent, String local) =>
    _child(parent, local, uris: _podcast, prefix: 'podcast');

String? _textOf(XmlElement? element) {
  if (element == null) return null;
  final text = element.innerText;
  return text.trim().isEmpty ? null : text;
}

// ------------------------------------------------------------ show

PodcastShow _readShow(XmlElement channel, String feedUrl) {
  final title =
      podcastText(_textOf(_child(channel, 'title'))) ??
      podcastText(_textOf(_itunesChild(channel, 'title'))) ??
      podcastText(Uri.tryParse(feedUrl)?.host) ??
      'Podcast';
  final owner = _itunesChild(channel, 'owner');
  final author =
      podcastText(_textOf(_itunesChild(channel, 'author'))) ??
      podcastText(_textOf(owner == null ? null : _itunesChild(owner, 'name')));
  final description =
      podcastPlainText(_textOf(_child(channel, 'description'))) ??
      podcastPlainText(_textOf(_itunesChild(channel, 'summary')));
  final artwork =
      _image(_itunesChild(channel, 'image')?.getAttribute('href')) ??
      _image(_podcastChild(channel, 'image')?.getAttribute('href')) ??
      _image(_textOf(_childOf(_child(channel, 'image'), 'url')));
  return PodcastShow(
    feedUrl: feedUrl,
    title: title,
    author: author,
    description: description,
    artwork: artwork,
    link: podcastUrl(
      _textOf(_child(channel, 'link'))?.trim(),
      httpsOnly: true,
    )?.toString(),
  );
}

/// [_child] on a possibly missing parent.
XmlElement? _childOf(XmlElement? parent, String local) =>
    parent == null ? null : _child(parent, local);

String? _image(String? value) => ondeaSafeCoverUrl(value?.trim());

// ------------------------------------------------------------ episodes

PodcastEpisode? _readEpisode(XmlElement item, String feedUrl) {
  final audio = _audioOf(item);
  if (audio == null) return null;
  final title =
      podcastText(_textOf(_child(item, 'title')), max: 300) ??
      podcastText(_textOf(_itunesChild(item, 'title')), max: 300);
  if (title == null) return null;
  final guid = podcastText(_textOf(_child(item, 'guid')), max: 500);
  final published = parsePodcastDate(_textOf(_child(item, 'pubDate')));
  final description =
      podcastPlainText(_textOf(_child(item, 'description'))) ??
      podcastPlainText(_textOf(_itunesChild(item, 'summary'))) ??
      podcastPlainText(
        _textOf(_child(item, 'encoded', uris: _content, prefix: 'content')),
      );
  return PodcastEpisode(
    key: podcastEpisodeKey(
      feedUrl,
      guid: guid,
      enclosureUrl: audio.url,
      title: title,
      published: published,
    ),
    feedUrl: feedUrl,
    title: title,
    audioUrl: audio.url,
    guid: guid,
    published: published,
    duration: parsePodcastDuration(_textOf(_itunesChild(item, 'duration'))),
    description: description,
    image: _image(_itunesChild(item, 'image')?.getAttribute('href')),
    mimeType: audio.type,
    bytes: audio.bytes,
  );
}

typedef _Audio = ({String url, String? type, int? bytes});

/// The episode's audio: the enclosure, else a Podcasting 2.0 alternate
/// enclosure, else a Media RSS content, when it is audio (or a video
/// whose sound plays).
_Audio? _audioOf(XmlElement item) {
  final enclosure = _child(item, 'enclosure');
  final candidates = <(String?, String?, String?)>[
    if (enclosure != null)
      (
        enclosure.getAttribute('url'),
        enclosure.getAttribute('type'),
        enclosure.getAttribute('length'),
      ),
    for (final alternate in item.childElements.where(
      (e) =>
          e.name.local == 'alternateEnclosure' &&
          _inNamespace(e.name, _podcast, 'podcast'),
    ))
      for (final source in alternate.childElements.where(
        (e) =>
            e.name.local == 'source' &&
            _inNamespace(e.name, _podcast, 'podcast'),
      ))
        (
          source.getAttribute('uri'),
          alternate.getAttribute('type'),
          alternate.getAttribute('length'),
        ),
    for (final content in item.childElements.where(
      (e) => e.name.local == 'content' && _inNamespace(e.name, _media, 'media'),
    ))
      (
        content.getAttribute('url'),
        content.getAttribute('type'),
        content.getAttribute('fileSize'),
      ),
  ];
  for (final (rawUrl, rawType, rawLength) in candidates) {
    final url = podcastUrl(rawUrl?.trim());
    if (url == null) continue;
    final type = rawType?.trim().toLowerCase();
    if (!_playableType(type, url)) continue;
    final length = int.tryParse(rawLength?.trim() ?? '');
    return (
      url: url.toString(),
      type: type == null || type.isEmpty ? null : podcastText(type, max: 60),
      bytes: length != null && length > 0 ? length : null,
    );
  }
  return null;
}

const _audioExtensions = [
  '.mp3', '.m4a', '.aac', '.ogg', '.oga', '.opus', '.wav', '.flac', '.mp4', //
  '.m4b', '.webm',
];

bool _playableType(String? type, Uri url) {
  if (type == null || type.isEmpty || type == 'application/octet-stream') {
    final path = url.path.toLowerCase();
    return _audioExtensions.any(path.endsWith) || type != null;
  }
  return type.startsWith('audio/') || type.startsWith('video/');
}

// ------------------------------------------------------------ values

final _unsafeChars = RegExp(
  r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F-\x9F\u200B-\u200F\u202A-\u202E\u2066-\u2069\uFEFF]',
);
final _blockTags = RegExp(
  r'<\s*(br|/p|/div|/li|/h[1-6]|/blockquote)\b[^>]*>',
  caseSensitive: false,
);
final _lineSpaces = RegExp(r'[ \t\r\f\v ]+');
final _manyBreaks = RegExp(r'\n\s*\n(\s*\n)+');

/// Plain text of a description that may hold HTML: tags removed by an HTML
/// parser (so `&amp;`, comments and scripts are handled like a browser
/// would, without running or showing anything), paragraphs kept as line
/// breaks, cut to [max] characters.
String? podcastPlainText(String? value, {int max = podcastMaxDescription}) {
  if (value == null) return null;
  // Enough for the part shown; bounds the HTML parser's work.
  var source = value.length > 40000 ? value.substring(0, 40000) : value;
  String text;
  if (source.contains('<') || source.contains('&')) {
    source = source.replaceAll(_blockTags, '\n');
    final fragment = html.parseFragment(source);
    for (final node in fragment.querySelectorAll('script, style')) {
      node.remove();
    }
    text = fragment.text ?? '';
  } else {
    text = source;
  }
  text = text
      .replaceAll(_unsafeChars, '')
      .split('\n')
      .map((line) => line.replaceAll(_lineSpaces, ' ').trim())
      .join('\n')
      .replaceAll(_manyBreaks, '\n\n')
      .trim();
  if (text.isEmpty) return null;
  if (text.runes.length > max) {
    text = '${String.fromCharCodes(text.runes.take(max)).trimRight()}…';
  }
  return text;
}

/// `itunes:duration`: seconds ("3600", "3600.5") or "MM:SS" / "H:MM:SS".
Duration? parsePodcastDuration(String? value) {
  final text = value?.trim();
  if (text == null || text.isEmpty || text.length > 16) return null;
  final parts = text.split(':');
  if (parts.length > 3) return null;
  var seconds = 0.0;
  for (final part in parts) {
    final number = double.tryParse(part.trim());
    if (number == null || number < 0 || !number.isFinite) return null;
    seconds = seconds * 60 + number;
  }
  if (seconds < 1 || seconds > 100 * 3600) return null;
  return Duration(seconds: seconds.round());
}

const _months = {
  'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6, //
  'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
};
const _zones = {
  'gmt': 0, 'ut': 0, 'utc': 0, 'z': 0, 'est': -5, 'edt': -4, 'cst': -6, //
  'cdt': -5, 'mst': -7, 'mdt': -6, 'pst': -8, 'pdt': -7, 'cet': 1,
  'cest': 2, 'bst': 1, 'ist': 5, 'jst': 9, 'aest': 10,
};
final _rfc822 = RegExp(
  r'^(?:[a-z]{2,9},?\s*)?(\d{1,2})[\s-]+([a-z]{3})[a-z]*\.?[\s-]+(\d{2,4})'
  r'(?:\s+(\d{1,2}):(\d{2})(?::(\d{2}))?)?\s*([+-]\d{2}:?\d{2}|[a-z]{1,5})?',
  caseSensitive: false,
);

/// `pubDate` as feeds write it (RFC 822, with the usual mistakes), or ISO
/// 8601. Null when unreadable or outside 1990 to 2 years from now.
DateTime? parsePodcastDate(String? value, {DateTime? now}) {
  final text = value?.trim();
  if (text == null || text.isEmpty || text.length > 64) return null;
  DateTime? date;
  final match = _rfc822.firstMatch(text);
  if (match != null) {
    final day = int.parse(match.group(1)!);
    final month = _months[match.group(2)!.toLowerCase()];
    var year = int.parse(match.group(3)!);
    if (year < 100) year += year < 70 ? 2000 : 1900;
    final hour = int.tryParse(match.group(4) ?? '') ?? 0;
    final minute = int.tryParse(match.group(5) ?? '') ?? 0;
    final second = int.tryParse(match.group(6) ?? '') ?? 0;
    if (month != null &&
        day >= 1 &&
        day <= 31 &&
        hour < 24 &&
        minute < 60 &&
        second < 61) {
      var offset = Duration.zero;
      final zone = match.group(7);
      if (zone != null) {
        if (zone.startsWith('+') || zone.startsWith('-')) {
          final digits = zone.substring(1).replaceAll(':', '');
          final hours = int.parse(digits.substring(0, 2));
          final minutes = int.parse(digits.substring(2));
          offset = Duration(hours: hours, minutes: minutes);
          if (zone.startsWith('-')) offset = -offset;
        } else {
          offset = Duration(hours: _zones[zone.toLowerCase()] ?? 0);
        }
      }
      date = DateTime.utc(
        year,
        month,
        day,
        hour,
        minute,
        second.clamp(0, 59),
      ).subtract(offset);
    }
  }
  date ??= DateTime.tryParse(text)?.toUtc();
  if (date == null) return null;
  final limit = (now ?? DateTime.now()).toUtc().add(const Duration(days: 730));
  if (date.year < 1990 || date.isAfter(limit)) return null;
  return date;
}
