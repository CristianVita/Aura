import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import 'audio_sources.dart';

/// just_audio normally inserts at a random shuffled position. An immediate
/// reinsertion at the removed index must instead recover its previous slot.
class QueueShuffleOrder extends DefaultShuffleOrder {
  int? _removed, _slot;

  @override
  void removeRange(int start, int end) {
    _removed = end == start + 1 ? start : null;
    _slot = indices.indexOf(start);
    super.removeRange(start, end);
  }

  @override
  void insert(int index, int count) {
    final slot = _slot;
    final restore = count == 1 && index == _removed;
    _removed = null;
    super.insert(index, count);
    if (restore && slot != null && slot >= 0 && slot < indices.length) {
      indices.remove(index);
      indices.insert(slot, index);
    }
  }

  @override
  void shuffle({int? initialIndex}) {
    _removed = null;
    super.shuffle(initialIndex: initialIndex);
  }

  @override
  void clear() {
    _removed = null;
    super.clear();
  }
}

/// One undo window per player, also when the sheet closes and reopens.
class QueueRemoval extends ChangeNotifier {
  QueueRemoval._(this.player);
  static final _instances = Expando<QueueRemoval>();
  static QueueRemoval of(AudioPlayer player) =>
      _instances[player] ??= QueueRemoval._(player);

  final AudioPlayer player;
  static const window = Duration(seconds: 8);
  Timer? _timer;
  IndexedAudioSource? _source;
  List<IndexedAudioSource> _snapshot = const [];
  int _index = 0;
  bool deferred = false;
  String title = '';
  bool failed = false;

  bool get available =>
      _source != null && listEquals(_snapshot, player.sequence);

  void _reset() {
    _timer?.cancel();
    _source = null;
    _snapshot = const [];
    deferred = false;
    failed = false;
  }

  Future<void> remove(IndexedAudioSource source, String displayTitle) async {
    if (deferred && available) return;
    final index = player.sequence.indexOf(source);
    if (index < 0) return;
    _reset();
    final pending = identical(player.sequenceState.currentSource, source);
    final remaining = List<IndexedAudioSource>.of(player.sequence);
    if (!pending) {
      remaining.removeAt(index);
      await editQueuePreservingCurrent(
        player,
        () => player.removeAudioSourceAt(index),
      );
    }
    if (!listEquals(remaining, player.sequence)) return;
    _source = source;
    _index = index;
    _snapshot = remaining;
    deferred = pending;
    title = displayTitle;
    _timer = Timer(window, _expire);
    notifyListeners();
  }

  Future<void> undo() async {
    if (!available) return;
    final source = _source!;
    final insert = !deferred;
    final index = _index;
    _reset();
    notifyListeners();
    if (insert) {
      await editQueuePreservingCurrent(
        player,
        () => player.insertAudioSource(index, source),
      );
    }
  }

  Future<void> _expire() async {
    final commit = deferred && available;
    final source = _source;
    final index = _index;
    _reset();
    notifyListeners();
    if (!commit) return;
    try {
      if (player.sequence.length == 1) {
        await player.stop();
        if (player.sequence.length == 1 &&
            identical(player.sequence.single, source)) {
          await player.clearAudioSources();
        }
      } else {
        await editQueuePreservingCurrent(
          player,
          () => player.removeAudioSourceAt(index),
        );
      }
    } catch (_) {
      failed = true;
      notifyListeners();
    }
  }
}
