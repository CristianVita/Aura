import 'dart:async';

import 'package:aura/audio_features.dart';
import 'package:aura/main.dart';
import 'package:aura/player_controls.dart';
import 'package:aura/playback_settings_controller.dart';
import 'package:aura/saved_music.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';

import 'support/memory_saved_music_storage.dart';

class _Player extends Fake implements AudioPlayer {
  @override
  Stream<PositionDiscontinuity> get positionDiscontinuityStream =>
      const Stream.empty();
  @override
  Stream<ProcessingState> get processingStateStream => const Stream.empty();
  @override
  Future<void> setSpeed(double speed) async {}
  @override
  Future<void> setVolume(double volume) async {}
}

void main() {
  test('legacy and unknown control styles default to circles', () {
    for (final value in [
      <String, dynamic>{},
      {'playerControlStyle': 'future'},
    ]) {
      expect(
        AudioFeatures.fromJson(value).playerControlStyle,
        PlayerControlStyle.circles,
      );
    }
  });
  testWidgets(
    'settings retain nested navigation and collapse sections on a narrow screen',
    (tester) async {
      tester.view.physicalSize = const Size(320, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final storage = MemorySavedMusicStorage();
      final saved = SavedMusicStore(storage);
      await saved.load();
      await saved.setRating('track-a', 4.5);
      await saved.setRating('track-b', 5);
      final controls = PlaybackSettingsController(
        player: _Player(),
        store: saved,
        onError: () {},
      );
      var sources = 0;
      await tester.pumpWidget(
        SavedMusicScope(
          store: saved,
          child: MaterialApp(
            home: Scaffold(
              body: SettingsScreen(
                sourceSummary: 'Local',
                controls: controls,
                onFilters: () {},
                filtersReady: true,
                onHistory: () {},
                onManageSources: () => sources++,
                onScan: () {},
                isScanning: false,
              ),
            ),
          ),
        ),
      );
      final pendingAndroidAuto = find
          .widgetWithText(ListTile, 'Android Auto')
          .evaluate()
          .where((element) => (element.widget as ListTile).onTap == null);
      expect(pendingAndroidAuto, isEmpty);
      await tester.tap(find.text('Interfață'));
      await tester.pumpAndSettle();
      expect(find.text('Setări de interfață'), findsOneWidget);
      await tester.tap(find.text('General'));
      await tester.pumpAndSettle();
      expect(find.text('Liste media'), findsNothing);
      await tester.tap(find.text('General'));
      await tester.pumpAndSettle();
      expect(find.text('Liste media'), findsOneWidget);
      await tester.ensureVisible(find.text('Ecran de redare'));
      await tester.tap(find.text('Ecran de redare'));
      await tester.pumpAndSettle();
      expect(find.text('Cercuri'), findsOneWidget);
      await tester.tap(find.text('Stilul comenzilor'));
      await tester.pumpAndSettle();
      expect(find.byType(PlayerControls), findsNWidgets(3));
      for (final style in [
        PlayerControlStyle.bar,
        PlayerControlStyle.circles,
        PlayerControlStyle.singleRow,
      ]) {
        final preview = find.byWidgetPredicate(
          (w) => w is PlayerStylePreview && w.style == style,
        );
        await tester.ensureVisible(preview);
        await tester.pumpAndSettle();
        await tester.tap(preview);
        await tester.pumpAndSettle();
        expect(tester.widget<PlayerStylePreview>(preview).selected, isTrue);
        expect(saved.data.audioFeatures.playerControlStyle, style);
        expect(saved.data.audioFeatures.showPlayerRating, isTrue);
        final reloaded = SavedMusicData.decode(storage.value!);
        expect(reloaded.audioFeatures.playerControlStyle, style);
        expect(reloaded.ratings, {'track-a': 4.5, 'track-b': 5});
      }
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Un singur rând'), findsOneWidget);
      expect(find.text('Ratingul pieselor'), findsOneWidget);
      expect(find.text('Mari'), findsOneWidget);
      final volumeToggle = find.widgetWithText(
        SwitchListTile,
        'Afișează volumul în player',
      );
      await tester.ensureVisible(volumeToggle);
      expect(tester.widget<SwitchListTile>(volumeToggle).value, isFalse);
      await tester.tap(volumeToggle);
      await tester.pumpAndSettle();
      expect(saved.data.audioFeatures.showPlayerVolume, isTrue);
      expect(tester.widget<SwitchListTile>(volumeToggle).value, isTrue);
      final settingsScroll = find.byType(Scrollable).last;
      await tester.drag(settingsScroll, const Offset(0, 600));
      await tester.pumpAndSettle();
      for (final label in [
        'Favorite',
        'Informații piesă',
        'Versuri',
        'Rating prin glisare',
      ]) {
        final toggle = find.widgetWithText(SwitchListTile, label);
        await tester.scrollUntilVisible(
          toggle,
          120,
          scrollable: settingsScroll,
        );
        await tester.pumpAndSettle();
        expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
        await tester.tap(toggle);
        await tester.pumpAndSettle();
        expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
      }
      await tester.pageBack();
      await tester.pumpAndSettle();
      final miniPlayer = find.text('Mini-player');
      await Scrollable.ensureVisible(tester.element(miniPlayer), alignment: .5);
      await tester.pumpAndSettle();
      await tester.tap(miniPlayer);
      await tester.pumpAndSettle();
      expect(find.text('Card flotant'), findsOneWidget);
      for (final style in [
        MiniPlayerStyle.progressRing,
        MiniPlayerStyle.quickRating,
        MiniPlayerStyle.floatingCard,
      ]) {
        await tester.tap(find.text('Stilul mini-playerului'));
        await tester.pumpAndSettle();
        expect(find.byType(StylePreviewCard), findsNWidgets(3));
        final choice = find.byKey(ValueKey(style));
        await tester.ensureVisible(choice);
        await tester.pumpAndSettle();
        await tester.tap(choice);
        await tester.pumpAndSettle();
        expect(tester.widget<StylePreviewCard>(choice).selected, isTrue);
        await tester.pageBack();
        await tester.pumpAndSettle();
        if (style == MiniPlayerStyle.progressRing) {
          final heart = find.widgetWithText(SwitchListTile, 'Favorite');
          expect(tester.widget<SwitchListTile>(heart).value, isFalse);
          await tester.tap(heart);
          await tester.pumpAndSettle();
        }
        final data = SavedMusicData.decode(storage.value!);
        expect(data.audioFeatures.miniPlayerStyle, style);
        expect(data.audioFeatures.ringButtons.favorite, isTrue);
        expect(
          data.audioFeatures.playerControlStyle,
          PlayerControlStyle.singleRow,
        );
        expect(data.ratingOf('track-a'), 4.5);
      }
      final previous = find.widgetWithText(SwitchListTile, 'Piesa anterioară');
      final favorite = find.widgetWithText(SwitchListTile, 'Favorite');
      final next = find.widgetWithText(SwitchListTile, 'Piesa următoare');
      expect(tester.widget<SwitchListTile>(previous).value, isFalse);
      expect(tester.widget<SwitchListTile>(favorite).value, isTrue);
      expect(tester.widget<SwitchListTile>(next).value, isTrue);
      tester.widget<SwitchListTile>(previous).onChanged!(true);
      tester.widget<SwitchListTile>(favorite).onChanged!(false);
      tester.widget<SwitchListTile>(next).onChanged!(false);
      final swipe = find.widgetWithText(
        SwitchListTile,
        'Glisează pentru a schimba piesa',
      );
      expect(tester.widget<SwitchListTile>(swipe).value, isFalse);
      tester.widget<SwitchListTile>(swipe).onChanged!(true);
      await tester.pumpAndSettle();
      final restored = SavedMusicData.decode(saved.data.encode()).audioFeatures;
      expect(restored.showMiniPrevious, isTrue);
      expect(restored.showMiniFavorite, isFalse);
      expect(restored.showMiniNext, isFalse);
      expect(restored.miniSwipeToSkip, isTrue);
      expect(restored.showPlayerVolume, isTrue);
      expect(restored.showPlayerFavorite, isFalse);
      expect(restored.showPlayerTrackInfo, isFalse);
      expect(restored.showPlayerLyrics, isFalse);
      expect(restored.showPlayerRating, isFalse);
      expect(restored.playerControlStyle, PlayerControlStyle.singleRow);
      await tester.pageBack();
      await tester.pumpAndSettle();
      final advancedInterface = find.text('Setări avansate de interfață');
      await tester.scrollUntilVisible(
        advancedInterface,
        180,
        scrollable: find.byType(Scrollable).last,
      );
      await Scrollable.ensureVisible(
        tester.element(advancedInterface),
        alignment: .5,
      );
      await tester.pumpAndSettle();
      await tester.tap(advancedInterface);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Afișează progresul în mini-player'));
      await tester.pumpAndSettle();
      expect(saved.data.audioFeatures.showMiniProgress, isFalse);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Redare'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Setări de ieșire'));
      await tester.pumpAndSettle();
      expect(find.text('Volumul playerului: 100%'), findsOneWidget);
      expect(find.text('Viteză: 1,00×'), findsNothing);
      final volumeSlider = tester.widget<Slider>(find.byType(Slider).first);
      volumeSlider.onChanged!(.45);
      volumeSlider.onChangeEnd!(.45);
      await tester.pumpAndSettle();
      expect(saved.data.playbackVolume, .45);
      expect(find.text('Volumul playerului: 45%'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Redare'));
      await tester.pumpAndSettle();
      expect(find.text('Viteză: 1,00×'), findsOneWidget);
      expect(find.text('Volumul playerului: 100%'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Focalizare audio'));
      await tester.tap(find.text('Focalizare audio'));
      await tester.pumpAndSettle();
      expect(find.text('Pauză pentru întreruperi scurte'), findsOneWidget);
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        isFalse,
      );
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).onChanged,
        isNotNull,
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        await tester.ensureVisible(find.text('Focalizare audio'));
        await tester.tap(find.text('Focalizare audio'));
        await tester.pumpAndSettle();
        final focus = tester.widget<SwitchListTile>(
          find.byType(SwitchListTile),
        );
        expect(focus.value, isFalse);
        expect(focus.onChanged, isNotNull);
        expect(
          find.textContaining('Windows detectează o sesiune de comunicații'),
          findsOneWidget,
        );
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Decodare și transcodare'));
      await tester.tap(find.text('Decodare și transcodare'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('quality-wifi')), findsOneWidget);
      expect(find.byKey(const ValueKey('quality-mobile')), findsOneWidget);
      expect(find.text('Originală'), findsNWidgets(2));
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('ReplayGain'));
      await tester.tap(find.text('ReplayGain'));
      await tester.pumpAndSettle();
      expect(find.text('Oprit'), findsOneWidget);
      expect(find.text('Pe piesă'), findsOneWidget);
      expect(find.text('Pe album'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      final advancedPlayback = find.text('Setări avansate de redare');
      await tester.scrollUntilVisible(
        advancedPlayback,
        180,
        scrollable: find.byType(Scrollable).last,
      );
      await Scrollable.ensureVisible(
        tester.element(advancedPlayback),
        alignment: .5,
      );
      await tester.pumpAndSettle();
      await tester.tap(advancedPlayback);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Restaurează coada la pornire'));
      await tester.pumpAndSettle();
      expect(saved.data.audioFeatures.restoreQueueOnLaunch, isFalse);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Surse media'));
      await tester.tap(find.text('Surse media'));
      expect(sources, 1);
      final helpAndFeedback = find.text('Ajutor și feedback');
      await tester.scrollUntilVisible(
        helpAndFeedback,
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await Scrollable.ensureVisible(
        tester.element(helpAndFeedback),
        alignment: .5,
      );
      await tester.pumpAndSettle();
      await tester.tap(helpAndFeedback);
      await tester.pumpAndSettle();
      expect(find.text('Documentația Aura'), findsOneWidget);
      expect(find.text('Vezi problemele pe GitHub'), findsOneWidget);
      expect(find.text('Raportează o problemă'), findsOneWidget);
      expect(
        find.textContaining('Rapoartele de pe GitHub sunt publice'),
        findsOneWidget,
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const browser = MethodChannel('plugins.flutter.io/url_launcher');
      String? opened;
      messenger.setMockMethodCallHandler(browser, (call) async {
        expect(call.method, 'launch');
        opened = call.arguments['url'] as String?;
        return false;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(browser, null));
      await tester.tap(find.text('Raportează o problemă'));
      await tester.pumpAndSettle();
      expect(opened, 'https://github.com/CristianVita/Aura/issues/new');
      expect(find.text(opened!), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      controls.dispose();
      saved.dispose();
    },
  );
}
