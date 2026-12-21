import 'package:flutter/material.dart';

import 'app_strings.dart';
import 'audio_track.dart';
import 'download_network_policy.dart';
import 'offline_storage.dart';

enum _Result { saved, inQueue, failed, blocked }

Future<_Result> _recover(
  AudioTrack track,
  OfflineStorage store,
  OfflineRemovalState Function(String) removalState,
) async {
  bool canReplace() => removalState(track.uri) == OfflineRemovalState.available;
  try {
    if (await store.localUri(track.uri) != null) return _Result.saved;
    if (!canReplace()) return _Result.inQueue;
    if (store.busy(track.uri) || !await store.hasRecord(track.uri)) {
      return _Result.failed;
    }
    await store.redownload(track, canReplace: canReplace);
    return _Result.saved;
  } on DownloadNetworkException {
    return _Result.blocked;
  } catch (_) {
    return canReplace() ? _Result.failed : _Result.inQueue;
  }
}

class OfflineRecoveryDialog extends StatefulWidget {
  const OfflineRecoveryDialog({
    super.key,
    required this.tracks,
    required this.store,
    required this.removalState,
    required this.onRecovered,
  });
  final List<AudioTrack> tracks;
  final OfflineStorage store;
  final OfflineRemovalState Function(String) removalState;
  final ValueChanged<String> onRecovered;

  @override
  State<OfflineRecoveryDialog> createState() => _OfflineRecoveryDialogState();
}

class _OfflineRecoveryDialogState extends State<OfflineRecoveryDialog> {
  final _results = <String, _Result>{};
  bool _running = false, _stopping = false;
  String? _current;

  Future<void> _start() async {
    if (_running) return;
    setState(() {
      _running = true;
      _stopping = false;
      _results.removeWhere((_, result) => result != _Result.saved);
    });
    for (final track in widget.tracks) {
      if (_stopping) break;
      if (_results[track.uri] == _Result.saved) continue;
      setState(() => _current = track.uri);
      final result = await _recover(track, widget.store, widget.removalState);
      if (!mounted) return;
      _results[track.uri] = result;
      if (result == _Result.saved) widget.onRecovered(track.uri);
      if (result == _Result.blocked) break;
    }
    setState(() {
      _running = false;
      _current = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = context.appStrings;
    final saved = _results.values.where((r) => r == _Result.saved).length;
    final complete = saved == widget.tracks.length;
    return PopScope(
      canPop: !_running,
      child: AlertDialog(
        title: Text(complete ? s.offlineSaved : s.offlineUnavailableCopies),
        content: SizedBox(
          width: 420,
          child: ListView(
            shrinkWrap: true,
            children: [
              if (_running) ...[
                const LinearProgressIndicator(),
                Text(
                  _stopping
                      ? s.offlineAlbumStopping
                      : '${s.offlineAlbumProgress} · ${_results.length} / ${widget.tracks.length}',
                ),
              ] else if (_results.containsValue(_Result.blocked))
                Text(s.offlineNetworkBlocked)
              else if (_stopping && !complete)
                Text(s.offlineAlbumStopped)
              else if (!complete)
                Text(s.offlineNetworkNotice),
              const SizedBox(height: 8),
              for (final track in widget.tracks)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(track.displayTitle),
                  subtitle: Text(
                    [
                      if (track.artist.isNotEmpty) track.artist,
                      if (track.album.isNotEmpty) track.album,
                      if (_results[track.uri] == _Result.inQueue)
                        s.offlineInQueue,
                      if (_results[track.uri] == _Result.failed) s.offlineError,
                    ].join(' · '),
                  ),
                  trailing: _current == track.uri
                      ? const Icon(Icons.downloading_rounded)
                      : switch (_results[track.uri]) {
                          _Result.saved => Icon(
                            Icons.download_done_rounded,
                            semanticLabel: s.offlineSaved,
                          ),
                          _Result.failed ||
                          _Result.blocked ||
                          _Result.inQueue => Icon(
                            Icons.error_outline,
                            semanticLabel: s.offlineAlbumFailed,
                          ),
                          null => null,
                        },
                ),
            ],
          ),
        ),
        actions: [
          if (_running)
            TextButton(
              onPressed: _stopping
                  ? null
                  : () => setState(() => _stopping = true),
              child: Text(s.uiCancel228),
            )
          else ...[
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(s.uiClose),
            ),
            if (!complete)
              FilledButton(
                key: const ValueKey('offline-recover'),
                onPressed: _start,
                child: Text(
                  _results.isEmpty ? s.offlineRedownload : s.uiTryAgain,
                ),
              ),
          ],
        ],
      ),
    );
  }
}
