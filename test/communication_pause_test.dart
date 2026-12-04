import 'dart:async';

import 'package:aura/communication_pause.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('an already paused player stays paused', () async {
    final focus = CommunicationPause(
      isPlaying: () => false,
      pause: () async => fail('Unexpected pause'),
      resume: () => fail('Unexpected resume'),
    );
    await focus.update(true);
    await focus.update(false);
  });

  test(
    'pauses once and waits for an asynchronous pause before resuming',
    () async {
      var playing = true;
      final canPause = Completer<void>();
      final started = Completer<void>();
      final focus = CommunicationPause(
        isPlaying: () => playing,
        pause: () async {
          started.complete();
          await canPause.future;
          playing = false;
        },
        resume: () {
          expect(playing, isFalse);
          playing = true;
        },
      );
      final begin = focus.update(true);
      await started.future;
      final duplicate = focus.update(true);
      final end = focus.update(false);
      canPause.complete();
      await Future.wait([begin, duplicate, end]);
      expect(playing, isTrue);
    },
  );

  for (final reset in [false, true]) {
    test(
      'cancels auto-resume after ${reset ? 'endpoint reset' : 'manual pause'}',
      () async {
        var playing = true;
        final focus = CommunicationPause(
          isPlaying: () => playing,
          pause: () async => playing = false,
          resume: () => fail('Unexpected resume'),
        );
        await focus.update(true);
        expect(playing, isFalse);
        if (reset) {
          await focus.update(null);
        } else {
          focus.cancelResume();
        }
        await focus.update(false);
        expect(playing, isFalse);
      },
    );
  }
}
