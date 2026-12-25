import 'package:aura/appearance_app.dart';
import 'package:aura/audio_track.dart';
import 'package:aura/library_panel.dart';
import 'package:aura/library_preferences.dart';
import 'package:aura/navigation_preferences.dart';
import 'package:aura/navigation_settings_screen.dart';
import 'package:aura/saved_music.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/memory_saved_music_storage.dart';

void main() {
  test('Legacy and unknown library styles preserve other preferences', () {
    for (final key in [null, 'future']) {
      final prefs = NavigationPreferences.fromJson({
        'libraryStyle': ?key,
        'homeStyle': 'quick',
        'style': 'integrated',
      });
      expect(prefs.libraryStyle, LibraryStyle.mosaic);
      expect(prefs.homeStyle, HomeStyle.quick);
      expect(prefs.style, BottomBarStyle.integrated);
      expect(
        prefs.copy(libraryStyle: LibraryStyle.cards).move(1, 0).libraryStyle,
        LibraryStyle.cards,
      );
    }
  });
  test('Counts follow rating filters, album groups and saved collections', () {
    final tracks = [
      for (final i in [1, 2, 3])
        AudioTrack(
          id: '$i',
          uri: 'song$i',
          title: 'Title $i',
          album: i == 1 ? 'Solo' : 'Pair',
          artist: 'Artist',
          genre: i == 2 ? ' Pop ' : 'Pop',
          durationMs: 120000,
        ),
    ];
    final saved = SavedMusicData(
      favorites: {'song2'},
      ratings: {'song2': 5, 'song3': 4},
      minimumRating: 4,
      playlists: [MusicPlaylist(id: 'demo', name: 'Sample')],
    );
    expect(libraryCounts(tracks, saved), {
      LibrarySection.albums: 1,
      LibrarySection.artists: 1,
      LibrarySection.tracks: 2,
      LibrarySection.genres: 1,
      LibrarySection.favorites: 1,
      LibrarySection.playlists: 1,
    });
    expect(libraryCounts([], SavedMusicData())[LibrarySection.tracks], 0);
  });
  for (final size in [
    const Size(320, 640),
    const Size(360, 800),
    const Size(1024, 720),
  ]) {
    testWidgets('Style preview, persistence and category actions $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await checkLibraryStyles(tester);
    });
  }
}

Future<void> checkLibraryStyles(WidgetTester tester) async {
  final storage = MemorySavedMusicStorage();
  final store = SavedMusicStore(storage);
  await store.load();
  await store.setNavigation(
    store.data.navigation.copy(homeStyle: HomeStyle.spotlight),
  );
  Widget app(Widget child) =>
      AuraAppearanceApp(locale: const Locale('ro'), store: store, home: child);
  await tester.pumpWidget(app(const NavigationSettingsScreen()));
  await tester.pumpAndSettle();
  expect(find.text('Mozaic vizual'), findsOneWidget);
  await tester.tap(find.text('Stilul ecranului Bibliotecă'));
  await tester.pumpAndSettle();
  expect(find.byType(LibraryPanel), findsNWidgets(3));
  for (final style in LibraryStyle.values) {
    final card = find.byKey(ValueKey(style));
    await tester.ensureVisible(card);
    await tester.pumpAndSettle();
    await tester.tap(card);
    await tester.pumpAndSettle();
    final loaded = SavedMusicData.decode(storage.value!).navigation;
    expect(loaded.libraryStyle, style);
    expect(loaded.homeStyle, HomeStyle.spotlight);
  }
  await tester.tap(find.byType(BackButton));
  await tester.pumpAndSettle();
  expect(find.text('Listă minimalistă'), findsOneWidget);
  final prefs = LibraryPagePreferences(hidden: [LibrarySection.artists])
      .move(5, 0);
  LibrarySection? opened;
  for (final style in LibraryStyle.values) {
    await tester.pumpWidget(
      app(
        Scaffold(
          body: SingleChildScrollView(
            child: LibraryPanel(
              style: style,
              preferences: prefs,
              counts: const {LibrarySection.tracks: 23456},
              onOpen: (s) => opened = s,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey(LibrarySection.artists)), findsNothing);
    expect(
      tester.getTopLeft(find.byKey(const ValueKey(LibrarySection.sources))).dy,
      0,
    );
    for (final section in prefs.visible) {
      final tile = find.byKey(ValueKey(section));
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(opened, section);
    }
  }
}
