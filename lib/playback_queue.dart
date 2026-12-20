import 'app_strings.dart';
import 'app_theme.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import 'audio_features.dart';
import 'audio_sources.dart';
import 'audio_track.dart';
import 'player_controls.dart';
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
          onQueue: () => showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            backgroundColor: context.auraSurface,
            builder: (_) => PlaybackQueueSheet(player: player),
          ),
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

class PlaybackQueueSheet extends StatefulWidget {
  const PlaybackQueueSheet({super.key, required this.player});
  final AudioPlayer player;

  @override
  State<PlaybackQueueSheet> createState() => _PlaybackQueueSheetState();
}

class _PlaybackQueueSheetState extends State<PlaybackQueueSheet> {
  bool _busy = false;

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
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 8, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          context.appStrings.playQueueCount(sources.length),
                          style: const TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w700,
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
                      : ReorderableListView.builder(
                          buildDefaultDragHandles: false,
                          padding: const EdgeInsets.only(bottom: 20),
                          itemCount: sources.length,
                          onReorderItem: (oldIndex, newIndex) {
                            if (_busy || player.shuffleModeEnabled) return;
                            // A track can advance while the user is dragging.
                            final source = sources[oldIndex];
                            final actual = player.sequence.indexOf(source);
                            if (actual < 0) return;
                            _edit(
                              () => editQueuePreservingCurrent(
                                player,
                                () => player.moveAudioSource(actual, newIndex),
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
                              selectedTileColor: context.auraAccent.withValues(
                                alpha: .08,
                              ),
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
                              onTap: _busy
                                  ? null
                                  : () => _edit(() async {
                                      final actual = player.sequence.indexOf(
                                        source,
                                      );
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
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: context.appStrings.removeFromQueue(
                                      track.displayTitle,
                                    ),
                                    icon: const Icon(
                                      Icons.remove_circle_outline_rounded,
                                      size: 21,
                                    ),
                                    onPressed: _busy
                                        ? null
                                        : () => _edit(() async {
                                            final actual = player.sequence
                                                .indexOf(source);
                                            if (actual < 0) return;
                                            if (player.sequence.length == 1) {
                                              await player.stop();
                                              await player.clearAudioSources();
                                            } else {
                                              await editQueuePreservingCurrent(
                                                player,
                                                () =>
                                                    player.removeAudioSourceAt(
                                                      actual,
                                                    ),
                                              );
                                            }
                                          }),
                                  ),
                                  if (!state.shuffleModeEnabled && !_busy)
                                    ReorderableDragStartListener(
                                      index: index,
                                      child: Semantics(
                                        label: context.appStrings.moveTrack(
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
