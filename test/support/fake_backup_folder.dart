import 'dart:typed_data';

import 'package:musify/ongaku/sauvegarde/backup_folder.dart';

/// A folder in memory, with the failures a real one can have.
class FakeFolder implements BackupFolder {
  final files = <String, Uint8List>{};
  BackupFolderState folderState = BackupFolderState.ok;
  bool canRename = true;
  bool cutWrites = false;
  bool failWrites = false;
  final deleted = <String>[];
  int chunksWritten = 0;

  @override
  Future<BackupFolderState> state() async => folderState;

  @override
  Future<String?> label() async => 'Drive';

  @override
  Future<List<BackupFolderEntry>> list() async {
    _check();
    return [
      for (final e in files.entries)
        BackupFolderEntry(name: e.key, size: e.value.length),
    ];
  }

  void _check() {
    if (folderState != BackupFolderState.ok) throw StateError('gone');
  }

  @override
  Future<void> write(String name, Stream<Uint8List> chunks) async {
    _check();
    if (failWrites) throw StateError('disk full');
    final out = BytesBuilder();
    await for (final chunk in chunks) {
      chunksWritten++;
      out.add(chunk);
    }
    final bytes = out.takeBytes();
    files[name] = cutWrites
        ? Uint8List.sublistView(bytes, 0, bytes.length ~/ 2)
        : bytes;
  }

  @override
  Future<bool> rename(String from, String to) async {
    _check();
    if (!canRename) return false;
    files[to] = files.remove(from)!;
    return true;
  }

  @override
  Future<void> copy(String from, String to) async {
    _check();
    files[to] = Uint8List.fromList(files[from]!);
  }

  @override
  Future<Uint8List> read(String name, {int? maxBytes}) async {
    _check();
    final bytes = files[name]!;
    return maxBytes == null || maxBytes >= bytes.length
        ? bytes
        : Uint8List.sublistView(bytes, 0, maxBytes);
  }

  @override
  Future<void> delete(String name) async {
    _check();
    deleted.add(name);
    files.remove(name);
  }
}
