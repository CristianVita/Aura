import 'package:audio_service/audio_service.dart';
import 'package:aura/album_progress.dart';
import 'package:aura/l10n/app_localizations_ro.dart';
import 'package:aura/playback_memory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';

void main() {
  final tracks = List.generate(8, (i) => AudioSource.uri(Uri.file('/$i.mp3')));
  SequenceState state(
    List<IndexedAudioSource> queue,
    int index, {
    List<int>? shuffle,
    LoopMode loop = LoopMode.off,
  }) => SequenceState(
    sequence: queue,
    currentIndex: index,
    shuffleIndices: shuffle ?? List.generate(queue.length, (i) => i),
    shuffleModeEnabled: shuffle != null,
    loopMode: loop,
  );

  List<IndexedAudioSource> album(List<int?> seconds) {
    final queue = [
      for (final (i, length) in seconds.indexed)
        AudioSource.uri(
          Uri.file('/$i.mp3'),
          tag: MediaItem(
            id: '$i',
            title: '$i',
            duration: length == null ? null : Duration(seconds: length),
          ),
        ),
    ];
    markAlbumSources(queue);
    return queue;
  }

  test('Romanian album time is compact and uses singular for one second', () {
    final ro = AppLocalizationsRo();
    expect(ro.albumMinutesLeft(24), '24 min rămase');
    expect(ro.albumSecondsLeft(1), '1 s rămasă');
    expect(ro.albumSecondsLeft(12), '12 s rămase');
  });

  test(
    'remaining time follows seeking, playback speed and measured length',
    () {
      final queue = album([600, 240, 1200]);
      final time = AlbumTime.from(state(queue, 1), crossfadeSeconds: 0)!;
      expect(time.secondsLeft(Duration.zero), 1440);
      expect(time.secondsLeft(const Duration(seconds: 45)), 1395);
      expect(time.secondsLeft(Duration.zero, speed: 2), 720);
      expect(
        time.secondsLeft(Duration.zero, duration: const Duration(seconds: 238)),
        1438,
      );
      final end = AlbumTime.from(state(queue, 2), crossfadeSeconds: 0)!;
      expect(end.secondsLeft(const Duration(milliseconds: 1199100)), 1);
      expect(end.secondsLeft(const Duration(seconds: 1201)), 0);
    },
  );

  test(
    'shuffle counts only the tracks ahead, excluding unknown past lengths',
    () {
      final queue = album([200, null, 70]);
      expect(AlbumTime.from(state(queue, 0), crossfadeSeconds: 0), isNull);
      final shuffled = AlbumTime.from(
        state(queue, 2, shuffle: [1, 2, 0]),
        crossfadeSeconds: 0,
      )!;
      expect(shuffled.secondsLeft(const Duration(seconds: 10)), 260);
      final unknown = AlbumTime.from(state(queue, 1), crossfadeSeconds: 0)!;
      expect(unknown.secondsLeft(Duration.zero), isNull);
      expect(
        unknown.secondsLeft(
          Duration.zero,
          duration: const Duration(seconds: 10),
        ),
        80,
      );
      expect(
        AlbumTime.from(
          state(queue, 2, loop: LoopMode.one),
          crossfadeSeconds: 0,
        ),
        isNull,
      );
    },
  );

  test('eligible fades overlap and short tracks stay intact', () {
    final queue = album([60, 60, 60, 4]);
    final time = AlbumTime.from(state(queue, 0), crossfadeSeconds: 5)!;
    expect(time.secondsLeft(Duration.zero), 174);
    expect(time.secondsLeft(Duration.zero, speed: 2), 82);
    expect(time.secondsLeft(const Duration(seconds: 59)), 119);
  });

  test('album counts playable sources, follows skips and reordering', () {
    markAlbumSources(tracks);
    expect(albumProgress(state(tracks, 1)), (position: 2, total: 8));
    expect(albumProgress(state(tracks, 7)), (position: 8, total: 8));
    expect(albumProgress(state([tracks.last, tracks.first], 0)), (
      position: 1,
      total: 2,
    ));
    expect(albumProgress(state([tracks.first], 0)), isNull);
    expect(albumProgress(state([], 0)), isNull);
  });

  test('shuffle counts in listening order', () {
    markAlbumSources(tracks);
    expect(albumProgress(state(tracks, 7, shuffle: [4, 7, 0, 1, 2, 3, 5, 6])), (
      position: 2,
      total: 8,
    ));
  });

  test('a playlist, mixed albums or an added track hide the indicator', () {
    final other = [
      AudioSource.uri(Uri.file('/0.mp3')),
      AudioSource.uri(Uri.file('/1.mp3')),
    ];
    expect(albumProgress(state(other, 0)), isNull);
    markAlbumSources(tracks);
    expect(albumProgress(state([...tracks, other.first], 0)), isNull);
    markAlbumSources(other);
    expect(albumProgress(state([...tracks, ...other], 0)), isNull);
  });

  test('restore keeps album origin while previous sessions stay unmarked', () {
    final json = PlaybackSession(
      uris: ['a', 'b'],
      index: 1,
      positionMs: 200,
      shuffle: false,
      order: [0, 1],
      loop: LoopMode.off,
      albumQueue: true,
    ).toJson();
    expect(PlaybackSession.fromJson(json).resolve([]).albumQueue, isTrue);
    json.remove('albumQueue');
    expect(PlaybackSession.fromJson(json).albumQueue, isFalse);
  });
}
