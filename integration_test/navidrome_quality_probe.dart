import 'dart:io';

import 'package:aura/audio_features.dart';
import 'package:aura/audio_track.dart';
import 'package:aura/download_network_policy.dart';
import 'package:aura/favorite_downloads.dart';
import 'package:aura/navidrome.dart';
import 'package:aura/offline_store.dart';
import 'package:aura/saved_music.dart';
import 'package:aura/stream_quality_policy.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/io_client.dart';
import 'package:integration_test/integration_test.dart';
import 'package:just_audio/just_audio.dart';

import '../test/support/memory_saved_music_storage.dart';

class _ProbeSecrets implements NavidromeSecrets {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String value) async => this.value = value;
}

void main() {
  // The local probe runner creates the loopback server and temporary TLS files.
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'Navidrome quality and automatic favorites produce playable audio',
    (tester) async {
      final directory = Directory(
        const String.fromEnvironment('AURA_PROBE_DIR'),
      );
      final config = await File('${directory.path}/client.txt').readAsLines();
      final context = SecurityContext(withTrustedRoots: false)
        ..setTrustedCertificates('${directory.path}/certificate.pem');
      final http = IOClient(HttpClient(context: context));
      final client = NavidromeClient(
        NavidromeServer(
          url: config[0],
          username: 'auraprobe',
          password: config[1],
          name: 'Local probe',
        ),
        client: http,
      );
      final player = AudioPlayer();
      try {
        final result = await client.request('search3', {
          'query': 'Aura Quality Fixture',
        });
        final song = (result['searchResult3']['song'] as List).single as Map;
        final id = song['id'] as String;
        await player.setVolume(0);
        final sizes = <int>[];
        final files = <File>[];
        for (final (network, requested) in [
          (ConnectivityResult.wifi, 192),
          (ConnectivityResult.mobile, 96),
          (ConnectivityResult.wifi, null),
        ]) {
          final policy = StreamQualityPolicy(connection: () async => [network]);
          final settings = requested == null
              ? const AudioFeatures()
              : const AudioFeatures(wifiBitrate: 192, mobileBitrate: 96);
          final quality = await policy.select(settings);
          expect(quality.maxBitRateKbps, requested);
          final response = await http.get(client.stream(id, quality: quality));
          expect(response.statusCode, 200);
          final mime = response.headers['content-type'] ?? '';
          final extension = switch (mime.split(';').first) {
            'audio/ogg' || 'application/ogg' || 'audio/opus' => 'opus',
            'audio/mpeg' => 'mp3',
            'audio/flac' || 'audio/x-flac' => 'flac',
            _ => throw StateError('Unexpected content type: $mime'),
          };
          final file = await File(
            '${directory.path}/${requested ?? 'original'}.$extension',
          ).writeAsBytes(response.bodyBytes);
          sizes.add(response.bodyBytes.length);
          files.add(file);
          debugPrint(
            'Navidrome ${requested ?? 'original'}: $mime, ${sizes.last} bytes',
          );
        }
        expect(sizes[1], lessThan(sizes[0]));
        expect(sizes[0], lessThan(sizes[2]));
        for (final file in files) {
          await player.pause();
          final duration = await player.setAudioSource(
            AudioSource.uri(file.uri),
          );
          expect(duration?.inSeconds, inInclusiveRange(5, 7));
          await player.play().timeout(const Duration(seconds: 12));
          expect(player.processingState, ProcessingState.completed);
          debugPrint('Played ${file.uri.pathSegments.last}');
        }

        String? cache;
        final repository = NavidromeRepository(
          readCache: () async => cache,
          writeCache: (value) async => cache = value,
          secrets: _ProbeSecrets(),
          clientFactory: (server) => NavidromeClient(
            server,
            client: IOClient(HttpClient(context: context)),
          ),
        );
        await repository.connect(client.server);
        final tracks = (await repository.cachedTracks())
            .map(AudioTrack.fromMap)
            .toList();
        final track = tracks.single;
        final metadata = await directory.createTemp('favorites-');
        final policy = DownloadNetworkPolicy(directory: () async => metadata);
        final offline = OfflineStore(
          directory: () async => metadata,
          open: (uri) => repository.openDownload(
            uri,
            quality: policy.downloadBitrate == 0
                ? const NavidromeStreamQuality.original()
                : NavidromeStreamQuality.limited(policy.downloadBitrate),
          ),
          networkGuard: policy,
        );
        final saved = SavedMusicStore(MemorySavedMusicStorage());
        await saved.load();
        await policy.setMode(DownloadNetworkMode.anyNetwork);
        final automatic = FavoriteDownloads(
          saved: saved,
          offline: offline,
          policy: policy,
          loadTracks: () async => tracks,
        );
        try {
          await policy.setAutoFavorites(true);
          await saved.toggleFavorite(track.uri);
          Uri? local;
          for (var attempt = 0; attempt < 100 && local == null; attempt++) {
            if (!offline.busy(track.uri)) {
              local = await offline.localUri(track.uri);
            }
            if (local == null) {
              await Future<void>.delayed(const Duration(milliseconds: 100));
            }
          }
          expect(local, isNotNull);
          await saved.toggleFavorite(track.uri);
          expect(await offline.localUri(track.uri), local);
          await player.pause();
          await player.setAudioSource(AudioSource.uri(local!));
          await player.play().timeout(const Duration(seconds: 12));
          expect(player.processingState, ProcessingState.completed);
          debugPrint('Played the retained automatic favorite copy from disk');
          await player.stop();
          await policy.setDownloadBitrate(96);
          await offline.download(track);
          expect(await offline.localUri(track.uri), local);
          final originalBytes = await File.fromUri(local).length();
          await offline.redownload(track, canReplace: () => true);
          final replacement = await offline.localUri(track.uri);
          expect(replacement, isNotNull);
          expect(
            await File.fromUri(replacement!).length(),
            lessThan(originalBytes),
          );
          await player.setAudioSource(AudioSource.uri(replacement));
          await player.play().timeout(const Duration(seconds: 12));
          expect(player.processingState, ProcessingState.completed);
          debugPrint('Played the replacement requested at 96 kbps');
        } finally {
          automatic.dispose();
          saved.dispose();
          offline.dispose();
          policy.dispose();
        }
      } finally {
        await player.dispose();
        client.close();
      }
    },
  );
}
