import 'dart:convert';
import 'dart:io';

import 'package:aura/audio_track.dart';
import 'package:aura/offline_check_report.dart';
import 'package:aura/offline_store.dart';
import 'package:aura/replay_gain.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' show join;

String pJoin(String a, String b) => join(a, b);

final track = AudioTrack(
  id: 'song',
  title: 'Synthetic',
  artist: 'Artist',
  album: 'Album',
  albumId: 'album-1',
  albumArtist: 'Album artist',
  trackNumber: 7,
  discNumber: 2,
  year: 1998,
  durationMs: 1000,
  uri: 'aura://navidrome/server/song',
  replayGain: ReplayGain.parse({'trackGain': -5.2, 'trackPeak': .9}),
);

void main() {
  late Directory dir;
  setUp(
    () async =>
        dir = await Directory.systemTemp.createTemp('aura-offline-test-'),
  );
  tearDown(() async => dir.delete(recursive: true));
  test('last check survives reopening and detects additions, replacement and file edits', () async {
    OfflineStore makeStore() => OfflineStore(
      directory: () async => dir,
      open: (_) async => (
        response: http.StreamedResponse(
          Stream.value([1, 2, 3]),
          200,
          headers: {'content-type': 'audio/opus'},
          contentLength: 3,
        ),
        close: () {},
      ),
    );
    final store = makeStore();
    addTearDown(store.dispose);
    expect(await store.lastCheck(), isNull);
    final empty = offlineIndexSignature(await store.checkIndex());
    await store.download(track);
    final signature = offlineIndexSignature(await store.checkIndex());
    expect(signature, isNot(empty));
    final report = OfflineCheckReport(
      completed: DateTime.utc(2026, 1, 1, 10, 30),
      total: 1,
      unavailable: 0,
      signature: signature,
    );
    await store.saveCheck(report);
    final reopened = makeStore();
    addTearDown(reopened.dispose);
    expect((await reopened.lastCheck())!.encode(), report.encode());
    expect(offlineIndexSignature(await reopened.checkIndex()), signature);
    await reopened.redownload(track, canReplace: () => true);
    final replaced = offlineIndexSignature(await reopened.checkIndex());
    expect(replaced, isNot(signature));
    final file = File.fromUri((await reopened.localUri(track.uri))!);
    await file.setLastModified(DateTime.utc(2020));
    expect(offlineIndexSignature(await reopened.checkIndex()), isNot(replaced));
    await file.delete();
    expect(offlineIndexSignature(await reopened.checkIndex()), isNot(replaced));
    await reopened.remove(track.uri);
    expect(offlineIndexSignature(await reopened.checkIndex()), empty);
    expect((await reopened.lastCheck())!.encode(), report.encode());
    expect(report.encode(), isNot(contains(track.uri)));
    await File(join(dir.path, 'last-check.v1')).writeAsString('invalid');
    expect(await reopened.lastCheck(), isNull);
  });

  test('redownload safely replaces a copy only after validation', () async {
    var status = 200;
    var payload = [1, 2, 3];
    var playable = true;
    final offline = OfflineStore(
      directory: () async => dir,
      open: (_) async => (
        response: http.StreamedResponse(
          Stream.value(payload),
          status,
          headers: {'content-type': 'audio/opus'},
          contentLength: payload.length,
        ),
        close: () {},
      ),
    );
    addTearDown(offline.dispose);
    await offline.download(track);
    final original = await offline.localUri(track.uri);
    expect(original, isNotNull);
    status = 503;
    await expectLater(
      offline.redownload(track, canReplace: () => playable),
      throwsFormatException,
    );
    expect(await offline.localUri(track.uri), original);

    status = 200;
    payload = [4, 5];
    await offline.download(track);
    expect(await offline.localUri(track.uri), original);
    var checks = 0;
    await expectLater(
      offline.redownload(track, canReplace: () => checks++ == 0),
      throwsStateError,
    );
    expect(await offline.localUri(track.uri), original);
    await offline.redownload(track, canReplace: () => playable);
    final replacement = await offline.localUri(track.uri);
    expect(replacement, isNot(original));
    expect(await File.fromUri(replacement!).readAsBytes(), [4, 5]);
    expect(await File.fromUri(original!).exists(), isFalse);
  });
  test(
    'download survives restart and keeps logical metadata without credentials',
    () async {
      var calls = 0, closed = 0;
      final store = OfflineStore(
        directory: () async => dir,
        open: (uri) async {
          calls++;
          return (
            response: http.StreamedResponse(
              Stream.value([1, 2, 3, 4]),
              200,
              headers: {'content-type': 'audio/mpeg'},
              contentLength: 4,
            ),
            close: () => closed++,
          );
        },
      );
      final adjusted = track.withDisplayMetadata(
        artist: 'Aura artist',
        album: 'Aura album',
      );
      await Future.wait([store.download(adjusted), store.download(adjusted)]);
      expect(calls, 1);
      expect(closed, 1);
      final restarted = OfflineStore(
        directory: () async => dir,
        open: (_) => throw StateError('offline'),
      );
      final path = await restarted.localUri(track.uri);
      expect(path, isNotNull);
      expect(await File.fromUri(path!).readAsBytes(), [1, 2, 3, 4]);
      final cached = (await restarted.cachedTracks()).single;
      expect(cached['uri'], track.uri);
      expect(cached['artist'], 'Artist');
      expect(cached['album'], 'Album');
      expect(cached['albumId'], 'album-1');
      expect(cached['albumArtist'], 'Album artist');
      expect(cached['trackNumber'], 7);
      expect(cached['discNumber'], 2);
      expect(cached['year'], 1998);
      expect(cached['length'], 4);
      expect(AudioTrack.fromMap(cached).replayGain?.trackGain, -5.2);
      final manifests = dir.listSync().whereType<File>().where(
        (f) => f.path.endsWith('.json'),
      );
      final text = await manifests.single.readAsString();
      expect(text, isNot(contains('password')));
      expect(text, isNot(contains('https://')));
      final legacy = (jsonDecode(text) as Map<String, dynamic>)
        ..remove('albumId')
        ..remove('albumArtist')
        ..remove('trackNumber')
        ..remove('discNumber');
      await manifests.single.writeAsString(jsonEncode(legacy));
      final legacyTrack = AudioTrack.fromMap(
        (await restarted.cachedTracks()).single,
      );
      expect(legacyTrack.albumId, isEmpty);
      expect(legacyTrack.albumArtist, isEmpty);
      expect(legacyTrack.trackNumber, 0);
      expect(legacyTrack.discNumber, 0);
      expect(await restarted.localUri(track.uri), path);
      await restarted.remove(track.uri);
      expect(await restarted.localUri(track.uri), isNull);
      expect(await restarted.cachedTracks(), isEmpty);
      store.dispose();
      restarted.dispose();
    },
  );
  test('corrupt audio is never returned for playback', () async {
    final store = OfflineStore(
      directory: () async => dir,
      open: (_) async => (
        response: http.StreamedResponse(
          Stream.value([1, 2, 3]),
          200,
          headers: {'content-type': 'audio/wav'},
          contentLength: 3,
        ),
        close: () {},
      ),
    );
    await store.download(track);
    final uri = await store.localUri(track.uri);
    await File.fromUri(uri!).writeAsBytes([3, 2, 1]);
    expect(await store.localUri(track.uri), isNull);
    store.dispose();
  });
  test('failed, truncated, oversized or non-audio downloads leave no completed item', () async {
    for (final mode in ['status', 'short', 'large', 'json', 'stream']) {
      var closed = false;
      final store = OfflineStore(
        directory: () async => dir,
        maxBytes: 4,
        open: (_) async => (
          response: http.StreamedResponse(
            mode == 'stream'
                ? Stream<List<int>>.error(StateError('secret'))
                : Stream.value([1, 2, 3]),
            mode == 'status' ? 403 : 200,
            headers: {
              'content-type': mode == 'json'
                  ? 'application/json'
                  : 'audio/mpeg',
            },
            contentLength: mode == 'short'
                ? 4
                : mode == 'large'
                ? 9
                : null,
          ),
          close: () => closed = true,
        ),
      );
      await expectLater(store.download(track), throwsA(anything), reason: mode);
      expect(closed, isTrue);
      expect(await store.localUri(track.uri), isNull);
      expect(dir.listSync(), isEmpty, reason: mode);
      store.dispose();
    }
  });
  test('untrusted manifests cannot escape the offline directory', () async {
    final store = OfflineStore(
      directory: () async => dir,
      open: (_) => throw StateError('offline'),
    );
    await File('${dir.path}${Platform.pathSeparator}outside.txt')
        .writeAsString('personal');
    final digest = sha256.convert(utf8.encode(track.uri)).toString();
    await File('${dir.path}${Platform.pathSeparator}$digest.json')
        .writeAsString(
          jsonEncode({
            'version': 1,
            'uri': track.uri,
            'file': '../outside.txt',
            'length': 8,
            'sha256': 'a' * 64,
          }),
        );
    expect(await store.cachedTracks(), isEmpty);
    expect(await store.hasRecord(track.uri), isTrue);
    await store.remove(track.uri);
    expect(await store.hasRecord(track.uri), isFalse);
    expect(
      await File('${dir.path}${Platform.pathSeparator}outside.txt')
          .readAsString(),
      'personal',
    );
    store.dispose();
  });
  test('media usage counts registered files with matching size only', () async {
    final store = OfflineStore(
      directory: () async => dir,
      open: (_) async => (
        response: http.StreamedResponse(
          Stream.value([1, 2, 3, 4]),
          200,
          headers: {'content-type': 'audio/mpeg'},
          contentLength: 4,
        ),
        close: () {},
      ),
    );
    await store.download(track);
    await File('${dir.path}${Platform.pathSeparator}unrelated.part')
        .writeAsBytes(List.filled(100, 0));
    final usage = await store.mediaUsage();
    expect(usage.tracks, 1);
    expect(usage.bytes, 4);
    final uri = await store.localUri(track.uri);
    await File.fromUri(uri!).writeAsBytes([1]);
    final damaged = await store.mediaUsage();
    expect(damaged.tracks, 0);
    expect(damaged.bytes, 0);
    expect(
      await File('${dir.path}${Platform.pathSeparator}unrelated.part').length(),
      100,
    );
    store.dispose();
  });
  test(
    'retry removes only abandoned temporary files for the selected track',
    () async {
      final key = sha256.convert(utf8.encode(track.uri)).toString();
      final oldPart = File(pJoin(dir.path, '${key}_0123456789abcdef.mp3.part'));
      final oldManifest = File(
        pJoin(dir.path, '${key}_0123456789abcdef.json.part'),
      );
      final unrelated = File(pJoin(dir.path, 'unrelated.mp3.part'));
      await oldPart.writeAsBytes([1]);
      await oldManifest.writeAsBytes([1]);
      await unrelated.writeAsBytes([7]);
      final store = OfflineStore(
        directory: () async => dir,
        cleanupInterrupted: true,
        open: (_) async => (
          response: http.StreamedResponse(
            Stream.value([1, 2, 3]),
            200,
            headers: {'content-type': 'audio/mpeg'},
            contentLength: 3,
          ),
          close: () {},
        ),
      );
      await store.download(track);
      expect(await oldPart.exists(), false);
      expect(await oldManifest.exists(), false);
      expect(await unrelated.readAsBytes(), [7]);
      expect(await store.localUri(track.uri), isNotNull);
      store.dispose();
    },
  );
}
