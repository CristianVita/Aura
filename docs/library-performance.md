# Library performance benchmark

The Windows benchmark runs Aura in Flutter profile mode. Each run creates a temporary profile with 5,000 synthetic local tracks. It feeds text through the Search field and checks the expected result count after each query.

Run from the root of the project:

```powershell
flutter drive --profile -d windows --target integration_test/library_performance_manual.dart --driver test_driver/performance_driver.dart
```

The driver writes `build/aura-library-performance.json` by default. Set `FLUTTER_TEST_OUTPUTS_DIR` to a separate directory for each run. Compare results on the same machine and build mode with the same fixture.

Startup measures Dart entry to the first Flutter build showing the loaded library count. It excludes process launch, fixture creation, media scanning and presentation by the operating system. Search measures simulated text input through the Flutter frame that updates the results. Each run includes one warm-up query and 20 measurements per query type.

## Windows baseline, 4 December 2026

Three runs in fresh Aura processes reached the library in 52.6, 44.5 and 47.5 ms. The median was 47.5 ms.

| Search | Median | P95 |
| --- | ---: | ---: |
| Broad query, 500 results | 15.0 ms | 19.1 ms |
| Exact title token, one result | 10.4 ms | 12.1 ms |
| Unmatched query | 7.8 ms | 9.7 ms |

Search figures pool 60 measurements per query type.

## OnePlus 8T baseline, 4 December 2026

The same harness ran in Android profile mode using a verified `.integration` APK and a synthetic cached library. Three fresh processes reached the library in 1.01, 1.30 and 1.41 seconds. The median was 1.30 seconds from Dart entry.

| Search | Median | P95 |
| --- | ---: | ---: |
| Broad query, 500 results | 33.5 ms | 41.1 ms |
| Exact title token, one result | 18.6 ms | 27.5 ms |
| Unmatched query | 13.5 ms | 17.4 ms |

The harness also performed six scroll gestures per run in the full track list. The display reported 120 Hz, with an 8.33 ms frame budget. Of 2,157 Flutter frames, three exceeded that budget in either build or raster. Build P95 was 3.64 ms and raster P95 was 3.30 ms. These are Flutter pipeline timings. The earlier SurfaceFlinger test documents physical frame presentation. [Earlier Android scrolling measurements](android-performance.md)

To run on Android, build the benchmark target with `flutter build apk --profile --target-platform android-arm64 --target integration_test/library_performance_manual.dart`. Check the exact APK application ID with `aapt dump badging` before installing. Only use `com.example.symphonium_clone.integration` for this test and grant audio access to that package. Pass this verified APK to the same driver with `--use-application-binary` and select the Android device with `-d`. Force-stop the isolated app between runs. The benchmark writes its synthetic metadata inside the isolated package. A temporary source checkout outside Documents can be used if the AOT compiler cannot write there.

### Android startup stages

The benchmark also records cumulative milestone timestamps as `startupMarksMs`. Three fresh runs on OnePlus 8T with the same 5,000-track fixture took 644, 840 and 1,040 ms in total. The catalog-and-folders stage took 575, 783 and 978 ms, or 89–94% of each run. That stage includes the library startup recovery check, catalog reads and merges, and the selected source folders read. The separate Dart conversion to track objects took about 2 ms.

Media service connection had a median of 4.5 ms, and audio session configuration had a median of 5.8 ms. The settings stage took a median of 16.5 ms. The difference in totals from the earlier baseline shows run-to-run conditions vary. Use repeated stage timings when evaluating any optimization.

### Cached Android library optimization

Aura now reads the existing Android library index as bytes and decodes it in Dart. The Android row-based reader still checks permissions, rebuilds a missing or damaged index, and serves the existing device-library entry point. The snapshot decoder validates the version and row fields before accepting it.

Across three OnePlus runs in profile mode, the benchmark alternated both readers, collecting 12 measurements per reader. Both returned identical rows for the 5,000-track fixture. The row-based median was 219.6 ms and the snapshot median was 37.4 ms, about 5.9 times faster in the paired test. Navidrome and offline cache reads still run in the same order. Their fixture caches were empty.

In the three separate fresh startups with the optimized reader, the library appeared after 189, 208 and 218 ms from Dart entry. The catalog-and-folders stage had a median of 136 ms. Compare whole-startup figures across series with care because device conditions varied.
