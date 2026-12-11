/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:math';

/// Breeze 3.0 « Profils »: one person of the family on a shared phone or
/// tablet. Each profile has its own library, history, statistics, tastes,
/// resume point, downloads list and personal settings (see
/// `profils_data.dart`).
class BreezeProfil {
  const BreezeProfil({
    required this.id,
    required this.name,
    this.color = 0,
    this.emoji = '',
    this.createdAt,
  });

  /// Never changes once given. The profile that held the library before
  /// 3.0 is [mainId].
  final String id;
  final String name;

  /// Index in [profilColors].
  final int color;

  /// One emoji, or empty: the initial of [name] shows instead.
  final String emoji;
  final DateTime? createdAt;

  /// The first profile: the library as it was before profiles existed.
  static const mainId = 'main';

  /// The longest name kept.
  static const maxName = 24;

  /// At most this many profiles on one device.
  static const maxCount = 8;

  BreezeProfil copyWith({String? name, int? color, String? emoji}) =>
      BreezeProfil(
        id: id,
        name: name ?? this.name,
        color: color ?? this.color,
        emoji: emoji ?? this.emoji,
        createdAt: createdAt,
      );

  Map<String, Object?> toMap() => {
    'id': id,
    'name': name,
    'color': color,
    'emoji': emoji,
    if (createdAt != null) 'createdAt': createdAt!.toUtc().toIso8601String(),
  };

  /// Null when [raw] is not a profile (a damaged or hostile value).
  static BreezeProfil? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final name = raw['name'];
    if (id is! String || !isValidId(id)) return null;
    if (name is! String) return null;
    final clean = cleanProfilName(name);
    final color = raw['color'];
    final emoji = raw['emoji'];
    return BreezeProfil(
      id: id,
      name: clean.isEmpty ? '?' : clean,
      color: color is int && color >= 0 && color < profilColors.length
          ? color
          : 0,
      emoji: emoji is String ? cleanProfilEmoji(emoji) : '',
      createdAt: DateTime.tryParse(raw['createdAt']?.toString() ?? ''),
    );
  }

  static final _id = RegExp(r'^[a-z0-9]{1,16}$');

  static bool isValidId(String id) => _id.hasMatch(id);

  /// A new random id (8 hex digits), different from [taken].
  static String newId(Iterable<String> taken, {Random? random}) {
    final r = random ?? Random.secure();
    final used = taken.toSet();
    while (true) {
      final id = List.generate(
        4,
        (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
      if (!used.contains(id) && id != mainId) return id;
    }
  }

  /// What the round avatar shows: the emoji, else the first letter.
  String get badge {
    if (emoji.isNotEmpty) return emoji;
    final runes = name.trim().runes;
    if (runes.isEmpty) return '?';
    return String.fromCharCode(runes.first).toUpperCase();
  }

  @override
  bool operator ==(Object other) =>
      other is BreezeProfil &&
      other.id == id &&
      other.name == name &&
      other.color == color &&
      other.emoji == emoji;

  @override
  int get hashCode => Object.hash(id, name, color, emoji);
}

/// Avatar colours (ARGB), picked in the add / edit sheet.
const profilColors = <int>[
  0xFFFF2E7E, // pink
  0xFF5E5CE6, // indigo
  0xFF0A84FF, // blue
  0xFF30B0C7, // teal
  0xFF34C759, // green
  0xFFFF9F0A, // orange
  0xFFFF453A, // red
  0xFFAF52DE, // purple
];

/// Emojis offered for the avatar (none is also a choice).
const profilEmojis = <String>[
  '🎧',
  '🎸',
  '🎹',
  '🎤',
  '🎻',
  '🥁',
  '🌙',
  '☀️',
  '🌊',
  '🌸',
  '🦊',
  '🐱',
  '🐶',
  '🐼',
  '🚀',
  '⭐',
];

/// Trims, folds spaces and control characters, and cuts a name.
String cleanProfilName(String raw) {
  final folded = raw
      .replaceAll(
        RegExp('[\\u0000-\\u001F\\u007F\\u200B-\\u200F\\u2028-\\u202E]'),
        '',
      )
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  final runes = folded.runes.toList();
  if (runes.length <= BreezeProfil.maxName) return folded;
  return String.fromCharCodes(runes.take(BreezeProfil.maxName)).trim();
}

/// Keeps one of [profilEmojis] (anything else becomes no emoji).
String cleanProfilEmoji(String raw) => profilEmojis.contains(raw) ? raw : '';

/// The key that pairs a profile across devices for the synchro: its name,
/// lower case, without accents or signs ("Maman" and "maman " match).
String profilSyncKey(String name) {
  const accents = {
    'à': 'a', 'â': 'a', 'ä': 'a', 'á': 'a', 'ã': 'a', //
    'ç': 'c',
    'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e', //
    'î': 'i', 'ï': 'i', 'í': 'i', 'ì': 'i', //
    'ô': 'o', 'ö': 'o', 'ó': 'o', 'ò': 'o', 'õ': 'o', //
    'ù': 'u', 'û': 'u', 'ü': 'u', 'ú': 'u', //
    'ÿ': 'y', 'ñ': 'n', 'œ': 'oe', 'æ': 'ae',
  };
  final buffer = StringBuffer();
  for (final char in cleanProfilName(name).toLowerCase().split('')) {
    final plain = accents[char] ?? char;
    if (RegExp(r'^[a-z0-9]+$').hasMatch(plain)) buffer.write(plain);
  }
  final key = buffer.toString();
  return key.isEmpty
      ? 'profil'
      : (key.length > 24 ? key.substring(0, 24) : key);
}
