import 'dart:async';

import 'package:aura/audio_track.dart';
import 'package:aura/playback_queue.dart';
import 'package:aura/saved_music.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';

import 'support/memory_saved_music_storage.dart';

class _Player extends Fake implements AudioPlayer {
  _Player(this.sequenceState);
  @override
  final SequenceState sequenceState;
  final updates = StreamController<SequenceState>.broadcast();
  @override
  Stream<SequenceState> get sequenceStateStream => updates.stream;
}

void main() {
  for (final (count, index, shuffle) in [
    (2, 1, false),
    (100, 0, false),
    (100, 99, false),
    (100, 65, false),
    (100, 10, true),
  ]) {
    testWidgets('queue opens on $index of $count, shuffle $shuffle', (
      tester,
    ) async {
      final store = SavedMusicStore(MemorySavedMusicStorage());
      await store.load();
      addTearDown(store.dispose);
      const track = AudioTrack(
        id: 'a',
        title: 'Duplicate',
        artist: 'Artist',
        album: '',
        durationMs: 1000,
        uri: 'file:///a.mp3',
      );
      const match = AudioTrack(
        id: 'b',
        title: 'Șoapte',
        artist: 'Andrieș',
        album: '',
        durationMs: 1000,
        uri: 'file:///b.mp3',
      );
      final sources = List.generate(count, (i) {
        final song = i == 13 || i == 85 ? match : track;
        return AudioSource.uri(Uri.parse(song.uri), tag: song.toMediaItem());
      });
      final state = SequenceState(
        sequence: sources,
        currentIndex: index,
        shuffleIndices: List.generate(count, (i) => count - i - 1),
        shuffleModeEnabled: shuffle,
        loopMode: LoopMode.off,
      );
      final player = _Player(state);
      addTearDown(player.updates.close);
      await tester.pumpWidget(
        SavedMusicScope(
          store: store,
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showPlaybackQueue(context, player),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );
      // Android can report a zero-size view during cold startup.
      for (var i = 0; i < 50 && tester.view.physicalSize.isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final row = find.byKey(ObjectKey(sources[index]));
      expect(tester.widget<ListTile>(row).selected, isTrue);
      final list = find.byType(ReorderableListView);
      final viewport = tester.getRect(list);
      final jump = find.byKey(const ValueKey('queue-return-current'));
      expect(jump, findsNothing);
      expect(tester.getRect(row).top, greaterThanOrEqualTo(viewport.top - 0.1));
      expect(
        tester.getRect(row).bottom,
        lessThanOrEqualTo(viewport.bottom + 0.1),
      );
      if (index == 65 || shuffle) {
        expect(tester.getCenter(row).dy, closeTo(viewport.center.dy, 1));
        final controller = tester
            .widget<ReorderableListView>(list)
            .scrollController!;
        final center = controller.offset;
        final rowHeight = tester.getSize(row).height;
        final edge = (viewport.height + rowHeight) / 2;
        for (final sign in [-1, 1]) {
          controller.jumpTo(center + sign * (edge - 2));
          await tester.pumpAndSettle();
          expect(jump, findsNothing);
          controller.jumpTo(center + sign * (edge + 2));
          await tester.pumpAndSettle();
          expect(jump, findsOneWidget);
          expect(
            find.byIcon(
              sign > 0
                  ? Icons.arrow_upward_rounded
                  : Icons.arrow_downward_rounded,
            ),
            findsOneWidget,
          );
          await tester.tap(jump);
          await tester.pumpAndSettle();
          expect(controller.offset, closeTo(center, 1));
          expect(jump, findsNothing);
        }
        await tester.drag(list, const Offset(0, 200));
        await tester.pumpAndSettle();
        final offset = controller.offset;
        player.updates.add(state.copyWith(currentIndex: 0));
        await tester.pumpAndSettle();
        expect(controller.offset, offset);
        expect(jump, findsOneWidget);
        await tester.tap(jump);
        await tester.pumpAndSettle();
        expect(jump, findsNothing);
        expect(
          tester
              .widget<ListTile>(find.byKey(ObjectKey(sources.first)))
              .selected,
          isTrue,
        );
      }
      if (index == 65 || shuffle) {
        final original = List.of(state.sequence);
        await tester.tap(find.byIcon(Icons.search_rounded));
        await tester.pumpAndSettle();
        final field = find.byKey(const ValueKey('queue-search'));
        await tester.enterText(field, '  SOAPTE  ');
        await tester.pumpAndSettle();
        expect(find.text('1 / 2'), findsOneWidget);
        final first = find.byKey(ObjectKey(sources[shuffle ? 85 : 13]));
        final second = find.byKey(ObjectKey(sources[shuffle ? 13 : 85]));
        expect(
          tester.getCenter(first).dy,
          closeTo(tester.getCenter(list).dy, 1),
        );
        await tester.tap(find.byKey(const ValueKey('queue-search-previous')));
        await tester.pumpAndSettle();
        expect(find.text('2 / 2'), findsOneWidget);
        expect(
          tester.getCenter(second).dy,
          closeTo(tester.getCenter(list).dy, 1),
        );
        await tester.tap(find.byKey(const ValueKey('queue-search-next')));
        await tester.pumpAndSettle();
        expect(find.text('1 / 2'), findsOneWidget);
        await tester.enterText(field, 'xyzmissing');
        await tester.pumpAndSettle();
        expect(find.text('0 rezultate'), findsOneWidget);
        await tester.enterText(field, 'andries');
        await tester.pumpAndSettle();
        expect(find.text('1 / 2'), findsOneWidget);
        await tester.tap(first);
        await tester.pumpAndSettle();
        expect(field, findsNothing);
        expect(
          tester.getCenter(first).dy,
          closeTo(tester.getCenter(list).dy, 1),
        );
        expect(state.sequence, orderedEquals(original));
      }
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Open'), findsOneWidget);
    });
  }
}
