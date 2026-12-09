/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// What to do after a scrobbling request failed.
enum ScrobbleFailure {
  /// Network, timeout, server busy or rate limit: try again later.
  retry,

  /// Token or session refused (wrong, revoked): the user must connect
  /// again. Waiting listens are kept.
  auth,

  /// The request was refused as it is: sending it again would not help.
  rejected,

  /// Last.fm refused the API key or its secret (wrong, deleted,
  /// suspended): the user must enter them again. Waiting listens are kept.
  keys,
}

/// A failed scrobbling request. Its message never holds a token, a session
/// key, a password or a song: it may be logged.
class ScrobbleException implements Exception {
  const ScrobbleException(this.failure, [this.reason = '', this.retryAfter]);

  final ScrobbleFailure failure;
  final String reason;

  /// Wait asked by the server (rate limit), if any.
  final Duration? retryAfter;

  @override
  String toString() =>
      'ScrobbleException(${failure.name}${reason.isEmpty ? '' : ': $reason'})';
}
