import 'package:aura/appearance_app.dart';
import 'package:aura/audio_track.dart';
import 'package:aura/home_panel.dart';
import 'package:aura/library_preferences.dart';
import 'package:aura/navigation_preferences.dart';
import 'package:aura/navigation_settings_screen.dart';
import 'package:aura/playback_memory.dart';
import 'package:aura/saved_music.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/memory_saved_music_storage.dart';

final songs = [
  for (final i in [1, 2, 3])
    AudioTrack(
      id: '$i',
      uri: 'song$i',
      title: 'Title $i',
      album: i == 1 ? 'Solo' : 'Pair',
      artist: 'Artist',
      durationMs: 120000,
      trackNumber: 4 - i,
      modifiedSeconds: i,
    ),
];
final history = [
  for (final i in [1, 2, 3])
    ListeningEntry(uri: 'song$i', lastPlayedMs: i, playCount: 2),
];

Future<void> checkHomeStyles(WidgetTester tester) async {
  final storage = MemorySavedMusicStorage();
  final store = SavedMusicStore(storage);
  await store.load();
  await tester.pumpWidget(
    AuraAppearanceApp(
      locale: const Locale('ro'),
      store: store,
      home: const NavigationSettingsScreen(),
    ),
  );
  await tester.pumpAndSettle();
  expect(find.text('Combinat'), findsOneWidget);
  await tester.tap(find.text('Stilul ecranului Acasă'));
  await tester.pumpAndSettle();
  expect(find.byType(HomePanel), findsNWidgets(4));
  for (final style in HomeStyle.values) {
    final card = find.byKey(ValueKey(style));
    await tester.ensureVisible(card);
    await tester.pumpAndSettle();
    await tester.tap(card);
    await tester.pumpAndSettle();
    expect(SavedMusicData.decode(storage.value!).navigation.homeStyle, style);
    expect(store.data.navigation.style, BottomBarStyle.floatingPill);
  }
  await tester.tap(find.byType(BackButton));
  await tester.pumpAndSettle();
  expect(find.text('Combinat'), findsOneWidget);
  List<AudioTrack>? played;
  HomeLink? opened;
  Future<void> show(HomeStyle style, {bool showRecent = true}) async {
    await tester.pumpWidget(
      AuraAppearanceApp(
        locale: const Locale('ro'),
        store: store,
        home: Scaffold(
          body: SingleChildScrollView(
            child: HomePanel(
              style: style,
              tracks: songs,
              recent: songs,
              history: history,
              saved: SavedMusicData(
                libraryPages: LibraryPagePreferences(
                  homeRecent: showRecent,
                  homeFavorites: false,
                ),
                ratings: {'song2': 5},
                playlists: [
                  MusicPlaylist(
                    id: 'one',
                    name: 'First',
                    tracks: ['missing', 'song3', 'song1'],
                  ),
                ],
              ),
              offline: const Text('0'),
              onOpen: (v) => opened = v,
              onPlay: (q, i) => played = q.skip(i).toList(),
              onHistory: () {},
              tile: (t, tap) =>
                  TextButton(onPressed: tap, child: Text(t.title)),
              empty: const Text('Empty'),
              preview: true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  await show(HomeStyle.spotlight);
  await tester.tap(find.text('First'));
  await tester.pumpAndSettle();
  expect(played, [songs[2], songs[0]]);
  await show(HomeStyle.quick);
  for (final link in HomeLink.values) {
    await tester.tap(find.byKey(ValueKey(link)));
    await tester.pumpAndSettle();
    expect(opened, link);
  }
  await show(HomeStyle.mosaic);
  await tester.tap(find.text('Actualizate'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Title 3'));
  await tester.pumpAndSettle();
  expect(played, songs.reversed.toList());
  await tester.tap(find.text('Top albume'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Pair'));
  await tester.pumpAndSettle();
  expect(played, [songs[2], songs[1]]);
  await show(HomeStyle.combined, showRecent: false);
  expect(find.text('Ascultate recent'), findsNothing);
  expect(find.text('First'), findsOneWidget);
  expect(find.byKey(const ValueKey(HomeLink.five)), findsOneWidget);
}

void main() {
  test('Legacy and unknown home styles preserve other preferences', () {
    for (final key in [null, 'future']) {
      final prefs = NavigationPreferences.fromJson({
        'style': 'integrated',
        'homeStyle': ?key,
      });
      expect(prefs.homeStyle, HomeStyle.combined);
      expect(prefs.style, BottomBarStyle.integrated);
      expect(
        prefs.copy(homeStyle: HomeStyle.quick).move(1, 0).homeStyle,
        HomeStyle.quick,
      );
    }
  });
  for (final size in [
    const Size(320, 640),
    const Size(360, 800),
    const Size(960, 720),
  ]) {
    testWidgets('Home previews, actions and storage $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await checkHomeStyles(tester);
    });
  }
}
