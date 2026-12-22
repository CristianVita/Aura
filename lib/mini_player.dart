import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import 'app_strings.dart';
import 'app_theme.dart';
import 'audio_features.dart';
import 'audio_track.dart';
import 'mini_player_swipe.dart';
import 'player_skip_button.dart';
import 'saved_music_ui.dart';
import 'track_artwork.dart';

extension MiniStyleLabel on MiniPlayerStyle {
  String label(BuildContext context) => switch (this) {
    MiniPlayerStyle.floatingCard => context.appStrings.miniFloatingCard,
    MiniPlayerStyle.progressRing => context.appStrings.miniProgressRing,
    MiniPlayerStyle.quickRating => context.appStrings.miniQuickRating,
  };
}

class MiniPlayerPanel extends StatelessWidget {
  const MiniPlayerPanel({
    this.integrated = false,
    super.key,
    required this.style,
    required this.buttons,
    required this.showProgress,
    required this.track,
    required this.playing,
    required this.onOpen,
    required this.onToggle,
    required this.onSkip,
    required this.onSwipe,
    required this.player,
  });
  const MiniPlayerPanel.preview({
    this.integrated = false,
    super.key,
    required this.style,
    required this.buttons,
    required this.showProgress,
  }) : track = null,
       player = null,
       playing = false,
       onOpen = _noop,
       onToggle = _noop,
       onSkip = _skip,
       onSwipe = null;
  static void _noop() {}
  static Future<void> _skip(bool next) async {}
  final MiniPlayerStyle style;
  final MiniButtons buttons;
  final bool showProgress, playing;
  final bool integrated;
  final AudioTrack? track;
  final AudioPlayer? player;
  final VoidCallback onOpen, onToggle;
  final Future<void> Function(bool) onSkip;
  final ValueChanged<bool>? onSwipe;
  bool get ring => style == MiniPlayerStyle.progressRing;
  bool get quick => style == MiniPlayerStyle.quickRating;

  Widget _progress(Widget Function(double, Duration, Duration) build) {
    final source = player;
    if (source == null) {
      return build(
        .5,
        const Duration(seconds: 98),
        const Duration(seconds: 196),
      );
    }
    return StreamBuilder<Duration?>(
      stream: source.durationStream,
      initialData: source.duration,
      builder: (context, duration) {
        final total =
            duration.data ?? Duration(milliseconds: track!.durationMs);
        return StreamBuilder<Duration>(
          stream: source.positionStream,
          initialData: source.position,
          builder: (context, snapshot) {
            final position = snapshot.data ?? Duration.zero;
            final fraction = total.inMilliseconds <= 0
                ? 0.0
                : (position.inMilliseconds / total.inMilliseconds).clamp(
                    0.0,
                    1.0,
                  );
            return build(fraction, position, total);
          },
        );
      },
    );
  }

  String _time(Duration value) =>
      '${value.inMinutes}:${value.inSeconds.remainder(60).toString().padLeft(2, "0")}';

