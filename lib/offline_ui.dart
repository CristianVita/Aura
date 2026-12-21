import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

import 'app_strings.dart';
import 'audio_track.dart';
import 'offline_albums.dart';
import 'offline_check.dart';
import 'offline_check_report.dart';
import 'offline_recovery.dart';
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
    this.onPlayAlbum,
    required this.removalState,
    this.delete,
    this.playerBar,
  });
  final OfflineStorage store;
  final Future<void> Function(AudioTrack, Future<Uri?> Function()) onPlay;
  final Future<List<AudioTrack>> Function(List<AudioTrack>)? onPlayAlbum;
  final OfflineRemovalState Function(String) removalState;
  final OfflineDelete? delete;
  final Widget? playerBar;
  @override
  State<OfflineDownloadsScreen> createState() => _OfflineDownloadsScreenState();
}

typedef _OfflineListing = ({
  List<OfflineCopy> copies,
  OfflineCheckReport? report,
  QuickCheckPreview? preview,
  bool changed,
});

class _OfflineDownloadsScreenState extends State<OfflineDownloadsScreen>
    with WidgetsBindingObserver {
  late Future<_OfflineListing> _tracks;
  Timer? _refreshTimer;
  final Set<String> _pendingRemoval = {};
  final _search = TextEditingController();
  var _sessionSort = OfflineSort.title;
  bool _sessionGrouped = false;
  final _expanded = <OfflineAlbumKey>{};
  OfflineAlbumKey? _loadingAlbum;
  List<AudioTrack> _skipped = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.store.addListener(_downloadsChanged);
    _refresh();
  }

  @override
  void didUpdateWidget(OfflineDownloadsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store) {
      oldWidget.store.removeListener(_downloadsChanged);
      widget.store.addListener(_downloadsChanged);
      _refresh();
    }
  }

  void _downloadsChanged() {
    _refreshTimer?.cancel();
    if (!widget.store.updating) {
      _refreshTimer = Timer(
        const Duration(milliseconds: 250),
        () => setState(_refresh),
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) setState(_refresh);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.store.removeListener(_downloadsChanged);
    _refreshTimer?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _refresh() {
    _refreshTimer?.cancel();
    _tracks = _loadListing();
  }

  Future<_OfflineListing> _loadListing() async {
    final store = widget.store;
    final report = await store.lastCheck();
    final rows = await (report == null
        ? store.cachedTracks()
        : store.checkIndex());
    return (
      report: report,
      preview: report?.revisions == null
          ? null
          : QuickCheckPreview(rows, report!.revisions!),
      changed:
          report != null && report.signature != offlineIndexSignature(rows),
      copies: <OfflineCopy>[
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

  Widget _lastCheck(
    BuildContext context,
    OfflineCheckReport report,
    bool changed,
  ) {
    final strings = context.appStrings;
    final date = context.dateTime(report.completed);
    final result = report.total == 0
        ? strings.offlineEmpty
        : report.unavailable == 0
        ? '${strings.offlineCheckOk} · ${strings.groupTracks(report.total)}'
        : '${strings.offlineUnavailableCopies} · ${context.number(report.unavailable)} / ${context.number(report.total)}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${strings.offlineLastCheck} · $date',
            key: const ValueKey('offline-last-check'),
            style: Theme.of(context).textTheme.labelMedium,
          ),
          Text(
            result,
            key: const ValueKey('offline-last-result'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (report.quick case final quick?) ...[
            Text(
              '${strings.offlineQuickCheck} · ${context.dateTime(quick.completed)}',
              key: const ValueKey('offline-quick-date'),
              style: Theme.of(context).textTheme.labelMedium,
            ),
            Text(
              quick.checked == 0
                  ? strings.offlineNoChanges
                  : quick.unavailable == 0
                  ? '${strings.offlineCheckOk} · ${strings.groupTracks(quick.checked)}'
                  : '${strings.offlineUnavailableCopies} · ${context.number(quick.unavailable)} / ${context.number(quick.checked)}',
              key: const ValueKey('offline-quick-result'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
          if (changed)
            Text(
              strings.offlineCheckChanged,
              key: const ValueKey('offline-check-changed'),
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: Theme.of(context).colorScheme.primary),
            ),
        ],
      ),
    );
  }

  Widget _withSummary(
    BuildContext context,
    _OfflineListing listing,
    List<OfflineCopy> tracks,
    Widget content,
  ) {
    final preview = listing.preview?.excluding(_pendingRemoval);
    final totalBytes = offlineBytes(tracks);
    final count = context.appStrings.searchResultCount(tracks.length);
    final summary = totalBytes == null
        ? count
        : '$count · ${context.fileSize(totalBytes)}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                summary,
                key: const ValueKey('offline-results-summary'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              TextButton.icon(
                key: const ValueKey('offline-check-all'),
                onPressed: _loadingAlbum == null
                    ? () => _checkDownloads(context)
                    : null,
                icon: const Icon(Icons.fact_check_outlined),
                label: Text(context.appStrings.offlineCheckAll),
              ),
              if (listing.report case final report?
                  when report.revisions != null)
                TextButton.icon(
                  key: const ValueKey('offline-check-quick'),
                  onPressed: _loadingAlbum == null
                      ? () => _checkDownloads(context, baseline: report)
                      : null,
                  icon: const Icon(Icons.bolt_rounded),
                  label: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(context.appStrings.offlineCheckNew),
                      if (preview != null)
                        Text(
                          [
                            context.appStrings.groupTracks(preview.count),
                            if (preview.bytes case final bytes?)
                              context.fileSize(bytes),
                          ].join(' · '),
                          key: const ValueKey('offline-quick-preview'),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (listing.report case final report?
            when MediaQuery.viewInsetsOf(context).bottom == 0)
          _lastCheck(context, report, listing.changed),
        if (_skipped.isNotEmpty) _recoveryNotice(context),
        Expanded(child: content),
      ],
    );
  }

  Widget _recoveryNotice(BuildContext context) {
    final strings = context.appStrings;
    final missing = _skipped
        .where((t) => !_pendingRemoval.contains(t.uri))
        .toList();
    if (missing.isEmpty) return const SizedBox.shrink();
    return ListTile(
      key: const ValueKey('offline-recovery-notice'),
      leading: const Icon(Icons.warning_amber_rounded),
      title: Text(
        '${strings.offlineUnavailableCopies} · ${strings.groupTracks(missing.length)}',
      ),
      subtitle: Text(strings.offlineReviewTracks),
      trailing: CloseButton(
        onPressed: () => setState(() => _skipped = const []),
      ),
      onTap: _loadingAlbum != null
          ? null
          : () => _reviewMissing(context, missing),
    );
  }

  Future<void> _checkDownloads(
    BuildContext context, {
    OfflineCheckReport? baseline,
  }) async {
    FocusScope.of(context).unfocus();
    final saved = SavedMusicScope.maybeOf(context);
    final result = await showDialog<List<AudioTrack>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => OfflineCheckDialog(
        baseline: baseline,
        store: widget.store,
        pendingRemoval: _pendingRemoval.contains,
        displayTrack: (track) => saved?.data.displayTrack(track) ?? track,
      ),
    );
    if (!mounted) return;
    if (result == null) {
      setState(_refresh);
      return;
    }
    setState(() {
      _skipped = result;
      _refresh();
    });
    if (result.isNotEmpty && context.mounted) {
      await _reviewMissing(context, result);
    }
  }

  Future<void> _reviewMissing(
    BuildContext context,
    List<AudioTrack> missing,
  ) async {
    FocusScope.of(context).unfocus();
    final recovered = <String>{};
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => OfflineRecoveryDialog(
        tracks: missing,
        store: widget.store,
        removalState: widget.removalState,
        onRecovered: recovered.add,
      ),
    );
    if (mounted && recovered.isNotEmpty) {
      setState(() {
        _skipped = _skipped.where((t) => !recovered.contains(t.uri)).toList();
        _refresh();
      });
    }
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
      if (mounted) {
        setState(() {
          _skipped = _skipped.where((t) => t.uri != track.uri).toList();
          _refresh();
        });
      }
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
          final removed = await _deleteDownload(
            widget.store,
            track.uri,
            widget.removalState,
            widget.delete,
            removeFromQueue: removeFromQueue,
          );
          if (removed) {
            _skipped = _skipped.where((t) => t.uri != track.uri).toList();
          } else if (mounted) {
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

  Future<void> _playAlbum(BuildContext context, OfflineAlbum album) async {
    if (_loadingAlbum != null) return;
    final messenger = ScaffoldMessenger.of(context);
    final strings = context.appStrings;
    setState(() => _loadingAlbum = album.key);
    try {
      final tracks = album.playbackTracks();
      final skipped = await widget.onPlayAlbum!(tracks);
      if (mounted) setState(() => _skipped = skipped);
    } catch (_) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text(strings.uiPlaybackIsUnavailable)),
        );
      }
    } finally {
      if (mounted) setState(() => _loadingAlbum = null);
    }
  }

  Widget _albumHeader(BuildContext context, OfflineAlbum album) {
    final strings = context.appStrings;
    final expanded = _expanded.contains(album.key);
    final details = [
      if (album.artist.isNotEmpty) album.artist,
      if (album.source.isNotEmpty) album.source,
    ].join(' · ');
    final summary = [
      strings.groupTracks(album.copies.length),
      if (album.bytes case final bytes?) context.fileSize(bytes),
    ].join(' · ');
    return Semantics(
      key: ValueKey(album.key),
      expanded: expanded,
      child: ListTile(
        leading: const Icon(Icons.album_outlined),
        title: Text(
          album.title.isEmpty ? strings.uiUnknownAlbum : album.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (details.isNotEmpty)
              Text(details, maxLines: 2, overflow: TextOverflow.ellipsis),
            Text(
              summary,
              style: TextStyle(color: Theme.of(context).colorScheme.primary),
            ),
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.onPlayAlbum != null)
              IconButton(
                tooltip: strings.playOfflineAlbum,
                onPressed: _loadingAlbum != null
                    ? null
                    : () => _playAlbum(context, album),
                icon: _loadingAlbum == album.key
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.play_arrow_rounded),
              ),
            Icon(expanded ? Icons.expand_less : Icons.expand_more),
          ],
        ),
        onTap: () => setState(() {
          if (!_expanded.add(album.key)) _expanded.remove(album.key);
        }),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final saved = SavedMusicScope.maybeOf(context);
    final sort = saved?.data.libraryPages.offlineSort ?? _sessionSort;
    final grouped =
        saved?.data.libraryPages.groupOfflineAlbums ?? _sessionGrouped;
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
            IconButton(
              key: const ValueKey('offline-group-albums'),
              tooltip: strings.offlineGroupAlbums,
              isSelected: grouped,
              icon: const Icon(Icons.album_outlined),
              selectedIcon: const Icon(Icons.album_rounded),
              onPressed: !(saved?.ready ?? true)
                  ? null
                  : () {
                      if (saved == null) {
                        setState(() => _sessionGrouped = !grouped);
                      } else {
                        unawaited(
                          saveMusicAction(
                            context,
                            () => saved.setGroupOfflineAlbums(!grouped),
                          ),
                        );
                      }
                    },
            ),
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
        body: FutureBuilder<_OfflineListing>(
          future: _tracks,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Center(child: Text(context.appStrings.offlineError));
            }
            final listing = snapshot.requireData;
            final downloads = listing.copies
                .where((copy) => !_pendingRemoval.contains(copy.track.uri))
                .map(
                  (copy) => (
                    track: saved?.data.displayTrack(copy.track) ?? copy.track,
                    bytes: copy.bytes,
                  ),
                )
                .toList();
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
                listing,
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
                OfflineSort.artist => compareOfflineText(
                  a.track.artist,
                  b.track.artist,
                ),
                OfflineSort.album => compareOfflineText(
                  a.track.album,
                  b.track.album,
                ),
                OfflineSort.size => (b.bytes ?? 0).compareTo(a.bytes ?? 0),
              };
              if (primary != 0) return primary;
              final title = compareOfflineText(
                a.track.displayTitle,
                b.track.displayTitle,
              );
              return title == 0 ? a.track.uri.compareTo(b.track.uri) : title;
            });
            final rows = grouped
                ? <(OfflineAlbum, OfflineCopy?)>[
                    for (final album in offlineAlbums(
                      downloads,
                      tracks,
                      sort,
                    )) ...[
                      (album, null),
                      if (_expanded.contains(album.key))
                        for (final copy in album.copies) (album, copy),
                    ],
                  ]
                : null;
            final list = ListView.builder(
              key: ValueKey((query, grouped)),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              itemCount: rows?.length ?? tracks.length,
              itemBuilder: (context, index) {
                final row = rows?[index];
                if (row != null && row.$2 == null) {
                  return _albumHeader(context, row.$1);
                }
                final (:track, :bytes) = row?.$2 ?? tracks[index];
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
                            !grouped &&
                                    sort == OfflineSort.album &&
                                    track.album.isNotEmpty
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
            return _withSummary(context, listing, tracks, list);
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
