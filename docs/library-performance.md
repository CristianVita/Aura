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
