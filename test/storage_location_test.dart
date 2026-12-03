import 'dart:io';

import 'package:aura/audio_track.dart';
import 'package:aura/generated_files.dart';
import 'package:aura/offline_store.dart';
import 'package:aura/storage_location_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

const track = AudioTrack(
  id: 'one',
  title: 'Synthetic',
  artist: '',
  album: '',
  durationMs: 1000,
  uri: 'aura://navidrome/demo/one',
);

void main() {
  testWidgets('storage selector commits only after confirmation', (
    tester,
  ) async {
    var path = 'D:/Synthetic offline';
    var moves = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.windows),
        home: Scaffold(
          body: StorageLocationPanel(
            title: 'Locație',
            path: () async => path,
            move: (destination) async {
              moves++;
              expect(destination, isNull);
              path = 'C:/Synthetic Aura storage';
              return true;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('D:/Synthetic offline'), findsOneWidget);
    await tester.tap(find.text('Locație'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.text('Spațiul implicit Aura'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(moves, 0);
    await tester.tap(find.widgetWithText(FilledButton, 'Mută fișierele'));
    await tester.pumpAndSettle();
    expect(moves, 1);
    expect(find.text('C:/Synthetic Aura storage'), findsOneWidget);
  });

  late Directory root, legacy, destination;
  late File config;
  var connections = 0;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('aura-storage-test-');
    legacy = Directory(p.join(root.path, 'private', 'legacy'));
    destination = await Directory(p.join(root.path, 'destination')).create();
    config = File(p.join(root.path, 'settings', 'location.json'));
    connections = 0;
  });
  tearDown(() => root.delete(recursive: true));

  OfflineStore offline() => OfflineStore(
    directory: () async => legacy,
    locationFile: () async => config,
    open: (_) async {
      connections++;
      return (
        response: http.StreamedResponse(
          Stream.value([1, 2, 3]),
          200,
          headers: {'content-type': 'audio/mpeg'},
          contentLength: 3,
        ),
        close: () {},
      );
    },
  );

  test(
    'offline location persists, moves verified copies, and can move back',
    () async {
      final first = offline();
      addTearDown(first.dispose);
      await first.download(track);
      final old = (await first.localUri(track.uri))!;
      final unrelated = await File(p.join(legacy.path, 'unrelated.txt'))
          .writeAsString('keep');
      expect(
        await first.moveStorage(destination.path, canMove: () => true),
        isTrue,
      );
      expect(await File.fromUri(old).exists(), isFalse);
      expect(await unrelated.readAsString(), 'keep');
      expect(connections, 1);
      final restarted = offline();
      addTearDown(restarted.dispose);
      final moved = (await restarted.localUri(track.uri))!;
      expect(p.isWithin(destination.path, moved.toFilePath()), isTrue);
      expect(await File.fromUri(moved).readAsBytes(), [1, 2, 3]);
      expect((await restarted.cachedTracks()).single['uri'], track.uri);
      final next = AudioTrack.fromMap({
        'id': 'two',
        'uri': 'aura://navidrome/demo/two',
      });
      await restarted.download(next);
      final newDownload = (await restarted.localUri(next.uri))!;
      expect(p.isWithin(destination.path, newDownload.toFilePath()), isTrue);
      expect(connections, 2);
      expect(await restarted.moveStorage(null, canMove: () => true), isTrue);
      expect(
        p.isWithin(legacy.parent.path, await restarted.storagePath()),
        isTrue,
      );
      expect(await restarted.localUri(track.uri), isNotNull);
      expect(await File.fromUri(moved).exists(), isFalse);
    },
  );

  test(
    'move is rolled back if the copy becomes busy or fails verification',
    () async {
      final store = offline();
      addTearDown(store.dispose);
      await store.download(track);
      final original = File.fromUri((await store.localUri(track.uri))!);
      var checks = 0;
      await expectLater(
        store.moveStorage(destination.path, canMove: () => checks++ == 0),
        throwsStateError,
      );
      expect(await original.readAsBytes(), [1, 2, 3]);
      expect(await config.exists(), isFalse);
      expect(await destination.list().toList(), isEmpty);

      await original.writeAsBytes([3, 2, 1]);
      await expectLater(
        store.moveStorage(destination.path, canMove: () => true),
        throwsFormatException,
      );
      expect(await original.readAsBytes(), [3, 2, 1]);
      expect(await config.exists(), isFalse);
      expect(await destination.list().toList(), isEmpty);
    },
  );

  test(
    'backup migration moves JSON backups and keeps playlist exports in place',
    () async {
      GeneratedFileStore generated() => GeneratedFileStore(
        directory: () async => legacy,
        backupLocationFile: () async => config,
      );
      final files = generated();
      final bytes = encodeGeneratedJson({
        'format': 'aura.backup',
        'version': 2,
      });
      final backup = await files.create(GeneratedKind.backup, bytes);
      final playlist = await files.create(GeneratedKind.playlist, bytes);
      expect(await files.moveBackups(destination.path), isTrue);
      expect(await File(p.join(legacy.path, backup.name)).exists(), isFalse);
      expect(await File(p.join(legacy.path, playlist.name)).exists(), isTrue);
      final restarted = generated();
      final location = await restarted.backupStoragePath();
      expect(p.isWithin(destination.path, location), isTrue);
      expect(await restarted.read(backup.name), bytes);
      expect(
        (await restarted.list()).map((entry) => entry.name),
        containsAll([backup.name, playlist.name]),
      );
      final created = await restarted.create(GeneratedKind.backup, bytes);
      expect(await File(p.join(location, created.name)).exists(), isTrue);
    },
  );
}
