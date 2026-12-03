import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

typedef StorageCopy = ({File source, String? sha256});

/// Switches an active directory only after all managed files have been copied.
class ManagedStorageLocation {
  ManagedStorageLocation({
    required this.defaultDirectory,
    required this.configFile,
    required this.folderPrefix,
  });

  final Future<Directory> Function() defaultDirectory;
  final Future<File> Function()? configFile;
  final String folderPrefix;
  Future<String?>? _loading;
  String? _custom;
  bool moving = false;
  int _writers = 0;

  Future<String?> _load() async {
    final file = await configFile?.call();
    if (file == null || !await file.exists()) return null;
    final data = jsonDecode(await file.readAsString());
    if (data is! Map ||
        data['version'] != 1 ||
        data['path'] is! String ||
        !p.isAbsolute(data['path'] as String) ||
        !p.basename(data['path'] as String).startsWith(folderPrefix)) {
      throw const FormatException('Invalid storage location');
    }
    return _custom = data['path'] as String;
  }

  Future<Directory> directory() async {
    await (_loading ??= _load());
    return _custom == null ? defaultDirectory() : Directory(_custom!);
  }

  Future<Directory> root() async {
    final dir = await directory();
    if (_custom == null) {
      await dir.create(recursive: true);
    } else if (await FileSystemEntity.type(dir.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      throw const FileSystemException('Storage location unavailable');
    }
    return dir;
  }

  Future<T> write<T>(Future<T> Function() action) async {
    if (moving) throw StateError('Storage is moving');
    _writers++;
    try {
      return await action();
    } finally {
      _writers--;
    }
  }

  /// Returns false if the move completed but an old copy could not be removed.
  Future<bool> moveTo(
    String? selectedParent, {
    required Future<List<StorageCopy>> Function(Directory) collect,
    required bool Function() canMove,
  }) async {
    if (moving || _writers != 0 || !canMove() || configFile == null) {
      throw StateError('Storage is in use');
    }
    moving = true;
    Directory? destination;
    File? pendingConfig;
    final copied = <File>[];
    final originals = <({File file, FileStat stat})>[];
    var switched = false;
    try {
      final source = Directory(await (await root()).resolveSymbolicLinks());
      final parent = selectedParent == null
          ? (await defaultDirectory()).parent
          : Directory(selectedParent);
      final canonicalParent = await parent.resolveSymbolicLinks();
      if (p.equals(source.parent.path, canonicalParent)) return true;
      if (p.equals(canonicalParent, source.path) ||
          p.isWithin(source.path, canonicalParent)) {
        throw const FileSystemException('Destination is inside active storage');
      }

      final files = await collect(source);
      destination = await Directory(canonicalParent).createTemp(folderPrefix);
      for (final (source: input, sha256: expectedDigest) in files) {
        if (await FileSystemEntity.type(input.path, followLinks: false) !=
            FileSystemEntityType.file) {
          throw const FileSystemException('Managed file unavailable');
        }
        final stat = await input.stat();
        final expected =
            expectedDigest ??
            (await sha256.bind(input.openRead()).first).toString();
        final output = File(p.join(destination.path, p.basename(input.path)));
        await output.create(exclusive: true);
        copied.add(output);
        await input.copy(output.path);
        if (await output.length() != stat.size ||
            (await sha256.bind(output.openRead()).first).toString() !=
                expected) {
          throw const FormatException('Copy verification failed');
        }
        await output.setLastModified(stat.modified);
        originals.add((file: input, stat: stat));
      }

      final config = await configFile!();
      await config.parent.create(recursive: true);
      pendingConfig = File('${config.path}.tmp');
      await pendingConfig.writeAsString(
        jsonEncode({'version': 1, 'path': destination.path}),
        flush: true,
      );
      if (!canMove()) throw StateError('Storage is in use');
      await pendingConfig.rename(config.path);
      _custom = destination.path;
      switched = true;
      var cleaned = true;
      for (final original in originals) {
        try {
          final type = await FileSystemEntity.type(
            original.file.path,
            followLinks: false,
          );
          if (type == FileSystemEntityType.notFound) continue;
          final current = await original.file.stat();
          if (type == FileSystemEntityType.file &&
              current.size == original.stat.size &&
              current.modified == original.stat.modified) {
            await original.file.delete();
          } else {
            cleaned = false;
          }
        } on FileSystemException {
          cleaned = false;
        }
      }
      return cleaned;
    } finally {
      try {
        await _delete(pendingConfig);
        if (!switched && destination != null) {
          for (final file in copied) {
            await _delete(file);
          }
          await _delete(destination);
        }
      } finally {
        moving = false;
      }
    }
  }

  Future<void> _delete(FileSystemEntity? item) async {
    try {
      await item?.delete();
    } on FileSystemException {
      // Files left after an interrupted move do not become active copies.
    }
  }
}
