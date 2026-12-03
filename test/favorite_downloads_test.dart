import 'dart:async';
import 'dart:io';

import 'package:aura/audio_track.dart';
import 'package:aura/download_network_policy.dart';
import 'package:aura/favorite_downloads.dart';
import 'package:aura/offline_store.dart';
import 'package:aura/saved_music.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'support/memory_saved_music_storage.dart';

class _Network extends DownloadNetworkPolicy {
  _Network(Directory root) : super(directory: () async => root);

  bool permitted = false;
  final events = StreamController<bool>.broadcast();

  @override
  Future<bool> allowed() async => permitted;

  @override
  Stream<bool> get changes => events.stream;

  @override
  void dispose() {
    unawaited(events.close());
    super.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'opt-in downloads eligible favorites and retains removed favorites',
    () async {
      final root = await Directory.systemTemp.createTemp('aura-favorites-');
      final saved = SavedMusicStore(MemorySavedMusicStorage());
      final network = _Network(root);
      final available = [
        for (final id in ['one', 'two', 'removed'])
          AudioTrack.fromMap({'id': id, 'uri': 'aura://navidrome/test/$id'}),
      ];
      final [first, second, removed] = available;
      final requests = <String>[];
      final offline = OfflineStore(
        directory: () async => root,
        networkGuard: network,
        open: (uri) async {
          requests.add(uri.toString());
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
      await saved.load();
      await network.load();
      await saved.toggleFavorite(first.uri);
      await saved.toggleFavorite(removed.uri);
      await saved.toggleFavorite('file:///local.mp3');
      var scans = 0;
      final controller = FavoriteDownloads(
        saved: saved,
        offline: offline,
        policy: network,
        loadTracks: () async {
          scans++;
          return available;
        },
      );
      addTearDown(() async {
        controller.dispose();
        saved.dispose();
        offline.dispose();
        network.dispose();
        await root.delete(recursive: true);
      });

      Future<void> waitForCopy(AudioTrack track) async {
        for (var attempt = 0; attempt < 100; attempt++) {
          if (await offline.hasRecord(track.uri) && !offline.busy(track.uri)) {
            expect(await offline.localUri(track.uri), isNotNull);
            return;
          }
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        fail('Missing favorite copy');
      }

      expect(network.autoFavorites, isFalse);
      expect(scans, 0);
      await network.setAutoFavorites(true);
      await saved.toggleFavorite(removed.uri);
      expect(scans, 0);
      network.permitted = true;
      network.events.add(true);
      await waitForCopy(first);
      await saved.toggleFavorite(second.uri);
      await waitForCopy(second);
      await saved.toggleFavorite(first.uri);
      expect(await offline.localUri(first.uri), isNotNull);
      expect(requests, [first.uri, second.uri]);
      final reloaded = _Network(root);
      await reloaded.load();
      expect(reloaded.autoFavorites, isTrue);
      reloaded.dispose();
    },
  );
}
