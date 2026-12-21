import 'app_language.dart';

import 'dart:async';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';

import 'audio_features.dart';
import 'audio_library.dart';
import 'audio_sources.dart';
import 'album_progress.dart';
import 'audio_track.dart';
import 'cached_playback_source.dart';
import 'car_media_catalog.dart';
import 'communication_pause.dart';
import 'offline_storage.dart';
import 'playback_cache.dart';
import 'queue_removal.dart';
import 'playback_prefetch.dart';
import 'replay_gain.dart';
import 'replay_gain_reader.dart';
import 'saved_music.dart';
import 'stream_quality_policy.dart';

AudioSessionConfiguration musicSessionConfiguration({
  required bool isAndroid,
  required bool pauseWhenDucked,
}) {
  const music = AudioSessionConfiguration.music();
  return isAndroid && pauseWhenDucked
      ? music.copyWith(androidWillPauseWhenDucked: true)
      : music;
}

MediaControl localizedMediaControl(MediaControl control) {
  final strings = AppText.current;
  return control.copyWith(
    label: switch (control.action) {
      MediaAction.play => strings.previewButton,
      MediaAction.pause => strings.uiPause,
      MediaAction.stop => strings.mediaStop,
      MediaAction.skipToPrevious => strings.uiPreviousTrack,
      MediaAction.skipToNext => strings.uiNextTrack,
      MediaAction.rewind => strings.mediaSeekBack,
      MediaAction.fastForward => strings.mediaSeekForward,
      _ => control.label,
    },
  );
}

/// The main queue remains authoritative; the second decoder renders the head
/// of the next track during an overlap and hands it back at the same position.
class AuraAudioRuntime {
  AuraAudioRuntime(this.store, {bool? android})
    : isAndroid =
          android ??
          (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    equalizer = isAndroid ? AndroidEqualizer() : null;
    player = AudioPlayer(
      audioPipeline: AudioPipeline(androidAudioEffects: [?equalizer]),
    );
    _subscriptions.add(
      player.positionDiscontinuityStream.listen(_discontinuity),
    );
    _subscriptions.add(
      player.playerStateStream.listen((state) {
        _syncTicker();
        _syncPrefetch();
        if (!state.playing ||
            (!(_handoff) &&
                state.processingState == ProcessingState.buffering)) {
          unawaited(cancelTransition());
        }
        if (state.processingState == ProcessingState.ready) {
          unawaited(_restoreEffects());
        }
      }),
    );
    _subscriptions.add(
      player.speedStream.listen((speed) {
        if (_overlapping) unawaited(_incoming?.setSpeed(speed));
      }),
    );
    _subscriptions.add(
      player.sequenceStateStream.listen((_) {
        _syncPrefetch();
        if (features.replayGainMode != ReplayGainMode.off) {
          _primeReplayGain();
          unawaited(refreshOutputGain());
        }
      }),
    );
    playbackCache.addListener(_syncPrefetch);
    store.addListener(_preferencesChanged);
    _syncTicker();
  }
  final SavedMusicStore store;
  final bool isAndroid;
  final StreamQualityPolicy _qualityPolicy = StreamQualityPolicy();
  final _prefetch = PlaybackPrefetch();
  final _sourceGains = Expando<ReplayGain>();
  final _gainReads = Expando<Future<void>>();
  late final AudioPlayer player;
  late final AndroidEqualizer? equalizer;
  AudioPlayer? _incoming;
  AuraMediaHandler? _handler;
  CommunicationPause? _communicationPause;
  StreamSubscription<dynamic>? _windowsFocus;
  Future<void> _queueLoad = Future.value();
  bool _removingDownload = false;
  AndroidEqualizer? _incomingEqualizer;
  final _subscriptions = <StreamSubscription<dynamic>>[];
  Timer? _ticker;
  IndexedAudioSource? _outgoingSource;
  IndexedAudioSource? _incomingSource;
  int? _targetIndex;
  String? _targetUri;
  String? _preparingUri;
  bool _preparing = false,
      _overlapping = false,
      _handoff = false,
      _tickBusy = false,
      _disposed = false;
  int _generation = 0, _fadeGeneration = 0;
  String? _effectsKey;
  bool _effectsBusy = false;
  Completer<void>? _effectsCompletion;
  double _lastPrimaryGain = -1;
  bool Function()? allowCrossfade;
  bool get incomingPlaying => _incoming?.playing ?? false;
  bool get transitioning => _overlapping || _handoff;
  AudioFeatures get features => store.data.audioFeatures;

