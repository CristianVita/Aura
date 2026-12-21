import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';

// Membership follows source instances through skips, moves and removals.
// A playlist containing the same tracks is still a separate queue.
final _album = Expando<Object>();

void markAlbumSources(List<AudioSource> sources) {
  final group = Object();
  for (final source in sources) {
    _album[source] = group;
  }
}

bool isAlbumQueue(SequenceState state) {
  final sequence = state.sequence;
  if (sequence.isEmpty) return false;
  final group = _album[sequence.first];
  return group != null && sequence.every((s) => identical(_album[s], group));
}

({int position, int total})? albumProgress(SequenceState state) {
  final index = state.currentIndex;
  final total = state.sequence.length;
  if (index == null || total < 2 || !isAlbumQueue(state)) return null;
  final offset = state.shuffleModeEnabled
      ? state.shuffleIndices.indexOf(index)
      : index;
  if (offset < 0 || offset >= total) return null;
  return (position: offset + 1, total: total);
}

int _milliseconds(IndexedAudioSource source) {
  final measured = source.duration?.inMilliseconds ?? 0;
  if (measured > 0) return measured;
  final tag = source.tag;
  return tag is MediaItem ? tag.duration?.inMilliseconds ?? 0 : 0;
}

/// Sum the tail once per sequence change, never on a position tick.
class AlbumTime {
  const AlbumTime._(
    this.currentMs,
    this.tailMs,
    this.overlapMs,
    this.futureFadeMs,
  );
  final int currentMs, tailMs, overlapMs, futureFadeMs;

  static AlbumTime? from(SequenceState state, {required int crossfadeSeconds}) {
    final progress = albumProgress(state);
    if (progress == null || state.loopMode == LoopMode.one) return null;
    final order = state.effectiveSequence;
    final current = _milliseconds(order[progress.position - 1]);
    final fade = crossfadeSeconds * 1000;
    var tail = 0, overlap = 0, futureFade = 0, previous = 0;
    for (var i = progress.position; i < order.length; i++) {
      final ms = _milliseconds(order[i]);
      if (ms <= 0) return null;
      tail += ms;
      // Match the decoder's minimum length for both sides of a fade.
      if (ms >= 2 * fade) {
        if (i == progress.position) {
          overlap = fade;
        } else if (previous >= 2 * fade) {
          futureFade += fade;
        }
      }
      previous = ms;
    }
    return AlbumTime._(current, tail, overlap, futureFade);
  }

  int? secondsLeft(Duration position, {Duration? duration, double speed = 1}) {
    final measured = duration?.inMilliseconds ?? 0;
    final length = measured > 0 ? measured : currentMs;
    if (length <= 0 || !speed.isFinite || speed <= 0) return null;
    final rest = length - position.inMilliseconds.clamp(0, length);
    final fade = length >= 2 * overlapMs ? overlapMs : 0;
    final current = (rest / speed - fade).clamp(0, double.infinity);
    final future = (tailMs / speed - futureFadeMs).clamp(0, double.infinity);
    return ((current + future) / 1000).ceil();
  }
}
