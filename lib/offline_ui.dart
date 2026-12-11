import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

import 'app_strings.dart';
import 'audio_track.dart';
import 'offline_storage.dart';
import 'download_network_policy.dart';
import 'audio_library.dart';
import 'background_downloads_ui.dart';
import 'library_preferences.dart';
import 'saved_music.dart';
import 'saved_music_ui.dart';

typedef OfflineDelete = Future<bool> Function(
  String uri, {
  required bool removeFromQueue,
});

const _offlineUndoDuration = Duration(seconds: 8);

class OfflineTrackAction extends StatefulWidget {
  const OfflineTrackAction({
    super.key,
    required this.store,
    required this.track,
    this.onChanged,
    this.removalState,
    this.delete,
    this.onRemove,
    this.iconOnly = false,
  });
  final OfflineStorage store;
  final AudioTrack track;
  final VoidCallback? onChanged;
  final OfflineRemovalState Function(String)? removalState;
  final OfflineDelete? delete;
  final ValueChanged<bool>? onRemove;
  final bool iconOnly;

  @override
  State<OfflineTrackAction> createState() => _OfflineTrackActionState();
}

class _OfflineTrackActionState extends State<OfflineTrackAction> {
  Timer? _undoTimer;
  bool _deleting = false;
  String? _removalError;

  @override
  void dispose() {
    _undoTimer?.cancel();
    super.dispose();
  }

