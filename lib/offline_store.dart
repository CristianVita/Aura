import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'audio_track.dart';
import 'offline_storage.dart';
import 'offline_check_report.dart';
import 'download_network_policy.dart';
import 'managed_storage_location.dart';

typedef OpenOfflineDownload =
    Future<({http.StreamedResponse response, void Function() close})> Function(
      Uri uri,
    );

class OfflineStore extends OfflineStorage {
  OfflineStore({
    required this.open,
    Future<Directory> Function()? directory,
    Future<File> Function()? locationFile,
    this.maxBytes = 512 * 1024 * 1024,
    this.networkGuard,
    bool? cleanupInterrupted,
  }) : _location = ManagedStorageLocation(
         defaultDirectory: directory ?? _defaultDirectory,
         configFile:
             locationFile ?? (directory == null ? _defaultLocationFile : null),
         folderPrefix: 'AuraOffline-',
       ),
       cleanupInterrupted = cleanupInterrupted ?? Platform.isAndroid;
  final OpenOfflineDownload open;
  final ManagedStorageLocation _location;
  final int maxBytes;
  final DownloadNetworkGuard? networkGuard;
  final bool cleanupInterrupted;
  final Set<String> _busy = {};
  final Map<String, Future<void>> _operations = {};
  static Future<Directory> _defaultDirectory() async => Directory(
    p.join((await getApplicationSupportDirectory()).path, 'offline_audio_v1'),
  );
  static Future<File> _defaultLocationFile() async => File(
    p.join(
      (await getApplicationSupportDirectory()).path,
      'offline_location.json',
    ),
  );
  @override
  bool get supportsMoving => _location.configFile != null;
  @override
  bool get moving => _location.moving;
  @override
  bool get updating => moving || _busy.isNotEmpty;
  @override
  bool busy(String uri) => moving || _busy.contains(uri);
  String _key(String uri) => sha256.convert(utf8.encode(uri)).toString();
  void _validateUri(String uri) {
    final parsed = Uri.tryParse(uri);
    if (parsed == null ||
        parsed.scheme != 'aura' ||
        parsed.host != 'navidrome' ||
        parsed.pathSegments.length != 2 ||
        parsed.hasQuery ||
        parsed.hasFragment ||
        parsed.userInfo.isNotEmpty ||
        parsed.pathSegments.any((part) => part.isEmpty)) {
      throw const FormatException('Invalid server track');
    }
  }

  Future<Directory> _root() => _location.root();

  @override
  Future<String> storagePath() async => (await _location.directory()).path;

  @override
  Future<bool> moveStorage(
    String? destination, {
    required bool Function() canMove,
  }) async {
    final operation = _location.moveTo(
      destination,
      collect: _collectForMove,
      canMove: canMove,
    );
    notifyListeners();
    try {
      return await operation;
    } finally {
      notifyListeners();
    }
  }

  Future<List<StorageCopy>> _collectForMove(Directory root) async {
    final files = <StorageCopy>[];
    final manifestPattern = RegExp(r'^[a-f0-9]{64}\.json$');
    await for (final item in root.list(followLinks: false)) {
      if (!manifestPattern.hasMatch(p.basename(item.path))) continue;
      if (item is! File) throw const FormatException('Invalid download record');
      final raw = jsonDecode(await item.readAsString());
      if (raw is! Map || raw['uri'] is! String) {
        throw const FormatException('Invalid download record');
      }
      final uri = raw['uri'] as String;
      _validateUri(uri);
      final row = await _read(uri, root);
      if (p.basename(item.path) != '${_key(uri)}.json' || row == null) {
        throw const FormatException('Invalid download record');
      }
      final audio = File(p.join(root.path, row['file'] as String));
      if (await audio.length() != row['length']) {
        throw const FormatException('Invalid download length');
      }
      files.add((source: audio, sha256: row['sha256'] as String));
      files.add((source: item, sha256: null));
    }
    return files;
  }

