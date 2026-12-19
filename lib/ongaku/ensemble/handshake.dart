/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.1 « Écouter ensemble », protocol 2: proving a secret without
/// sending it.
///
/// The secret is the QR code's key (first join) or the ticket of an earlier
/// join (coming back). It never travels. Each side draws a fresh random
/// nonce; the host then the guest each send HMAC-SHA256(secret, transcript)
/// with its own role in the transcript, and each checks the other's. The
/// transcript holds the kind of secret, the session's id, the guest's
/// device id and both nonces, so a proof is good for this one connection
/// only: it cannot be replayed later, sent back to its author, or used for
/// another session or phone.
///
/// Three more values come out of the same HMAC, each with its own label:
/// the ticket (so that it never travels either), and the key that signs
/// every later line of the connection ([EnsembleSeal]). Signing lines is
/// what stops a phone sitting between the two (it can pass the proofs
/// along, since they are not secret) from adding or changing a message.
///
/// What this does not do: it hides nothing (anyone on the Wi-Fi who can
/// read the traffic sees what plays and the names), and everyone who has
/// the QR code holds the same key.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:musify/ongaku/ensemble/ensemble_links.dart';

const _label = 'breeze-ensemble/2';

/// Which secret a guest says it holds.
enum EnsembleAuthKind { key, ticket }

/// A fresh nonce: 128 random bits.
String ensembleNonce() => ensembleRandomToken();

String _b64(List<int> bytes) => base64UrlEncode(bytes).replaceAll('=', '');

/// Compares two proofs without stopping at the first difference, so that
/// the time taken says nothing about where they differ.
bool ensembleSameProof(String a, String b) {
  final x = utf8.encode(a);
  final y = utf8.encode(b);
  if (x.length != y.length) return false;
  var diff = 0;
  for (var i = 0; i < x.length; i++) {
    diff |= x[i] ^ y[i];
  }
  return diff == 0;
}

/// What both sides know of one handshake. No field can hold a line break
/// (ids and nonces are checked when read), so joining them with one is
/// unambiguous.
class EnsembleTranscript {
  const EnsembleTranscript({
    required this.kind,
    required this.sessionId,
    required this.device,
    required this.guestNonce,
    required this.hostNonce,
  });

  final EnsembleAuthKind kind;
  final String sessionId;
  final String device;
  final String guestNonce;
  final String hostNonce;

  List<int> _mac(String secret, String purpose) =>
      Hmac(sha256, utf8.encode(secret))
          .convert(
            utf8.encode(
              [
                _label,
                purpose,
                kind.name,
                sessionId,
                device,
                guestNonce,
                hostNonce,
              ].join('\n'),
            ),
          )
          .bytes;

  /// The host's proof that it holds [secret].
  String hostProof(String secret) => _b64(_mac(secret, 'host'));

  /// The guest's proof that it holds [secret].
  String guestProof(String secret) => _b64(_mac(secret, 'guest'));

  /// The ticket both sides keep after a join with the QR code's key.
  String ticket(String secret) => _b64(_mac(secret, 'ticket'));

  /// The key that signs the lines of this connection.
  List<int> sessionKey(String secret) => _mac(secret, 'session');
}

/// Signs and checks the lines of one connection, once both sides have
/// proved the secret. A line becomes `<signature> <json>`; the signature
/// covers who sends, the line's rank and its text, so a line cannot be
/// changed, added, sent twice, sent back, or moved.
class EnsembleSeal {
  EnsembleSeal(List<int> key, {required this.host}) : _hmac = Hmac(sha256, key);

  /// This end is the host's.
  final bool host;
  final Hmac _hmac;
  int _sent = 0;
  int _received = 0;

  /// Length of a signature: 32 bytes in base64url, no padding.
  static const signatureLength = 43;

  String _sign(bool fromHost, int rank, String text) => _b64(
    _hmac.convert(utf8.encode('${fromHost ? 'H' : 'G'}\n$rank\n$text')).bytes,
  );

  /// The line to send for [text].
  String seal(String text) => '${_sign(host, _sent++, text)} $text';

  /// The text of a received [line]; null when its signature is wrong.
  String? open(String line) {
    if (line.length <= signatureLength || line[signatureLength] != ' ') {
      return null;
    }
    final text = line.substring(signatureLength + 1);
    final expected = _sign(!host, _received, text);
    if (!ensembleSameProof(line.substring(0, signatureLength), expected)) {
      return null;
    }
    _received++;
    return text;
  }
}