  void _scheduleRemoval(bool removeFromQueue) {
    if (_undoTimer != null || _deleting) return;
    final OfflineTrackAction action = widget;
    final strings = context.appStrings;
    setState(() {
      _removalError = null;
      _undoTimer = Timer(_offlineUndoDuration, () async {
        setState(() {
          _undoTimer = null;
          _deleting = true;
        });
        String? error;
        try {
          final deleted = await _deleteDownload(
            action.store,
            action.track.uri,
            action.removalState!,
            action.delete,
            removeFromQueue: removeFromQueue,
          );
          if (deleted) {
            action.onChanged?.call();
          } else {
            error = strings.offlineInQueue;
          }
        } catch (_) {
          error = strings.offlineError;
        }
        if (mounted) {
          setState(() {
            _deleting = false;
            _removalError = error;
          });
        }
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final OfflineTrackAction(
      :store,
      :track,
      :onChanged,
      :removalState,
      :delete,
      :onRemove,
      :iconOnly,
    ) = widget;
    if (_undoTimer != null) {
      final colors = Theme.of(context).colorScheme;
      return Material(
        color: colors.inverseSurface,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: _OfflineRemovalNotice(
            track: track,
            color: colors.onInverseSurface,
            showUndoLabel: true,
            onUndo: () => setState(() {
              _undoTimer?.cancel();
              _undoTimer = null;
            }),
          ),
        ),
      );
    }
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) => FutureBuilder<bool>(
        future: store.hasRecord(track.uri),
        builder: (context, snapshot) {
          final busy =
              _deleting ||
              store.busy(track.uri) ||
              snapshot.connectionState != ConnectionState.done;
          final saved = snapshot.data == true;
          final VoidCallback? onPressed = busy
              ? null
              : () async {
                  var removeFromQueue = false;
                  if (saved) {
                    final state = removalState?.call(track.uri);
                    if (state == null ||
                        state == OfflineRemovalState.current ||
                        (state == OfflineRemovalState.queued &&
                            delete == null)) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(context.appStrings.offlineInQueue),
                        ),
                      );
                      return;
                    }
                    if (state == OfflineRemovalState.queued) {
                      final strings = context.appStrings;
                      final confirmed = await showDialog<bool>(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: Text(strings.offlineRemove),
                          content: Text(strings.offlineRemoveQueuedNotice),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: Text(strings.uiCancel),
                            ),
                            FilledButton(
                              key: const ValueKey(
                                'offline-remove-queued-confirm',
                              ),
                              onPressed: () => Navigator.pop(context, true),
                              child: Text(strings.offlineRemove),
                            ),
                          ],
                        ),
                      );
                      if (confirmed != true || !context.mounted) return;
                      removeFromQueue = true;
                    }
                    (onRemove ?? _scheduleRemoval)(removeFromQueue);
                    return;
                  }
                  if (!saved) {
                    final confirmed = await showDialog<String>(
                      context: context,
                      builder: (dialogContext) => AlertDialog(
                        title: Text(context.appStrings.offlineDownload),
                        content: SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(context.appStrings.offlineNetworkNotice),
                              if (!kIsWeb &&
                                  defaultTargetPlatform ==
                                      TargetPlatform.android &&
                                  identical(store, AudioLibrary.offline)) ...[
                                const SizedBox(height: 12),
                                Text(context.appStrings.backgroundNotice),
                              ],
                            ],
                          ),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(dialogContext),
                            child: Text(context.appStrings.uiCancel),
                          ),
                          if (!kIsWeb &&
                              defaultTargetPlatform == TargetPlatform.android &&
                              identical(store, AudioLibrary.offline))
                            TextButton(
                              key: const ValueKey('offline-track-background'),
                              onPressed: () =>
                                  Navigator.pop(dialogContext, 'background'),
                              child: Text(context.appStrings.backgroundButton),
                            ),
                          FilledButton(
                            key: const ValueKey('offline-download-confirm'),
                            onPressed: () =>
                                Navigator.pop(dialogContext, 'foreground'),
                            child: Text(context.appStrings.offlineDownload),
                          ),
                        ],
                      ),
                    );
                    if (confirmed == null || !context.mounted) return;
                    if (confirmed == 'background') {
                      await openBackgroundDownloads(context, [track]);
                      onChanged?.call();
                      return;
                    }
                  }
                  try {
                    await store.download(track);
                    onChanged?.call();
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(context.appStrings.offlineSaved),
                        ),
                      );
                    }
                  } on DownloadNetworkException {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            context.appStrings.offlineNetworkBlocked,
                          ),
                        ),
                      );
                    }
                  } catch (_) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(context.appStrings.offlineError),
                        ),
                      );
                    }
                  }
                };
          final label = busy
              ? context.appStrings.offlineWorking
              : saved
              ? context.appStrings.offlineRemove
              : context.appStrings.offlineDownload;
          final icon = saved
              ? Icons.delete_outline_rounded
              : Icons.download_rounded;
          if (iconOnly) {
            return IconButton.filledTonal(
              key: const ValueKey('offline-track-action'),
              tooltip: label,
              icon: Icon(icon),
              onPressed: onPressed,
            );
          }
          final button = TextButton.icon(
            key: const ValueKey('offline-track-action'),
            icon: Icon(icon),
            label: Text(label),
            onPressed: onPressed,
          );
          final removalError = _removalError;
          return removalError == null
              ? button
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    button,
                    Text(removalError, textAlign: TextAlign.center),
                  ],
                );
        },
      ),
    );
  }
}

class _OfflineRemovalNotice extends StatelessWidget {
  const _OfflineRemovalNotice({
    required this.track,
    required this.color,
    required this.onUndo,
    this.showUndoLabel = false,
  });

  final AudioTrack track;
  final Color color;
  final VoidCallback onUndo;
  final bool showUndoLabel;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(Icons.delete_outline_rounded, color: color),
      const SizedBox(width: 12),
      Expanded(
        child: Text(
          '${track.displayTitle}: ${context.appStrings.offlineRemovePending}',
          style: TextStyle(color: color),
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      const SizedBox(width: 8),
      if (showUndoLabel)
        TextButton(
          key: const ValueKey('offline-undo'),
          style: TextButton.styleFrom(foregroundColor: color),
          onPressed: onUndo,
          child: Text(context.appStrings.offlineUndo),
        )
      else
        IconButton.filledTonal(
          key: const ValueKey('offline-undo'),
          tooltip: context.appStrings.offlineUndo,
          icon: const Icon(Icons.undo_rounded),
          onPressed: onUndo,
        ),
    ],
  );
}

