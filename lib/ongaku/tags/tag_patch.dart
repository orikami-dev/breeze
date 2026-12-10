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
import 'dart:io';
import 'dart:typed_data';

import 'package:musify/ongaku/tags/tag_edit.dart';

/// Breeze 2.5: writes tags without touching a single byte of the audio.
///
/// audio_metadata_reader can write MP3, FLAC and M4A, but it rebuilds the
/// whole tag from its own model: lyrics, comments, ReplayGain, disc
/// numbers and every frame it does not model are lost. So Breeze patches
/// the tag itself: only the frames of the edited fields are replaced, all
/// the others are copied as they are, and the audio follows unchanged. The
/// package still reads the result back to check it (tag_writer.dart).
///
/// A patch is the new beginning of the file ([head]) and the offset where
/// the original file goes on unchanged ([keepFrom]): the new file is
/// `head + original[keepFrom..]`, written by streaming, so a 200 MB FLAC
/// never sits in memory.
class TagPatch {
  const TagPatch(this.head, this.keepFrom);

  final Uint8List head;
  final int keepFrom;
}

/// Why a file is left alone.
enum TagSkipReason {
  /// Ogg, Opus, WAV, AIFF, WMA...: no safe writer.
  format,

  /// An old or unusual tag layout (ID3v2.2, unsynchronised, extended
  /// header, FLAC behind an ID3 tag...).
  layout,

  /// The tag does not parse: better leave it than guess.
  damaged,

  /// Larger than the editor handles.
  tooLarge,

  /// Missing, unreadable, or the phone refused to let Breeze write it.
  access,
}

class TagUnsupported implements Exception {
  const TagUnsupported(this.reason, [this.detail = '']);

  final TagSkipReason reason;
  final String detail;

  @override
  String toString() => 'TagUnsupported(${reason.name}: $detail)';
}

enum TagFormat { mp3, flac, mp4, ogg, wav, aiff, other }

/// The container of a file, from its first bytes (never the extension
/// alone: a renamed file is common).
TagFormat detectTagFormat(Uint8List start, String path) {
  bool at(int offset, String text) {
    if (start.length < offset + text.length) return false;
    for (var i = 0; i < text.length; i++) {
      if (start[offset + i] != text.codeUnitAt(i)) return false;
    }
    return true;
  }

  final ext = path.split('.').last.toLowerCase();
  if (at(0, 'fLaC')) return TagFormat.flac;
  if (at(0, 'ID3')) {
    // An ID3 tag in front of a FLAC stream is not MP3.
    return ext == 'flac' ? TagFormat.flac : TagFormat.mp3;
  }
  if (at(4, 'ftyp')) return TagFormat.mp4;
  if (at(0, 'OggS')) return TagFormat.ogg;
  if (at(0, 'RIFF')) return TagFormat.wav;
  if (at(0, 'FORM')) return TagFormat.aiff;
  if (start.length > 2 && start[0] == 0xFF && (start[1] & 0xE0) == 0xE0) {
    return ext == 'aac' ? TagFormat.other : TagFormat.mp3;
  }
  return TagFormat.other;
}

/// Formats Breeze writes.
bool tagFormatWritable(TagFormat format) =>
    format == TagFormat.mp3 || format == TagFormat.flac;

/// Builds the patch of [file] for [edit] (already normalised).
TagPatch buildTagPatch(RandomAccessFile file, String path, TagEdit edit) {
  file.setPositionSync(0);
  final start = file.readSync(12);
  return switch (detectTagFormat(start, path)) {
    TagFormat.mp3 => _Id3Patcher(file, edit).build(),
    TagFormat.flac => _FlacPatcher(file, edit).build(),
    _ => throw const TagUnsupported(TagSkipReason.format),
  };
}

// --------------------------------------------------------------- ID3v2

class _Id3Patcher {
  _Id3Patcher(this.file, this.edit);

  final RandomAccessFile file;
  final TagEdit edit;

