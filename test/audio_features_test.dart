import 'package:aura/audio_features.dart';
import 'package:aura/audio_runtime.dart';
import 'package:aura/audio_track.dart';
import 'package:aura/replay_gain.dart';
import 'package:audio_session/audio_session.dart';
import 'package:aura/saved_music.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';

import 'support/memory_saved_music_storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'old saved libraries keep safe transition and media command defaults',
    () {
      final saved = SavedMusicData.decode(
        '{"version":1,"favorites":["kept"],"playlists":[]}',
      );
      expect(saved.audioFeatures.crossfadeSeconds, 0);
      expect(saved.audioFeatures.equalizerEnabled, isFalse);
      expect(saved.audioFeatures.keepPausedOnSkip, isTrue);
      expect(saved.audioFeatures.seekButtons, isFalse);
      expect(saved.audioFeatures.pauseWhenDucked, isFalse);
      expect(saved.audioFeatures.showMiniPrevious, isFalse);
      expect(saved.audioFeatures.showMiniFavorite, isTrue);
      expect(saved.audioFeatures.showMiniNext, isTrue);
      expect(saved.audioFeatures.replayGainMode, ReplayGainMode.off);
    },
  );
  test('audio features survive concurrent rating and favorite edits', () async {
    final store = SavedMusicStore(MemorySavedMusicStorage());
    await store.load();
    await Future.wait([
      store.setAudioFeatures(
        const AudioFeatures(
          crossfadeSeconds: 3,
          fadeMilliseconds: 500,
          equalizerEnabled: true,
          bandGains: [4, 2, 0, -1, 0],
          seekButtons: true,
          headsetSeek: true,
          showStop: false,
          pauseWhenDucked: true,
          replayGainMode: ReplayGainMode.album,
        ),
      ),
      store.toggleFavorite('song'),
      store.setRating('song', 4.5),
    ]);
    final saved = SavedMusicData.decode(store.data.encode());
    expect(saved.audioFeatures.crossfadeSeconds, 3);
    expect(saved.audioFeatures.fadeMilliseconds, 500);
    expect(saved.audioFeatures.bandGains, [4, 2, 0, -1, 0]);
    expect(saved.audioFeatures.headsetSeek, isTrue);
    expect(saved.audioFeatures.showStop, isFalse);
    expect(saved.audioFeatures.replayGainMode, ReplayGainMode.album);
    expect(saved.audioFeatures.pauseWhenDucked, isTrue);
    expect(saved.favorites, ['song']);
    expect(saved.ratingOf('song'), 4.5);
    store.dispose();
  });
  test('ReplayGain updates queue selection, user volume and mode', () async {
    final store = SavedMusicStore(MemorySavedMusicStorage());
    await store.load();
    final runtime = AuraAudioRuntime(store, android: false);
    addTearDown(() async {
      await runtime.dispose();
      store.dispose();
    });

    final tagged = AudioTrack.fromMap({
      'uri': 'aura://navidrome/demo/tagged',
      'replayGain': {'trackGain': -6, 'albumGain': -12},
    });
    final untagged = AudioTrack.fromMap({'uri': 'aura://navidrome/demo/plain'});
    final player = runtime.player;
    final queue = [
      AudioSource.uri(
        Uri.https('example.test', '/tagged'),
        tag: tagged.toMediaItem(),
      ),
      AudioSource.uri(
        Uri.https('example.test', '/plain'),
        tag: untagged.toMediaItem(),
      ),
    ];
    await player.setAudioSources(queue, preload: false);
    expect(player.volume, 1);

    await runtime.changeFeatures(
      const AudioFeatures(replayGainMode: ReplayGainMode.track),
    );
    expect(player.volume, closeTo(0.501187, .000001));
    await store.setPlaybackPreferences(volume: .8);
    expect(player.volume, closeTo(0.400950, .000001));

    await runtime.changeFeatures(
      const AudioFeatures(replayGainMode: ReplayGainMode.album),
    );
    expect(player.volume, closeTo(0.200951, .000001));
    await player.setAudioSources([queue.last], preload: false);
    await player.volumeStream
        .firstWhere((volume) => volume == .8)
        .timeout(const Duration(seconds: 2));
    expect(player.volume, .8);

    await player.setAudioSources([queue.first], preload: false);
    await player.volumeStream
        .firstWhere((volume) => volume < .8)
        .timeout(const Duration(seconds: 2));
    expect(player.volume, closeTo(0.200951, .000001));
    await runtime.changeFeatures(const AudioFeatures());
    expect(player.volume, .8);
    await runtime.refreshOutputGain(userVolume: .0005);
    await runtime.refreshOutputGain(userVolume: 0);
    expect(player.volume, 0);
  });
  test('audio focus keeps defaults except for the opted-in Android flag', () {
    const defaults = AudioSessionConfiguration.music();
    expect(
      musicSessionConfiguration(
        isAndroid: true,
        pauseWhenDucked: false,
      ).toJson(),
      defaults.toJson(),
    );
    expect(
      musicSessionConfiguration(
        isAndroid: false,
        pauseWhenDucked: true,
      ).toJson(),
      defaults.toJson(),
    );
    final expected = defaults.toJson()..['androidWillPauseWhenDucked'] = true;
    expect(
      musicSessionConfiguration(
        isAndroid: true,
        pauseWhenDucked: true,
      ).toJson(),
      expected,
    );
  });
  test(
    'invalid transition durations and equalizer values cannot be saved',
    () async {
      final store = SavedMusicStore(MemorySavedMusicStorage());
      await store.load();
      for (final invalid in [
        const AudioFeatures(crossfadeSeconds: -1),
        const AudioFeatures(crossfadeSeconds: 11),
        const AudioFeatures(fadeMilliseconds: 2500),
        const AudioFeatures(bandGains: [16]),
        AudioFeatures(bandGains: [double.nan]),
      ]) {
        await expectLater(
          store.setAudioFeatures(invalid),
          throwsFormatException,
        );
      }
      expect(store.data.audioFeatures.crossfadeSeconds, 0);
      store.dispose();
    },
  );
}
