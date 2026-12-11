import 'dart:async';

import 'package:aura/app_strings.dart';
import 'package:aura/appearance_app.dart';
import 'package:aura/audio_track.dart';
import 'package:aura/library_preferences.dart';
import 'package:aura/offline_storage.dart';
import 'package:aura/offline_store.dart';
import 'package:aura/offline_ui.dart';
import 'package:aura/saved_music.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/memory_saved_music_storage.dart';

const track = AudioTrack(
  id: 'song',
  title: 'Synthetic track',
  artist: 'Artist',
  album: 'Night Signals',
  durationMs: 10,
  uri: 'aura://navidrome/server/song',
);

class FakeDownloads extends OfflineStore {
  FakeDownloads() : super(open: (_) => throw StateError('unexpected'));
  bool exists = false, valid = true;
  int removes = 0;
  List<AudioTrack> otherTracks = const [];
  Map<String, int> lengths = const {};
  @override
  bool busy(String uri) => false;
  @override
  Future<bool> hasRecord(String uri) async =>
      (uri == track.uri && exists) ||
      otherTracks.any((item) => item.uri == uri);
  @override
  Future<Uri?> localUri(String uri) async =>
      valid && await hasRecord(uri) ? Uri.file('/synthetic.mp3') : null;
  @override
  Future<void> download(AudioTrack track) async {
    exists = true;
    notifyListeners();
  }

  @override
  Future<void> remove(String uri) async {
    removes++;
    if (uri == track.uri) {
      exists = false;
    } else {
      otherTracks = otherTracks.where((item) => item.uri != uri).toList();
    }
    notifyListeners();
  }

  @override
  Future<List<Map<String, Object?>>> cachedTracks() async => [
    for (final track in [if (exists) track, ...otherTracks])
      {
        'id': track.id,
        'uri': track.uri,
        'title': track.title,
        'artist': track.artist,
        'album': track.album,
        'durationMs': track.durationMs,
        'length': lengths[track.uri],
      },
  ];
}