  static const _padding = 1024;
  static const _maxTag = 64 * 1024 * 1024;

  TagPatch build() {
    file.setPositionSync(0);
    final header = file.readSync(10);
    if (header.length == 10 &&
        header[0] == 0x49 &&
        header[1] == 0x44 &&
        header[2] == 0x33) {
      final major = header[3];
      final flags = header[5];
      if (major != 3 && major != 4) {
        throw TagUnsupported(TagSkipReason.layout, 'ID3v2.$major');
      }
      // Unsynchronised, extended header or footer: rare, and easy to get
      // wrong. Left alone.
      if (flags & 0xD0 != 0 || flags & 0x40 != 0) {
        throw const TagUnsupported(TagSkipReason.layout, 'ID3 flags');
      }
      if (header.sublist(6).any((b) => b & 0x80 != 0)) {
        throw const TagUnsupported(TagSkipReason.damaged, 'ID3 size');
      }
      final size = _synchsafe(header, 6);
      if (size > _maxTag || size + 10 > file.lengthSync()) {
        throw const TagUnsupported(TagSkipReason.damaged, 'ID3 size');
      }
      final body = file.readSync(size);
      final frames = _frames(body, major);
      return TagPatch(_tag(major, _edited(frames, major)), 10 + size);
    }
    // No ID3v2 tag: the file must start with MPEG audio; a new ID3v2.3
    // tag (the most widely read version) goes in front.
    if (header.length < 2 || header[0] != 0xFF || header[1] & 0xE0 != 0xE0) {
      throw const TagUnsupported(TagSkipReason.damaged, 'no MPEG sync');
    }
    return TagPatch(_tag(3, _edited(const [], 3)), 0);
  }

  /// The frames of a tag body, raw (header included). Stops at padding.
  List<({String id, Uint8List raw})> _frames(Uint8List body, int major) {
    final frames = <({String id, Uint8List raw})>[];
    var pos = 0;
    while (pos + 10 <= body.length) {
      if (body[pos] == 0) break; // padding
      final id = String.fromCharCodes(body.sublist(pos, pos + 4));
      if (!RegExp(r'^[A-Z0-9]{4}$').hasMatch(id)) {
        throw const TagUnsupported(TagSkipReason.damaged, 'frame id');
      }
      final int size;
      if (major == 4) {
        if (body.sublist(pos + 4, pos + 8).any((b) => b & 0x80 != 0)) {
          throw const TagUnsupported(TagSkipReason.damaged, 'frame size');
        }
        size = _synchsafe(body, pos + 4);
      } else {
        size = ByteData.sublistView(body, pos + 4, pos + 8).getUint32(0);
      }
      final end = pos + 10 + size;
      if (size < 0 || end > body.length) {
        throw const TagUnsupported(TagSkipReason.damaged, 'frame length');
      }
      frames.add((id: id, raw: Uint8List.sublistView(body, pos, end)));
      pos = end;
    }
    return frames;
  }

  /// [frames] with the edited ones replaced, in their order; new frames
  /// at the end, a new cover first.
  List<Uint8List> _edited(
    List<({String id, Uint8List raw})> frames,
    int major,
  ) {
    final yearId = major == 4 ? 'TDRC' : 'TYER';
    final replaced = <TagField, (Set<String>, String)>{
      TagField.title: ({'TIT2'}, 'TIT2'),
      TagField.artist: ({'TPE1'}, 'TPE1'),
      TagField.album: ({'TALB'}, 'TALB'),
      TagField.albumArtist: ({'TPE2'}, 'TPE2'),
      TagField.track: ({'TRCK'}, 'TRCK'),
      TagField.genre: ({'TCON'}, 'TCON'),
      TagField.year: ({'TYER', 'TDRC'}, yearId),
    };
    final drop = <String>{
      for (final entry in replaced.entries)
        if (edit[entry.key] != null) ...entry.value.$1,
    };
    final cover = edit.cover;
    final out = <Uint8List>[];
    if (cover != null) out.add(_frame(major, 'APIC', _apic(cover)));
    for (final frame in frames) {
      if (drop.contains(frame.id)) continue;
      if (cover != null && frame.id == 'APIC' && _isFrontCover(frame.raw)) {
        continue;
      }
      out.add(frame.raw);
    }
    for (final entry in replaced.entries) {
      final value = edit[entry.key];
      if (value == null || value.isEmpty) continue;
      out.add(_frame(major, entry.value.$2, _text(major, value)));
    }
    return out;
  }

