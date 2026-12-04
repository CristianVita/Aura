import 'package:just_audio/just_audio.dart';

import 'audio_library.dart';
import 'audio_track.dart';
import 'cached_playback_source.dart';
import 'navidrome.dart';
import 'playback_cache.dart';

Future<void> editQueuePreservingCurrent(
  AudioPlayer player,
  Future<void> Function() change,
) async {
  final current = player.sequenceState.currentSource;
  final position = player.position;
  // An ended playlist can still have playing=true. Keep an edit from
  // advancing it when the native timeline becomes playable again.
  if (player.processingState == ProcessingState.completed) {
    await player.pause();
  }
  await change();
  final index = current == null ? -1 : player.sequence.indexOf(current);
  if (index >= 0 && !identical(player.sequenceState.currentSource, current)) {
    await player.seek(position, index: index);
  }
}

Future<AudioSource> sourceForCrossfade(
  IndexedAudioSource queued,
  AudioTrack track,
) async {
  // Two players need separate source instances, but must use the same stream.
  if (queued is UriAudioSource) {
    return AudioSource.uri(
      queued.uri,
      headers: queued.headers,
      tag: queued.tag,
    );
  }
  return sourceForTrack(track);
}

Future<AudioSource> sourceForTrack(
  AudioTrack track, {
  AudioLibrary library = const AudioLibrary(),
  PlaybackCache? cache,
  NavidromeStreamQuality quality = const NavidromeStreamQuality.original(),
}) async {
  var uri = Uri.parse(track.uri);
  if (uri.scheme == 'aura') {
    final activeCache = cache ?? playbackCache;
    if (quality.maxBitRateKbps == null) await activeCache.load();
    // Until cache keys include stream quality, limited streams bypass it.
    if (quality.maxBitRateKbps == null &&
        activeCache.enabled &&
        uri.host == 'navidrome' &&
        uri.pathSegments.length == 2) {
      final downloads = library.offlineStore ?? AudioLibrary.offline;
      if (!await downloads.hasRecord(track.uri)) {
        return CachedPlaybackSource(
          trackUri: track.uri,
          cache: activeCache,
          tag: track.toMediaItem(),
          resolve: () async => Uri.parse(
            (await library.invokeMethod<String>('resolvePlaybackUri', {
              'uri': track.uri,
            }))!,
          ),
        );
      }
    }
    uri = Uri.parse(
      (await library.invokeMethod<String>('resolvePlaybackUri', {
        'uri': track.uri,
        'quality': quality,
      }))!,
    );
  }
  return AudioSource.uri(uri, tag: track.toMediaItem());
}
