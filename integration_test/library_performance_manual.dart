import 'dart:convert';
import 'dart:io';
import 'dart:ui' show FrameTiming;

import 'package:aura/app_language.dart';
import 'package:aura/audio_library.dart';
import 'package:aura/l10n/app_localizations_en.dart';
import 'package:aura/main.dart' as aura;
import 'package:aura/navigation_ui.dart';
import 'package:aura/saved_music.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

const _trackCount = 5000;
const _samplesPerQueryType = 20;

class _BenchmarkPaths extends PathProviderPlatform {
  _BenchmarkPaths(this.path);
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

String _trackNumber(int i) => i.toString().padLeft(4, '0');

Future<void> _seedLibrary(Directory directory) async {
  await File('${directory.path}/audio_library.json').writeAsString(
    jsonEncode({
      'version': Platform.isAndroid ? 3 : 1,
      'tracks': List.generate(_trackCount, (i) {
        return {
          'id': '$i',
          'uri': File('${directory.path}/track-$i.wav').uri.toString(),
          'title': 'Fixture track #${_trackNumber(i)} Signal ${i % 10}',
          'artist': 'Artist ${i % 125}',
          'album': 'Record ${i % 250}',
          'durationMs': 180000 + i,
          'folder': 'Folder ${i % 20}',
          'modifiedSeconds': 1,
          'genre': 'Genre ${i % 8}',
          'year': 1990 + i % 35,
        };
      }),
    }),
  );
  final store = SavedMusicStore(DeviceSavedMusicStorage());
  try {
    await store.load();
    await store.setNativeLanguage(AppLanguage.en);
  } finally {
    store.dispose();
  }
}

Map<String, Object> _summarize(List<int> timings) {
  final sorted = [...timings]..sort();
  final middle = sorted.length ~/ 2;
  return {
    'medianMs': sorted.length.isOdd
        ? sorted[middle] / 1000
        : (sorted[middle - 1] + sorted[middle]) / 2000,
    'p95Ms': sorted[(sorted.length * .95).ceil() - 1] / 1000,
    'samplesUs': timings,
  };
}

Future<Map<String, Object>> _measureScroll(
  WidgetTester tester,
  IntegrationTestWidgetsFlutterBinding binding,
  AppLocalizationsEn strings,
) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.tap(_navigation(Icons.library_music_outlined));
  await tester.pumpAndSettle();
  await tester.tap(find.text(strings.landingTracks).hitTestable().first);
  await tester.pumpAndSettle();
  final list = find.byType(ListView).hitTestable();
  expect(list, findsOneWidget);

  final frames = <FrameTiming>[];
  final onTimings = frames.addAll;
  final positions = <double>[];
  final view = View.of(tester.element(list));
  final rate = view.display.refreshRate;
  final framePolicy = binding.framePolicy;
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  // Drain timing batches from opening the track list before the scroll sample.
  await Future<void>.delayed(const Duration(milliseconds: 400));
  final scrollable = tester.state<ScrollableState>(
    find.descendant(of: list, matching: find.byType(Scrollable)).first,
  );
  positions.add(scrollable.position.pixels);
  binding.addTimingsCallback(onTimings);
  try {
    for (var i = 0; i < 6; i++) {
      await tester.fling(list, Offset(0, i < 3 ? -390 : 390), 2100);
      await tester.pumpAndSettle(const Duration(milliseconds: 16));
      positions.add(scrollable.position.pixels);
    }
    // Engine timing callbacks can arrive in batches after the last frame.
    await Future<void>.delayed(const Duration(milliseconds: 800));
  } finally {
    binding.removeTimingsCallback(onTimings);
    binding.framePolicy = framePolicy;
  }
  expect(positions[3], greaterThan(positions.first));
  expect(positions.last, lessThan(positions[3]));
  expect(frames.length, greaterThan(30));
  final builds = frames
      .map((frame) => frame.buildDuration.inMicroseconds)
      .toList();
  final rasters = frames
      .map((frame) => frame.rasterDuration.inMicroseconds)
      .toList();
  final budget = rate > 0 ? Duration.microsecondsPerSecond / rate : null;
  return {
    'refreshRateHz': rate,
    'frames': frames.length,
    'positions': positions,
    if (budget != null)
      'overBudget': frames
          .where(
            (frame) =>
                frame.buildDuration.inMicroseconds > budget ||
                frame.rasterDuration.inMicroseconds > budget,
          )
          .length,
    'build': _summarize(builds),
    'raster': _summarize(rasters),
  };
}

Finder _navigation(IconData icon) => find
    .descendant(of: find.byType(AuraNavigation), matching: find.byIcon(icon))
    .hitTestable()
    .first;