Future<bool> _deleteDownload(
  OfflineStorage store,
  String uri,
  OfflineRemovalState Function(String) removalState,
  OfflineDelete? delete, {
  required bool removeFromQueue,
}) async {
  if (delete != null) {
    return delete(uri, removeFromQueue: removeFromQueue);
  }
  if (removalState(uri) != OfflineRemovalState.available) return false;
  await store.remove(uri);
  return true;
}

class OfflineDownloadsScreen extends StatefulWidget {
  const OfflineDownloadsScreen({
    super.key,
    required this.store,
    required this.onPlay,
    required this.removalState,
    this.delete,
    this.playerBar,
  });
  final OfflineStorage store;
  final Future<void> Function(AudioTrack, Future<Uri?> Function()) onPlay;
  final OfflineRemovalState Function(String) removalState;
  final OfflineDelete? delete;
  final Widget? playerBar;
  @override
  State<OfflineDownloadsScreen> createState() => _OfflineDownloadsScreenState();
}

typedef _OfflineCopy = ({AudioTrack track, int? bytes});

int _compareOfflineText(String a, String b) {
  final left = a.trim().toLowerCase();
  final right = b.trim().toLowerCase();
  if (left.isEmpty != right.isEmpty) return left.isEmpty ? 1 : -1;
  return left.compareTo(right);
}

class _OfflineDownloadsScreenState extends State<OfflineDownloadsScreen> {
  late Future<List<_OfflineCopy>> _tracks;
  final Set<String> _pendingRemoval = {};
  final _search = TextEditingController();
  var _sessionSort = OfflineSort.title;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _refresh() {
    _tracks = widget.store.cachedTracks().then(
      (rows) => [
        for (final row in rows)
          (
            track: AudioTrack.fromMap(row),
            bytes: switch (row['length']) {
              int value when value > 0 => value,
              _ => null,
            },
          ),
      ],
    );
  }

