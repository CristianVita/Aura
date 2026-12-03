import 'dart:convert';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:crypto/crypto.dart';

import 'audio_track.dart';

/// A local snapshot for the car media browser. No network or playback is
/// started here; the hosting audio handler must resolve and play selected IDs.
class CarMediaCatalog {
  CarMediaCatalog({
    required Iterable<AudioTrack> tracks,
    required Set<String> favoriteUris,
    required this.allTracksLabel,
    required this.favoritesLabel,
  }) {
    final unique = <String, AudioTrack>{};
    for (final track in tracks) {
      if (track.uri.isNotEmpty) unique.putIfAbsent(track.uri, () => track);
    }
    final byId = <String, AudioTrack>{};
    final ids = <String>[];
    final favorites = <String>[];
    for (final track in unique.values) {
      final id = 'track:${sha256.convert(utf8.encode(track.uri))}';
      if (byId.containsKey(id)) {
        throw StateError('Media ID collision');
      }
      byId[id] = track;
      ids.add(id);
      if (favoriteUris.contains(track.uri)) favorites.add(id);
    }
    _tracksById = Map.unmodifiable(byId);
    _allTrackIds = List.unmodifiable(ids);
    _favoriteTrackIds = List.unmodifiable(favorites);
  }

  static const rootId = 'root';
  static const allTracksId = 'aura:tracks';
  static const favoritesId = 'aura:favorites';
  static const maxPageSize = 100;

  final String allTracksLabel;
  final String favoritesLabel;
  late final Map<String, AudioTrack> _tracksById;
  late final List<String> _allTrackIds;
  late final List<String> _favoriteTrackIds;

  AudioTrack? trackForId(String id) => _tracksById[id];

  /// Android Auto clients may subscribe without requesting Android pagination.
  /// Range nodes keep those responses bounded and let the host reach every item.
  List<MediaItem> browse(String parentId, {int? page, int? pageSize}) {
    const rangeSize = 48;
    if (page != null || pageSize != null) {
      if (page == null ||
          page < 0 ||
          page > 0x7fffffff ||
          pageSize == null ||
          pageSize < 1 ||
          pageSize > 0x7fffffff) {
        return const [];
      }
      final offset = page * pageSize;
      final limit = math.min(pageSize, maxPageSize);
      if (parentId.contains('/')) {
        final range = browse(parentId);
        if (offset >= range.length) return const [];
        return range.sublist(offset, math.min(offset + limit, range.length));
      }
      return children(parentId, offset: offset, limit: limit);
    }

    final parts = parentId.split('/');
    final id = parts.first;
    final count = switch (id) {
      allTracksId => _allTrackIds.length,
      favoritesId => _favoriteTrackIds.length,
      _ => 0,
    };
    if (parts.length == 1 && count <= rangeSize) {
      return children(parentId, limit: rangeSize);
    }
    if (parts.length > 2 || count == 0) return const [];
    final offset = parts.length == 1 ? 0 : int.tryParse(parts.last);
    if (offset == null ||
        offset < 0 ||
        offset >= count ||
        offset % rangeSize != 0) {
      return const [];
    }
    final next = offset + rangeSize;
    return [
      ...children(id, offset: offset, limit: rangeSize),
      if (next < count)
        MediaItem(
          id: '$id/$next',
          title: '${next + 1}–${math.min(next + rangeSize, count)}',
          playable: false,
        ),
    ];
  }

  /// Returns one bounded page; [offset] is the zero-based item offset.
  List<MediaItem> children(String parentId, {int offset = 0, int limit = 50}) {
    if (offset < 0 || limit < 1 || limit > maxPageSize) {
      throw RangeError('Invalid page');
    }
    if (parentId == rootId) {
      final roots = <MediaItem>[
        MediaItem(id: allTracksId, title: allTracksLabel, playable: false),
        MediaItem(id: favoritesId, title: favoritesLabel, playable: false),
      ];
      if (offset >= roots.length) return const [];
      return roots.sublist(offset, math.min(offset + limit, roots.length));
    }
    final ids = switch (parentId) {
      allTracksId => _allTrackIds,
      favoritesId => _favoriteTrackIds,
      _ => const <String>[],
    };
    if (offset >= ids.length) return const [];
    return ids
        .sublist(offset, math.min(offset + limit, ids.length))
        .map((id) {
          final track = _tracksById[id]!;
          return MediaItem(
            id: id,
            title: track.displayTitle,
            artist: track.displayArtist,
            album: track.album,
            duration: track.durationMs > 0
                ? Duration(milliseconds: track.durationMs)
                : null,
            playable: true,
          );
        })
        .toList(growable: false);
  }
}