Future<Map<String, Object>> _measureAndroidCatalogPaths() async {
  const library = AudioLibrary();
  final legacy = <int>[], snapshot = <int>[];
  List<Object?>? nativeRows, snapshotRows;
  Future<void> readNativeRows() async {
    final timer = Stopwatch()..start();
    nativeRows = await library.invokeListMethod<Object?>('loadDeviceLibrary');
    timer.stop();
    legacy.add(timer.elapsedMicroseconds);
  }

  Future<void> readSnapshot() async {
    final timer = Stopwatch()..start();
    snapshotRows = await library.loadCatalog(
      report: (stage) {
        if (stage == 'localCatalogRead') timer.stop();
      },
    );
    snapshot.add(timer.elapsedMicroseconds);
  }

  for (var i = 0; i < 4; i++) {
    if (i.isEven) {
      await readNativeRows();
      await readSnapshot();
    } else {
      await readSnapshot();
      await readNativeRows();
    }
    expect(nativeRows, hasLength(_trackCount));
    expect(snapshotRows, nativeRows);
  }
  return {'legacyRows': _summarize(legacy), 'snapshot': _summarize(snapshot)};
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('measure Aura startup and search with 5000 tracks', (
    tester,
  ) async {
    expect(Platform.isWindows || Platform.isAndroid, isTrue);
    final androidFiles = Platform.isAndroid
        ? await getApplicationSupportDirectory()
        : null;
    if (androidFiles != null) {
      const channel = MethodChannel(
        'com.example.symphonium_clone/audio_library',
      );
      if (!androidFiles.path.endsWith(
        '/com.example.symphonium_clone.integration/files',
      )) {
        throw StateError('The benchmark requires the isolated Android package');
      }
      if (await channel.invokeMethod<bool>('requestSyntheticReadPermission') !=
          true) {
        throw StateError('The Android benchmark requires audio permission');
      }
    }
    final directory = await Directory.systemTemp.createTemp('aura-benchmark-');
    final previousPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _BenchmarkPaths(directory.path);
    FlutterSecureStorage.setMockInitialValues({});
    try {
      await _seedLibrary(androidFiles ?? directory);
      final strings = AppLocalizationsEn();
      final ready = find.text(strings.libraryRhythm(_trackCount));
      final startup = Stopwatch()..start();
      final marks = <String, double>{};
      aura.reportStartupStage = (stage) {
        marks[stage] = startup.elapsedMicroseconds / 1000;
      };
      await aura.main();
      await tester.pump();
      while (ready.evaluate().isEmpty &&
          startup.elapsed < const Duration(seconds: 20)) {
        await Future<void>.delayed(const Duration(milliseconds: 4));
        await tester.pump();
      }
      startup.stop();
      aura.reportStartupStage = null;
      expect(ready, findsOneWidget);
      expect(
        marks.keys,
        containsAllInOrder([
          'backupRecoveryReady',
          'settingsReady',
          'audioRuntimeReady',
          if (Platform.isAndroid) 'mediaServiceReady',
          'audioReady',
          'libraryLoadStarted',
          'localCatalogStarted',
          'localCatalogRead',
          'navidromeCatalogRead',
          'offlineCatalogRead',
          'catalogRead',
          'catalogMapped',
          'playbackMemoryReady',
        ]),
      );

      final catalogPaths = Platform.isAndroid
          ? await _measureAndroidCatalogPaths()
          : null;
      await tester.tap(_navigation(Icons.search_rounded));
      await tester.pumpAndSettle();
      tester.testTextInput.register();
      await tester.showKeyboard(find.byType(TextField));
      await tester.pump();

      Future<int> measure(String query, int matches) async {
        final timer = Stopwatch()..start();
        tester.testTextInput.enterText(query);
        await tester.idle();
        await tester.pump();
        timer.stop();
        expect(find.text(strings.searchResultCount(matches)), findsOneWidget);
        return timer.elapsedMicroseconds;
      }

      await measure('Signal 9', 500); // Warm the search UI before sampling.
      final common = <int>[], precise = <int>[], missing = <int>[];
      for (var i = 0; i < _samplesPerQueryType; i++) {
        common.add(await measure('Signal ${i % 10}', 500));
        precise.add(
          await measure('Fixture track #${_trackNumber(i * 239)}', 1),
        );
        missing.add(await measure('No matching benchmark item $i', 0));
      }
      final results = <String, Object>{
        'buildMode': kProfileMode ? 'profile' : 'debug',
        'platform': Platform.operatingSystem,
        'tracks': _trackCount,
        'dartStartupToLibraryMs': startup.elapsedMicroseconds / 1000,
        'startupMarksMs': marks,
        'androidCatalogPaths': ?catalogPaths,
        'search': {
          'common': _summarize(common),
          'precise': _summarize(precise),
          'missing': _summarize(missing),
        },
        if (Platform.isAndroid)
          'scroll': await _measureScroll(tester, binding, strings),
      };
      binding.reportData = results;
      debugPrint('AURA_PERF ${jsonEncode(results)}');
    } finally {
      aura.reportStartupStage = null;
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      tester.testTextInput.unregister();
      PathProviderPlatform.instance = previousPaths;
      await directory.delete(recursive: true);
    }
  });
}
