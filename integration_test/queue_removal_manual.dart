import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:aura/audio_track.dart';
import 'package:aura/playback_queue.dart';
import 'package:aura/queue_removal.dart';
import 'package:aura/saved_music.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';

import '../test/support/memory_saved_music_storage.dart';

Uint8List _silentWave(int length) {
  final bytes = Uint8List(length);
  final header = ByteData.sublistView(bytes);
  bytes.setAll(0, ascii.encode('RIFF'));
  header.setUint32(4, length - 8, Endian.little);
  bytes.setAll(8, ascii.encode('WAVEfmt '));
  header.setUint32(16, 16, Endian.little);
  header.setUint16(20, 1, Endian.little);
  header.setUint16(22, 1, Endian.little);
  header.setUint32(24, 8000, Endian.little);
  header.setUint32(28, 16000, Endian.little);
  header.setUint16(32, 2, Endian.little);
  header.setUint16(34, 16, Endian.little);
  bytes.setAll(36, ascii.encode('data'));
  header.setUint32(40, length - 44, Endian.little);
  return bytes;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('undo preserves the playing source, duplicates and shuffle', (
    tester,
  ) async {
    if (Platform.isAndroid &&
        !(await getApplicationSupportDirectory()).path.endsWith(
          '/com.example.symphonium_clone.integration/files',
        )) {
      throw StateError('Requires isolated package');
    }
    final dir = await Directory.systemTemp.createTemp('aura-undo-');
    final player = AudioPlayer();
    final store = SavedMusicStore(MemorySavedMusicStorage());
    try {
      await store.load();
      final file = await File('${dir.path}/silent.wav')
          .writeAsBytes(_silentWave(44 + 16000 * 45));
      final sources = List.generate(4, (i) {
        final title = i == 2 ? 'Current' : 'Duplicate';
        final track = AudioTrack(
          id: title,
          uri: file.uri.toString(),
          title: title,
          artist: 'Test',
          album: '',
          durationMs: 45000,
        );
        return AudioSource.uri(file.uri, tag: track.toMediaItem());
      });
      await player.setAudioSources(
        sources,
        initialIndex: 2,
        shuffleOrder: QueueShuffleOrder(),
      );
      await player.setShuffleModeEnabled(true);
      await player.seek(const Duration(seconds: 3));
      unawaited(player.play());
      await tester.pumpWidget(
        SavedMusicScope(
          store: store,
          child: MaterialApp(
            home: Scaffold(body: PlaybackQueueSheet(player: player)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final before = player.position;
      final order = List.of(player.sequenceState.effectiveSequence);
      final undo = find.byKey(const ValueKey('queue-undo'));
      Future<void> tap(Finder button) async {
        await tester.tap(button);
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 350));
      }

      final duplicate = find.byKey(ObjectKey(sources.first));
      await tap(
        find.descendant(
          of: duplicate,
          matching: find.byIcon(Icons.remove_circle_outline_rounded),
        ),
      );
      expect(player.sequence.length, 3);
      expect(player.sequence.contains(sources.first), isFalse);
      expect(player.sequenceState.currentSource, same(sources[2]));
      await tap(undo);
      expect(player.sequence, orderedEquals(sources));
      expect(player.sequenceState.effectiveSequence, orderedEquals(order));
      expect(player.sequenceState.currentSource, same(sources[2]));
      await tap(
        find.descendant(
          of: find.byKey(ObjectKey(sources[2])),
          matching: find.byIcon(Icons.remove_circle_outline_rounded),
        ),
      );
      await tap(undo);
      expect(player.sequenceState.currentSource, same(sources[2]));
      expect(player.playing, isTrue);
      expect(player.position, greaterThan(before));
      expect(player.position, greaterThan(const Duration(seconds: 3)));
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await player.dispose();
      store.dispose();
      await dir.delete(recursive: true);
    }
  });
}