  /// A front cover or an « other » picture (what players show): replaced
  /// by a new cover. A frame with flags (compressed...) is replaced too.
  static bool _isFrontCover(Uint8List raw) {
    if (raw[8] != 0 || raw[9] != 0) return true;
    final data = Uint8List.sublistView(raw, 10);
    if (data.isEmpty) return true;
    var pos = 1;
    while (pos < data.length && data[pos] != 0) {
      pos++;
    }
    pos++;
    if (pos >= data.length) return true;
    final type = data[pos];
    return type == 3 || type == 0;
  }

  static Uint8List _apic(Uint8List jpeg) {
    final b = BytesBuilder(copy: false)
      ..addByte(0) // Latin-1
      ..add(latin1.encode('image/jpeg'))
      ..addByte(0)
      ..addByte(3) // front cover
      ..addByte(0) // empty description
      ..add(jpeg);
    return b.toBytes();
  }

  static Uint8List _text(int major, String value) {
    final b = BytesBuilder(copy: false);
    if (major == 4) {
      b
        ..addByte(3)
        ..add(utf8.encode(value));
    } else if (value.codeUnits.every((c) => c <= 0xFF)) {
      b
        ..addByte(0)
        ..add(latin1.encode(value));
    } else {
      b
        ..addByte(1)
        ..add(const [0xFF, 0xFE]);
      for (final unit in value.codeUnits) {
        b
          ..addByte(unit & 0xFF)
          ..addByte(unit >> 8);
      }
    }
    return b.toBytes();
  }

  static Uint8List _frame(int major, String id, Uint8List data) {
    final header = ByteData(10);
    for (var i = 0; i < 4; i++) {
      header.setUint8(i, id.codeUnitAt(i));
    }
    if (major == 4) {
      final size = _toSynchsafe(data.length);
      for (var i = 0; i < 4; i++) {
        header.setUint8(4 + i, size[i]);
      }
    } else {
      header.setUint32(4, data.length);
    }
    return (BytesBuilder(copy: false)
          ..add(header.buffer.asUint8List())
          ..add(data))
        .toBytes();
  }

  static Uint8List _tag(int major, List<Uint8List> frames) {
    final body = BytesBuilder(copy: false);
    for (final frame in frames) {
      body.add(frame);
    }
    body.add(Uint8List(_padding));
    final size = body.length;
    if (size > _maxTag) {
      throw const TagUnsupported(TagSkipReason.tooLarge, 'tag');
    }
    return (BytesBuilder(copy: false)
          ..add(const [0x49, 0x44, 0x33])
          ..addByte(major)
          ..addByte(0)
          ..addByte(0)
          ..add(_toSynchsafe(size))
          ..add(body.takeBytes()))
        .toBytes();
  }

  static int _synchsafe(List<int> b, int offset) =>
      (b[offset] << 21) |
      (b[offset + 1] << 14) |
      (b[offset + 2] << 7) |
      b[offset + 3];

  static List<int> _toSynchsafe(int value) => [
    (value >> 21) & 0x7F,
    (value >> 14) & 0x7F,
    (value >> 7) & 0x7F,
    value & 0x7F,
  ];
}

// ---------------------------------------------------------------- FLAC

class _FlacPatcher {
  _FlacPatcher(this.file, this.edit);

  final RandomAccessFile file;
  final TagEdit edit;

