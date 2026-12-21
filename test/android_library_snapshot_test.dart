import 'dart:convert';
import 'dart:io';

import 'package:aura/audio_library.dart';
import 'package:aura/navidrome.dart';
import 'package:aura/offline_store.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.example.symphonium_clone/audio_library');
  const row = {
    'id': '1',
    'title': 'Synthetic title',
    'artist': 'Synthetic artist',
    'album': '',
    'durationMs': 1000,
    'uri': 'content://media/external/audio/media/1',
    'folder': 'Music',
    'modifiedSeconds': 1,
  };
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  for (final damaged in [false, true]) {
    test(
      damaged ? 'invalid snapshot falls back' : 'valid snapshot reads catalog',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final directory = await Directory.systemTemp.createTemp(
          'aura-snapshot-',
        );
        addTearDown(() => directory.delete(recursive: true));
        final offline = OfflineStore(
          directory: () async => directory,
          open: (_) => throw StateError('Unexpected transfer'),
        );
        addTearDown(offline.dispose);
        final library = AudioLibrary(
          offlineStore: offline,
          navidromeRepository: NavidromeRepository(
            readCache: () async => null,
            writeCache: (_) => throw StateError('Unexpected write'),
          ),
        );
        const defaults = {
          ...row,
          'genre': '',
          'year': 0,
          'albumArtist': '',
          'trackNumber': 0,
          'discNumber': 0,
        };
        final enriched = {
          ...defaults,
          'id': '2',
          'uri': 'content://media/external/audio/media/2',
          'albumArtist': 'Album artist',
          'trackNumber': 7,
          'discNumber': 2,
        };
        final calls = <String>[];
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          return switch (call.method) {
            'loadLibrarySnapshot' => Uint8List.fromList(
              utf8.encode(
                jsonEncode({
                  'version': 3,
                  'tracks': [
                    if (damaged)
                      {'id': 'invalid'}
                    else ...[
                      {...row, 'unrecognized': 1},
                      enriched,
                    ],
                  ],
                }),
              ),
            ),
            'loadLibrary' => [defaults, enriched],
            _ => throw StateError('Unexpected native call'),
          };
        });
        expect(await library.loadCatalog(), [defaults, enriched]);
        expect(calls, ['loadLibrarySnapshot', if (damaged) 'loadLibrary']);
      },
    );
  }
}
