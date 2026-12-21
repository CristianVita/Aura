import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:aura/app_strings.dart';
import 'package:aura/appearance_app.dart';
import 'package:aura/audio_runtime.dart';
import 'package:aura/audio_track.dart';
import 'package:aura/offline_store.dart';
import 'package:aura/offline_ui.dart';
import 'package:aura/saved_music.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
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

class _ReopenedStore extends OfflineStore {
  _ReopenedStore(Directory root, OpenOfflineDownload open)
    : super(directory: () async => root, open: open);

  final reads = <String>[];
  final started = Completer<void>();
  final resume = Completer<void>();

  @override
  Future<Uri?> localUri(String uri) async {
    reads.add(uri);
    if (!started.isCompleted) started.complete();
    await resume.future;
    return super.localUri(uri);
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('grouped offline files on Android', (tester) async {
    final directory = await getApplicationSupportDirectory();
    if (!Platform.isAndroid ||
        !directory.path.endsWith(
          '/com.example.symphonium_clone.integration/files',
        )) {
      throw StateError('Requires the isolated Android package');
    }
    final root = await directory.createTemp('offline-albums-');
    addTearDown(() => root.delete(recursive: true));
    final requests = <int>[];
    bool failOnce = false;
    final offline = OfflineStore(
      directory: () async => root,
      open: (uri) async {
        final length = int.parse(uri.pathSegments.last);
        requests.add(length);
        if (failOnce && length == 16044) {
          failOnce = false;
          throw const HttpException('Synthetic outage');
        }
        return (
          response: http.StreamedResponse(
            Stream.value(_silentWave(length)),
            200,
            headers: {'content-type': 'audio/wav'},
            contentLength: length,
          ),
          close: () {},
        );
      },
    );
    addTearDown(offline.dispose);
    for (final (server, size) in [('A', 16044), ('A', 32044), ('B', 64044)]) {
      await offline.download(
        AudioTrack(
          id: '$size',
          uri: 'aura://navidrome/$server/$size',
          title: 'Song $size',
          artist: 'Test',
          album: 'Echoes',
          albumId: 'same',
          folder: 'Server $server',
          durationMs: (size - 44) ~/ 16,
          discNumber: size == 16044 ? 2 : 1,
          trackNumber: 1,
        ),
      );
    }
    final saved = SavedMusicStore(MemorySavedMusicStorage());
    await saved.load();
    addTearDown(saved.dispose);
    final runtime = AuraAudioRuntime(saved);
    addTearDown(runtime.dispose);
    final player = runtime.player;
    Uri? local;
    await tester.pumpWidget(
      AuraAppearanceApp(
        store: saved,
        home: OfflineDownloadsScreen(
          store: offline,
          removalState: runtime.offlineRemovalState,
          onPlayAlbum: (tracks) async {
            final skipped = await runtime.loadOfflineAlbum(tracks, offline);
            if (skipped.length < tracks.length) await runtime.play();
            return skipped;
          },
          onPlay: (_, resolve) async {
            local = await resolve();
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final toggle = find.byKey(const ValueKey('offline-group-albums'));
    final context = tester.element(toggle);
    Finder summary(int count, int size) => find.text(
      '${context.appStrings.groupTracks(count)} · ${context.fileSize(size)}',
    );
    Future<void> tap(Finder f) async {
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    await tap(toggle);
    expect(find.text('Echoes'), findsNWidgets(2));
    expect(summary(2, 48088), findsOneWidget);
    expect(summary(1, 64044), findsOneWidget);
    await tap(summary(2, 48088));
    await tap(find.text('Song 16044'));
    expect(await File.fromUri(local!).length(), 16044);
    await tap(find.byKey(const ValueKey('offline-track-action')).first);
    expect(summary(1, 32044), findsOneWidget);
    await tap(find.byKey(const ValueKey('offline-undo')));
    expect(summary(2, 48088), findsOneWidget);
    final search = find.byKey(const ValueKey('offline-search'));
    await tester.enterText(search, '32044');
    await tester.pumpAndSettle();
    expect(summary(1, 32044), findsOneWidget);
    expect(find.text('Echoes'), findsOneWidget);
    final play = find.byTooltip(context.appStrings.playOfflineAlbum);
    await tap(play);
    expect(player.sequence.map((s) => audioTrackOf(s)?.id), ['32044', '16044']);
    expect(
      player.sequence.cast<UriAudioSource>().every(
        (s) => s.uri.isScheme('file'),
      ),
      isTrue,
    );
    for (var i = 0; i < 60 && player.currentIndex != 1; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(player.currentIndex, 1);
    await runtime.pause();
    await File.fromUri(local!).delete();
    await tap(play);
    expect(player.sequence.map((s) => audioTrackOf(s)?.id), ['32044']);
    expect(
      find.textContaining(context.appStrings.offlineUnavailableCopies),
      findsOneWidget,
    );
    await runtime.pause();
    final remaining = player.sequence.single as UriAudioSource;
    await File.fromUri(remaining.uri).delete();
    await tap(play);
    expect(player.sequence.single, same(remaining));
    expect(player.playing, isFalse);
    final notice = find.byKey(const ValueKey('offline-recovery-notice'));
    final recover = find.byKey(const ValueKey('offline-recover'));
    await player.clearAudioSources();
    requests.clear();
    failOnce = true;
    final strings = context.appStrings;
    await tap(notice);
    final dialog = find.byType(AlertDialog);
    for (final size in [32044, 16044]) {
      expect(
        find.descendant(of: dialog, matching: find.text('Song $size')),
        findsOneWidget,
      );
    }
    expect(requests, isEmpty);
    await tap(recover);
    expect(requests, [32044, 16044]);
    expect(find.text(strings.uiTryAgain), findsOneWidget);
    await tap(recover);
    expect(requests, [32044, 16044, 16044]);
    expect(find.text(strings.offlineSaved), findsOneWidget);
    await tap(find.text(strings.uiClose));
    expect(notice, findsNothing);
    await tap(play);
    expect(player.sequence.map((s) => audioTrackOf(s)?.id), ['32044', '16044']);
    expect(requests, [32044, 16044, 16044]);
    await runtime.pause();
    await tap(toggle);
    expect(find.text('Song 32044'), findsOneWidget);
    expect(find.text('Echoes'), findsNothing);
    final check = find.byKey(const ValueKey('offline-check-all'));
    final corrupt = File.fromUri(
      (await offline.localUri('aura://navidrome/B/64044'))!,
    );
    final data = await corrupt.readAsBytes();
    data.last = 42;
    await corrupt.writeAsBytes(data, flush: true);
    final previous = player.sequence.first;
    requests.clear();
    await tap(check);
    expect(
      find.descendant(of: dialog, matching: find.text('Song 64044')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dialog, matching: find.text('Song 32044')),
      findsNothing,
    );
    expect(requests, isEmpty);
    expect(player.sequence.first, same(previous));
    expect(player.playing, isFalse);
    await tap(recover);
    expect(requests, [64044]);
    await tap(find.text(strings.uiClose));
    final changed = find.byKey(const ValueKey('offline-check-changed'));
    final date = find.byKey(const ValueKey('offline-last-check'));
    final result = find.byKey(const ValueKey('offline-last-result'));
    expect(changed, findsOneWidget);
    expect(tester.widget<Text>(result).data, contains('1 / 3'));
    await tap(check);
    expect(find.textContaining(strings.offlineCheckOk), findsOneWidget);
    expect(find.textContaining(strings.groupTracks(3)), findsOneWidget);
    await tap(find.text(strings.uiClose));
    expect(player.sequence.first, same(previous));
    expect(player.playing, isFalse);
    expect(requests, [64044]);
    expect(changed, findsNothing);
    final stamp = tester.widget<Text>(date).data;
    expect(tester.widget<Text>(result).data, contains(strings.offlineCheckOk));
    final original = (await offline.lastCheck())!.encode();
    await tester.pumpWidget(const SizedBox());
    final reopened = _ReopenedStore(root, offline.open);
    addTearDown(reopened.dispose);
    await tester.pumpWidget(
      AuraAppearanceApp(
        store: saved,
        home: OfflineDownloadsScreen(
          store: reopened,
          removalState: runtime.offlineRemovalState,
          onPlay: (_, _) async => fail('Unexpected playback'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(date).data, stamp);
    expect(changed, findsNothing);
    await tester.tap(check);
    for (var i = 0; i < 50 && !reopened.started.isCompleted; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(reopened.started.isCompleted, isTrue);
    await tap(find.text(strings.uiCancel228));
    reopened.resume.complete();
    await tester.pumpAndSettle();
    expect((await reopened.lastCheck())!.encode(), original);
    expect(tester.widget<Text>(date).data, stamp);
    final fullDate = (await reopened.lastCheck())!.completed;
    final quick = find.byKey(const ValueKey('offline-check-quick'));
    Future<void> runQuick(List<String> expected) async {
      reopened.reads.clear();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      final preview = find.byKey(const ValueKey('offline-quick-preview'));
      final screen = tester.element(quick);
      final total = expected.fold<int>(
        0,
        (sum, uri) => sum + int.parse(Uri.parse(uri).pathSegments.last),
      );
      expect(
        tester.widget<Text>(preview).data,
        '${strings.groupTracks(expected.length)} · ${screen.fileSize(total)}',
      );
      expect(reopened.reads, isEmpty);
      await tap(quick);
      expect(reopened.reads, unorderedEquals(expected));
      expect(find.byType(AlertDialog), findsOneWidget);
      await tap(find.text(strings.uiClose));
      final report = (await reopened.lastCheck())!;
      expect(report.completed, fullDate);
      expect(report.quick!.checked, expected.length);
      expect(tester.widget<Text>(date).data, stamp);
      expect(
        find.byKey(const ValueKey('offline-quick-result')),
        findsOneWidget,
      );
    }

    await runQuick([]);
    const added = AudioTrack(
      id: '48044',
      uri: 'aura://navidrome/B/48044',
      title: 'Added',
      artist: 'Test',
      album: 'Echoes',
      durationMs: 3000,
    );
    const second = AudioTrack(
      id: '80044',
      uri: 'aura://navidrome/B/80044',
      title: 'Other',
      artist: 'Test',
      album: 'Echoes',
      durationMs: 5000,
    );
    await reopened.download(added);
    await reopened.download(second);
    await runQuick([added.uri, second.uri]);
    await runQuick([]);
    await reopened.redownload(added, canReplace: () => true);
    await runQuick([added.uri]);
    await reopened.remove(added.uri);
    await reopened.remove(second.uri);
    await runQuick([]);
    expect((await reopened.lastCheck())!.revisions, hasLength(3));
    expect(player.playing, isFalse);
    await tester.pumpWidget(const SizedBox());
  });
}
