import 'app_strings.dart';
import 'app_theme.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import 'audio_features.dart';
import 'audio_sources.dart';
import 'audio_track.dart';
import 'player_controls.dart';
import 'queue_search.dart';
import 'queue_removal.dart';
import 'saved_music.dart';
import 'track_artwork.dart';

class PlaybackOptions extends StatefulWidget {
  const PlaybackOptions({
    super.key,
    required this.player,
    required this.style,
    required this.playing,
    required this.onToggle,
    required this.onSkip,
  });
  final PlayerControlStyle style;
  final bool playing;
  final VoidCallback onToggle;
  final Future<void> Function(bool) onSkip;
  final AudioPlayer player;

  @override
  State<PlaybackOptions> createState() => _PlaybackOptionsState();
}

class _PlaybackOptionsState extends State<PlaybackOptions> {
  bool _busy = false;

  Future<void> _change(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (_) {
      if (mounted) _showError(context);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final player = widget.player;
    return StreamBuilder<SequenceState>(
      stream: player.sequenceStateStream,
      initialData: player.sequenceState,
      builder: (context, snapshot) {
        final state = snapshot.data!;
        return PlayerControls(
          style: widget.style,
          playing: widget.playing,
          hasPrevious: player.hasPrevious,
          hasNext: player.hasNext,
          onSkip: widget.onSkip,
          onToggle: widget.onToggle,
          shuffle: state.shuffleModeEnabled,
          loop: state.loopMode,
          count: state.sequence.length,
          onShuffle: _busy
              ? null
              : () => _change(() async {
                  final enabled = !player.shuffleModeEnabled;
                  if (enabled) await player.shuffle();
                  await player.setShuffleModeEnabled(enabled);
                }),
          onQueue: () => showPlaybackQueue(context, player),
          onRepeat: _busy
              ? null
              : () => _change(
                  () => player.setLoopMode(switch (player.loopMode) {
                    LoopMode.off => LoopMode.all,
                    LoopMode.all => LoopMode.one,
                    LoopMode.one => LoopMode.off,
                  }),
                ),
        );
      },
    );
  }
}

void showPlaybackQueue(BuildContext context, AudioPlayer player) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: context.auraSurface,
    builder: (_) => PlaybackQueueSheet(player: player),
  );
}

class PlaybackQueueSheet extends StatefulWidget {
  const PlaybackQueueSheet({super.key, required this.player});
  final AudioPlayer player;

  @override
  State<PlaybackQueueSheet> createState() => _PlaybackQueueSheetState();
}

class _PlaybackQueueSheetState extends State<PlaybackQueueSheet> {
  bool _busy = false;
  ScrollController? _scroll;
  final _direction = ValueNotifier<AxisDirection?>(null);
  late final _removal = QueueRemoval.of(widget.player);

  @override
  void initState() {
    super.initState();
    _removal.addListener(_removalChanged);
  }

  void _removalChanged() {
    if (_removal.failed) _showError(context);
    setState(() {});
  }

