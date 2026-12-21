import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'audio_track.dart';
import 'navidrome.dart';
import 'offline_storage.dart';
import 'download_network_policy.dart';
import 'offline_store_stub.dart' if (dart.library.io) 'offline_store.dart';

import 'desktop_library_stub.dart' if (dart.library.io) 'desktop_library.dart';

/// Keeps the Android method-channel contract while providing Windows storage.
class AudioLibrary {
  const AudioLibrary({
    this.offlineStore,
    this.navidromeRepository,
    this.localInvoke,
  });
  final OfflineStorage? offlineStore;
  final NavidromeRepository? navidromeRepository;
  final Future<Object?> Function(String, Object?)? localInvoke;
  static const _channel = MethodChannel(
    'com.example.symphonium_clone/audio_library',
  );
  static final _desktop = DesktopLibrary();
  static final navidrome = NavidromeRepository(
    readCache: () async => await _local('loadServerCache', null) as String?,
    writeCache: (json) async {
      await _local('saveServerCache', {'json': json});
    },
  );
  static final downloadNetwork = DownloadNetworkPolicy();
  static final offline = OfflineStore(
    open: (uri) async {
      await downloadNetwork.load();
      final bitrate = downloadNetwork.downloadBitrate;
      return navidrome.openDownload(
        uri,
        quality: bitrate == 0
            ? const NavidromeStreamQuality.original()
            : NavidromeStreamQuality.limited(bitrate),
      );
    },
    networkGuard: downloadNetwork,
  );
  static bool get isWindows =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  Future<T?> invokeMethod<T>(String method, [Object? arguments]) async {
    final downloads = offlineStore ?? offline;
    final servers = navidromeRepository ?? navidrome;
    if (method == 'resolvePlaybackUri') {
      final uri = Uri.parse((arguments as Map)['uri'] as String);
      if (uri.scheme == 'aura') {
        // A damaged download must not silently use a metered connection.
        if (await downloads.hasRecord(uri.toString())) {
          final local = await downloads.localUri(uri.toString());
          if (local == null) throw StateError('Offline copy unavailable');
          return local.toString() as T;
        }
        final quality =
            (arguments['quality'] as NavidromeStreamQuality?) ??
            const NavidromeStreamQuality.original();
        return (await servers.resolve(uri, quality: quality)).toString() as T;
      }
      return uri.toString() as T;
    }
    if (method == 'loadArtwork') {
      final uri = Uri.parse((arguments as Map)['uri'] as String);
      if (uri.scheme == 'aura') return await servers.artwork(uri) as T?;
    }
    if (method == 'loadLibrary') {
      return await loadCatalog(arguments: arguments) as T;
    }
    final local = await (localInvoke ?? _local)(method, arguments);
    if (method == 'scanAudio' ||
        method == 'chooseAudioFolder' ||
        method == 'removeAudioFolder') {
      if (local == null && method == 'chooseAudioFolder') return null;
      return await _mergeCatalog(local) as T;
    }
    return local as T?;
  }

  Future<List<Object?>> loadCatalog({
    Object? arguments,
    ValueChanged<String>? report,
  }) async {
    report?.call('localCatalogStarted');
    final local = await _readLocalCatalog(arguments);
    report?.call('localCatalogRead');
    return _mergeCatalog(local, report: report);
  }

  Future<Object?> _readLocalCatalog(Object? arguments) async {
    if (arguments == null &&
        localInvoke == null &&
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android) {
      try {
        final bytes = await _channel.invokeMethod<Uint8List>(
          'loadLibrarySnapshot',
        );
        if (bytes != null) return _decodeLibrarySnapshot(bytes);
      } on FormatException {
        // Let the native reader recover the index if the snapshot is damaged.
      } on PlatformException {
        // The native reader also handles unreadable indexes.
      } on MissingPluginException {
        // Older Android hosts still support the row-based method.
      }
    }
    return (localInvoke ?? _local)('loadLibrary', arguments);
  }

  List<Map<String, Object?>> _decodeLibrarySnapshot(Uint8List bytes) {
    final root = jsonDecode(utf8.decode(bytes));
    if (root is! Map || root['version'] != 3 || root['tracks'] is! List) {
      throw const FormatException('Invalid Android library snapshot');
    }
    const textFields = ['id', 'title', 'artist', 'album', 'uri', 'folder'];
    const numberFields = ['durationMs', 'modifiedSeconds'];
    const optionalTextFields = ['genre', 'albumArtist'];
    const optionalNumberFields = ['year', 'trackNumber', 'discNumber'];
    return (root['tracks'] as List)
        .map((row) {
          if (row is! Map ||
              textFields.any((field) => row[field] is! String) ||
              numberFields.any((field) => row[field] is! int) ||
              optionalTextFields.any(
                (field) => row[field] != null && row[field] is! String,
              ) ||
              optionalNumberFields.any(
                (field) => row[field] != null && row[field] is! int,
              )) {
            throw const FormatException('Invalid Android library row');
          }
          return <String, Object?>{
            for (final field in textFields) field: row[field],
            for (final field in numberFields) field: row[field],
            for (final field in optionalTextFields) field: row[field] ?? '',
            for (final field in optionalNumberFields)
              field: metadataIndex(row[field]),
          };
        })
        .toList(growable: false);
  }

  Future<List<Object?>> _mergeCatalog(
    Object? local, {
    ValueChanged<String>? report,
  }) async {
    final merged = <Object?>[...?local as List?];
    final seen = <String>{};
    try {
      for (final row
          in await (navidromeRepository ?? navidrome).cachedTracks()) {
        final uri = row['uri'] as String?;
        if (uri != null && seen.add(uri)) merged.add(row);
      }
    } catch (_) {
      // A damaged server cache must not hide local music.
    }
    report?.call('navidromeCatalogRead');
    try {
      for (final row in await (offlineStore ?? offline).cachedTracks()) {
        final uri = row['uri'] as String?;
        if (uri != null && seen.add(uri)) merged.add(row);
      }
    } catch (_) {
      // A damaged offline cache must not hide the rest of the library.
    }
    report?.call('offlineCatalogRead');
    return merged;
  }

  static Future<Object?> _local(String method, Object? arguments) => isWindows
      ? _desktop.invoke(method, arguments)
      : _channel.invokeMethod<Object?>(method, arguments);

  Future<List<T>?> invokeListMethod<T>(
    String method, [
    Object? arguments,
  ]) async => (await invokeMethod<List<Object?>>(method, arguments))?.cast<T>();
}