  Future<Map<String, dynamic>?> _read(String uri, Directory root) async {
    final file = File(p.join(root.path, '${_key(uri)}.json'));
    if (!await file.exists()) return null;
    try {
      final row = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      final name = row['file'] as String;
      if (row['version'] != 1 ||
          row['uri'] != uri ||
          !RegExp('^${_key(uri)}_[a-f0-9]{16}\\.(mp3|m4a|ogg|flac|wav|audio)\$')
              .hasMatch(name) ||
          row['length'] is! int ||
          (row['length'] as int) <= 0 ||
          (row['length'] as int) > maxBytes ||
          [
            'id',
            'uri',
            'title',
            'artist',
            'album',
            'genre',
            'coverId',
            'folder',
          ].any((key) => row[key] is! String) ||
          row['durationMs'] is! int ||
          row['modifiedSeconds'] is! int ||
          row['sha256'] is! String ||
          !RegExp(r'^[a-f0-9]{64}$').hasMatch(row['sha256'] as String)) {
        return null;
      }
      return row;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> hasRecord(String uri) async {
    _validateUri(uri);
    final root = await _root();
    return File(p.join(root.path, '${_key(uri)}.json')).exists();
  }

  @override
  Future<Uri?> localUri(String uri) async {
    _validateUri(uri);
    if (moving) return null;
    final root = await _root();
    final row = await _read(uri, root);
    if (row == null) return null;
    final file = File(p.join(root.path, row['file'] as String));
    try {
      if (!await file.exists() || await file.length() != row['length']) {
        return null;
      }
      final digest = (await sha256.bind(file.openRead()).first).toString();
      return digest == row['sha256'] &&
              !moving &&
              p.equals(root.path, (await _location.directory()).path)
          ? file.uri
          : null;
    } on FileSystemException {
      return null;
    }
  }

  // Keep the report private even if the user moves audio to removable storage.
  Future<File> _reportFile() async =>
      File(p.join((await _location.defaultDirectory()).path, 'last-check.v1'));

  @override
  Future<OfflineCheckReport?> lastCheck() async {
    try {
      final file = await _reportFile();
      return await file.exists()
          ? OfflineCheckReport.decode(await file.readAsString())
          : null;
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
  }

  @override
  Future<void> saveCheck(OfflineCheckReport report) async {
    final file = await _reportFile();
    await file.parent.create(recursive: true);
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(report.encode(), flush: true);
    await temp.rename(file.path);
  }

  @override
  Future<List<Map<String, Object?>>> cachedTracks() => _readTracks(false);

  @override
  Future<List<Map<String, Object?>>> checkIndex() => _readTracks(true);

  Future<List<Map<String, Object?>>> _readTracks(bool includeRevision) async {
    final root = await _root();
    final rows = <Map<String, Object?>>[];
    await for (final item in root.list(followLinks: false)) {
      if (item is! File ||
          !RegExp(r'^[a-f0-9]{64}\.json$').hasMatch(p.basename(item.path))) {
        continue;
      }
      try {
        final raw =
            jsonDecode(await item.readAsString()) as Map<String, dynamic>;
        final uri = raw['uri'] as String;
        _validateUri(uri);
        if (p.basename(item.path) != '${_key(uri)}.json') continue;
        final row = await _read(uri, root);
        if (row == null) continue;
        final stat = includeRevision
            ? await File(p.join(root.path, row['file'] as String)).stat()
            : null;
        rows.add({
          if (stat != null)
            'fileBytes': stat.type == FileSystemEntityType.notFound
                ? 0
                : stat.size,
          if (stat != null)
            'revision': [
              row['file'],
              stat.size,
              stat.modified.microsecondsSinceEpoch,
            ],
          for (final key in [
            'id',
            'uri',
            'title',
            'artist',
            'album',
            'genre',
            'coverId',
            'folder',
            'modifiedSeconds',
            'durationMs',
            'length',
          ])
            key: row[key],
          'year': metadataYear(row['year']),
          'albumId': row['albumId'] is String ? row['albumId'] : '',
          'albumArtist': row['albumArtist'] is String ? row['albumArtist'] : '',
          'trackNumber': metadataIndex(row['trackNumber']),
          'discNumber': metadataIndex(row['discNumber']),
          'replayGain': ?row['replayGain'],
        });
      } catch (_) {
        continue;
      }
    }
    return rows;
  }

  @override
  Future<OfflineMediaUsage> mediaUsage() async {
    final root = await _root();
    var count = 0, bytes = 0;
    await for (final item in root.list(followLinks: false)) {
      if (item is! File ||
          !RegExp(r'^[a-f0-9]{64}\.json$').hasMatch(p.basename(item.path))) {
        continue;
      }
      try {
        final raw = jsonDecode(await item.readAsString());
        if (raw is! Map || raw['uri'] is! String) continue;
        final uri = raw['uri'] as String;
        _validateUri(uri);
        if (p.basename(item.path) != '${_key(uri)}.json') continue;
        final row = await _read(uri, root);
        if (row == null) continue;
        final file = File(p.join(root.path, row['file'] as String));
        final length = await file.length();
        if (length != row['length']) continue;
        count++;
        bytes += length;
      } on FormatException {
        continue;
      } on FileSystemException {
        continue;
      } on TypeError {
        continue;
      }
    }
    return OfflineMediaUsage(tracks: count, bytes: bytes);
  }

  @override
  Future<void> download(AudioTrack track) => _queueDownload(track);

  @override
  Future<void> redownload(
    AudioTrack track, {
    required bool Function() canReplace,
  }) => _queueDownload(track, canReplace: canReplace);

  Future<void> _queueDownload(AudioTrack track, {bool Function()? canReplace}) {
    _validateUri(track.uri);
    if (moving) return Future.error(StateError('Storage is moving'));
    final active = _operations[track.uri];
    if (active != null && canReplace == null) return active;
    if (_busy.contains(track.uri)) {
      return Future.error(StateError('Offline operation in progress'));
    }
    return _operations.putIfAbsent(track.uri, () {
      final future = _location.write(
        () => _download(track, canReplace: canReplace),
      );
      return future.whenComplete(() {
        _operations.remove(track.uri);
      });
    });
  }

  Future<void> _deleteOwned(File? file, bool owned) async {
    if (!owned || file == null) return;
    try {
      if (await file.exists()) await file.delete();
    } on FileSystemException {
      /* A later cleanup can retry. */
    }
  }

  Future<void> _cleanInterruptedParts(String uri, Directory root) async {
    final prefix = _key(uri);
    final pattern = RegExp(
      '^$prefix'
      r'_[a-f0-9]{16}\.(?:mp3|m4a|ogg|flac|wav|audio|json)\.part$',
    );
    await for (final entry in root.list(followLinks: false)) {
      if (entry is File && pattern.hasMatch(p.basename(entry.path))) {
        try {
          await entry.delete();
        } on FileSystemException catch (_) {}
      }
    }
  }

  Future<void> _download(
    AudioTrack track, {
    bool Function()? canReplace,
  }) async {
    _busy.add(track.uri);
    notifyListeners();
    File? partial;
    File? finalFile;
    File? temporary;
    bool ownsPartial = false, ownsFinal = false, ownsTemporary = false;
    void Function()? close;
    StreamSubscription<bool>? networkSubscription;
    var blocked = false;
    Future<void> checkNetwork() async {
      if (networkGuard != null && !await networkGuard!.allowed()) {
        blocked = true;
        close?.call();
        throw const DownloadNetworkException();
      }
    }

    try {
      final root = await _root();
      if (cleanupInterrupted) await _cleanInterruptedParts(track.uri, root);
      if (canReplace == null && await localUri(track.uri) != null) return;
      if (canReplace?.call() == false) throw StateError('Copy is in use');
      final previous = await _read(track.uri, root);
      if (networkGuard != null) {
        networkSubscription = networkGuard!.changes.listen(
          (permitted) {
            if (!permitted) {
              blocked = true;
              close?.call();
            }
          },
          onError: (_) {
            blocked = true;
            close?.call();
          },
        );
        await checkNetwork();
      }
      final response = await open(Uri.parse(track.uri));
      close = response.close;
      if (blocked) {
        close();
        throw const DownloadNetworkException();
      }
      await checkNetwork();
      if (response.response.statusCode != 200) {
        throw const FormatException('Download failed');
      }
      final mime = (response.response.headers['content-type'] ?? '')
          .split(';')
          .first
          .toLowerCase()
          .trim();
      final extension = switch (mime) {
        'audio/mpeg' || 'audio/mp3' => 'mp3',
        'audio/mp4' || 'audio/x-m4a' => 'm4a',
        'audio/ogg' || 'application/ogg' || 'audio/opus' => 'ogg',
        'audio/flac' || 'audio/x-flac' => 'flac',
        'audio/wav' || 'audio/x-wav' || 'audio/wave' => 'wav',
        'application/octet-stream' => 'audio',
        _ => throw const FormatException('Invalid audio response'),
      };
      final expected = response.response.contentLength;
      if (expected != null && (expected <= 0 || expected > maxBytes)) {
        throw const FormatException('Invalid audio size');
      }
      final random = Random.secure();
      final nonce = List.generate(
        8,
        (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
      final filename = '${_key(track.uri)}_$nonce.$extension';
      finalFile = File(p.join(root.path, filename));
      partial = File(p.join(root.path, '$filename.part'));
      if (await finalFile.exists() || await partial.exists()) {
        throw const FileSystemException('Download collision');
      }
      await partial.create(exclusive: true);
      ownsPartial = true;
      final sink = partial.openWrite();
      var size = 0;
      try {
        await sink.addStream(
          response.response.stream.timeout(const Duration(seconds: 30)).map((
            chunk,
          ) {
            if (blocked) throw const DownloadNetworkException();
            size += chunk.length;
            if (size > maxBytes) throw const FormatException('Audio too large');
            return chunk;
          }),
        );
        await sink.flush();
      } finally {
        await sink.close();
      }
      if (blocked) throw const DownloadNetworkException();
      await checkNetwork();
      if (size == 0 || (expected != null && size != expected)) {
        throw const FormatException('Incomplete audio');
      }
      final digest = (await sha256.bind(partial.openRead()).first).toString();
      await partial.rename(finalFile.path);
      ownsPartial = false;
      ownsFinal = true;
      final row = {
        'version': 1,
        'file': filename,
        'length': size,
        'sha256': digest,
        'id': track.id,
        'uri': track.uri,
        'title': track.title,
        'artist': track.originalArtist,
        'album': track.originalAlbum,
        'albumId': track.albumId,
        'albumArtist': track.originalAlbumArtist,
        'genre': track.originalGenre,
        'year': metadataYear(track.originalYear),
        'trackNumber': metadataIndex(track.originalTrackNumber),
        'discNumber': metadataIndex(track.originalDiscNumber),
        'replayGain': ?track.replayGain?.toJson(),
        'coverId': track.coverId,
        'folder': track.folder,
        'modifiedSeconds': track.modifiedSeconds,
        'durationMs': track.durationMs,
      };
      final manifest = File(p.join(root.path, '${_key(track.uri)}.json'));
      temporary = File(
        p.join(root.path, '${_key(track.uri)}_$nonce.json.part'),
      );
      await temporary.create(exclusive: true);
      ownsTemporary = true;
      await temporary.writeAsString(jsonEncode(row), flush: true);
      try {
        await checkNetwork();
        if (canReplace?.call() == false) throw StateError('Copy is in use');
        await temporary.rename(manifest.path);
        ownsTemporary = false;
      } finally {
        await _deleteOwned(temporary, ownsTemporary);
        ownsTemporary = false;
      }
      ownsFinal = false;
      if (previous != null && previous['file'] != filename) {
        try {
          final old = File(p.join(root.path, previous['file'] as String));
          if (await old.exists()) await old.delete();
        } on FileSystemException {
          // The prior file may still be in use.
        }
      }
    } catch (_) {
      if (blocked) throw const DownloadNetworkException();
      rethrow;
    } finally {
      await networkSubscription?.cancel();
      try {
        close?.call();
      } catch (_) {}
      await _deleteOwned(temporary, ownsTemporary);
      await _deleteOwned(partial, ownsPartial);
      await _deleteOwned(finalFile, ownsFinal);
      _busy.remove(track.uri);
      notifyListeners();
    }
  }

  @override
  Future<void> remove(String uri) => _location.write(() => _remove(uri));

  Future<void> _remove(String uri) async {
    _validateUri(uri);
    if (busy(uri)) throw StateError('Download in progress');
    _busy.add(uri);
    notifyListeners();
    try {
      final root = await _root();
      final row = await _read(uri, root);
      if (row == null) {
        final invalid = File(p.join(root.path, '${_key(uri)}.json'));
        if (await invalid.exists()) await invalid.delete();
        return;
      }
      final audio = File(p.join(root.path, row['file'] as String));
      if (await audio.exists()) await audio.delete();
      final manifest = File(p.join(root.path, '${_key(uri)}.json'));
      if (await manifest.exists()) await manifest.delete();
    } finally {
      _busy.remove(uri);
      notifyListeners();
    }
  }
}