  Future<List<AudioSource>> sourcesForQueue(List<AudioTrack> tracks) async {
    final quality = await _qualityPolicy.select(features);
    return Future.wait(
      tracks.map((track) => sourceForTrack(track, quality: quality)),
    );
  }

  Future<void> loadQueue(
    List<AudioTrack> tracks,
    int index, {
    bool album = false,
  }) {
    _cancelCommunicationResume();
    return runQueueOperation(() async {
      await player.pause();
      final sources = await sourcesForQueue(tracks);
      if (album) markAlbumSources(sources);
      await player.setAudioSources(
        sources,
        shuffleOrder: QueueShuffleOrder(),
        initialIndex: index,
        initialPosition: Duration.zero,
      );
    });
  }

  Future<T> runQueueOperation<T>(Future<T> Function() change) {
    final next = _queueLoad.then((_) => change());
    _queueLoad = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  Future<void> loadOfflineTrack(
    AudioTrack track,
    Future<Uri?> Function() resolve,
  ) {
    _cancelCommunicationResume();
    return runQueueOperation(() async {
      final local = await resolve();
      if (local == null) throw StateError('Offline file unavailable');
      await player.pause();
      await player.setAudioSource(
        AudioSource.uri(local, tag: track.toMediaItem()),
      );
    });
  }

  /// Only verified local files enter this queue, even when streaming is possible.
  /// Returns the skipped tracks so the user can choose whether to recover them.
  Future<List<AudioTrack>> loadOfflineAlbum(
    List<AudioTrack> tracks,
    OfflineStorage downloads,
  ) {
    return runQueueOperation(() async {
      final sources = <AudioSource>[];
      final skipped = <AudioTrack>[];
      for (final track in tracks) {
        final local = await downloads.localUri(track.uri);
        if (local == null || !local.isScheme('file')) {
          skipped.add(track);
          continue;
        }
        sources.add(AudioSource.uri(local, tag: track.toMediaItem()));
      }
      if (sources.isEmpty) return skipped;
      markAlbumSources(sources);
      _cancelCommunicationResume();
      await player.pause();
      if (player.shuffleModeEnabled) await player.setShuffleModeEnabled(false);
      await player.setAudioSources(
        sources,
        shuffleOrder: QueueShuffleOrder(),
        initialIndex: 0,
        initialPosition: Duration.zero,
      );
      return skipped;
    });
  }

  OfflineRemovalState offlineRemovalState(String uri) {
    if (audioTrackOf(player.sequenceState.currentSource)?.uri == uri) {
      return OfflineRemovalState.current;
    }
    return player.sequence.any((source) => audioTrackOf(source)?.uri == uri)
        ? OfflineRemovalState.queued
        : OfflineRemovalState.available;
  }

  Future<bool> removeOfflineDownload(
    String uri, {
    required bool removeFromQueue,
    required Future<void> Function() remove,
  }) => runQueueOperation(() async {
    final state = offlineRemovalState(uri);
    final removesQueueEntries = state == OfflineRemovalState.queued;
    if (state == OfflineRemovalState.current ||
        (removesQueueEntries && (!removeFromQueue || _preparing || _handoff)) ||
        _preparingUri == uri) {
      return false;
    }
    final incoming = _incoming;
    final incomingUsesDownload =
        audioTrackOf(incoming?.sequenceState.currentSource)?.uri == uri;
    _removingDownload = removesQueueEntries || incomingUsesDownload;
    try {
      if ((removesQueueEntries && transitioning) || incomingUsesDownload) {
        await cancelTransition();
      }
      if (incomingUsesDownload) {
        await incoming?.stop();
        await incoming?.clearAudioSources();
      }
      final matches = player.sequence
          .where((source) => audioTrackOf(source)?.uri == uri)
          .toList()
          .reversed;
      for (final source in matches) {
        if (offlineRemovalState(uri) == OfflineRemovalState.current) {
          return false;
        }
        final index = player.sequence.indexOf(source);
        if (index < 0) continue;
        await editQueuePreservingCurrent(
          player,
          () => player.removeAudioSourceAt(index),
        );
      }
      if (offlineRemovalState(uri) != OfflineRemovalState.available) {
        return false;
      }
      await remove();
      return true;
    } finally {
      _removingDownload = false;
    }
  });

  Future<CarMediaCatalog> _loadCarCatalog() async {
    const library = AudioLibrary();
    final rows = await library.invokeListMethod<Object?>('loadDeviceLibrary');
    final folders = (await library.invokeListMethod<String>(
      'loadSourceFolders',
    ))?.toSet();
    final saved = store.data;
    return CarMediaCatalog(
      tracks: (rows ?? const [])
          .whereType<Map<Object?, Object?>>()
          .map(AudioTrack.fromMap)
          .where((track) {
            final uri = Uri.tryParse(track.uri);
            return uri?.scheme == 'content' &&
                uri?.authority == 'media' &&
                (folders == null || folders.contains(track.folder));
          })
          .map(saved.displayTrack),
      favoriteUris: saved.favorites,
      allTracksLabel: AppText.current.landingTracks,
      favoritesLabel: AppText.current.landingFavorites,
    );
  }

  Future<List<MediaItem>> browseCar(
    String parentId, {
    int? page,
    int? pageSize,
  }) async => (await _loadCarCatalog()).browse(
    parentId,
    page: page == -1 ? null : page,
    pageSize: pageSize == -1 ? null : pageSize,
  );

  double get baseVolume => _volumeFor(player.sequenceState.currentSource);

  double _volumeFor(IndexedAudioSource? source, {double? userVolume}) {
    final positive = features.equalizerEnabled && isAndroid
        ? features.bandGains.fold<double>(0, (a, b) => math.max(a, b))
        : 0.0;
    final mode = features.replayGainMode;
    final normalization = mode == ReplayGainMode.off || source == null
        ? 1.0
        : (_sourceGains[source] ?? ReplayGain.absent).multiplier(mode);
    final volume = userVolume ?? store.data.playbackVolume;
    return (volume * math.pow(10, -positive / 20) * normalization).clamp(0, 1);
  }

  Future<void> refreshOutputGain({double? userVolume}) async {
    if (_disposed || transitioning || _fadeGeneration != 0) return;
    await _gain(
      player,
      _volumeFor(player.sequenceState.currentSource, userVolume: userVolume),
    );
  }

  Future<void> _readReplayGain(IndexedAudioSource source) {
    if (_sourceGains[source] != null) return Future.value();
    final pending = _gainReads[source];
    if (pending != null) return pending;
    final tag = audioTrackOf(source)?.replayGain;
    if (tag != null) {
      _sourceGains[source] = tag;
      return Future.value();
    }
    if (source is! UriAudioSource) return Future.value();
    return _gainReads[source] = readLocalReplayGain(source.uri).then((gain) {
      _sourceGains[source] = gain;
      if (!_disposed &&
          features.replayGainMode != ReplayGainMode.off &&
          identical(player.sequenceState.currentSource, source)) {
        unawaited(refreshOutputGain());
      }
    });
  }

  void _primeReplayGain() {
    if (_disposed || features.replayGainMode == ReplayGainMode.off) return;
    final current = player.sequenceState.currentSource;
    if (current != null) unawaited(_readReplayGain(current));
    final next = player.nextIndex;
    if (next != null && next != player.currentIndex) {
      unawaited(_readReplayGain(player.sequence[next]));
    }
  }

  Future<void> applyStoredAudioPreferences() async {
    await cancelTransition();
    await _restoreEffects(reportErrors: true);
    await refreshOutputGain();
  }

  Future<void> initializeService({VoidCallback? onMediaServiceReady}) async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
      if (features.pauseWhenDucked && _windowsFocus == null) {
        final policy = _communicationPause = CommunicationPause(
          isPlaying: () =>
              player.playing &&
              player.processingState != ProcessingState.completed,
          pause: () async {
            _fadeGeneration = 0;
            await Future.wait([cancelTransition(), player.pause()]);
          },
          resume: () => unawaited(player.play().catchError((Object _) {})),
        );
        _windowsFocus =
            const EventChannel(
              'com.example.symphonium_clone/windows_audio_focus',
            ).receiveBroadcastStream().listen(
              (event) => unawaited(
                policy.update(event as bool?).catchError((Object _) {}),
              ),
              onError: (Object _) => unawaited(policy.update(null)),
            );
      }
      return;
    }
    if (kIsWeb ||
        defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS) {
      await AudioService.init<AuraMediaHandler>(
        builder: () => _handler = AuraMediaHandler(this),
        config: AudioServiceConfig(
          androidNotificationChannelId: 'com.example.symphonium_clone.playback',
          androidNotificationChannelName: AppText.current.uiAudioPlayback,
          androidNotificationIcon: 'drawable/ic_stat_audio',
          androidNotificationOngoing: true,
          androidStopForegroundOnPause: true,
        ),
      );
      onMediaServiceReady?.call();
      final session = await AudioSession.instance;
      await session.configure(
        musicSessionConfiguration(
          isAndroid: isAndroid,
          pauseWhenDucked: features.pauseWhenDucked,
        ),
      );
    }
  }

  void _syncTicker() {
    if (_disposed) return;
    if (player.playing && features.crossfadeSeconds > 0) {
      _ticker ??= Timer.periodic(
        const Duration(milliseconds: 50),
        (_) => unawaited(_tick()),
      );
    } else {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  void _preferencesChanged() {
    _syncTicker();
    _primeReplayGain();
    if (features.crossfadeSeconds == 0 && transitioning) {
      unawaited(cancelTransition());
    }
    unawaited(_restoreEffects());
    unawaited(refreshOutputGain());
  }

  void _syncPrefetch() {
    final next = player.nextIndex;
    if (_disposed ||
        !playbackCache.enabled ||
        !playbackCache.prefetchNext ||
        !player.playing ||
        player.processingState != ProcessingState.ready ||
        player.loopMode == LoopMode.one ||
        _preparing ||
        transitioning ||
        next == null ||
        next == player.currentIndex) {
      _prefetch.select(null);
      return;
    }
    final source = player.sequence[next];
    _prefetch.select(source is CachedPlaybackSource ? source : null);
  }

  Future<AndroidEqualizerParameters?> equalizerParameters() async {
    if (equalizer == null || player.processingState == ProcessingState.idle) {
      return null;
    }
    return equalizer!.parameters.timeout(const Duration(seconds: 5));
  }

  Future<void> _applyEqualizer(
    AndroidEqualizer effect,
    AudioFeatures value,
  ) async {
    final parameters = await effect.parameters.timeout(
      const Duration(seconds: 5),
    );
    for (final band in parameters.bands) {
      final gain = band.index < value.bandGains.length
          ? value.bandGains[band.index]
          : 0.0;
      await band.setGain(
        gain.clamp(parameters.minDecibels, parameters.maxDecibels),
      );
    }
    await effect.setEnabled(value.equalizerEnabled);
  }

  Future<void> changeFeatures(AudioFeatures next) async {
    // Validate before touching the decoder or durable settings.
    AudioFeatures.fromJson(next.toJson());
    final previous = features;
    try {
      if (equalizer != null && player.processingState != ProcessingState.idle) {
        await _applyEqualizer(equalizer!, next);
      }
      await store.setAudioFeatures(next);
    } catch (_) {
      if (equalizer != null && player.processingState != ProcessingState.idle) {
        await _applyEqualizer(equalizer!, previous);
      }
      rethrow;
    }
  }

  Future<void> _restoreEffects({bool reportErrors = false}) async {
    if (_disposed ||
        equalizer == null ||
        player.processingState != ProcessingState.ready) {
      return;
    }
    if (_effectsBusy) {
      await _effectsCompletion!.future;
      return _restoreEffects(reportErrors: reportErrors);
    }
    final key = '${features.equalizerEnabled}:${features.bandGains}';
    if (key == _effectsKey) return;
    _effectsBusy = true;
    final completion = _effectsCompletion = Completer<void>();
    var applied = false;
    try {
      await _applyEqualizer(equalizer!, features);
      _effectsKey = key;
      applied = true;
      if (!transitioning && _fadeGeneration == 0) {
        await _gain(player, baseVolume);
      }
    } catch (_) {
      if (reportErrors) rethrow;
    } finally {
      _effectsBusy = false;
      completion.complete();
    }
    if (applied &&
        key != '${features.equalizerEnabled}:${features.bandGains}') {
      await _restoreEffects(reportErrors: reportErrors);
    }
  }

  Future<void> _gain(AudioPlayer target, double gain) async {
    final volume = gain.clamp(0.0, 1.0);
    if (identical(target, player)) {
      if (player.volume == volume && _lastPrimaryGain == volume) {
        return;
      }
      _lastPrimaryGain = volume;
    }
    await target.setVolume(volume);
  }

  Future<void> _tick() async {
    if (_disposed || _tickBusy || _handoff || _removingDownload) return;
    _tickBusy = true;
    try {
      if (allowCrossfade?.call() == false) {
        if (_overlapping || _preparing) {
          await cancelTransition();
        }
        return;
      }
      if (_overlapping) {
        if (!player.playing ||
            player.sequenceState.currentSource != _outgoingSource) {
          return;
        }
        final duration = player.duration;
        if (duration == null) {
          await cancelTransition();
          return;
        }
        final remaining =
            (duration - player.position).inMilliseconds / 1000 / player.speed;
        final progress = (1 - remaining / features.crossfadeSeconds).clamp(
          0.0,
          1.0,
        );
        await _gain(player, baseVolume * math.cos(progress * math.pi / 2));
        if (_overlapping && _incoming != null) {
          await _gain(
            _incoming!,
            _volumeFor(_incomingSource) * math.sin(progress * math.pi / 2),
          );
        }
      } else if (_fadeGeneration == 0) {
        if (_lastPrimaryGain < 0) await _gain(player, baseVolume);
        if (_preparing ||
            features.crossfadeSeconds == 0 ||
            !player.playing ||
            player.processingState != ProcessingState.ready ||
            player.loopMode == LoopMode.one) {
          return;
        }
        final duration = player.duration, next = player.nextIndex;
        if (duration == null ||
            next == null ||
            duration.inSeconds < features.crossfadeSeconds * 2) {
          return;
        }
        final remaining =
            (duration - player.position).inMilliseconds / 1000 / player.speed;
        if (!_removingDownload &&
            remaining <= features.crossfadeSeconds &&
            remaining > .25) {
          unawaited(_prepare(next));
        }
      }
    } catch (_) {
      await cancelTransition();
    } finally {
      _tickBusy = false;
    }
  }

  Future<void> _prepare(int index) async {
    _preparing = true;
    _prefetch.select(null);
    final generation = ++_generation;
    final source = player.sequenceState.currentSource;
    final nextSource = player.sequence[index];
    final track = audioTrackOf(nextSource);
    _preparingUri = track?.uri;
    try {
      if (track == null ||
          (track.durationMs > 0 &&
              track.durationMs < features.crossfadeSeconds * 2000)) {
        return;
      }
      if (_incoming == null) {
        _incomingEqualizer = isAndroid ? AndroidEqualizer() : null;
        _incoming = AudioPlayer(
          handleInterruptions: false,
          handleAudioSessionActivation: false,
          audioPipeline: AudioPipeline(
            androidAudioEffects: [?_incomingEqualizer],
          ),
        );
      }
      await _incoming!.setVolume(0);
      await _incoming!.setSpeed(player.speed);
      await _incoming!.setAudioSource(
        await sourceForCrossfade(nextSource, track),
      );
      if (_incomingEqualizer != null) {
        await _applyEqualizer(_incomingEqualizer!, features);
      }
      if (_disposed ||
          generation != _generation ||
          !player.playing ||
          player.sequenceState.currentSource != source ||
          player.nextIndex != index ||
          player.sequence[index] != nextSource ||
          features.crossfadeSeconds == 0) {
        return;
      }
      _targetIndex = index;
      _targetUri = track.uri;
      _outgoingSource = source;
      _incomingSource = nextSource;
      _overlapping = true;
      unawaited(_incoming!.play().catchError((Object _) => cancelTransition()));
    } catch (_) {
      await cancelTransition();
    } finally {
      _preparing = false;
      _preparingUri = null;
    }
  }

  void _discontinuity(PositionDiscontinuity event) {
    if (_handoff) return;
    // Discontinuity is emitted before just_audio updates currentIndex and
    // sequenceState. Resolve the target from the event, not stale getters.
    final index = event.event.currentIndex;
    final targetSource =
        index != null && index >= 0 && index < player.sequence.length
        ? player.sequence[index]
        : null;
    if (event.reason == PositionDiscontinuityReason.autoAdvance &&
        _overlapping &&
        index == _targetIndex &&
        audioTrackOf(targetSource)?.uri == _targetUri) {
      unawaited(_completeHandoff());
    } else if (_preparing || _overlapping) {
      unawaited(cancelTransition());
    } else if (_fadeGeneration == 0 &&
        targetSource != null &&
        features.replayGainMode != ReplayGainMode.off &&
        !identical(targetSource, player.sequenceState.currentSource)) {
      unawaited(_readReplayGain(targetSource));
      unawaited(_gain(player, _volumeFor(targetSource)));
    }
  }

  Future<void> _completeHandoff() async {
    _handoff = true;
    final generation = _generation;
    final target = _targetIndex;
    try {
      await player.currentIndexStream
          .firstWhere((index) => index == target)
          .timeout(const Duration(seconds: 2));
      if (!player.playing || _incoming == null) return;
      await _gain(player, 0);
      // Seek while the incoming decoder continues rendering, then transfer
      // gain over a short overlap rather than cutting the second decoder.
      await player.seek(_incoming!.position);
      for (var step = 1; step <= 5; step++) {
        if (_disposed || generation != _generation || !player.playing) return;
        await _gain(player, baseVolume * step / 5);
        await _gain(_incoming!, _volumeFor(_incomingSource) * (1 - step / 5));
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    } catch (_) {
      /* Fall back to the authoritative queue. */
    } finally {
      _handoff = false;
      await cancelTransition();
    }
  }

  Future<void> cancelTransition() async {
    _generation++;
    _overlapping = false;
    _outgoingSource = null;
    _incomingSource = null;
    _targetIndex = null;
    _targetUri = null;
    if (_incoming != null) {
      await _incoming!.pause();
      await _incoming!.setVolume(0);
    }
    if (!_disposed && _fadeGeneration == 0) await _gain(player, baseVolume);
  }

  void _cancelCommunicationResume() => _communicationPause?.cancelResume();

  Future<void> play() async {
    _cancelCommunicationResume();
    if (player.processingState == ProcessingState.completed) {
      await player.seek(Duration.zero);
    }
    final source = player.sequenceState.currentSource;
    if (features.replayGainMode != ReplayGainMode.off && source != null) {
      await _readReplayGain(source)
          .timeout(const Duration(milliseconds: 350), onTimeout: () {});
      await refreshOutputGain();
    }
    final milliseconds = features.fadeMilliseconds;
    if (milliseconds == 0) {
      unawaited(player.play().catchError((Object _) {}));
      return;
    }
    final token = ++_fadeGeneration;
    await _gain(player, 0);
    unawaited(player.play().catchError((Object _) {}));
    await _fade(token, milliseconds, true);
  }

  Future<void> pause() async {
    _cancelCommunicationResume();
    await cancelTransition();
    if (!player.playing || features.fadeMilliseconds == 0) {
      await player.pause();
      return;
    }
    final token = ++_fadeGeneration;
    await _fade(token, features.fadeMilliseconds, false);
    if (_fadeGeneration == 0) await player.pause();
    await _gain(player, baseVolume);
  }

  Future<void> _fade(int token, int milliseconds, bool fadeIn) async {
    for (var step = 1; step <= 20; step++) {
      if (_disposed || token != _fadeGeneration) return;
      await _gain(player, baseVolume * (fadeIn ? step / 20 : 1 - step / 20));
      await Future<void>.delayed(Duration(milliseconds: milliseconds ~/ 20));
    }
    if (token == _fadeGeneration) _fadeGeneration = 0;
  }

  Future<void> skip(bool next) async {
    _cancelCommunicationResume();
    await cancelTransition();
    final paused = !player.playing;
    if (next ? player.hasNext : player.hasPrevious) {
      await (next ? player.seekToNext() : player.seekToPrevious());
      if (paused && !features.keepPausedOnSkip) await play();
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    await _windowsFocus?.cancel();
    await _communicationPause?.update(null);
    playbackCache.removeListener(_syncPrefetch);
    _prefetch.select(null);
    _handler?.detachLocale();
    _generation++;
    _fadeGeneration++;
    _ticker?.cancel();
    store.removeListener(_preferencesChanged);
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _incoming?.dispose();
    await player.dispose();
  }
}

class AuraMediaHandler extends BaseAudioHandler {
  AuraMediaHandler(this.runtime) {
    runtime.player.playbackEventStream.listen(
      (_) => _broadcast(),
      onError: (Object _, StackTrace stack) {
        playbackState.add(
          playbackState.value.copyWith(
            processingState: AudioProcessingState.error,
            errorCode: 1,
            errorMessage: AppText.current.uiPlaybackIsUnavailable,
          ),
        );
      },
    );
    runtime.player.playerStateStream.listen((_) => _broadcast());
    runtime.player.sequenceStateStream.listen((_) => _broadcast());
    runtime.store.addListener(_broadcast);
    AppText.changes.addListener(_broadcast);
    _broadcast();
  }
  final AuraAudioRuntime runtime;
  void detachLocale() {
    AppText.changes.removeListener(_broadcast);
    runtime.store.removeListener(_broadcast);
  }

  AudioPlayer get player => runtime.player;
  void _broadcast() {
    final tracks = player.sequence
        .map(audioTrackOf)
        .whereType<AudioTrack>()
        .map((t) => runtime.store.data.displayTrack(t).toMediaItem())
        .toList();
    if (queue.value.length != tracks.length ||
        !listEquals(
          queue.value.map((t) => (t.id, t.title)).toList(),
          tracks.map((t) => (t.id, t.title)).toList(),
        )) {
      queue.add(tracks);
    }
    final currentTrack = audioTrackOf(player.sequenceState.currentSource);
    final current = currentTrack == null
        ? null
        : runtime.store.data.displayTrack(currentTrack).toMediaItem();
    if (current != null) {
      mediaItem.add(
        current.copyWith(duration: player.duration ?? current.duration),
      );
    }
    final controls = <MediaControl>[
      if (runtime.features.seekButtons)
        MediaControl.rewind
      else if (player.hasPrevious)
        MediaControl.skipToPrevious,
      player.playing ? MediaControl.pause : MediaControl.play,
      if (runtime.features.seekButtons)
        MediaControl.fastForward
      else if (player.hasNext)
        MediaControl.skipToNext,
      if (runtime.features.showStop) MediaControl.stop,
    ];
    playbackState.add(
      playbackState.value.copyWith(
        controls: controls.map(localizedMediaControl).toList(growable: false),
        androidCompactActionIndices: List.generate(
          math.min(3, controls.length),
          (index) => index,
        ),
        systemActions: {
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
          MediaAction.setRepeatMode,
          MediaAction.setShuffleMode,
          if (runtime.isAndroid) MediaAction.playFromMediaId,
        },
        processingState: switch (player.processingState) {
          ProcessingState.idle => AudioProcessingState.idle,
          ProcessingState.loading => AudioProcessingState.loading,
          ProcessingState.buffering => AudioProcessingState.buffering,
          ProcessingState.ready => AudioProcessingState.ready,
          ProcessingState.completed => AudioProcessingState.completed,
        },
        playing:
            player.playing &&
            player.processingState != ProcessingState.completed,
        updatePosition: player.position,
        bufferedPosition: player.bufferedPosition,
        speed: player.speed,
        queueIndex: player.currentIndex,
        repeatMode: switch (player.loopMode) {
          LoopMode.off => AudioServiceRepeatMode.none,
          LoopMode.one => AudioServiceRepeatMode.one,
          LoopMode.all => AudioServiceRepeatMode.all,
        },
        shuffleMode: player.shuffleModeEnabled
            ? AudioServiceShuffleMode.all
            : AudioServiceShuffleMode.none,
      ),
    );
  }

  @override
  Future<void> play() => runtime.play();
  @override
  Future<void> playFromMediaId(
    String mediaId, [
    Map<String, dynamic>? extras,
  ]) async {
    if (!runtime.isAndroid ||
        !mediaId.startsWith('track:') ||
        mediaId.length != 70) {
      return;
    }
    try {
      final track = (await runtime._loadCarCatalog()).trackForId(mediaId);
      if (track != null) {
        await runtime.loadQueue([track], 0);
        await runtime.play();
        return;
      }
    } catch (_) {
      // Report a localized error without forwarding source details to the host.
    }
    playbackState.add(
      playbackState.value.copyWith(
        processingState: AudioProcessingState.error,
        errorCode: 1,
        errorMessage: AppText.current.uiPlaybackIsUnavailable,
      ),
    );
  }

  @override
  Future<void> pause() => runtime.pause();
  @override
  Future<void> stop() async {
    await runtime.cancelTransition();
    await player.stop();
    await super.stop();
  }

  @override
  Future<void> seek(Duration position) async {
    await runtime.cancelTransition();
    await player.seek(position);
  }

  @override
  Future<void> skipToNext() => runtime.skip(true);
  @override
  Future<void> skipToPrevious() => runtime.skip(false);
  @override
  Future<void> skipToQueueItem(int index) async {
    if (index < 0 || index >= player.sequence.length) return;
    await runtime.cancelTransition();
    await player.seek(Duration.zero, index: index);
  }

  Future<void> _relative(int seconds) => seek(
    Duration(
      milliseconds: (player.position.inMilliseconds + seconds * 1000).clamp(
        0,
        player.duration?.inMilliseconds ?? 0,
      ),
    ),
  );
  @override
  Future<void> fastForward() => _relative(10);
  @override
  Future<void> rewind() => _relative(-10);
  @override
  Future<void> click([MediaButton button = MediaButton.media]) async {
    if (button == MediaButton.media) {
      if (player.playing) {
        await pause();
      } else {
        await play();
      }
    } else if (runtime.features.headsetSeek) {
      if (button == MediaButton.next) {
        await fastForward();
      } else {
        await rewind();
      }
    } else {
      if (button == MediaButton.next) {
        await skipToNext();
      } else {
        await skipToPrevious();
      }
    }
  }

  @override
  Future<void> setSpeed(double speed) => player.setSpeed(speed);
  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) =>
      player.setLoopMode(switch (repeatMode) {
        AudioServiceRepeatMode.one => LoopMode.one,
        AudioServiceRepeatMode.all ||
        AudioServiceRepeatMode.group => LoopMode.all,
        _ => LoopMode.off,
      });
  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    if (shuffleMode != AudioServiceShuffleMode.none) await player.shuffle();
    await player.setShuffleModeEnabled(
      shuffleMode != AudioServiceShuffleMode.none,
    );
  }
}
