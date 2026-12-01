import 'audio_track.dart';
import 'playback_memory.dart';
import 'saved_music.dart';

enum SmartPlaylist { highlyRated, recentlyPlayed, mostPlayed }

List<AudioTrack> smartPlaylistTracks(
  SmartPlaylist playlist,
  Map<String, AudioTrack> available,
  SavedMusicData saved,
  Iterable<ListeningEntry> history,
) {
  if (playlist == SmartPlaylist.highlyRated) {
    final rated = available.values.indexed
        .where((entry) => saved.ratingOf(entry.$2.uri) >= 4)
        .toList();
    rated.sort((a, b) {
      final rating = saved
          .ratingOf(b.$2.uri)
          .compareTo(saved.ratingOf(a.$2.uri));
      return rating != 0 ? rating : a.$1.compareTo(b.$1);
    });
    return rated.map((entry) => entry.$2).toList(growable: false);
  }

  final listened = history.where((entry) => entry.playCount > 0).toList();
  listened.sort((a, b) {
    if (playlist == SmartPlaylist.mostPlayed) {
      final plays = b.playCount.compareTo(a.playCount);
      if (plays != 0) return plays;
    }
    final date = b.lastPlayedMs.compareTo(a.lastPlayedMs);
    return date != 0 ? date : a.uri.compareTo(b.uri);
  });
  return listened
      .map((entry) => entry.uri)
      .toSet()
      .map((uri) => available[uri])
      .whereType<AudioTrack>()
      .toList(growable: false);
}