  Widget _withSummary(
    BuildContext context,
    List<_OfflineCopy> tracks,
    Widget content,
  ) {
    final totalBytes = tracks.fold<int?>(0, (total, copy) {
      final bytes = copy.bytes;
      return total == null || bytes == null ? null : total + bytes;
    });
    final count = context.appStrings.searchResultCount(tracks.length);
    final summary = totalBytes == null
        ? count
        : '$count · ${context.fileSize(totalBytes)}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Text(
            summary,
            key: const ValueKey('offline-results-summary'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        Expanded(child: content),
      ],
    );
  }

  Future<void> _redownload(AudioTrack track, BuildContext itemContext) async {
    final strings = itemContext.appStrings;
    final messenger = ScaffoldMessenger.of(itemContext);
    bool canReplace() =>
        widget.removalState(track.uri) == OfflineRemovalState.available;
    if (!canReplace()) {
      messenger.showSnackBar(SnackBar(content: Text(strings.offlineInQueue)));
      return;
    }
    final confirmed = await showDialog<bool>(
      context: itemContext,
      builder: (context) => AlertDialog(
        title: Text(strings.offlineRedownload),
        content: Text(strings.offlineRedownloadNotice),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(strings.uiCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(strings.offlineRedownload),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    String message;
    try {
      await widget.store.redownload(track, canReplace: canReplace);
      if (mounted) setState(_refresh);
      message = strings.offlineSaved;
    } on DownloadNetworkException {
      message = strings.offlineNetworkBlocked;
    } catch (_) {
      message = canReplace() ? strings.offlineError : strings.offlineInQueue;
    }
    if (mounted) messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  void _removeWithUndo(
    AudioTrack track,
    BuildContext itemContext, {
    required bool removeFromQueue,
  }) {
    if (_pendingRemoval.contains(track.uri)) return;
    final messenger = ScaffoldMessenger.of(itemContext);
    final strings = context.appStrings;
    setState(() => _pendingRemoval.add(track.uri));
    final notice = messenger.showSnackBar(
      SnackBar(
        content: _OfflineRemovalNotice(
          track: track,
          color: Theme.of(itemContext).colorScheme.onInverseSurface,
          onUndo: () => messenger.hideCurrentSnackBar(
            reason: SnackBarClosedReason.action,
          ),
        ),
        behavior: SnackBarBehavior.floating,
        duration: _offlineUndoDuration,
        persist: false,
      ),
    );
    notice.closed.then((reason) async {
      if (!mounted) return;
      if (reason == SnackBarClosedReason.timeout) {
        try {
          if (!await _deleteDownload(
                widget.store,
                track.uri,
                widget.removalState,
                widget.delete,
                removeFromQueue: removeFromQueue,
              ) &&
              mounted) {
            messenger.showSnackBar(
              SnackBar(content: Text(strings.offlineInQueue)),
            );
          }
        } catch (_) {
          if (mounted) {
            messenger.showSnackBar(
              SnackBar(content: Text(strings.offlineError)),
            );
          }
        }
      }
      if (mounted) {
        setState(() {
          _pendingRemoval.remove(track.uri);
          _refresh();
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final saved = SavedMusicScope.maybeOf(context);
    final sort = saved?.data.libraryPages.offlineSort ?? _sessionSort;
    final strings = context.appStrings;
    String sortLabel(OfflineSort value) => switch (value) {
      OfflineSort.title => strings.uiTitle,
      OfflineSort.artist => strings.uiArtist,
      OfflineSort.album => strings.uiAlbum,
      OfflineSort.size => strings.offlineMediaSize,
    };
    return ScaffoldMessenger(
      child: Scaffold(
        appBar: AppBar(
          title: Text(strings.uiOfflineFiles),
          actions: [
            PopupMenuButton<OfflineSort>(
              key: const ValueKey('offline-sort'),
              icon: const Icon(Icons.sort_rounded),
              tooltip: strings.trackSortLabel,
              enabled: saved?.ready ?? true,
              onSelected: (value) {
                if (value == sort) return;
                if (saved == null) {
                  setState(() => _sessionSort = value);
                } else {
                  unawaited(
                    saveMusicAction(context, () => saved.setOfflineSort(value)),
                  );
                }
              },
              itemBuilder: (context) => [
                for (final value in OfflineSort.values)
                  CheckedPopupMenuItem(
                    checked: sort == value,
                    value: value,
                    child: Text(sortLabel(value)),
                  ),
              ],
            ),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(64),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                key: const ValueKey('offline-search'),
                controller: _search,
                onChanged: (_) => setState(() {}),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: context.appStrings.uiSearchForATrack,
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: context.appStrings.uiClearSearch,
                          icon: const Icon(Icons.clear_rounded),
                          onPressed: () => setState(_search.clear),
                        ),
                ),
              ),
            ),
          ),
        ),
        bottomNavigationBar: widget.playerBar == null
            ? null
            : SafeArea(top: false, child: widget.playerBar!),
        body: FutureBuilder<List<_OfflineCopy>>(
          future: _tracks,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Center(child: Text(context.appStrings.offlineError));
            }
            final downloads = (snapshot.data ?? [])
                .where((copy) => !_pendingRemoval.contains(copy.track.uri))
                .map(
                  (copy) => (
                    track: saved?.data.displayTrack(copy.track) ?? copy.track,
                    bytes: copy.bytes,
                  ),
                );
            final query = _search.text.trim().toLowerCase();
            final tracks = downloads.where((copy) {
              final track = copy.track;
              return query.isEmpty ||
                  track.displayTitle.toLowerCase().contains(query) ||
                  track.artist.toLowerCase().contains(query) ||
                  track.album.toLowerCase().contains(query);
            }).toList();
            if (tracks.isEmpty) {
              return _withSummary(
                context,
                tracks,
                Center(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      downloads.isEmpty
                          ? strings.offlineEmpty
                          : strings.uiNoResultsMatchTheSelectedFilters,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              );
            }
            tracks.sort((a, b) {
              final primary = switch (sort) {
                OfflineSort.title => 0,
                OfflineSort.artist => _compareOfflineText(
                  a.track.artist,
                  b.track.artist,
                ),
                OfflineSort.album => _compareOfflineText(
                  a.track.album,
                  b.track.album,
                ),
                OfflineSort.size => (b.bytes ?? 0).compareTo(a.bytes ?? 0),
              };
              if (primary != 0) return primary;
              final title = _compareOfflineText(
                a.track.displayTitle,
                b.track.displayTitle,
              );
              return title == 0 ? a.track.uri.compareTo(b.track.uri) : title;
            });
            final list = ListView.builder(
              key: ValueKey(query),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              itemCount: tracks.length,
              itemBuilder: (context, index) {
                final (:track, :bytes) = tracks[index];
                return Card(
                  key: ValueKey(track.uri),
                  margin: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 5,
                  ),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 6,
                    ),
                    leading: CircleAvatar(
                      backgroundColor: Theme.of(context)
                          .colorScheme
                          .secondaryContainer,
                      child: Icon(
                        Icons.download_done_rounded,
                        color: Theme.of(context)
                            .colorScheme
                            .onSecondaryContainer,
                      ),
                    ),
                    title: Text(
                      track.displayTitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Row(
                      children: [
                        Expanded(
                          child: Text(
                            sort == OfflineSort.album && track.album.isNotEmpty
                                ? track.album
                                : track.displayArtist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (bytes != null)
                          Padding(
                            padding: const EdgeInsetsDirectional.only(start: 8),
                            child: Text(context.fileSize(bytes)),
                          ),
                      ],
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (identical(widget.store, AudioLibrary.offline))
                          ListenableBuilder(
                            listenable: widget.store,
                            builder: (context, _) => IconButton(
                              tooltip: context.appStrings.offlineRedownload,
                              icon: const Icon(Icons.refresh),
                              onPressed: widget.store.busy(track.uri)
                                  ? null
                                  : () => _redownload(track, context),
                            ),
                          ),
                        OfflineTrackAction(
                          store: widget.store,
                          track: track,
                          removalState: widget.removalState,
                          delete: widget.delete,
                          onRemove: (removeFromQueue) => _removeWithUndo(
                            track,
                            context,
                            removeFromQueue: removeFromQueue,
                          ),
                          iconOnly: true,
                          onChanged: () {
                            if (mounted) setState(_refresh);
                          },
                        ),
                      ],
                    ),
                    onTap: () async {
                      try {
                        await widget.onPlay(
                          track,
                          () => widget.store.localUri(track.uri),
                        );
                      } catch (_) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(context.appStrings.offlineError),
                            ),
                          );
                        }
                      }
                    },
                  ),
                );
              },
            );
            return _withSummary(context, tracks, list);
          },
        ),
      ),
    );
  }
}

