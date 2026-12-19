// FROZEN COPY, do not edit: what update_check.dart read from
// lib/ongaku/reseau/net_guards.dart (git blob 9c6a2a16fd) and
// lib/ongaku/services/ongaku_updates.dart (git blob 14ff3b55a4), the same
// in every version from 2.3.0 to 3.0.3. Verbatim extracts.
// ignore_for_file: type=lint

import 'update_check.dart' show breezeUpdateLink;

final _whitespace = RegExp(r'\s');

/// [value] as an https address with a host and no credentials, or null.
/// Anything else (`http:`, `file:`, `content:`, `intent:`, `javascript:`,
/// a local path, a `data:` image) is refused.
Uri? ondeaHttpsUri(Object? value) {
  if (value is! String) return null;
  final text = value.trim();
  if (text.isEmpty || text.length > 2048 || text.contains(_whitespace)) {
    return null;
  }
  final uri = Uri.tryParse(text);
  if (uri == null || uri.scheme.toLowerCase() != 'https') return null;
  if (uri.host.isEmpty || uri.userInfo.isNotEmpty) return null;
  return uri;
}

/// The update's APK is far smaller; a bigger answer is not the update.
const ondeaUpdateMaxBytes = 200 * 1024 * 1024;

final _dottedVersion = RegExp(r'^\d{1,6}(\.\d{1,6}){0,3}$');
const _checkLinks = ['url', 'arm64url', 'announcementurl', 'notesurl'];

/// Links the app downloads or reads: GitHub's hosts only (Breeze 2.3).
const _githubLinks = {'url', 'arm64url', 'notesurl'};

/// check.json as the app accepts it, or null: a map whose `version` is made
/// of dotted numbers and whose links (`url`, `arm64url`, `announcementurl`,
/// `notesurl`) are https, when present; the ones the app downloads or reads
/// on GitHub's hosts (`breezeUpdateHosts`). A file that is not what the release writes is
/// refused whole, so no link of it is downloaded or opened.
Map<String, dynamic>? ondeaValidUpdateCheck(Object? decoded) {
  if (decoded is! Map) return null;
  final map = <String, dynamic>{};
  for (final entry in decoded.entries) {
    if (entry.key is String) map[entry.key as String] = entry.value;
  }
  final version = map['version'];
  if ((version is! String && version is! num) ||
      !_dottedVersion.hasMatch('$version')) {
    return null;
  }
  for (final key in _checkLinks) {
    final link = map[key];
    if (link == null) continue;
    if (ondeaHttpsUri(link) == null) return null;
    if (_githubLinks.contains(key) && breezeUpdateLink(link) == null) {
      return null;
    }
  }
  return map;
}
