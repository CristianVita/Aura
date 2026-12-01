import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:aura/cached_playback_source.dart';
import 'package:aura/playback_cache.dart';
import 'package:aura/playback_prefetch.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _TrackingSource extends CachedPlaybackSource {
  _TrackingSource(this.onPrefetch)
    : super(
        trackUri: 'aura://navidrome/test/tracked',
        resolve: () async => throw StateError('Unexpected URL resolution'),
        cache: playbackCache,
      );

  final Future<void> Function(Completer<void>) onPrefetch;

  @override
  Future<void> prefetch(Completer<void> cancelled) => onPrefetch(cancelled);
}

void main() {
  test(
    'preload requires Wi-Fi and cancels when that connection changes',
    () async {
      final network = StreamController<List<ConnectivityResult>>.broadcast();
      addTearDown(network.close);
      final started = Completer<void>();
      final stopped = Completer<void>();
      final checked = Completer<void>();
      var wifi = false;
      var mobileTransfers = 0;
      final preload = PlaybackPrefetch(
        connection: () async {
          if (!checked.isCompleted) checked.complete();
          return [wifi ? ConnectivityResult.wifi : ConnectivityResult.mobile];
        },
        changes: network.stream,
      );
      preload.select(_TrackingSource((_) async => mobileTransfers++));
      await checked.future;
      await Future<void>.delayed(Duration.zero);
      wifi = true;
      preload.select(
        _TrackingSource((cancelled) async {
          started.complete();
          await cancelled.future;
          stopped.complete();
        }),
      );
      await started.future;
      expect(mobileTransfers, 0);
      network.add([ConnectivityResult.wifi, ConnectivityResult.vpn]);
      await stopped.future;
      preload.select(null);
    },
  );

  test(
    'preload fills free cache space and normal playback reuses it',
    () async {
      final dir = await Directory.systemTemp.createTemp('aura-preload-cache-');
      final cache = PlaybackCache(directory: () async => dir, maxBytes: 4);
      addTearDown(() async {
        await cache.close();
        cache.dispose();
        await dir.delete(recursive: true);
      });
      await cache.setEnabled(true);
      var requests = 0;
      CachedPlaybackSource source(String id) => CachedPlaybackSource(
        trackUri: 'aura://navidrome/test/$id',
        cache: cache,
        resolve: () async => Uri.parse('https://example.test/$id'),
        clientFactory: () => MockClient.streaming((request, _) async {
          requests++;
          expect(request, isA<http.AbortableRequest>());
          expect(request.headers.containsKey('range'), false);
          return http.StreamedResponse(
            Stream.value([1, 2, 3, 4]),
            200,
            contentLength: 4,
            headers: {'content-type': 'audio/mpeg'},
          );
        }),
      );
      final next = source('next');
      await next.prefetch(Completer<void>());
      expect(requests, 0);
      await cache.setPrefetchNext(true);
      await next.prefetch(Completer<void>());
      await source('other').prefetch(Completer<void>());
      final read = await next.request(1, 3);
      expect((await read.stream.toList()).expand((chunk) => chunk), [2, 3]);
      expect(requests, 2);
      expect(await cache.acquire('aura://navidrome/test/other'), isNull);
    },
  );

  test(
    'a completed preload survives a skip and can be evicted to make room',
    () async {
      final dir = await Directory.systemTemp.createTemp(
        'aura-skipped-preload-',
      );
      final cache = PlaybackCache(directory: () async => dir, maxBytes: 4);
      addTearDown(() async {
        await cache.close();
        cache.dispose();
        await dir.delete(recursive: true);
      });
      await cache.setEnabled(true);
      await cache.setPrefetchNext(true);
      final skipped = CachedPlaybackSource(
        trackUri: 'aura://navidrome/test/skipped',
        cache: cache,
        resolve: () async => Uri.parse('https://example.test/next'),
        clientFactory: () => MockClient(
          (_) async => http.Response.bytes(
            [1, 2, 3, 4],
            200,
            headers: {'content-type': 'audio/mpeg'},
          ),
        ),
      );
      final cancelled = Completer<void>();
      await skipped.prefetch(cancelled);
      cancelled.complete();
      expect(
        dir.listSync().where((entry) => entry.path.endsWith('.audio')),
        hasLength(1),
      );
      final current = await cache.begin('aura://navidrome/test/current', 4);
      expect(current, isNotNull);
      expect(await cache.acquire(skipped.trackUri), isNull);
      await current!.abort();
    },
  );
  test(
    'cancelled preload deletes its partial file and frees its reservation',
    () async {
      final dir = await Directory.systemTemp.createTemp('aura-preload-cache-');
      final cache = PlaybackCache(directory: () async => dir, maxBytes: 4);
      addTearDown(() async {
        await cache.close();
        cache.dispose();
        await dir.delete(recursive: true);
      });
      await cache.setEnabled(true);
      await cache.setPrefetchNext(true);
      final cancelled = Completer<void>();
      Stream<List<int>> response() async* {
        yield [1, 2];
        cancelled.complete();
        yield [3, 4];
      }

      final source = CachedPlaybackSource(
        trackUri: 'aura://navidrome/test/cancel',
        cache: cache,
        resolve: () async => Uri.parse('https://example.test/next'),
        clientFactory: () => MockClient.streaming(
          (_, _) async => http.StreamedResponse(
            response(),
            200,
            contentLength: 4,
            headers: {'content-type': 'audio/mpeg'},
          ),
        ),
      );
      await source.prefetch(cancelled);
      expect(await cache.acquire(source.trackUri), isNull);
      expect(
        dir.listSync().where((file) => file.path.endsWith('.part')),
        isEmpty,
      );
      final next = await cache.begin('other', 4, allowEviction: false);
      expect(next, isNotNull);
      await next!.abort();
    },
  );

  test(
    'complete playback is cached and later ranges come from the cache',
    () async {
      final dir = await Directory.systemTemp.createTemp('aura-playback-test-');
      try {
        final cache = PlaybackCache(directory: () async => dir, maxBytes: 10);
        await cache.setEnabled(true);
        var requests = 0;
        final source = CachedPlaybackSource(
          trackUri: 'aura://navidrome/test/one',
          cache: cache,
          resolve: () async => Uri.parse('https://example.test/song'),
          clientFactory: () => MockClient((request) async {
            requests++;
            expect(request.headers['range'], 'bytes=0-');
            return http.Response.bytes(
              [1, 2, 3, 4],
              206,
              headers: {
                'content-range': 'bytes 0-3/4',
                'content-type': 'audio/mpeg',
              },
            );
          }),
        );
        final initial = await source.request(0);
        expect((await initial.stream.toList()).expand((x) => x), [1, 2, 3, 4]);
        final cached = await source.request(1, 3);
        expect((await cached.stream.toList()).expand((x) => x), [2, 3]);
        expect(requests, 1);
        await cache.close();
        cache.dispose();
      } finally {
        await dir.delete(recursive: true);
      }
    },
  );
  test('partial response is not stored as a complete track', () async {
    final dir = await Directory.systemTemp.createTemp('aura-playback-test-');
    try {
      final cache = PlaybackCache(directory: () async => dir, maxBytes: 10);
      await cache.setEnabled(true);
      final source = CachedPlaybackSource(
        trackUri: 'aura://navidrome/test/one',
        cache: cache,
        resolve: () async => Uri.parse('https://example.test/song'),
        clientFactory: () => MockClient(
          (_) async => http.Response.bytes(
            Uint8List.fromList([1, 2]),
            206,
            headers: {
              'content-range': 'bytes 0-1/4',
              'content-type': 'audio/mpeg',
            },
          ),
        ),
      );
      final response = await source.request(0, 2);
      await response.stream.drain<void>();
      expect(await cache.acquire('aura://navidrome/test/one'), isNull);
      await cache.close();
      cache.dispose();
    } finally {
      await dir.delete(recursive: true);
    }
  });
  test('cancelled playback removes the partial cache entry', () async {
    final dir = await Directory.systemTemp.createTemp('aura-playback-test-');
    try {
      final cache = PlaybackCache(directory: () async => dir, maxBytes: 10);
      await cache.setEnabled(true);
      final source = CachedPlaybackSource(
        trackUri: 'aura://navidrome/test/cancel',
        cache: cache,
        resolve: () async => Uri.parse('https://example.test/song'),
        clientFactory: () => MockClient(
          (_) async => http.Response.bytes(
            [1, 2, 3, 4],
            200,
            headers: {'content-type': 'audio/mpeg'},
          ),
        ),
      );
      final response = await source.request();
      await response.stream.take(1).toList();
      expect(await cache.acquire('aura://navidrome/test/cancel'), isNull);
      expect(
        dir.listSync().whereType<File>().where((f) => f.path.endsWith('.part')),
        isEmpty,
      );
      await cache.close();
      cache.dispose();
    } finally {
      await dir.delete(recursive: true);
    }
  });
}
