import 'package:aura/appearance_app.dart';
import 'package:aura/audio_track.dart';
import 'package:aura/aura_backup.dart';
import 'package:aura/library_catalog.dart';
import 'package:aura/library_preferences.dart';
import 'package:aura/playback_memory.dart';
import 'package:aura/saved_music.dart';
import 'package:aura/track_sort_control.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';

import 'support/memory_saved_music_storage.dart';

AudioTrack song(
  String id,
  String title, {
  String artist = '',
  String album = '',
  String genre = '',
  int year = 0,
  int duration = 0,
  int trackNumber = 0,
  int discNumber = 0,
}) => AudioTrack(
  id: id,
  uri: 'file:///$id',
  title: title,
  artist: artist,
  album: album,
  genre: genre,
  year: year,
  durationMs: duration,
  trackNumber: trackNumber,
  discNumber: discNumber,
);

void main() {
  test(
    'album order uses Aura disc and track edits and keeps unnumbered last',
    () async {
      final saved = SavedMusicStore(MemorySavedMusicStorage());
      addTearDown(saved.dispose);
      await saved.load();
      final raw = [
        song('missing-disc-one', 'Title', discNumber: 1),
        song('disc-two', 'Title', discNumber: 2, trackNumber: 1),
        song('tie-one', 'Title', discNumber: 1, trackNumber: 2),
        song('edited', 'Title', discNumber: 3, trackNumber: 5),
        song('tie-two', 'Title', discNumber: 1, trackNumber: 2),
        song('implicit-disc-one', 'Title', trackNumber: 1),
        song('missing-disc-two', 'Title', discNumber: 2),
      ];
      await saved.updateTrackMetadata('file:///edited', {
        TrackMetadataField.discNumber: '1',
        TrackMetadataField.trackNumber: '3',
      });
      final displayed = raw.map(saved.data.displayTrack);
      final sorted = sortLibraryTracks(
        displayed,
        TrackSort.albumOrder,
        primary: (a, b) => a.id.compareTo(b.id),
      );
      expect(albumDiscQueue(sorted, 1).map((t) => t.id), [
        'implicit-disc-one',
        'tie-one',
        'tie-two',
        'edited',
      ]);
      expect(albumDiscQueue(sorted, 2).single.id, 'disc-two');
      expect(albumDiscQueue(sorted, 3), isEmpty);
      expect(sorted.map((track) => track.id), [
        'implicit-disc-one',
        'tie-one',
        'tie-two',
        'edited',
        'disc-two',
        'missing-disc-one',
        'missing-disc-two',
      ]);
      expect(raw[3].trackNumber, 5);
      expect(raw[3].discNumber, 3);
    },
  );

  final a = song(
    'a',
    'Zulu',
    artist: 'Beta',
    album: 'Y',
    genre: 'Rock',
    year: 2000,
    duration: 4000,
  );
  final b = song(
    'b',
    'alpha',
    artist: 'alpha',
    album: 'X',
    genre: 'Jazz',
    year: 1990,
    duration: 1000,
  );
  final c = song('c', 'Beta', year: 0, duration: 0);
  test('each metadata sort is stable, unknown values last and input stays unchanged', () {
    final input = [a, c, b];
    List<String> ids(TrackSort sort) =>
        sortLibraryTracks(input, sort).map((t) => t.id).toList();
    expect(ids(TrackSort.original), ['a', 'c', 'b']);
    expect(ids(TrackSort.title), ['b', 'c', 'a']);
    for (final sort in [
      TrackSort.year,
      TrackSort.artist,
      TrackSort.album,
      TrackSort.genre,
      TrackSort.duration,
    ]) {
      expect(ids(sort), ['b', 'a', 'c']);
    }
    expect(input.map((track) => track.id), ['a', 'c', 'b']);
    expect(
      sortLibraryTracks([
        a,
        song('d', 'Zulu'),
      ], TrackSort.title).map((t) => t.id),
      ['a', 'd'],
    );
    expect(
      sortLibraryTracks(
        [a, b],
        TrackSort.title,
        primary: (left, right) => left.id == 'a' ? -1 : 1,
      ).first.id,
      'a',
    );
  });

  test('year and title overrides survive queue metadata and sorting preference backs up', () {
    final selected = a.withDisplayTitle('AAA');
    final source = AudioSource.uri(
      Uri.parse(selected.uri),
      tag: selected.toMediaItem(),
    );
    final restored = audioTrackOf(source as IndexedAudioSource)!;
    expect(restored.year, 2000);
    expect(sortLibraryTracks([b, restored], TrackSort.title).first.id, 'a');
    expect(AudioTrack.fromMap({'year': 0}).year, 0);
    expect(AudioTrack.fromMap({'year': '2001'}).year, 2001);
    expect(AudioTrack.fromMap({'year': -42}).year, 0);
    expect(AudioTrack.fromMap({}).year, 0);
    final prefs = LibraryPagePreferences(
      trackSort: TrackSort.year,
      useAlbumTrackOrder: true,
    );
    final saved = SavedMusicData(libraryPages: prefs);
    expect(
      SavedMusicData.decode(saved.encode()).libraryPages.trackSort,
      TrackSort.year,
    );
    expect(LibraryPagePreferences.fromJson({}).trackSort, TrackSort.original);
    expect(
      LibraryPagePreferences.fromJson({}).trackSortFor(inAlbum: true),
      TrackSort.original,
    );
    final plan = BackupPlan(
      AuraBackup.capture(saved, PlaybackMemoryData(), []),
      [],
    );
    expect(
      plan
          .savedResult(SavedMusicData(), replace: false, settings: true)
          .libraryPages
          .trackSort,
      TrackSort.year,
    );
    expect(
      plan
          .savedResult(SavedMusicData(), replace: false, settings: true)
          .libraryPages
          .trackSortFor(inAlbum: true),
      TrackSort.albumOrder,
    );
    expect(
      plan
          .savedResult(SavedMusicData(), replace: false, settings: false)
          .libraryPages
          .trackSort,
      TrackSort.original,
    );
  });

  testWidgets(
    'sort picker persists selection and failed save retains previous sort',
    (tester) async {
      final disk = MemorySavedMusicStorage();
      final store = SavedMusicStore(disk);
      await store.load();
      await tester.pumpWidget(
        AuraAppearanceApp(
          store: store,
          locale: const Locale('en'),
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: TrackSortControl(store: store),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('track-sort')));
      await tester.pumpAndSettle();
      expect(find.text('Disc and track number'), findsNothing);
      await tester.tap(find.text('Year (metadata)').last);
      await tester.pumpAndSettle();
      expect(store.data.libraryPages.trackSort, TrackSort.year);
      expect(find.textContaining('Rescan local files'), findsOneWidget);
      expect(
        SavedMusicData.decode(disk.value!).libraryPages.trackSort,
        TrackSort.year,
      );
      disk.failNextWrite = true;
      await tester.tap(find.byKey(const ValueKey('track-sort')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Artist').last);
      await tester.pumpAndSettle();
      expect(store.data.libraryPages.trackSort, TrackSort.year);
      expect(find.text('Year (metadata)'), findsOneWidget);
      expect(find.text('Artist'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      store.dispose();
    },
  );

  testWidgets('album picker saves disc ordering separately', (tester) async {
    final disk = MemorySavedMusicStorage();
    final store = SavedMusicStore(disk);
    await store.load();
    await store.setTrackSort(TrackSort.artist, inAlbum: false);
    await tester.pumpWidget(
      AuraAppearanceApp(
        store: store,
        locale: const Locale('en'),
        home: Scaffold(body: TrackSortControl(store: store, inAlbum: true)),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('track-sort')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Disc and track number').last);
    await tester.pumpAndSettle();
    final prefs = SavedMusicData.decode(disk.value!).libraryPages;
    expect(prefs.trackSortFor(inAlbum: true), TrackSort.albumOrder);
    expect(prefs.trackSortFor(inAlbum: false), TrackSort.artist);
    await store.setTrackSort(TrackSort.title, inAlbum: false);
    await tester.pumpAndSettle();
    expect(find.text('Disc and track number'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('track-sort')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Title').last);
    await tester.pumpAndSettle();
    expect(
      store.data.libraryPages.trackSortFor(inAlbum: true),
      TrackSort.title,
    );
    await tester.pumpWidget(const SizedBox());
    store.dispose();
  });
}