  Widget _undoBar() {
    final strings = context.appStrings;
    return Material(
      color: context.auraAccent.withValues(alpha: .1),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(
                  _removal.deferred
                      ? strings.queueRemoving(_removal.title)
                      : strings.queueRemoved(_removal.title),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            TextButton.icon(
              key: const ValueKey('queue-undo'),
              onPressed: _busy ? null : () => _edit(_removal.undo),
              icon: const Icon(Icons.undo_rounded),
              label: Text(strings.offlineUndo),
            ),
          ],
        ),
      ),
    );
  }

  int _row = -1;
  double _extent = 0;
  final _query = TextEditingController();
  QueueSearch? _search;
  int _match = 0;
  int? _target;
  double? _lastHeight;

  void _closeSearch({int? row}) {
    setState(() {
      _query.clear();
      _search = null;
      _match = 0;
      _target = row;
    });
  }

  void _changeQuery(String value) {
    setState(() {
      _match = 0;
      _target = null;
    });
  }

  Widget _results(List<int> matches, int count) {
    final strings = context.appStrings;
    void step(int delta) => setState(() {
      _match = (_match + delta) % matches.length;
      _target = null;
    });
    return Row(
      children: [
        const SizedBox(width: 16),
        Expanded(
          child: Text(
            _query.text.trim().isEmpty
                ? strings.playQueueCount(count)
                : matches.isEmpty
                ? strings.searchResultCount(0)
                : '${context.number(_match + 1)} / ${context.number(matches.length)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            semanticsLabel: matches.isEmpty
                ? null
                : '${_match + 1} / ${strings.searchResultCount(matches.length)}',
          ),
        ),
        IconButton(
          key: const ValueKey('queue-search-previous'),
          tooltip: strings.previousQueueMatch,
          onPressed: matches.length > 1 ? () => step(-1) : null,
          icon: const Icon(Icons.keyboard_arrow_up_rounded),
        ),
        IconButton(
          key: const ValueKey('queue-search-next'),
          tooltip: strings.nextQueueMatch,
          onPressed: matches.length > 1 ? () => step(1) : null,
          icon: const Icon(Icons.keyboard_arrow_down_rounded),
        ),
      ],
    );
  }

  void _updateDirection() {
    final scroll = _scroll;
    if (!mounted || scroll == null || !scroll.hasClients) return;
    final view = scroll.position;
    if (!view.hasContentDimensions) return;
    final top = _row * _extent - view.pixels;
    // Even a partially visible row needs no shortcut.
    _direction.value = _row < 0
        ? null
        : top + _extent <= 0
        ? AxisDirection.up
        : top >= view.viewportDimension
        ? AxisDirection.down
        : null;
  }

  double _center(int row, double height, double end) =>
      ((row + .5) * _extent - height / 2).clamp(0.0, end);

  void _scrollTo(int row, {bool animate = true}) {
    final scroll = _scroll;
    if (scroll == null || !scroll.hasClients || row < 0) return;
    final view = scroll.position;
    final offset = _center(row, view.viewportDimension, view.maxScrollExtent);
    if (!animate || MediaQuery.disableAnimationsOf(context)) {
      scroll.jumpTo(offset);
    } else {
      scroll.animateTo(
        offset,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void dispose() {
    _removal.removeListener(_removalChanged);
    _scroll?.dispose();
    _query.dispose();
    _direction.dispose();
    super.dispose();
  }

  ScrollController _initialScroll(
    SequenceState state,
    double height,
    double extent,
  ) {
    final end = (state.sequence.length * extent - height).clamp(
      0.0,
      double.infinity,
    );
    return ScrollController(
      initialScrollOffset: _center(_row, height, end),
      keepScrollOffset: false,
    )..addListener(_updateDirection);
  }

  Future<void> _edit(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (_) {
      if (mounted) _showError(context);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final player = widget.player;
    return SafeArea(
      minimum: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .85,
        child: StreamBuilder<SequenceState>(
          stream: player.sequenceStateStream,
          initialData: player.sequenceState,
          builder: (context, snapshot) {
            final state = snapshot.data!;
            // Use source identity, including duplicate tracks, for row keys and
            // resolve indices again after async player updates.
            final sources = state.effectiveSequence;
            final canUndo = _removal.available;
            final waiting = canUndo && _removal.deferred;
            final searching = _search != null;
            final matches =
                _search?.find(
                  sources,
                  SavedMusicScope.of(context).data,
                  _query.text,
                ) ??
                const <int>[];
            if (_match >= matches.length) _match = 0;
            final hit = matches.isEmpty ? null : matches[_match];
            _row = state.shuffleModeEnabled
                ? state.shuffleIndices.indexOf(state.currentIndex ?? -1)
                : state.currentIndex ?? -1;
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 8, 0),
                  child: Row(
                    children: [
                      if (searching)
                        BackButton(onPressed: () => _closeSearch(row: hit))
                      else if (sources.isNotEmpty)
                        IconButton(
                          tooltip: context.appStrings.navigationSearch,
                          icon: const Icon(Icons.search_rounded),
                          onPressed: () =>
                              setState(() => _search = QueueSearch()),
                        ),
                      Expanded(
                        child: searching
                            ? TextField(
                                key: const ValueKey('queue-search'),
                                controller: _query,
                                autofocus: true,
                                textInputAction: TextInputAction.search,
                                onChanged: _changeQuery,
                                onSubmitted: (_) {
                                  if (hit != null) _scrollTo(hit);
                                },
                                decoration: InputDecoration(
                                  hintText: context.appStrings.queueSearchHint,
                                  suffixIcon: _query.text.isEmpty
                                      ? null
                                      : IconButton(
                                          tooltip:
                                              context.appStrings.uiClearSearch,
                                          onPressed: () {
                                            _query.clear();
                                            _changeQuery('');
                                          },
                                          icon: const Icon(Icons.clear_rounded),
                                        ),
                                ),
                              )
                            : Text(
                                context.appStrings.playQueueCount(
                                  sources.length,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 21,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                      ),
                      if (sources.isNotEmpty && !searching)
                        SizedBox.square(
                          dimension: 48,
                          child: ValueListenableBuilder<AxisDirection?>(
                            valueListenable: _direction,
                            builder: (context, direction, _) =>
                                direction == null
                                ? const SizedBox.shrink()
                                : IconButton.filledTonal(
                                    key: const ValueKey('queue-return-current'),
                                    tooltip:
                                        context.appStrings.returnToCurrentTrack,
                                    onPressed: () => _scrollTo(_row),
                                    icon: Icon(
                                      direction == AxisDirection.up
                                          ? Icons.arrow_upward_rounded
                                          : Icons.arrow_downward_rounded,
                                    ),
                                  ),
                          ),
                        ),
                      IconButton(
                        tooltip: context.appStrings.uiCloseQueue,
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                ),
                if (canUndo) _undoBar(),
                if (searching)
                  _results(matches, sources.length)
                else if (!canUndo)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                    child: Text(
                      state.shuffleModeEnabled
                          ? context
                                .appStrings
                                .uiShuffledOrderTurnOffShuffleToReorder
                          : context.appStrings.uiDragTheHandleToChangeTheOrder,
                      style: TextStyle(color: context.auraMuted, fontSize: 12),
                    ),
                  ),
                Expanded(
                  child: sources.isEmpty
                      ? Center(
                          child: Text(context.appStrings.uiTheQueueIsEmpty),
                        )
                      : LayoutBuilder(
                          builder: (context, constraints) {
                            final scale = MediaQuery.textScalerOf(context);
                            final extent =
                                72.0 +
                                (scale.scale(16) - 16).clamp(
                                      0.0,
                                      double.infinity,
                                    ) *
                                    3;
                            _extent = extent;
                            final target = searching ? hit : _target;
                            final move =
                                target != null &&
                                (!searching ||
                                    _target != target ||
                                    _lastHeight != constraints.maxHeight);
                            _lastHeight = constraints.maxHeight;
                            // Android animates the keyboard after the field is removed.
                            // Keep centering the chosen row until the final viewport is laid out.
                            _target =
                                searching ||
                                    MediaQuery.viewInsetsOf(context).bottom > 0
                                ? target
                                : null;
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (!mounted) return;
                              if (move) _scrollTo(target, animate: false);
                              _updateDirection();
                            });
                            // Only center on open. Stream updates must not steal a manual scroll.
                            _scroll ??= _initialScroll(
                              state,
                              constraints.maxHeight,
                              extent,
                            );
                            return ReorderableListView.builder(
                              scrollController: _scroll,
                              itemExtent: extent,
                              buildDefaultDragHandles: false,
                              padding: const EdgeInsets.only(bottom: 20),
                              itemCount: sources.length,
                              onReorderItem: (oldIndex, newIndex) {
                                if (_busy ||
                                    canUndo ||
                                    player.shuffleModeEnabled) {
                                  return;
                                }
                                // A track can advance while the user is dragging.
                                final source = sources[oldIndex];
                                final actual = player.sequence.indexOf(source);
                                if (actual < 0) return;
                                _edit(
                                  () => editQueuePreservingCurrent(
                                    player,
                                    () => player.moveAudioSource(
                                      actual,
                                      newIndex,
                                    ),
                                  ),
                                );
                              },
                              itemBuilder: (context, index) {
                                final source = sources[index];
                                final track = SavedMusicScope.of(context).data
                                    .displayTrack(audioTrackOf(source)!);
                                final current = identical(
                                  source,
                                  state.currentSource,
                                );
                                return ListTile(
                                  key: ObjectKey(source),
                                  selected: current,
                                  shape: hit == index
                                      ? RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                          side: BorderSide(
                                            color: context.auraAccent,
                                            width: 2,
                                          ),
                                        )
                                      : null,
                                  selectedTileColor: context.auraAccent
                                      .withValues(alpha: .08),
                                  contentPadding: const EdgeInsets.only(
                                    left: 16,
                                    right: 4,
                                  ),
                                  leading: TrackArtwork(
                                    uri: track.artworkUri.toString(),
                                    cacheKey: track.artworkKey,
                                    album: track.artworkAlbum,
                                    size: 42,
                                  ),
                                  title: Text(
                                    track.displayTitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Text(
                                    current
                                        ? context.appStrings.currentTrackArtist(
                                            track.artist,
                                          )
                                        : track.artist,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  onTap: searching
                                      ? () => _closeSearch(row: index)
                                      : _busy
                                      ? null
                                      : () => _edit(() async {
                                          final actual = player.sequence
                                              .indexOf(source);
                                          if (actual < 0) return;
                                          await player.seek(
                                            Duration.zero,
                                            index: actual,
                                          );
                                          unawaited(
                                            player.play().catchError((
                                              Object error,
                                            ) {
                                              if (context.mounted) {
                                                _showError(context);
                                              }
                                            }),
                                          );
                                        }),
                                  trailing: searching
                                      ? (hit == index
                                            ? Icon(
                                                Icons.search_rounded,
                                                color: context.auraAccent,
                                              )
                                            : null)
                                      : Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            IconButton(
                                              tooltip: context.appStrings
                                                  .removeFromQueue(
                                                    track.displayTitle,
                                                  ),
                                              icon: const Icon(
                                                Icons
                                                    .remove_circle_outline_rounded,
                                                size: 21,
                                              ),
                                              onPressed: _busy || waiting
                                                  ? null
                                                  : () => _edit(
                                                      () => _removal.remove(
                                                        source,
                                                        track.displayTitle,
                                                      ),
                                                    ),
                                            ),
                                            if (!state.shuffleModeEnabled &&
                                                !_busy &&
                                                !canUndo)
                                              ReorderableDragStartListener(
                                                index: index,
                                                child: Semantics(
                                                  label: context.appStrings
                                                      .moveTrack(
                                                        track.displayTitle,
                                                      ),
                                                  child: Padding(
                                                    padding: EdgeInsets.all(12),
                                                    child: Icon(
                                                      Icons.drag_handle_rounded,
                                                      color: context.auraMuted,
                                                    ),
                                                  ),
                                                ),
                                              )
                                            else
                                              const SizedBox(width: 48),
                                          ],
                                        ),
                                );
                              },
                            );
                          },
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

void _showError(BuildContext context) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(context.appStrings.uiCouldNotUpdatePlaybackTryAgain),
    ),
  );
}
