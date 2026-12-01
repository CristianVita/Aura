import 'package:aura/audio_track.dart';
import 'package:aura/playback_memory.dart';
import 'package:aura/saved_music.dart';
import 'package:aura/saved_music_ui.dart';
import 'package:aura/smart_playlists.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/memory_saved_music_storage.dart';

const library = [
  AudioTrack(
    id: 'a',
    uri: 'file:///a.wav',
    title: 'Alpha',
    artist: 'Synthetic',
    album: '',
    durationMs: 2000,
  ),
  AudioTrack(
    id: 'b',
    uri: 'file:///b.wav',
    title: 'Beta',
    artist: 'Synthetic',
    album: '',
    durationMs: 2000,
  ),
  AudioTrack(
    id: 'c',
    uri: 'file:///c.wav',
    title: 'Gamma',
    artist: 'Synthetic',
    album: '',
    durationMs: 2000,
  ),
];

const history = [
  ListeningEntry(uri: 'file:///c.wav', playCount: 1, lastPlayedMs: 30),
  ListeningEntry(uri: 'file:///a.wav', playCount: 4, lastPlayedMs: 10),
  ListeningEntry(uri: 'file:///b.wav', playCount: 4, lastPlayedMs: 20),
  ListeningEntry(uri: 'file:///filtered.wav', playCount: 100, lastPlayedMs: 40),
];

void main() {
  test(
    'derived playlists respect visible tracks and sort by their own rule',
    () {
      final visible = {for (final track in library) track.uri: track};
      final saved = SavedMusicData(
        ratings: {library[0].uri: 4, library[1].uri: 3.5, library[2].uri: 4.5},
      );
      Iterable<String> ids(SmartPlaylist rule) => smartPlaylistTracks(
        rule,
        visible,
        saved,
        history,
      ).map((track) => track.id);

      expect(ids(SmartPlaylist.highlyRated), ['c', 'a']);
      expect(ids(SmartPlaylist.recentlyPlayed), ['c', 'b', 'a']);
      expect(ids(SmartPlaylist.mostPlayed), ['b', 'a', 'c']);
    },
  );

  testWidgets(
    'smart playlist refreshes after a rating change and plays its order',
    (tester) async {
      final store = SavedMusicStore(MemorySavedMusicStorage());
      await store.load();
      await store.setRating(library[0].uri, 4);
      List<AudioTrack>? queued;
      await tester.pumpWidget(
        SavedMusicScope(
          store: store,
          child: MaterialApp(
            home: Scaffold(
              body: SavedMusicScreen(
                tracks: library,
                listeningHistory: history,
                onPlay: (tracks, index) async {
                  expect(index, 0);
                  queued = tracks;
                },
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey(SmartPlaylist.highlyRated)));
      await tester.pumpAndSettle();
      expect(find.text('Alpha'), findsOneWidget);
      expect(find.text('Beta'), findsNothing);
      await store.setRating(library[1].uri, 5);
      await tester.pumpAndSettle();
      expect(find.text('Beta'), findsOneWidget);
      await tester.tap(find.widgetWithIcon(FilledButton, Icons.play_arrow));
      expect(queued?.map((track) => track.id), ['b', 'a']);
      expect(store.data.playlists, isEmpty);
      await tester.pumpWidget(const SizedBox());
      store.dispose();
    },
  );
}
