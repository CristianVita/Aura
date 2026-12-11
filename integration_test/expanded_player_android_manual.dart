import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:aura/app_language.dart';
import 'package:aura/l10n/app_localizations_en.dart';
import 'package:aura/main.dart' as aura;
import 'package:aura/mini_player_swipe.dart';
import 'package:aura/navigation_ui.dart';
import 'package:aura/saved_music.dart';
import 'package:aura/saved_music_ui.dart';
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
  testWidgets('expanded player reflects saved display controls on Android', (
    tester,
  ) async {
    final directory = await getApplicationSupportDirectory();
    if (!Platform.isAndroid ||
        !directory.path.endsWith(
          '/com.example.symphonium_clone.integration/files',
        )) {
      throw StateError('This probe requires the isolated Android package');
    }
    final fixture = File('${directory.path}/aura-expanded-player-probe.wav');
    await _writeSilentWave(fixture);
    const title = 'Aura Expanded Player Probe';
    await File('${directory.path}/audio_library.json').writeAsString(
      jsonEncode({
        'version': 3,
        'tracks': [
          {
            'id': 'expanded-player-probe',
            'uri': fixture.uri.toString(),
            'title': title,
            'artist': 'Aura Probe',
            'album': 'Aura Probe',
            'folder': 'Aura Probe',
            'durationMs': 30000,
            'modifiedSeconds': 1,
          },
        ],
      }),
    );
    FlutterSecureStorage.setMockInitialValues({});
    final preferences = SavedMusicStore(DeviceSavedMusicStorage());
    await preferences.load();
    await preferences.setNativeLanguage(AppLanguage.en);
    preferences.dispose();
    await aura.main();
    await tester.pumpAndSettle();

    final strings = AppLocalizationsEn();
    Finder navigation(IconData icon) => find
        .descendant(
          of: find.byType(AuraNavigation),
          matching: find.byIcon(icon),
        )
        .hitTestable()
        .first;
    await tester.tap(navigation(Icons.library_music_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text(strings.landingTracks).hitTestable().first);
    await tester.pumpAndSettle();
    final track = find.text(title).hitTestable();
    expect(track, findsOneWidget);
    await tester.tap(track);
    final pause = find.byTooltip(strings.uiPause).hitTestable();
    for (var i = 0; i < 50 && pause.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(pause, findsOneWidget);
    await tester.tap(pause);
    await tester.pumpAndSettle();

    Future<void> checkPlayer(bool showsOptionalControls) async {
      await tester.tap(
        find.descendant(
          of: find.byType(MiniPlayerSwipe),
          matching: find.text(title),
        ),
      );
      await tester.pumpAndSettle();
      final sheet = find
          .ancestor(
            of: find.byKey(const ValueKey('now-playing-title')),
            matching: find.byType(SingleChildScrollView),
          )
          .first;
      final optional = showsOptionalControls ? findsOneWidget : findsNothing;
      for (final finder in [
        find.byTooltip(strings.uiAddToFavorites),
        find.byTooltip(strings.uiTrackInformation),
        find.text(strings.lyricsTitle),
        find.byType(TrackRating),
      ]) {
        expect(find.descendant(of: sheet, matching: finder), optional);
      }
      expect(
        find.descendant(of: sheet, matching: find.byType(Slider)),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: sheet,
          matching: find.byTooltip(strings.previewButton),
        ),
        findsOneWidget,
      );
      Navigator.of(tester.element(sheet)).pop();
      await tester.pumpAndSettle();
    }

    await checkPlayer(true);
    await tester.tap(navigation(Icons.tune_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text(strings.uiInterface).hitTestable().first);
    await tester.pumpAndSettle();
    final page = find.text(strings.uiNowPlayingScreen);
    await tester.scrollUntilVisible(
      page,
      140,
      scrollable: find.byType(Scrollable).last,
    );
    await Scrollable.ensureVisible(tester.element(page), alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(page);
    await tester.pumpAndSettle();
    for (final label in [
      strings.landingFavorites,
      strings.uiTrackInformation,
      strings.lyricsTitle,
      strings.uiSwipeToRate,
    ]) {
      final toggle = find.widgetWithText(SwitchListTile, label);
      await tester.scrollUntilVisible(
        toggle,
        120,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
    }
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await checkPlayer(false);
  });
}
