import 'audio_track.dart';
import 'library_catalog.dart';
import 'library_preferences.dart';

typedef OfflineCopy = ({AudioTrack track, int? bytes});
typedef OfflineAlbumKey = ({
  String source,
  String title,
  String id,
  String artist,
});

int? offlineBytes(Iterable<OfflineCopy> copies) {
  var total = 0;
  for (final copy in copies) {
    final bytes = copy.bytes;
    if (bytes == null) return null;
    total += bytes;
  }
  return total;
}

String _artist(AudioTrack track) => track.albumArtist.trim().isEmpty
    ? track.artist.trim()
    : track.albumArtist.trim();

OfflineAlbumKey _fallback(AudioTrack track) {
  final uri = Uri.tryParse(track.uri);
  final source = uri != null && uri.pathSegments.isNotEmpty
      ? uri.pathSegments.first
      : track.folder;
  return (
    source: source,
    title: track.album.trim().toLowerCase(),
    id: '',
    artist: _artist(track).toLowerCase(),
  );
}

class OfflineAlbum {
  OfflineAlbum(this.key, this.copies, this._allCopies)
    : bytes = offlineBytes(copies);
  final OfflineAlbumKey key;
  final List<OfflineCopy> copies;
  final int? bytes;
  final List<OfflineCopy> _allCopies;

  List<AudioTrack> playbackTracks() =>
      sortLibraryTracks(_allCopies.map((c) => c.track), TrackSort.albumOrder);

  String get title => copies.first.track.album.trim();
  String get source => copies.first.track.folder.trim();
  late final String artist =
      copies.every(
        (c) =>
            _artist(c.track).toLowerCase() ==
            _artist(copies.first.track).toLowerCase(),
      )
      ? _artist(copies.first.track)
      : '';
}

/// Resolve legacy copies against the whole library, even during a search.
List<OfflineAlbum> offlineAlbums(
  List<OfflineCopy> all,
  List<OfflineCopy> visible,
  OfflineSort sort,
) {
  final ids = <OfflineAlbumKey, Set<String>>{};
  for (final copy in all) {
    final track = copy.track;
    if (track.albumId.isNotEmpty) {
      (ids[_fallback(track)] ??= {}).add(track.albumId);
    }
  }
  OfflineAlbumKey keyFor(OfflineCopy copy) {
    final track = copy.track;
    final fallback = _fallback(track);
    final matches = ids[fallback];
    final id = track.albumId.isNotEmpty
        ? track.albumId
        : matches?.length == 1 && fallback.title.isNotEmpty
        ? matches!.single
        : '';
    return id.isEmpty
        ? fallback
        : (source: fallback.source, title: fallback.title, id: id, artist: '');
  }

  Map<OfflineAlbumKey, List<OfflineCopy>> group(List<OfflineCopy> copies) {
    final groups = <OfflineAlbumKey, List<OfflineCopy>>{};
    for (final copy in copies) {
      (groups[keyFor(copy)] ??= []).add(copy);
    }
    return groups;
  }

  final groups = group(visible);
  final complete = all.length == visible.length ? groups : group(all);
  final albums = [
    for (final entry in groups.entries)
      OfflineAlbum(entry.key, entry.value, complete[entry.key]!),
  ];
  albums.sort((a, b) {
    final primary = switch (sort) {
      OfflineSort.size => (b.bytes ?? 0).compareTo(a.bytes ?? 0),
      OfflineSort.artist => compareOfflineText(a.artist, b.artist),
      _ => 0,
    };
    if (primary != 0) return primary;
    final title = compareOfflineText(a.title, b.title);
    if (title != 0) return title;
    final artist = compareOfflineText(a.artist, b.artist);
    if (artist != 0) return artist;
    return compareOfflineText(a.source, b.source);
  });
  return albums;
}

int compareOfflineText(String a, String b) {
  final left = a.trim().toLowerCase();
  final right = b.trim().toLowerCase();
  if (left.isEmpty != right.isEmpty) return left.isEmpty ? 1 : -1;
  return left.compareTo(right);
}
