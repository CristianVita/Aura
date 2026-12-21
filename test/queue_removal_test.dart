import 'package:aura/queue_removal.dart';
import 'package:aura/playback_memory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';

class _Player extends Fake implements AudioPlayer {
  _Player(int count) {
    sequence = List.generate(
      count,
      (_) => AudioSource.uri(Uri.file('/same.wav')),
    );
    current = sequence.last;
  }
  @override
  late List<IndexedAudioSource> sequence;
  late IndexedAudioSource current;
  bool stopped = false;
  @override
  SequenceState get sequenceState => SequenceState(
    sequence: sequence,
    currentIndex: sequence.indexOf(current),
    shuffleIndices: List.generate(sequence.length, (i) => i),
    shuffleModeEnabled: false,
    loopMode: LoopMode.off,
  );
  @override
  ProcessingState get processingState => ProcessingState.ready;
  @override
  Duration get position => const Duration(seconds: 17);
  @override
  Future<void> stop() async {
    stopped = true;
  }

  @override
  Future<void> clearAudioSources() async {
    sequence.clear();
  }

  @override
  Future<void> removeAudioSourceAt(int index) async {
    sequence.removeAt(index);
  }

  @override
  Future<void> insertAudioSource(int index, AudioSource source) async {
    sequence.insert(index, source as IndexedAudioSource);
  }
}

void main() {
  test(
    'shuffle recovers the slot after removal even for restored sessions',
    () {
      final order = RestoredShuffleOrder([3, 0, 2, 1]);
      order.insert(0, 4);
      order.shuffle();
      for (var i = 0; i < 4; i++) {
        order.removeRange(i, i + 1);
        order.insert(i, 1);
        expect(order.indices, [3, 0, 2, 1]);
      }
    },
  );

  testWidgets('undo only restores the latest removed occurrence', (
    tester,
  ) async {
    final p = _Player(4);
    final old = List.of(p.sequence);
    final action = QueueRemoval.of(p);
    await action.remove(old[0], 'a');
    await action.remove(old[1], 'a');
    await action.undo();
    await action.undo();
    expect(p.sequence, old.skip(1).toList());
    expect(p.current, same(old.last));
    expect(p.stopped, isFalse);
  });

  testWidgets('current and last track keep playing until timeout', (
    tester,
  ) async {
    final p = _Player(1);
    final action = QueueRemoval.of(p);
    await action.remove(p.current, 'a');
    await tester.pump(const Duration(seconds: 7));
    expect(p.stopped, isFalse);
    await action.undo();
    await tester.pump(const Duration(seconds: 2));
    expect(p.sequence, hasLength(1));
    expect(p.stopped, isFalse);
    await action.remove(p.current, 'a');
    await tester.pump(QueueRemoval.window);
    expect(p.sequence, isEmpty);
    expect(p.stopped, isTrue);
    expect(action.available, isFalse);
  });

  testWidgets('replaced queues reject stale undo and delayed removal', (
    tester,
  ) async {
    for (final i in [0, 1]) {
      final p = _Player(2);
      final action = QueueRemoval.of(p);
      await action.remove(p.sequence[i], 'a');
      final fresh = _Player(2);
      p.sequence = List.of(fresh.sequence);
      p.current = fresh.current;
      await action.undo();
      await tester.pump(QueueRemoval.window);
      expect(p.sequence, fresh.sequence);
      expect(p.stopped, isFalse);
    }
  });
}