  static const _maxBlocks = 256;
  static const _maxMetadata = 64 * 1024 * 1024;

  static const _keys = <TagField, Set<String>>{
    TagField.title: {'TITLE'},
    TagField.artist: {'ARTIST'},
    TagField.album: {'ALBUM'},
    TagField.albumArtist: {'ALBUMARTIST', 'ALBUM ARTIST', 'ALBUM_ARTIST'},
    TagField.year: {'DATE', 'YEAR'},
    TagField.track: {'TRACKNUMBER'},
    TagField.genre: {'GENRE'},
  };

  static const _writeKey = <TagField, String>{
    TagField.title: 'TITLE',
    TagField.artist: 'ARTIST',
    TagField.album: 'ALBUM',
    TagField.albumArtist: 'ALBUMARTIST',
    TagField.year: 'DATE',
    TagField.track: 'TRACKNUMBER',
    TagField.genre: 'GENRE',
  };

  TagPatch build() {
    file.setPositionSync(0);
    final magic = file.readSync(4);
    if (String.fromCharCodes(magic) != 'fLaC') {
      throw const TagUnsupported(TagSkipReason.layout, 'FLAC behind ID3');
    }
    final blocks = <({int type, Uint8List data})>[];
    var last = false;
    var total = 0;
    while (!last) {
      final header = file.readSync(4);
      if (header.length < 4) {
        throw const TagUnsupported(TagSkipReason.damaged, 'block header');
      }
      last = header[0] & 0x80 != 0;
      final type = header[0] & 0x7F;
      final length = (header[1] << 16) | (header[2] << 8) | header[3];
      total += length;
      if (type == 127 || blocks.length >= _maxBlocks || total > _maxMetadata) {
        throw const TagUnsupported(TagSkipReason.damaged, 'blocks');
      }
      final data = file.readSync(length);
      if (data.length != length) {
        throw const TagUnsupported(TagSkipReason.damaged, 'block length');
      }
      blocks.add((type: type, data: data));
    }
    final keepFrom = file.positionSync();
    if (blocks.isEmpty || blocks.first.type != 0) {
      throw const TagUnsupported(TagSkipReason.damaged, 'no STREAMINFO');
    }

    final out = <({int type, Uint8List data})>[blocks.first];
    final comments = blocks.where((b) => b.type == 4).toList();
    out.add((
      type: 4,
      data: _comments(comments.isEmpty ? null : comments.first),
    ));
    final cover = edit.cover;
    if (cover != null) out.add((type: 6, data: _picture(cover)));
    final padding = <({int type, Uint8List data})>[];
    for (final block in blocks.skip(1)) {
      if (block.type == 4) continue;
      if (block.type == 1) {
        padding.add(block);
        continue;
      }
      if (cover != null && block.type == 6 && _isFrontCover(block.data)) {
        continue;
      }
      out.add(block);
    }
    out.addAll(padding.isEmpty ? [(type: 1, data: Uint8List(1024))] : padding);

    final head = BytesBuilder(copy: false)..add(magic);
    for (var i = 0; i < out.length; i++) {
      final block = out[i];
      if (block.data.length > 0xFFFFFF) {
        throw const TagUnsupported(TagSkipReason.tooLarge, 'block');
      }
      head
        ..addByte((i == out.length - 1 ? 0x80 : 0) | block.type)
        ..addByte((block.data.length >> 16) & 0xFF)
        ..addByte((block.data.length >> 8) & 0xFF)
        ..addByte(block.data.length & 0xFF)
        ..add(block.data);
    }
    return TagPatch(head.toBytes(), keepFrom);
  }

  static bool _isFrontCover(Uint8List data) {
    if (data.length < 4) return true;
    final type = ByteData.sublistView(data, 0, 4).getUint32(0);
    return type == 3 || type == 0;
  }