  Widget _info(BuildContext context) {
    final size = quick
        ? 52.0
        : ring
        ? 48.0
        : 44.0;
    final radius = ring ? size / 2 : 8.0;
    final song = track;
    return Row(
      children: [
        if (song != null)
          TrackArtwork(
            uri: song.artworkUri.toString(),
            cacheKey: song.artworkKey,
            album: song.artworkAlbum,
            size: size,
            radius: radius,
          )
        else
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  context.auraAccent,
                  context.auraAccent.withValues(alpha: .5),
                ],
              ),
            ),
            child: Icon(Icons.graphic_eq_rounded, color: context.auraOnAccent),
          ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                song?.displayTitle ?? 'Afterglow',
                maxLines: quick ? 2 : 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                song?.displayArtist ?? 'Mira Vale',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: context.auraMuted, fontSize: 12),
              ),
              if (ring && showProgress)
                _progress(
                  (_, position, total) => Text(
                    total.inMilliseconds > 0
                        ? '${_time(position)} / ${_time(total)}'
                        : _time(position),
                    textDirection: TextDirection.ltr,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: context.auraMuted, fontSize: 11),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final accent = context.auraAccent;
    final base = Color.alphaBlend(
      context.auraOnSurface.withValues(alpha: ring ? .05 : .085),
      context.auraSurface,
    );
    final trackColor = context.auraOnSurface.withValues(alpha: .12);
    final play = IconButton.filled(
      tooltip: playing
          ? context.appStrings.uiPause
          : context.appStrings.previewButton,
      onPressed: onToggle,
      style: IconButton.styleFrom(
        fixedSize: Size(quick ? 76 : 48, 48),
        padding: EdgeInsets.zero,
        backgroundColor: ring ? Colors.transparent : accent,
        foregroundColor: ring ? accent : context.auraOnAccent,
        shape: quick
            ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))
            : const CircleBorder(),
      ),
      icon: Icon(
        playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
        size: 29,
      ),
    );
    Widget skip(bool next) => PlayerSkipButton(
      next: next,
      enabled: next ? (player?.hasNext ?? true) : (player?.hasPrevious ?? true),
      onSkip: onSkip,
      iconSize: 28,
    );
    final controls = <Widget>[
      if (buttons.previous) skip(false),
      if (ring && showProgress)
        Stack(
          alignment: Alignment.center,
          children: [
            _progress(
              (fraction, _, _) => SizedBox.square(
                dimension: 44,
                child: CircularProgressIndicator(
                  value: fraction,
                  strokeWidth: 3,
                  strokeCap: StrokeCap.round,
                  color: accent,
                  backgroundColor: trackColor,
                ),
              ),
            ),
            play,
          ],
        )
      else
        play,
      if (buttons.next) skip(true),
    ];
    final favorites = <Widget>[
      if (buttons.favorite)
        if (track != null)
          SavedTrackActions(track: track!, showPlaylist: false)
        else
          IconButton(
            onPressed: _noop,
            icon: Icon(
              Icons.favorite_border_rounded,
              color: context.auraMuted,
              size: 22,
            ),
          ),
    ];
    final trailing = [...favorites, if (!quick) ...controls];
    final info = _info(context);
    return Padding(
      padding: ring || integrated
          ? EdgeInsets.zero
          : const EdgeInsets.fromLTRB(10, 5, 10, 7),
      child: Material(
        color: base,
        borderRadius: BorderRadius.circular(ring || integrated ? 0 : 20),
        clipBehavior: Clip.antiAlias,
        child: MiniPlayerSwipe(
          onSkip: onSwipe,
          child: InkWell(
            onTap: onOpen,
            child: Ink(
              decoration: BoxDecoration(
                gradient: quick
                    ? LinearGradient(
                        colors: [
                          Color.alphaBlend(accent.withValues(alpha: .13), base),
                          base,
                        ],
                      )
                    : null,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      ring ? 14 : 10,
                      quick ? 10 : 8,
                      6,
                      quick ? 0 : 8,
                    ),
                    child: LayoutBuilder(
                      builder: (context, bounds) {
                        final minimum =
                            60 +
                            48 * trailing.length +
                            MediaQuery.textScalerOf(context).scale(80);
                        if (bounds.maxWidth < minimum && trailing.length > 1) {
                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              info,
                              Wrap(
                                alignment: WrapAlignment.center,
                                children: trailing,
                              ),
                            ],
                          );
                        }
                        return Row(
                          children: [
                            Expanded(child: info),
                            ...trailing,
                          ],
                        );
                      },
                    ),
                  ),
                  if (quick) ...[
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: track == null
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                for (int i = 1; i <= 5; i++)
                                  SizedBox.square(
                                    dimension: 48,
                                    child: Icon(
                                      Icons.star,
                                      size: TrackRating.starSize(context),
                                      color: i <= 4
                                          ? context.auraRating
                                          : context.auraRating.withValues(
                                              alpha: .22,
                                            ),
                                    ),
                                  ),
                              ],
                            )
                          : TrackRating(
                              key: ValueKey(track!.uri),
                              uri: track!.uri,
                              compact: true,
                            ),
                    ),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 20,
                      children: controls,
                    ),
                    const SizedBox(height: 9),
                  ],
                  if (showProgress && !ring)
                    _progress(
                      (fraction, _, _) => LinearProgressIndicator(
                        value: fraction,
                        minHeight: 3,
                        color: accent,
                        backgroundColor: trackColor,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
