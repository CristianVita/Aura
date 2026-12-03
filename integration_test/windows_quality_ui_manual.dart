import 'dart:convert';
import 'dart:io';

import 'package:aura/app_language.dart';
import 'package:aura/main.dart' as aura;
import 'package:aura/navigation_ui.dart';
import 'package:aura/saved_music.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _ProbePaths extends PathProviderPlatform {
  _ProbePaths(this.path);
  final String path;

  @override
  Future<String?> getApplicationSupportPath() async => path;
  @override
  Future<String?> getApplicationDocumentsPath() async => path;
  @override
  Future<String?> getApplicationCachePath() async => path;
  @override
  Future<String?> getTemporaryPath() async => path;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Aura Windows quality UI persists both selections and plays audio',
    (tester) async {
      final fixture = File(const String.fromEnvironment('AURA_UI_AUDIO_FILE'));
      expect(await fixture.exists(), isTrue);
      final profile = await Directory.systemTemp.createTemp('aura-quality-ui-');
      final originalPaths = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _ProbePaths(profile.path);
      FlutterSecureStorage.setMockInitialValues({});
      const trackTitle = 'Aura Quality UI Fixture';
      try {
        final saved = SavedMusicStore(DeviceSavedMusicStorage());
        await saved.load();
        await saved.setNativeLanguage(AppLanguage.fr);
        await saved.setPlaybackPreferences(volume: 0);
        saved.dispose();
        await File('${profile.path}/audio_library.json').writeAsString(
          jsonEncode({
            'version': 1,
            'tracks': [
              {
                'id': 'aura-probe-file',
                'title': trackTitle,
                'artist': 'Aura Probe',
                'album': 'Aura Probe',
                'uri': fixture.absolute.uri.toString(),
                'durationMs': 6000,
              },
            ],
          }),
        );

        await aura.main();
        await tester.pumpAndSettle();
        Finder navigationIcon(IconData icon) => find
            .descendant(
              of: find.byType(AuraNavigation),
              matching: find.byIcon(icon),
            )
            .hitTestable()
            .first;
        await tester.tap(navigationIcon(Icons.tune_rounded));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Lecture').hitTestable().first);
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Décodage et transcodage'),
          150,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.tap(find.text('Décodage et transcodage'));
        await tester.pumpAndSettle();

        expect(
          find.text('Qualité de lecture en ligne'),
          findsAtLeastNWidgets(1),
        );
        expect(find.text('En Wi-Fi'), findsOneWidget);
        expect(find.text('Avec les données mobiles'), findsOneWidget);
        const wifi = ValueKey('quality-wifi');
        const mobile = ValueKey('quality-mobile');
        Future<void> choose(ValueKey<String> key, String label) async {
          await tester.tap(find.byKey(key));
          await tester.pumpAndSettle();
          await tester.tap(find.text(label).hitTestable().last);
          await tester.pumpAndSettle();
        }

        await choose(wifi, '192 kbps');
        await choose(mobile, '96 kbps');
        final preferences = SavedMusicData.decode(
          (await DeviceSavedMusicStorage().read())!,
        );
        expect(preferences.audioFeatures.wifiBitrate, 192);
        expect(preferences.audioFeatures.mobileBitrate, 96);
        final store = SavedMusicScope.of(tester.element(find.byKey(wifi)));
        store.previewLanguage(AppLanguage.ar);
        await tester.pumpAndSettle();
        expect(find.text('جودة التشغيل عبر الإنترنت'), findsAtLeastNWidgets(1));
        expect(
          Directionality.of(tester.element(find.byKey(wifi))),
          TextDirection.rtl,
        );
        store.previewLanguage(null);
        await tester.pumpAndSettle();
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Décodage et transcodage').hitTestable());
        await tester.pumpAndSettle();
        expect(tester.state<FormFieldState<int>>(find.byKey(wifi)).value, 192);
        expect(tester.state<FormFieldState<int>>(find.byKey(mobile)).value, 96);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();

        await tester.tap(navigationIcon(Icons.search_rounded));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).first, 'Quality UI');
        await tester.pumpAndSettle();
        await tester.tap(find.text(trackTitle));
        var played = false;
        for (var attempt = 0; attempt < 30 && !played; attempt++) {
          await Future<void>.delayed(const Duration(milliseconds: 200));
          await tester.pump();
          played = tester
              .widgetList<LinearProgressIndicator>(
                find.byType(LinearProgressIndicator),
              )
              .any((indicator) => (indicator.value ?? 0) > 0.03);
        }
        expect(
          played,
          isTrue,
          reason: 'The mini-player position should advance',
        );
        expect(find.byTooltip('Pause'), findsOneWidget);
        await tester.tap(find.byTooltip('Pause'));
        for (
          var attempt = 0;
          attempt < 5 && find.byTooltip('Pause').evaluate().isNotEmpty;
          attempt++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
          await tester.pump();
        }
        expect(find.byTooltip('Pause'), findsNothing);
        await tester.tap(navigationIcon(Icons.tune_rounded));
        await tester.pumpAndSettle();
        expect(find.byTooltip('Morceau suivant'), findsOneWidget);
        expect(find.byTooltip('Ajouter aux favoris'), findsOneWidget);
        expect(find.byTooltip('Morceau précédent'), findsNothing);
        await tester.tap(find.text('Interface').hitTestable().first);
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Mini-lecteur'),
          150,
          scrollable: find.byType(Scrollable).last,
        );
        final miniPlayer = find.text('Mini-lecteur');
        await Scrollable.ensureVisible(
          tester.element(miniPlayer),
          alignment: .5,
        );
        await tester.pumpAndSettle();
        await tester.tap(miniPlayer);
        await tester.pumpAndSettle();
        for (final label in [
          'Morceau précédent',
          'Favoris',
          'Morceau suivant',
        ]) {
          await tester.tap(find.widgetWithText(SwitchListTile, label));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.byTooltip('Morceau précédent'), findsOneWidget);
        expect(find.byTooltip('Ajouter aux favoris'), findsNothing);
        expect(find.byTooltip('Morceau suivant'), findsNothing);
        expect(find.byTooltip('Lire'), findsOneWidget);

        await tester.tap(find.text(trackTitle).hitTestable());
        await tester.pumpAndSettle();
        final cover = find.byKey(const ValueKey('now-playing-artwork'));
        final title = find.byKey(const ValueKey('now-playing-title'));

        tester.view.physicalSize =
            const Size(1024, 600) * tester.view.devicePixelRatio;
        await tester.pumpAndSettle();
        expect(
          tester.getRect(cover).right,
          lessThan(tester.getRect(title).left),
        );
        expect(find.text('Paroles'), findsOneWidget);

        tester.view.physicalSize =
            const Size(400, 800) * tester.view.devicePixelRatio;
        await tester.pumpAndSettle();
        expect(
          tester.getRect(cover).bottom,
          lessThan(tester.getRect(title).top),
        );
        expect(find.text('Paroles'), findsOneWidget);
      } finally {
        tester.view.resetPhysicalSize();
        await tester.pumpWidget(const SizedBox());
        await tester.pump();
        PathProviderPlatform.instance = originalPaths;
      }
    },
  );
}
