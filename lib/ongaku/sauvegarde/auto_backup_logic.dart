/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:convert';
import 'dart:typed_data';

/// Breeze 2.5 « Sauvegarde automatique »: the rules, without any file,
/// clock or platform, so that they are tested on their own.

/// How often an automatic backup is made.
enum AutoBackupFrequency {
  daily(Duration(days: 1)),
  weekly(Duration(days: 7)),
  monthly(Duration(days: 30));

  const AutoBackupFrequency(this.period);

  final Duration period;

  static AutoBackupFrequency parse(Object? value) => values.firstWhere(
    (f) => f.name == value,
    orElse: () => AutoBackupFrequency.weekly,
  );
}

/// How many automatic backups may stay in the folder.
const autoBackupKeepChoices = [2, 4, 8, 12];
const autoBackupDefaultKeep = 4;

/// Allowed earliness: the app is opened at a different hour each day, so a
/// weekly backup made on Monday at 20:00 is due again next Monday at 9:00,
/// not on Tuesday. An eighth of the period, at most 12 hours.
Duration autoBackupTolerance(AutoBackupFrequency frequency) {
  final eighth = frequency.period ~/ 8;
  const most = Duration(hours: 12);
  return eighth > most ? most : eighth;
}

/// Whether an automatic backup is due at [now], the last one having been
/// made at [last] (null: never). Several missed periods give one backup,
/// not one per period. A clock moved back by more than a day (the last
/// backup seems to be in the future) gives one backup, after which the
/// new clock is the reference; a small change of time (time zone, a few
/// minutes) does not.
bool autoBackupDue({
  required DateTime? last,
  required DateTime now,
  required AutoBackupFrequency frequency,
}) {
  if (last == null) return true;
  final elapsed = now.difference(last);
  if (elapsed.isNegative) return elapsed < -const Duration(days: 1);
  return elapsed >= frequency.period - autoBackupTolerance(frequency);
}

/// Name prefix of the files the app writes on its own.
const autoBackupPrefix = 'breeze-auto-';

/// Extension of a file still being written.
const autoBackupPartSuffix = '.part';

String _two(int n) => n.toString().padLeft(2, '0');

/// File name of the automatic backup made at [at] (local time), such as
/// `breeze-auto-2026-12-10-2105.breeze`. One per minute at most.
String autoBackupFileName(DateTime at) =>
    '$autoBackupPrefix${at.year}-${_two(at.month)}-${_two(at.day)}-'
    '${_two(at.hour)}${_two(at.minute)}.breeze';

final _ownName = RegExp(
  r'^breeze-auto-(\d{4})-(\d{2})-(\d{2})-(\d{2})(\d{2})\.breeze(\.part)?$',
);

/// When the backup named [name] was made, if the name is one of the app's
/// (finished or still `.part`), else null.
DateTime? autoBackupDateOf(String name) {
  final match = _ownName.firstMatch(name);
  if (match == null) return null;
  final parts = [for (var i = 1; i <= 5; i++) int.parse(match.group(i)!)];
  final date = DateTime(parts[0], parts[1], parts[2], parts[3], parts[4]);
  // 2026-02-31 would roll over: not a name the app writes.
  if (date.month != parts[1] || date.day != parts[2]) return null;
  return date;
}

/// A file the app wrote: its name has the app's pattern AND it is in the
/// list of what the app wrote in this folder ([written]). A file the user
/// named the same way, or one left by another phone, is never touched.
bool isOwnAutoBackup(String name, Set<String> written) =>
    autoBackupDateOf(name) != null && written.contains(name);

bool _isPart(String name) => name.endsWith(autoBackupPartSuffix);

/// The files to delete once a new backup is safely written: the app's own
/// finished backups beyond the [keep] newest, and its own `.part` files
/// left by an interrupted run. [justWritten] is never deleted.
List<String> autoBackupsToDelete({
  required Iterable<String> names,
  required Set<String> written,
  required int keep,
  String? justWritten,
}) {
  final own = [
    for (final name in names)
      if (isOwnAutoBackup(name, written) && name != justWritten) name,
  ];
  final finished = own.where((name) => !_isPart(name)).toList()
    ..sort((a, b) => autoBackupDateOf(b)!.compareTo(autoBackupDateOf(a)!));
  // The file just written counts as one of the [keep].
  final wanted = keep < 1 ? 1 : keep;
  final room = justWritten != null && names.contains(justWritten)
      ? wanted - 1
      : wanted;
  final kept = finished.take(room).toSet();
  return [
    ...own.where(_isPart),
    ...finished.where((name) => !kept.contains(name)),
  ];
}

/// The finished automatic backups in [names] (the app's pattern), newest
/// first, for the import page. The list of what the app wrote is not
/// needed to read one.
List<String> autoBackupsNewestFirst(Iterable<String> names) => [
  for (final name in names)
    if (!_isPart(name) && autoBackupDateOf(name) != null) name,
]..sort((a, b) => autoBackupDateOf(b)!.compareTo(autoBackupDateOf(a)!));

/// Bytes read back from the start of a written file to check it.
const autoBackupHeadBytes = 64 * 1024 + 64;

/// Whether [head], the first bytes of a written file, and [size], the
/// file's size as the folder reports it, describe a whole backup of
/// [expectedSize] bytes: the magic line, a header that reads, and boxes
/// whose lengths add up to the file's size.
bool autoBackupLooksWhole(
  Uint8List head, {
  required int size,
  required int expectedSize,
}) {
  if (size != expectedSize) return false;
  final magic = ascii.encode('ONDEA-BACKUP\n');
  if (head.length < magic.length + 4) return false;
  for (var i = 0; i < magic.length; i++) {
    if (head[i] != magic[i]) return false;
  }
  final length = ByteData.sublistView(head).getUint32(magic.length);
  final start = magic.length + 4;
  if (start + length > head.length) return false;
  try {
    final header = jsonDecode(
      utf8.decode(Uint8List.sublistView(head, start, start + length)),
    );
    if (header is! Map || header['format'] != 'ondea-backup') return false;
    final boxes = header['boxes'];
    if (boxes is! List || boxes.isEmpty) return false;
    var total = start + length;
    for (final box in boxes) {
      final boxLength = box is Map ? box['length'] : null;
      if (boxLength is! int || boxLength < 0) return false;
      total += boxLength;
    }
    return total == size;
  } catch (_) {
    return false;
  }
}

/// Size for people: « 2,4 Mo » / "2.4 MB".
String autoBackupSizeLabel(int bytes, {required bool french}) {
  final unit = french ? ['o', 'Ko', 'Mo', 'Go'] : ['B', 'KB', 'MB', 'GB'];
  var value = bytes.toDouble();
  var index = 0;
  while (value >= 1000 && index < unit.length - 1) {
    value /= 1024;
    index++;
  }
  final text = index == 0 || value >= 10
      ? value.round().toString()
      : value.toStringAsFixed(1);
  return '${french ? text.replaceAll('.', ',') : text} ${unit[index]}';
}
