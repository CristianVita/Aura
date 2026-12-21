import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:aura/app_language.dart';
import 'package:aura/l10n/app_localizations_en.dart';
import 'package:aura/main.dart' as aura;
import 'package:aura/mini_player_swipe.dart';
import 'package:aura/navigation_ui.dart';
import 'package:aura/saved_music.dart';
import 'package:aura/library_preferences.dart';
import 'package:aura/track_sort_control.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';

Future<void> _writeSilentWave(File file) async {
  const sampleRate = 8000, dataLength = sampleRate * 2 * 30;
  final bytes = Uint8List(44 + dataLength);
  final header = ByteData.sublistView(bytes);
  bytes.setAll(0, ascii.encode('RIFF'));
  header.setUint32(4, bytes.length - 8, Endian.little);
  bytes.setAll(8, ascii.encode('WAVEfmt '));
  header.setUint32(16, 16, Endian.little);
  header.setUint16(20, 1, Endian.little);
  header.setUint16(22, 1, Endian.little);
  header.setUint32(24, sampleRate, Endian.little);
  header.setUint32(28, sampleRate * 2, Endian.little);
  header.setUint16(32, 2, Endian.little);
  header.setUint16(34, 16, Endian.little);
  bytes.setAll(36, ascii.encode('data'));
  header.setUint32(40, dataLength, Endian.little);
  await file.writeAsBytes(bytes);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('album numbering follows local edits and playback', (
    tester,
  ) async {
    final directory = await getApplicationSupportDirectory();
    if (!Platform.isAndroid ||
        !directory.path.endsWith(
          '/com.example.symphonium_clone.integration/files',
        )) {
      throw StateError('This probe requires the isolated Android package');
    }
    const album = 'Disc probe';
    final files = [
      for (final name in ['Ending', 'Bonus', 'Opening', 'Middle'])
        File('${directory.path}/$name.wav'),
    ];
    for (final file in files) {
      await _writeSilentWave(file);
    }
    String uri(int i) => files[i].uri.toString();
    await File('${directory.path}/audio_library.json').writeAsString(
      jsonEncode({
        'version': 3,
        'tracks': [
          for (final (i, name) in [
            'Ending',
            'Bonus',
            'Opening',
            'Middle',
          ].indexed)
            {
              'id': 'probe-$i',
              'uri': uri(i),
              'title': name,
              'artist': 'Probe',
              'album': album,
              'folder': 'Test',
              'durationMs': 30000,
              'modifiedSeconds': 1,
              'trackNumber': [9, 0, 3, 4][i],
            },
        ],
      }),
    );
    FlutterSecureStorage.setMockInitialValues({});
    final preferences = SavedMusicStore(DeviceSavedMusicStorage());
    await preferences.load();
    await preferences.setNativeLanguage(AppLanguage.en);
    await preferences.setTrackSort(TrackSort.albumOrder, inAlbum: true);
    preferences.dispose();
    await aura.main();
    await tester.pumpAndSettle();
    final strings = AppLocalizationsEn();
    Future<void> tap(Finder finder) async {
      await tester.tap(finder.hitTestable().first);
      await tester.pumpAndSettle();
    }

    await tap(
      find.descendant(
        of: find.byType(AuraNavigation),
        matching: find.byIcon(Icons.library_music_outlined),
      ),
    );
    await tap(find.text(strings.landingAlbums));
    await tap(find.text(album));
    final store = tester
        .widget<TrackSortControl>(find.byType(TrackSortControl))
        .store;
    Finder number(int i) =>
        find.byKey(ValueKey(('album-track-number', uri(i))));
    Finder header(String id) => find.byKey(ValueKey('album-$id'));
    String label(Finder f) => tester.widget<Text>(f).data!;
    Finder playDisc(int number) =>
        find.byTooltip(strings.playOnlyDisc('$number'));
    expect(playDisc(1), findsNothing);
    expect(label(number(0)), '9');
    expect(header('disc-1'), findsNothing);
    expect(header('unnumbered'), findsNothing);
    await store.updateTrackMetadata(uri(0), {
      TrackMetadataField.discNumber: '2',
      TrackMetadataField.trackNumber: '1',
    });
    await tester.pumpAndSettle();
    // Collapse the album controls so the lazy list builds the last section.
    await tester.drag(header('disc-1'), const Offset(0, -235));
    await tester.pumpAndSettle();
    expect(label(number(0)), '1');
    expect(label(number(2)), '3');
    expect(number(1), findsNothing);
    expect(label(header('disc-1')), 'Disc 1');
    expect(label(header('disc-2')), 'Disc 2');
    expect(label(header('unnumbered')), 'Tracks without a number');
    double y(Finder f) => tester.getCenter(f).dy;
    final positions = [
      header('disc-1'),
      number(2),
      header('disc-2'),
      number(0),
      header('unnumbered'),
      find.text('Bonus'),
    ].map(y).toList();
    expect(positions, orderedEquals([...positions]..sort()));
    await store.setTrackSort(TrackSort.title, inAlbum: true);
    await tester.pumpAndSettle();
    expect(playDisc(1), findsNothing);
    expect(playDisc(2), findsNothing);
    expect(number(0), findsNothing);
    expect(header('disc-1'), findsNothing);
    expect(header('disc-2'), findsNothing);
    expect(header('unnumbered'), findsNothing);
    await store.setTrackSort(TrackSort.albumOrder, inAlbum: true);
    await tester.pumpAndSettle();
    await tester.ensureVisible(number(0));
    await tester.pumpAndSettle();
    await tester.tap(number(0));
    final mini = find.byType(MiniPlayerSwipe);
    Future<void> playing(String name) async {
      final title = find.descendant(of: mini, matching: find.text(name));
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (title.evaluate().isNotEmpty &&
            find.byTooltip(strings.uiPause).evaluate().isNotEmpty) {
          return;
        }
      }
      fail('Expected playback of $name');
    }

    await playing('Ending');
    await tester.tap(find.byTooltip(strings.uiNextTrack).hitTestable().first);
    await playing('Bonus');
    Future<void> pause() async {
      await tester.tap(find.byTooltip(strings.uiPause).hitTestable().first);
      await tester.pumpAndSettle();
    }

    await pause();
    Future<void> startDisc(int disc, String first) async {
      final button = playDisc(disc);
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await playing(first);
    }

    void checkLastTrack() {
      final next = find.descendant(
        of: mini,
        matching: find.byWidgetPredicate(
          (w) => w is IconButton && w.tooltip == strings.uiNextTrack,
        ),
      );
      expect(tester.widget<IconButton>(next).onPressed, isNull);
    }

    await startDisc(1, 'Opening');
    await tester.tap(find.byTooltip(strings.uiNextTrack).hitTestable().first);
    await playing('Middle');
    await pause();
    checkLastTrack();
    await startDisc(2, 'Ending');
    await pause();
    checkLastTrack();
  });
}
