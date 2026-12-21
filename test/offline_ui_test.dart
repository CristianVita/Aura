import 'dart:async';

import 'package:aura/app_strings.dart';
import 'package:aura/appearance_app.dart';
import 'package:aura/audio_track.dart';
import 'package:aura/download_network_policy.dart';
import 'package:aura/library_preferences.dart';
import 'package:aura/offline_albums.dart';
import 'package:aura/offline_check.dart';
import 'package:aura/offline_check_report.dart';
import 'package:aura/offline_storage.dart';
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

class FakeDownloads extends OfflineStorage {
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
        'albumId': track.albumId,
        'albumArtist': track.albumArtist,
        'durationMs': track.durationMs,
        'length': lengths[track.uri],
      },
  ];
}

class CheckDownloads extends FakeDownloads {
  final checked = <String>[];
  final first = Completer<Uri?>();
  bool failRead = false;
  @override
  Future<Uri?> localUri(String uri) async {
    checked.add(uri);
    if (failRead) throw StateError('Storage unavailable');
    if (checked.length == 1) return first.future;
    return uri == track.uri ? null : Uri.file('/valid');
  }
}

class RecoveryDownloads extends FakeDownloads {
  final attempts = <String>[];
  final restored = <String>{};
  bool blocked = true;
  @override
  Future<Uri?> localUri(String uri) async =>
      restored.contains(uri) ? Uri.file('/restored.mp3') : null;

  @override
  Future<void> redownload(
    AudioTrack track, {
    required bool Function() canReplace,
  }) async {
    expect(canReplace(), isTrue);
    attempts.add(track.id);
    if (blocked) throw const DownloadNetworkException();
    restored.add(track.uri);
  }
}

