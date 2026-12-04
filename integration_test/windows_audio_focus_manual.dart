import 'dart:convert';
import 'dart:io';

import 'package:aura/audio_features.dart';
import 'package:aura/audio_runtime.dart';
import 'package:aura/audio_track.dart';
import 'package:aura/saved_music.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:just_audio/just_audio.dart';

import '../test/support/memory_saved_music_storage.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Windows communications pause Aura until the last session ends', (
    tester,
  ) async {
    const executable = String.fromEnvironment('AURA_WINDOWS_FOCUS_PROBE');
    final fixture = File(
      const String.fromEnvironment('AURA_WINDOWS_FOCUS_WAV'),
    );
    expect(await File(executable).exists(), isTrue);
    expect(await fixture.exists(), isTrue);

    final store = SavedMusicStore(MemorySavedMusicStorage());
    await store.load();
    await store.setAudioFeatures(
      const AudioFeatures(crossfadeSeconds: 5, pauseWhenDucked: true),
    );
    final runtime = AuraAudioRuntime(store);
    final player = runtime.player;
    final processes = <Process>[];

    Future<Process> startCommunications() async {
      final process = await Process.start(executable, ['--communications']);
      processes.add(process);
      process.stderr.drain<void>();
      await process.stdout
          .transform(systemEncoding.decoder)
          .transform(const LineSplitter())
          .firstWhere((line) => line.contains('communications: playing'))
          .timeout(const Duration(seconds: 5));
      return process;
    }

    Future<void> waitFor(bool Function() check, String description) async {
      final elapsed = Stopwatch()..start();
      while (!check() && elapsed.elapsed < const Duration(seconds: 3)) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      expect(check(), isTrue, reason: description);
    }

    try {
      await runtime.initializeService();
      await runtime.loadQueue([
        for (final title in ['First', 'Second'])
          AudioTrack(
            id: title,
            uri: fixture.absolute.uri.toString(),
            title: title,
            artist: 'Synthetic',
            album: '',
            durationMs: 20000,
          ),
      ], 0);
      await player.seek(const Duration(seconds: 15));
      await runtime.play();
      await waitFor(() => runtime.incomingPlaying, 'crossfade active');

      final first = await startCommunications();
      await waitFor(
        () => !player.playing && !runtime.incomingPlaying,
        'both players paused',
      );
      final position = player.position;
      await Future<void>.delayed(const Duration(milliseconds: 900));
      final second = await startCommunications();
      expect(await first.exitCode, 0);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(player.playing, isFalse, reason: 'second session is still open');
      expect(player.position, position);
      expect(await second.exitCode, 0);
      await waitFor(
        () => player.playing,
        'playback resumed after both sessions',
      );

      final manual = await startCommunications();
      await waitFor(() => !player.playing, 'playback paused by Windows');
      await runtime.pause();
      expect(await manual.exitCode, 0);
      await Future<void>.delayed(const Duration(milliseconds: 800));
      expect(
        player.playing,
        isFalse,
        reason: 'manual pause cancels auto-resume',
      );
      expect(player.processingState, ProcessingState.ready);
    } finally {
      for (final process in processes) {
        process.kill();
        await process.exitCode;
      }
      await runtime.dispose();
      store.dispose();
    }
  });
}
