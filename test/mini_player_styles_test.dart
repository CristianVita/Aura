import 'package:aura/audio_features.dart';
import 'package:aura/audio_track.dart';
import 'package:aura/mini_player.dart';
import 'package:aura/saved_music.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';

import 'support/memory_saved_music_storage.dart';

class _Player extends Fake implements AudioPlayer {
  @override
  bool get hasPrevious => true;
  @override
  bool get hasNext => true;
  @override
  Duration get position => const Duration(seconds: 60);
  @override
  Duration? get duration => null;
  @override
  Stream<Duration> get positionStream => const Stream.empty();
  @override
  Stream<Duration?> get durationStream => const Stream.empty();
}

void main() {
  test('Legacy and unknown styles preserve existing button choices', () {
    for (final value in [null, 'unknown', 42]) {
      final features = AudioFeatures.fromJson({
        'miniPlayerStyle': value,
        'showMiniPrevious': true,
        'showMiniFavorite': false,
      });
      expect(features.miniPlayerStyle, MiniPlayerStyle.floatingCard);
      expect(features.buttonsFor(features.miniPlayerStyle).previous, isTrue);
      expect(features.buttonsFor(features.miniPlayerStyle).favorite, isFalse);
      expect(features.ratingButtons.favorite, isTrue);
      expect(features.ringButtons.favorite, isFalse);
    }
  });

  test(
    'Button overrides stay with the selected style across restarts',
    () async {
      final storage = MemorySavedMusicStorage();
      final store = SavedMusicStore(storage);
      await store.load();
      await store.setMiniPlayerButtons(previous: true);
      await store.setMiniPlayerStyle(MiniPlayerStyle.progressRing);
      await store.setMiniPlayerButtons(next: false);
      await store.setMiniPlayerStyle(MiniPlayerStyle.quickRating);
      await store.setMiniPlayerButtons(previous: false, favorite: false);
      store.dispose();
      final restored = SavedMusicStore(storage);
      await restored.load();
      addTearDown(restored.dispose);
      final config = restored.data.audioFeatures;
      expect(config.miniPlayerStyle, MiniPlayerStyle.quickRating);
      expect(config.buttonsFor(MiniPlayerStyle.floatingCard).previous, isTrue);
      expect(config.buttonsFor(MiniPlayerStyle.floatingCard).favorite, isTrue);
      expect(config.ringButtons.next, isFalse);
      expect(config.ringButtons.previous, isTrue);
      expect(config.ratingButtons.previous, isFalse);
      expect(config.ratingButtons.favorite, isFalse);
      expect(config.ratingButtons.next, isTrue);
    },
  );

  testWidgets(
    'Controls, progress and independent rating gestures on a narrow phone',
    (tester) async {
      final store = SavedMusicStore(MemorySavedMusicStorage());
      await store.load();
      addTearDown(store.dispose);
      final player = _Player();
      final calls = <String>[];
      Future<void> show(
        MiniPlayerStyle style, {
        bool progress = true,
        String uri = 'file:///one.mp3',
      }) async {
        await tester.pumpWidget(
          SavedMusicScope(
            store: store,
            child: MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  width: 320,
                  child: MiniPlayerPanel(
                    style: style,
                    buttons: const MiniButtons(),
                    showProgress: progress,
                    track: AudioTrack(
                      id: uri,
                      uri: uri,
                      title: 'Afterglow',
                      artist: 'Mira Vale',
                      album: '',
                      durationMs: 120000,
                    ),
                    playing: false,
                    onOpen: () => calls.add('open'),
                    onToggle: () => calls.add('play'),
                    onSkip: (next) async {
                      calls.add('skip');
                    },
                    onSwipe: (next) => calls.add('swipe'),
                    player: player,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      for (final style in MiniPlayerStyle.values) {
        calls.clear();
        await show(style);
        if (style == MiniPlayerStyle.progressRing) {
          expect(find.text('1:00 / 2:00'), findsOneWidget);
          expect(
            tester
                .widget<CircularProgressIndicator>(
                  find.byType(CircularProgressIndicator),
                )
                .value,
            .5,
          );
        } else {
          expect(
            tester
                .widget<LinearProgressIndicator>(
                  find.byType(LinearProgressIndicator),
                )
                .value,
            .5,
          );
        }
        await tester.tap(find.text('Afterglow'));
        await tester.tap(find.byTooltip('Redă'));
        await tester.tap(find.byTooltip('Piesa următoare'));
        await tester.drag(find.text('Afterglow'), const Offset(-85, 0));
        await tester.pumpAndSettle();
        expect(calls, ['open', 'play', 'skip', 'swipe']);
        await show(style, progress: false);
        expect(find.byType(LinearProgressIndicator), findsNothing);
        expect(find.byType(CircularProgressIndicator), findsNothing);
      }
      calls.clear();
      const uri = 'file:///one.mp3';
      expect(find.byIcon(Icons.star), findsNWidgets(5));
      await tester.tap(find.byTooltip('Acordă 5 stele'));
      await tester.pumpAndSettle();
      expect(store.data.ratingOf(uri), 5);
      await tester.tap(find.byTooltip('Șterge ratingul'));
      await tester.pumpAndSettle();
      expect(store.data.ratingOf(uri), 0);
      final area = find.byKey(const ValueKey('rating-drag-area'));
      await tester.dragFrom(
        tester.getTopLeft(area) + const Offset(5, 24),
        const Offset(200, 0),
      );
      await tester.pumpAndSettle();
      expect(store.data.ratingOf(uri), 4.5);
      expect(calls, isEmpty);
      await show(MiniPlayerStyle.quickRating, uri: 'file:///two.mp3');
      expect(find.byIcon(Icons.star), findsNWidgets(5));
      expect(store.data.ratingOf(uri), 4.5);
    },
  );
}