void main() {
  test('preview counts missing and truncated files and never guesses unknown sizes', () {
    final rows = <Map<String, Object?>>[
      {'uri': 'missing', 'length': 800, 'fileBytes': 0},
      {'uri': 'short', 'length': 1000, 'fileBytes': 80},
      {'uri': 'old', 'length': 500},
    ];
    final known = {offlineFileRevision(rows.last): false};
    final preview = QuickCheckPreview(rows, known);
    expect(preview.excluding({}), (count: 2, bytes: 80));
    expect(preview.excluding({'short'}), (count: 1, bytes: 0));
    expect(preview.excluding({'missing', 'short'}), (count: 0, bytes: 0));
    expect(
      QuickCheckPreview([
        ...rows,
        {'uri': 'unknown'},
      ], known).excluding({}),
      (count: 3, bytes: null),
    );
  });

  testWidgets(
    'quick check preview ignores search and follows removal and undo',
    (tester) async {
      final offline = CheckDownloads()
        ..exists = true
        ..lengths = {track.uri: 100};
      final original = await offline.checkIndex();
      await offline.saveCheck(
        OfflineCheckReport(
          completed: DateTime.now(),
          total: 1,
          unavailable: 0,
          signature: offlineIndexSignature(original),
          revisions: {offlineFileRevision(original.single): true},
        ),
      );
      offline.otherTracks = [
        for (final id in ['Alpha', 'Beta'])
          AudioTrack(
            id: id,
            uri: 'aura://navidrome/server/$id',
            title: id,
            artist: 'Test',
            album: 'Another',
            durationMs: 1000,
          ),
      ];
      offline.lengths = {
        track.uri: 100,
        'aura://navidrome/server/Alpha': 200,
        'aura://navidrome/server/Beta': 300,
      };
      final saved = SavedMusicStore(MemorySavedMusicStorage());
      await saved.load();
      await tester.pumpWidget(
        AuraAppearanceApp(
          store: saved,
          home: OfflineDownloadsScreen(
            store: offline,
            removalState: (_) => OfflineRemovalState.available,
            onPlay: (_, _) async => fail('Unexpected playback'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final preview = find.byKey(const ValueKey('offline-quick-preview'));
      final strings = tester.element(preview).appStrings;
      String? value() => tester.widget<Text>(preview).data;
      expect(value(), '${strings.groupTracks(2)} · 500 B');
      await tester.enterText(
        find.byKey(const ValueKey('offline-search')),
        'Alpha',
      );
      await tester.pumpAndSettle();
      expect(value(), '${strings.groupTracks(2)} · 500 B');
      await tester.tap(find.byKey(const ValueKey('offline-track-action')));
      await tester.pumpAndSettle();
      expect(value(), '${strings.groupTracks(1)} · 300 B');
      await tester.tap(find.byKey(const ValueKey('offline-undo')));
      await tester.pumpAndSettle();
      expect(value(), '${strings.groupTracks(2)} · 500 B');
      expect(offline.checked, isEmpty);
      await tester.pumpWidget(const SizedBox());
      saved.dispose();
      offline.dispose();
    },
  );

  test('quick check skips known revisions, keeps failures and preserves full history', () async {
    final offline = CheckDownloads()..exists = true;
    addTearDown(offline.dispose);
    offline.first.complete(null);
    const other = AudioTrack(
      id: 'other',
      title: 'Other',
      artist: 'Test',
      album: 'Another',
      durationMs: 10,
      uri: 'aura://navidrome/server/other',
    );
    Future<({List<AudioTrack> missing, OfflineCheckReport report})?> run([
      OfflineCheckReport? baseline,
    ]) => checkOfflineDownloads(
      store: offline,
      baseline: baseline,
      pendingRemoval: (_) => false,
      cancelled: () => false,
      progress: (_, _, _) {},
    );
    final full = (await run())!;
    expect(full.report.unavailable, 1);
    expect(full.report.quick, isNull);
    final old = OfflineCheckReport.decode(full.report.encode())!;
    expect(old.encode(), isNot(contains(track.uri)));
    offline.otherTracks = [other];
    final first = (await run(old))!;
    expect(offline.checked, [track.uri, other.uri]);
    expect(first.missing.single.uri, track.uri);
    expect(first.report.quick!.checked, 1);
    expect(first.report.quick!.unavailable, 0);
    expect(first.report.completed, old.completed);
    expect(first.report.total, 1);
    final repeated = (await run(
      OfflineCheckReport.decode(first.report.encode()),
    ))!;
    expect(repeated.report.quick!.checked, 0);
    expect(repeated.missing.single.uri, track.uri);
    expect(offline.checked, hasLength(2));
    offline.lengths = {track.uri: 123};
    final changed = (await run(repeated.report))!;
    expect(offline.checked, [track.uri, other.uri, track.uri]);
    expect(changed.report.quick!.unavailable, 1);
    offline.exists = false;
    final removed = (await run(changed.report))!;
    expect(removed.missing, isEmpty);
    expect(removed.report.revisions, hasLength(1));
    expect(offline.checked, hasLength(3));
    final again = (await run())!;
    expect(again.report.quick, isNull);
    expect(offline.checked, hasLength(4));
  });

  testWidgets(
    'check all downloads cancels without reporting incomplete results and retries safely',
    (tester) async {
      final offline = CheckDownloads()
        ..exists = true
        ..otherTracks = const [
          AudioTrack(
            id: 'valid',
            title: 'Valid',
            artist: 'Test',
            album: 'Another',
            durationMs: 10,
            uri: 'aura://navidrome/server/valid',
          ),
        ];
      final previous = OfflineCheckReport(
        completed: DateTime(2026, 1, 1, 10, 30),
        total: 2,
        unavailable: 0,
        signature: offlineIndexSignature((await offline.checkIndex()).reversed),
      );
      await offline.saveCheck(previous);
      final saved = SavedMusicStore(MemorySavedMusicStorage());
      await saved.load();
      await tester.pumpWidget(
        AuraAppearanceApp(
          store: saved,
          home: OfflineDownloadsScreen(
            store: offline,
            removalState: (_) => OfflineRemovalState.available,
            onPlay: (_, _) async => fail('Unexpected playback'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final check = find.byKey(const ValueKey('offline-check-all'));
      final strings = tester.element(check).appStrings;
      Future<void> tap(Finder f) async {
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      await tester.enterText(
        find.byKey(const ValueKey('offline-search')),
        'Valid',
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('offline-check-quick')), findsNothing);
      await tap(check);
      expect(find.text('0 / 2'), findsOneWidget);
      expect(find.text(track.title), findsOneWidget);
      await tap(find.text(strings.uiCancel228));
      offline.first.complete(null);
      await tester.pumpAndSettle();
      expect(offline.checked, [track.uri]);
      expect(await offline.lastCheck(), same(previous));
      expect(find.byKey(const ValueKey('offline-check-changed')), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
      expect(
        find.byKey(const ValueKey('offline-recovery-notice')),
        findsNothing,
      );
      offline.failRead = true;
      await tap(check);
      expect(
        find.text(strings.uiCouldNotReadTheFolderCheckThat),
        findsOneWidget,
      );
      await tap(find.text(strings.uiClose));
      expect(await offline.lastCheck(), same(previous));
      offline.failRead = false;
      await tap(check);
      expect(offline.checked.last, offline.otherTracks.single.uri);
      expect((await offline.lastCheck())!.unavailable, 1);
      expect(find.text(track.title), findsOneWidget);
      expect(find.byKey(const ValueKey('offline-recover')), findsOneWidget);
      await tap(find.text(strings.uiClose));
      expect(
        find.byKey(const ValueKey('offline-recovery-notice')),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
      offline.dispose();
      saved.dispose();
    },
  );

  testWidgets(
    'recovery requires consent, respects network and queue and skips restored files',
    (tester) async {
      final offline = RecoveryDownloads()
        ..exists = true
        ..otherTracks = [
          for (final id in ['a', 'b', 'c'])
            AudioTrack(
              id: id,
              uri: 'aura://navidrome/server/$id',
              title: id,
              artist: track.artist,
              album: track.album,
              durationMs: 1000,
            ),
        ];
      final saved = SavedMusicStore(MemorySavedMusicStorage());
      await saved.load();
      await saved.setGroupOfflineAlbums(true);
      var queued = true;
      await tester.pumpWidget(
        AuraAppearanceApp(
          store: saved,
          home: OfflineDownloadsScreen(
            store: offline,
            removalState: (uri) => queued && uri == track.uri
                ? OfflineRemovalState.queued
                : OfflineRemovalState.available,
            onPlay: (_, _) async {},
            onPlayAlbum: (tracks) async => tracks,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final strings = tester
          .element(find.byType(OfflineDownloadsScreen))
          .appStrings;
      Future<void> tap(Finder f) async {
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      await tap(find.byTooltip(strings.playOfflineAlbum));
      final notice = find.byKey(const ValueKey('offline-recovery-notice'));
      await tap(notice);
      expect(find.text(track.title), findsOneWidget);
      expect(offline.attempts, isEmpty);
      final recover = find.byKey(const ValueKey('offline-recover'));
      await tap(recover);
      expect(offline.attempts, ['a']);
      expect(find.text(strings.offlineNetworkBlocked), findsOneWidget);
      offline.blocked = false;
      offline.restored.add('aura://navidrome/server/b');
      await tap(recover);
      expect(offline.attempts, ['a', 'a', 'c']);
      expect(find.textContaining(strings.offlineInQueue), findsOneWidget);
      await tap(find.text(strings.uiClose));
      expect(find.textContaining(strings.groupTracks(1)), findsOneWidget);
      queued = false;
      await tap(notice);
      await tap(recover);
      expect(offline.attempts, ['a', 'a', 'c', 'song']);
      await tap(find.text(strings.uiClose));
      expect(notice, findsNothing);
      await tester.pumpWidget(const SizedBox());
      offline.dispose();
      saved.dispose();
    },
  );

  test(
    'legacy copies join only a unique matching album even when filtered',
    () {
      OfflineCopy copy(String id) => (
        track: AudioTrack(
          id: id,
          uri: 'aura://navidrome/server/song-$id',
          title: 'Song',
          artist: 'Artist',
          album: ' Night Signals ',
          albumId: id,
          durationMs: 1000,
        ),
        bytes: 100,
      );
      final legacy = (track: track, bytes: 200);
      final one = [legacy, copy('a')];
      final album = offlineAlbums(one, one, OfflineSort.title).single;
      expect(album.bytes, 300);
      expect(
        offlineAlbums(one, [legacy], OfflineSort.title).single.key,
        album.key,
      );
      final both = [...one, copy('b')];
      expect(offlineAlbums(both, both, OfflineSort.title), hasLength(3));
      expect(
        offlineAlbums(both, [legacy], OfflineSort.title).single.key.id,
        isEmpty,
      );
    },
  );
  test(
    'offline playback uses the complete matching edition in album order',
    () {
      OfflineCopy copy(
        String id,
        int disc,
        int number, {
        String edition = 'one',
      }) => (
        track: AudioTrack(
          id: id,
          uri: 'aura://navidrome/server/$id',
          title: id,
          artist: 'Artist',
          album: 'Album',
          albumId: edition,
          durationMs: 1000,
          discNumber: disc,
          trackNumber: number,
        ),
        bytes: 100,
      );
      final match = copy('a', 2, 1);
      final all = [
        match,
        copy('b', 1, 2),
        copy('c', 1, 0),
        copy('d', 0, 1),
        copy('e', 1, 1, edition: 'other'),
      ];
      final album = offlineAlbums(all, [match], OfflineSort.size).single;
      expect(album.copies, hasLength(1));
      expect(album.playbackTracks().map((t) => t.id), ['d', 'b', 'a', 'c']);
    },
  );

  testWidgets(
    'album groups persist, separate editions and update on search and undo',
    (tester) async {
      final disk = MemorySavedMusicStorage();
      final saved = SavedMusicStore(disk);
      await saved.load();
      final offline = FakeDownloads()
        ..otherTracks = [
          for (final (id, albumId, artist) in [
            ('one', 'a', 'A'),
            ('two', 'a', 'B'),
            ('three', 'b', 'A'),
          ])
            AudioTrack(
              id: id,
              uri: 'aura://navidrome/server/$id',
              title: id,
              album: 'Test',
              artist: artist,
              albumId: albumId,
              durationMs: 1000,
            ),
          track,
        ]
        ..lengths = {
          'aura://navidrome/server/one': 200,
          'aura://navidrome/server/two': 300,
          'aura://navidrome/server/three': 400,
        };
      final played = <String>[];
      Widget screen(SavedMusicStore saved) => AuraAppearanceApp(
        store: saved,
        home: OfflineDownloadsScreen(
          store: offline,
          removalState: (_) => OfflineRemovalState.available,
          onPlay: (_, _) async {},
          onPlayAlbum: (tracks) async {
            played.addAll(tracks.map((t) => t.id));
            return [tracks.first];
          },
        ),
      );
      await saved.setOfflineSort(OfflineSort.size);
      await tester.pumpWidget(screen(saved));
      await tester.pumpAndSettle();
      final toggle = find.byKey(const ValueKey('offline-group-albums'));
      Future<void> tap(Finder f) async {
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      await tap(toggle);
      final strings = tester.element(toggle).appStrings;
      Finder summary(int count, int size) =>
          find.text('${strings.groupTracks(count)} · $size B');
      expect(find.text('Test'), findsNWidgets(2));
      expect(find.text(strings.groupTracks(1)), findsOneWidget);
      expect(
        tester.getTopLeft(summary(2, 500)).dy,
        lessThan(tester.getTopLeft(summary(1, 400)).dy),
      );
      await tap(summary(2, 500));
      expect(find.text('two'), findsOneWidget);
      expect(find.text('three'), findsNothing);
      await tap(find.byKey(const ValueKey('offline-track-action')).first);
      expect(summary(1, 200), findsOneWidget);
      await tap(find.byKey(const ValueKey('offline-undo')));
      expect(summary(2, 500), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('offline-search')),
        'two',
      );
      await tester.pumpAndSettle();
      expect(summary(1, 300), findsOneWidget);
      await tap(find.byTooltip(strings.playOfflineAlbum));
      expect(played, unorderedEquals(['one', 'two']));
      expect(
        find.textContaining(strings.offlineUnavailableCopies),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
      final reopened = SavedMusicStore(disk);
      await reopened.load();
      await tester.pumpWidget(screen(reopened));
      await tester.pumpAndSettle();
      expect(summary(2, 500), findsOneWidget);
      await tap(toggle);
      expect(find.text('three'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      reopened.dispose();
      saved.dispose();
      offline.dispose();
    },
  );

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
