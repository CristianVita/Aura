import 'dart:async';

import 'package:flutter/widgets.dart';

import 'audio_track.dart';
import 'download_network_policy.dart';
import 'offline_storage.dart';
import 'saved_music.dart';

/// Reconciles local Aura favorites with permanent offline copies.
class FavoriteDownloads with WidgetsBindingObserver {
  FavoriteDownloads({
    required this.saved,
    required this.offline,
    required this.policy,
    required this.loadTracks,
  }) {
    final binding = WidgetsBinding.instance;
    _foreground =
        binding.lifecycleState == null ||
        binding.lifecycleState == AppLifecycleState.resumed;
    binding.addObserver(this);
    saved.addListener(_select);
    policy.addListener(_select);
    _wasMoving = offline.moving;
    offline.addListener(_storageChanged);
    unawaited(policy.load());
    _select();
  }

  final SavedMusicStore saved;
  final OfflineStorage offline;
  final DownloadNetworkPolicy policy;
  final Future<List<AudioTrack>> Function() loadTracks;
  final _pending = <String>{};
  Set<String> _selected = {};
  StreamSubscription<bool>? _network;
  bool _foreground = true, _disposed = false, _running = false;
  bool _recheck = false;
  late bool _wasMoving;

  bool get _enabled => !_disposed && saved.ready && policy.autoFavorites;
  bool get _canRun => _enabled && _foreground && !offline.moving;

  void _storageChanged() {
    final wasMoving = _wasMoving;
    _wasMoving = offline.moving;
    if (wasMoving && !_wasMoving) unawaited(_drain());
  }

  void _select() {
    if (!_enabled) {
      _selected = {};
      _pending.clear();
      unawaited(_network?.cancel());
      _network = null;
      return;
    }
    _network ??= policy.changes.listen((allowed) {
      if (allowed) unawaited(_drain());
    });
    final current = saved.data.favorites.where((uri) {
      final parsed = Uri.tryParse(uri);
      return parsed?.scheme == 'aura' && parsed?.host == 'navidrome';
    }).toSet();
    _pending.removeWhere((uri) => !current.contains(uri));
    _pending.addAll(current.difference(_selected));
    _selected = current;
    unawaited(_drain());
  }

  Future<void> _drain() async {
    if (!_canRun || _pending.isEmpty) return;
    if (_running) {
      _recheck = true;
      return;
    }
    _running = true;
    try {
      while (_canRun && _pending.isNotEmpty && await policy.allowed()) {
        final batch = _pending.toList();
        final tracks = {
          for (final track in await loadTracks()) track.uri: track,
        };
        for (final uri in batch) {
          if (!_canRun) return;
          if (!_pending.contains(uri)) continue;
          final track = tracks[uri];
          try {
            if (track != null && !await offline.hasRecord(uri)) {
              if (!_canRun || !_pending.contains(uri)) continue;
              await offline.download(track);
            }
          } on DownloadNetworkException {
            return;
          } catch (_) {
            // A failed item can be retried on the next launch or manually.
          }
          _pending.remove(uri);
        }
      }
    } catch (_) {
      // If the server catalog is unavailable, keep the pending selection.
    } finally {
      _running = false;
      if (_recheck) {
        _recheck = false;
        unawaited(_drain());
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) unawaited(_drain());
  }

  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    saved.removeListener(_select);
    policy.removeListener(_select);
    offline.removeListener(_storageChanged);
    unawaited(_network?.cancel());
  }
}