class OfflineSeekBar extends StatelessWidget {
  const OfflineSeekBar({
    super.key,
    required this.positions,
    required this.durations,
    required this.initialPosition,
    required this.fallbackDuration,
    required this.onSeek,
  });

  final Stream<Duration> positions;
  final Stream<Duration?> durations;
  final Duration initialPosition;
  final Duration fallbackDuration;
  final ValueChanged<Duration> onSeek;

  String _format(Duration value) =>
      '${value.inMinutes}:${(value.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) => StreamBuilder<Duration>(
    stream: positions,
    initialData: initialPosition,
    builder: (context, positionSnapshot) => StreamBuilder<Duration?>(
      stream: durations,
      initialData: fallbackDuration,
      builder: (context, durationSnapshot) {
        final position = positionSnapshot.data ?? Duration.zero;
        final duration = durationSnapshot.data ?? fallbackDuration;
        final max = duration.inMilliseconds > 0
            ? duration.inMilliseconds.toDouble()
            : 1.0;
        return Row(
          children: [
            const SizedBox(width: 12),
            Text(_format(position)),
            Expanded(
              child: Slider(
                key: const ValueKey('offline-seek-slider'),
                value: position.inMilliseconds.toDouble().clamp(0, max),
                max: max,
                onChanged: duration.inMilliseconds <= 0
                    ? null
                    : (value) => onSeek(Duration(milliseconds: value.round())),
              ),
            ),
            Text(_format(duration)),
            const SizedBox(width: 12),
          ],
        );
      },
    ),
  );
}