  /// The Vorbis comment block: the vendor and every comment kept, the
  /// edited ones replaced.
  Uint8List _comments(({int type, Uint8List data})? block) {
    var vendor = utf8.encode('Breeze');
    final kept = <Uint8List>[];
    if (block != null) {
      final data = ByteData.sublistView(block.data);
      var pos = 0;
      int u32() {
        if (pos + 4 > block.data.length) {
          throw const TagUnsupported(TagSkipReason.damaged, 'comments');
        }
        final v = data.getUint32(pos, Endian.little);
        pos += 4;
        return v;
      }

      Uint8List bytes(int n) {
        if (n < 0 || pos + n > block.data.length) {
          throw const TagUnsupported(TagSkipReason.damaged, 'comments');
        }
        final v = Uint8List.sublistView(block.data, pos, pos + n);
        pos += n;
        return v;
      }

      vendor = bytes(u32());
      final count = u32();
      final drop = <String>{
        for (final entry in _keys.entries)
          if (edit[entry.key] != null) ...entry.value,
        if (edit.track != null && edit.track!.contains('/')) ...{
          'TRACKTOTAL',
          'TOTALTRACKS',
        },
      };
      for (var i = 0; i < count; i++) {
        final entry = bytes(u32());
        final eq = entry.indexOf(0x3D);
        final key = eq <= 0
            ? ''
            : ascii
                  .decode(entry.sublist(0, eq), allowInvalid: true)
                  .toUpperCase();
        if (drop.contains(key)) continue;
        kept.add(entry);
      }
    }
    for (final entry in _writeKey.entries) {
      final value = edit[entry.key];
      if (value == null || value.isEmpty) continue;
      if (entry.key == TagField.track && value.contains('/')) {
        final parts = value.split('/');
        kept
          ..add(utf8.encode('TRACKNUMBER=${parts[0]}'))
          ..add(utf8.encode('TRACKTOTAL=${parts[1]}'));
        continue;
      }
      kept.add(utf8.encode('${entry.value}=$value'));
    }
    final out = BytesBuilder(copy: false);
    void u32(int v) {
      final b = ByteData(4)..setUint32(0, v, Endian.little);
      out.add(b.buffer.asUint8List());
    }

    u32(vendor.length);
    out.add(vendor);
    u32(kept.length);
    for (final entry in kept) {
      u32(entry.length);
      out.add(entry);
    }
    return out.toBytes();
  }

  static Uint8List _picture(Uint8List jpeg) {
    final size = jpegSize(jpeg);
    final out = BytesBuilder(copy: false);
    void u32(int v) {
      final b = ByteData(4)..setUint32(0, v);
      out.add(b.buffer.asUint8List());
    }

    const mime = 'image/jpeg';
    u32(3);
    u32(mime.length);
    out.add(ascii.encode(mime));
    u32(0); // description
    u32(size?.width ?? 0);
    u32(size?.height ?? 0);
    u32(24);
    u32(0);
    u32(jpeg.length);
    out.add(jpeg);
    return out.toBytes();
  }
}

/// Width and height of a JPEG, from its frame header; null if not found.
({int width, int height})? jpegSize(Uint8List jpeg) {
  var pos = 2;
  while (pos + 9 < jpeg.length) {
    if (jpeg[pos] != 0xFF) return null;
    final marker = jpeg[pos + 1];
    if (marker == 0xD8 || (marker >= 0xD0 && marker <= 0xD7)) {
      pos += 2;
      continue;
    }
    final length = (jpeg[pos + 2] << 8) | jpeg[pos + 3];
    final isFrame =
        marker >= 0xC0 &&
        marker <= 0xCF &&
        marker != 0xC4 &&
        marker != 0xC8 &&
        marker != 0xCC;
    if (isFrame) {
      return (
        height: (jpeg[pos + 5] << 8) | jpeg[pos + 6],
        width: (jpeg[pos + 7] << 8) | jpeg[pos + 8],
      );
    }
    if (length < 2) return null;
    pos += 2 + length;
  }
  return null;
}
