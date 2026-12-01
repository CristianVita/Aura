import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';

import 'cached_playback_source.dart';

/// Keeps at most one speculative transfer in flight when the next track changes.
class PlaybackPrefetch {
  PlaybackPrefetch({
    Future<List<ConnectivityResult>> Function()? connection,
    Stream<List<ConnectivityResult>>? changes,
  }) : _connection = connection ?? Connectivity().checkConnectivity,
       _changes = changes ?? Connectivity().onConnectivityChanged;

  final Future<List<ConnectivityResult>> Function() _connection;
  final Stream<List<ConnectivityResult>> _changes;
  CachedPlaybackSource? _next;
  int _revision = 0;
  bool _running = false;
  Completer<void>? _cancel;

  void select(CachedPlaybackSource? source) {
    if (identical(_next, source)) return;
    _next = source;
    _revision++;
    _cancelTransfer();
    unawaited(_run());
  }

  void _cancelTransfer() {
    final cancel = _cancel;
    if (cancel != null && !cancel.isCompleted) cancel.complete();
  }

  static bool _isWifi(List<ConnectivityResult> state) =>
      state.isNotEmpty &&
      state.every((item) => item == ConnectivityResult.wifi);

  Future<void> _run() async {
    if (_running) return;
    _running = true;
    try {
      while (_next != null) {
        final source = _next!;
        final revision = _revision;
        final cancelled = _cancel = Completer<void>();
        StreamSubscription<List<ConnectivityResult>>? network;
        try {
          network = _changes.listen((state) {
            if (!_isWifi(state)) _cancelTransfer();
          }, onError: (Object _) => _cancelTransfer());
          final state = await _connection().timeout(const Duration(seconds: 2));
          if (_isWifi(state) && !cancelled.isCompleted) {
            await source.prefetch(cancelled);
          }
        } catch (_) {
          // A speculative download must never interrupt playback.
        } finally {
          _cancelTransfer();
          await network?.cancel().catchError((Object _) {});
          _cancel = null;
        }
        if (_revision == revision) return;
      }
    } finally {
      _running = false;
    }
  }
}