void main() {
  testWidgets('offline sort orders filtered copies and survives reopening', (
    tester,
  ) async {
    final preferences = MemorySavedMusicStorage();
    final saved = SavedMusicStore(preferences);
    await saved.load();
    final offline = FakeDownloads()
      ..exists = true
      ..otherTracks = const [
        AudioTrack(
          id: 'alpha',
          uri: 'aura://navidrome/server/alpha',
          title: 'Alpha live',
          artist: 'Zeta',
          album: 'Early',
          durationMs: 2000,
        ),
        AudioTrack(
          id: 'bravo',
          uri: 'aura://navidrome/server/bravo',
          title: 'Bravo live',
          artist: 'Able',
          album: 'Late',
          durationMs: 2000,
        ),
        AudioTrack(
          id: 'charlie',
          uri: 'aura://navidrome/server/charlie',
          title: 'Charlie live',
          artist: 'Able',
          album: 'Early',
          durationMs: 2000,
        ),
      ]
      ..lengths = {
        track.uri: 300,
        'aura://navidrome/server/alpha': 400,
        'aura://navidrome/server/bravo': 500,
      };
    Widget screen(SavedMusicStore saved) => AuraAppearanceApp(
      store: saved,
      home: OfflineDownloadsScreen(
        store: offline,
        removalState: (_) => OfflineRemovalState.available,
        onPlay: (_, _) async {},
      ),
    );
    await tester.pumpWidget(screen(saved));
    await tester.pumpAndSettle();
    List<String> titles() => tester
        .widgetList<ListTile>(find.byType(ListTile))
        .map((tile) => (tile.title! as Text).data!)
        .toList();
    final menu = find.byKey(const ValueKey('offline-sort'));
    Future<void> select(OfflineSort value) async {
      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byWidgetPredicate(
          (widget) =>
              widget is CheckedPopupMenuItem<OfflineSort> &&
              widget.value == value,
        ),
      );
      await tester.pumpAndSettle();
    }

    expect(titles(), [
      'Alpha live',
      'Bravo live',
      'Charlie live',
      'Synthetic track',
    ]);
    expect(find.text('500 B'), findsOneWidget);
    final summary = find.byKey(const ValueKey('offline-results-summary'));
    expect(
      tester.widget<Text>(summary).data,
      tester.element(summary).appStrings.searchResultCount(4),
    );
    await select(OfflineSort.artist);
    expect(titles(), [
      'Bravo live',
      'Charlie live',
      'Synthetic track',
      'Alpha live',
    ]);
    await select(OfflineSort.album);
    expect(titles(), [
      'Alpha live',
      'Charlie live',
      'Bravo live',
      'Synthetic track',
    ]);
    await tester.enterText(
      find.byKey(const ValueKey('offline-search')),
      'live',
    );
    await tester.pumpAndSettle();
    await select(OfflineSort.size);
    expect(titles(), ['Bravo live', 'Alpha live', 'Charlie live']);

    await tester.pumpWidget(const SizedBox());
    final reopened = SavedMusicStore(preferences);
    await reopened.load();
    await tester.pumpWidget(screen(reopened));
    await tester.pumpAndSettle();
    expect(titles(), [
      'Bravo live',
      'Alpha live',
      'Synthetic track',
      'Charlie live',
    ]);
    await tester.pumpWidget(const SizedBox());
    reopened.dispose();
    offline.dispose();
    saved.dispose();
  });

  testWidgets('offline search filters metadata and keeps track actions', (
    tester,
  ) async {
    final saved = SavedMusicStore(MemorySavedMusicStorage());
    await saved.load();
    final offline = FakeDownloads()
      ..exists = true
      ..otherTracks = const [
        AudioTrack(
          id: 'other',
          uri: 'aura://navidrome/server/other',
          title: 'Other recording',
          artist: 'Someone else',
          album: 'Morning',
          durationMs: 2000,
        ),
      ]
      ..lengths = {track.uri: 100, 'aura://navidrome/server/other': 200};
    AudioTrack? played;
    Uri? localUri;
    await tester.pumpWidget(
      AuraAppearanceApp(
        store: saved,
        home: OfflineDownloadsScreen(
          store: offline,
          removalState: (_) => OfflineRemovalState.available,
          onPlay: (track, resolve) async {
            played = track;
            localUri = await resolve();
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final search = find.byKey(const ValueKey('offline-search'));
    final strings = tester.element(search).appStrings;
    final summary = find.byKey(const ValueKey('offline-results-summary'));
    String? summaryText() => tester.widget<Text>(summary).data;
    final result = find.text('Synthetic track');
    final other = find.text('Other recording');
    expect(result, findsOneWidget);
    expect(other, findsOneWidget);
    expect(summaryText(), '${strings.searchResultCount(2)} · 300 B');
    for (final query in [' synthETIC ', 'ARTIST', 'signALs']) {
      await tester.enterText(search, query);
      await tester.pumpAndSettle();
      expect(result, findsOneWidget);
      expect(other, findsNothing);
      expect(summaryText(), '${strings.searchResultCount(1)} · 100 B');
    }
    await tester.tap(result);
    await tester.pumpAndSettle();
    expect(played?.uri, track.uri);
    expect(localUri, Uri.file('/synthetic.mp3'));
    await tester.tap(find.byKey(const ValueKey('offline-track-action')));
    await tester.pumpAndSettle();
    expect(result, findsNothing);
    expect(offline.exists, isTrue);
    expect(summaryText(), '${strings.searchResultCount(0)} · 0 B');
    await tester.tap(find.byKey(const ValueKey('offline-undo')));
    await tester.pumpAndSettle();
    expect(result, findsOneWidget);
    expect(other, findsNothing);
    expect(summaryText(), '${strings.searchResultCount(1)} · 100 B');
    await tester.enterText(search, 'no match');
    await tester.pumpAndSettle();
    expect(summaryText(), '${strings.searchResultCount(0)} · 0 B');
    expect(
      find.text(strings.uiNoResultsMatchTheSelectedFilters),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip(strings.uiClearSearch));
    await tester.pumpAndSettle();
    expect(result, findsOneWidget);
    expect(other, findsOneWidget);
    expect(summaryText(), '${strings.searchResultCount(2)} · 300 B');
    await tester.pumpWidget(const SizedBox());
    offline.dispose();
    saved.dispose();
  });

  testWidgets('track menu can undo before the file or queue changes', (
    tester,
  ) async {
    final saved = SavedMusicStore(MemorySavedMusicStorage());
    await saved.load();
    final offline = FakeDownloads()..exists = true;
    var state = OfflineRemovalState.queued;
    final queue = [track.uri, track.uri];
    await tester.pumpWidget(
      AuraAppearanceApp(
        store: saved,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                builder: (_) => OfflineTrackAction(
                  store: offline,
                  track: track,
                  removalState: (_) => state,
                  delete: (uri, {required removeFromQueue}) async {
                    if (state == OfflineRemovalState.current) return false;
                    expect(removeFromQueue, isTrue);
                    queue.removeWhere((entry) => entry == uri);
                    await offline.remove(uri);
                    return true;
                  },
                ),
              ),
              child: const Text('Open track menu'),
            ),
          ),
        ),
      ),
    );
    final remove = find.byKey(const ValueKey('offline-track-action'));
    final confirm = find.byKey(const ValueKey('offline-remove-queued-confirm'));
    final undo = find.byKey(const ValueKey('offline-undo'));

    Future<void> startRemoval() async {
      await tester.tap(remove);
      await tester.pumpAndSettle();
      expect(confirm, findsOneWidget);
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(undo.hitTestable(), findsOneWidget);
    }

    await tester.tap(find.text('Open track menu'));
    await tester.pumpAndSettle();
    await startRemoval();
    await tester.pump(const Duration(seconds: 7));
    expect(offline.exists, isTrue);
    expect(queue, [track.uri, track.uri]);
    await tester.tap(undo);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));
    expect(offline.removes, 0);
    expect(queue, [track.uri, track.uri]);

    await startRemoval();
    state = OfflineRemovalState.current;
    await tester.pump(const Duration(seconds: 8));
    await tester.pumpAndSettle();
    expect(offline.removes, 0);
    expect(queue, [track.uri, track.uri]);

    state = OfflineRemovalState.queued;
    await startRemoval();
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 8));
    expect(offline.removes, 0);
    expect(queue, [track.uri, track.uri]);

    await tester.tap(find.text('Open track menu'));
    await tester.pumpAndSettle();
    await startRemoval();
    await tester.pump(const Duration(seconds: 8));
    await tester.pumpAndSettle();
    expect(offline.removes, 1);
    expect(queue, isEmpty);
    await tester.pumpWidget(const SizedBox());
    offline.dispose();
    saved.dispose();
  });

  testWidgets('offline seek bar follows playback and seeks within duration', (
    tester,
  ) async {
    final positions = StreamController<Duration>.broadcast();
    final durations = StreamController<Duration?>.broadcast();
    Duration? seek;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OfflineSeekBar(
            positions: positions.stream,
            durations: durations.stream,
            initialPosition: const Duration(seconds: 10),
            fallbackDuration: const Duration(seconds: 100),
            onSeek: (value) => seek = value,
          ),
        ),
      ),
    );
    expect(find.text('0:10'), findsOneWidget);
    expect(find.text('1:40'), findsOneWidget);
    positions.add(const Duration(seconds: 25));
    await tester.pump();
    durations.add(const Duration(seconds: 120));
    await tester.pump();
    await tester.pump();
    expect(find.text('0:25'), findsOneWidget);
    expect(find.text('2:00'), findsOneWidget);
    final slider = tester.widget<Slider>(
      find.byKey(const ValueKey('offline-seek-slider')),
    );
    expect(slider.value, 25000);
    slider.onChanged!(60000);
    expect(seek, const Duration(seconds: 60));
    durations.add(Duration.zero);
    await tester.pump();
    await tester.pump();
    expect(
      tester
          .widget<Slider>(find.byKey(const ValueKey('offline-seek-slider')))
          .onChanged,
      isNull,
    );
    await tester.pumpWidget(const SizedBox());
    await positions.close();
    await durations.close();
  });
  testWidgets('offline control downloads and protects a queued track', (
    tester,
  ) async {
    final saved = SavedMusicStore(MemorySavedMusicStorage());
    await saved.load();
    final offline = FakeDownloads();
    await tester.pumpWidget(
      AuraAppearanceApp(
        store: saved,
        home: Scaffold(
          body: OfflineTrackAction(
            store: offline,
            track: track,
            removalState: (_) => OfflineRemovalState.current,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('offline-track-action')));
    await tester.pumpAndSettle();
    expect(offline.exists, isFalse);
    await tester.tap(find.byKey(const ValueKey('offline-download-confirm')));
    await tester.pumpAndSettle();
    expect(offline.exists, isTrue);
    await tester.tap(find.byKey(const ValueKey('offline-track-action')));
    await tester.pumpAndSettle();
    expect(offline.exists, isTrue);
    expect(offline.removes, 0);
    await tester.pumpWidget(const SizedBox());
    offline.dispose();
    saved.dispose();
  });
  testWidgets(
    'offline list plays the verified local file and never streams missing files',
    (tester) async {
      final saved = SavedMusicStore(MemorySavedMusicStorage());
      await saved.load();
      final offline = FakeDownloads()..exists = true;
      Uri? played;
      await tester.pumpWidget(
        AuraAppearanceApp(
          store: saved,
          home: OfflineDownloadsScreen(
            store: offline,
            removalState: (_) => OfflineRemovalState.available,
            onPlay: (_, resolve) async => played = await resolve(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Synthetic track'));
      await tester.pumpAndSettle();
      expect(played, Uri.file('/synthetic.mp3'));
      played = null;
      offline.valid = false;
      await tester.tap(find.text('Synthetic track'));
      await tester.pumpAndSettle();
      expect(played, isNull);
      await tester.pumpWidget(const SizedBox());
      offline.dispose();
      saved.dispose();
    },
  );
  testWidgets('offline deletion can be undone before the file is removed', (
    tester,
  ) async {
    final saved = SavedMusicStore(MemorySavedMusicStorage());
    await saved.load();
    final offline = FakeDownloads()..exists = true;
    await tester.pumpWidget(
      AuraAppearanceApp(
        store: saved,
        home: OfflineDownloadsScreen(
          store: offline,
          removalState: (_) => OfflineRemovalState.available,
          onPlay: (_, _) async {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('offline-track-action')));
    await tester.pumpAndSettle();
    expect(find.text('Synthetic track'), findsNothing);
    expect(offline.exists, isTrue);
    expect(offline.removes, 0);
    await tester.tap(find.byKey(const ValueKey('offline-undo')));
    await tester.pumpAndSettle();
    expect(find.text('Synthetic track'), findsOneWidget);
    expect(offline.removes, 0);
    await tester.pumpWidget(const SizedBox());
    offline.dispose();
    saved.dispose();
  });

  testWidgets('offline deletion commits on timeout and leaving cancels it', (
    tester,
  ) async {
    final saved = SavedMusicStore(MemorySavedMusicStorage());
    await saved.load();
    final offline = FakeDownloads()..exists = true;
    Widget screen() => AuraAppearanceApp(
      store: saved,
      home: OfflineDownloadsScreen(
        store: offline,
        removalState: (_) => OfflineRemovalState.available,
        onPlay: (_, _) async {},
      ),
    );
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('offline-track-action')));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
    expect(offline.exists, isTrue);
    expect(offline.removes, 0);
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('offline-track-action')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 9));
    await tester.pumpAndSettle();
    expect(offline.exists, isFalse);
    expect(offline.removes, 1);
    await tester.pumpWidget(const SizedBox());
    offline.dispose();
    saved.dispose();
  });
  testWidgets(
    'a queued download needs confirmation and undo precedes the queue edit',
    (tester) async {
      final saved = SavedMusicStore(MemorySavedMusicStorage());
      await saved.load();
      final offline = FakeDownloads()..exists = true;
      var removals = 0;
      await tester.pumpWidget(
        AuraAppearanceApp(
          store: saved,
          home: OfflineDownloadsScreen(
            store: offline,
            removalState: (_) => OfflineRemovalState.queued,
            onPlay: (_, _) async {},
            delete: (uri, {required removeFromQueue}) async {
              expect(removeFromQueue, isTrue);
              removals++;
              await offline.remove(uri);
              return true;
            },
          ),
        ),
      );
      final remove = find.byKey(const ValueKey('offline-track-action'));
      final confirm = find.byKey(
        const ValueKey('offline-remove-queued-confirm'),
      );
      await tester.pumpAndSettle();
      await tester.tap(remove);
      await tester.pumpAndSettle();
      expect(confirm, findsOneWidget);
      expect(removals, 0);
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('offline-undo')));
      await tester.pumpAndSettle();
      expect(removals, 0);
      await tester.tap(remove);
      await tester.pumpAndSettle();
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 9));
      await tester.pumpAndSettle();
      expect(removals, 1);
      expect(offline.exists, isFalse);
      await tester.pumpWidget(const SizedBox());
      offline.dispose();
      saved.dispose();
    },
  );
  testWidgets(
    'queued track is protected if playback starts during undo window',
    (tester) async {
      final saved = SavedMusicStore(MemorySavedMusicStorage());
      await saved.load();
      final offline = FakeDownloads()..exists = true;
      var removable = true;
      await tester.pumpWidget(
        AuraAppearanceApp(
          store: saved,
          home: OfflineDownloadsScreen(
            store: offline,
            removalState: (_) => removable
                ? OfflineRemovalState.available
                : OfflineRemovalState.current,
            onPlay: (_, _) async {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('offline-track-action')));
      await tester.pumpAndSettle();
      removable = false;
      await tester.pump(const Duration(seconds: 9));
      await tester.pumpAndSettle();
      expect(offline.exists, isTrue);
      expect(offline.removes, 0);
      expect(find.text('Synthetic track'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      offline.dispose();
      saved.dispose();
    },
  );
}
