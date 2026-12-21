import 'package:aura/audio_track.dart';
import 'package:aura/queue_search.dart';
import 'package:aura/saved_music.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';

void main() {
  test(
    'matches displayed title and artist, including edits and duplicate sources',
    () {
      const track = AudioTrack(
        id: '1',
        title: 'Original',
        artist: 'Singer',
        album: 'Hidden',
        durationMs: 10,
        uri: 'file:///1.mp3',
      );
      final sources = List.generate(
        2,
        (_) => AudioSource.uri(Uri.parse(track.uri), tag: track.toMediaItem()),
      );
      final search = QueueSearch();
      final saved = SavedMusicData();
      expect(search.find(sources, saved, 'original'), [0, 1]);
      expect(search.find(sources, saved, 'hidden'), isEmpty);
      expect(search.find(sources, saved, '  '), isEmpty);
      final edited = SavedMusicData(
        trackTitles: {track.uri: 'Întâmplări'},
        trackArtists: {track.uri: 'Ștefan'},
      );
      expect(search.find(sources, edited, 'original'), isEmpty);
      expect(search.find(sources, edited, ' STEFAN   intamplari '), [0, 1]);
      expect(search.find(sources, edited, 'Ştefan'), [0, 1]);
    },
  );
}
