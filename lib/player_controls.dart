import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import 'app_strings.dart';
import 'app_theme.dart';
import 'audio_features.dart';
import 'player_skip_button.dart';

extension PlayerStyleLabel on PlayerControlStyle {
  String label(BuildContext context) => switch (this) {
    PlayerControlStyle.circles => context.appStrings.playerCircles,
    PlayerControlStyle.bar => context.appStrings.playerBar,
    PlayerControlStyle.singleRow => context.appStrings.playerSingleRow,
  };
}

class PlayerControls extends StatelessWidget {
  const PlayerControls({
    super.key,
    required this.style,
    required this.playing,
    required this.hasPrevious,
    required this.hasNext,
    required this.shuffle,
    required this.loop,
    required this.count,
    required this.onSkip,
    required this.onToggle,
    required this.onShuffle,
    required this.onRepeat,
    required this.onQueue,
  });

  final PlayerControlStyle style;
  final bool playing, hasPrevious, hasNext, shuffle;
  final LoopMode loop;
  final int count;
  final Future<void> Function(bool) onSkip;
  final VoidCallback onToggle, onQueue;
  final VoidCallback? onShuffle, onRepeat;

  @override
  Widget build(BuildContext context) {
    final strings = context.appStrings;
    final accent = context.auraAccent;
    final tone = context.auraOnSurface.withValues(alpha: .08);
    final circles = style == PlayerControlStyle.circles;
    final bar = style == PlayerControlStyle.bar;
    final inline = style == PlayerControlStyle.singleRow;
    final shuffleButton = IconButton(
      tooltip: shuffle ? strings.uiShuffleOn : strings.uiShuffleOff,
      isSelected: shuffle,
      color: shuffle ? accent : context.auraMuted,
      icon: const Icon(Icons.shuffle_rounded),
      onPressed: onShuffle,
    );
    final repeatButton = IconButton(
      tooltip: switch (loop) {
        LoopMode.off => strings.uiRepeatOff,
        LoopMode.all => strings.uiRepeatEntireQueue,
        LoopMode.one => strings.uiRepeatCurrentTrack,
      },
      color: loop == LoopMode.off ? context.auraMuted : accent,
      icon: Icon(
        loop == LoopMode.one ? Icons.repeat_one_rounded : Icons.repeat_rounded,
      ),
      onPressed: onRepeat,
    );
    final queueLabel = strings.queueCount(count);
    final queue = inline
        ? FilledButton.tonalIcon(
            onPressed: onQueue,
            icon: const Icon(Icons.queue_music_rounded),
            label: Text(queueLabel, textAlign: TextAlign.center),
          )
        : IconButton(
            tooltip: queueLabel,
            onPressed: onQueue,
            icon: Badge.count(
              count: count,
              maxCount: 99,
              backgroundColor: accent,
              textColor: context.auraOnAccent,
              child: const Icon(Icons.queue_music_rounded),
            ),
          );
    Widget skip(bool next) => PlayerSkipButton(
      next: next,
      enabled: next ? hasNext : hasPrevious,
      onSkip: onSkip,
      iconSize: 34,
      style: IconButton.styleFrom(
        backgroundColor: circles ? tone : null,
        fixedSize: circles
            ? const Size.square(54)
            : bar
            ? const Size(64, 60)
            : const Size.square(48),
        padding: EdgeInsets.zero,
      ),
    );
    final play = IconButton.filled(
      tooltip: playing ? strings.uiPause : strings.previewButton,
      onPressed: onToggle,
      iconSize: 36,
      style: IconButton.styleFrom(
        backgroundColor: accent,
        foregroundColor: context.auraOnAccent,
        fixedSize: circles
            ? const Size.square(70)
            : bar
            ? const Size(116, 60)
            : const Size.square(62),
        shape: circles
            ? const CircleBorder()
            : RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(bar ? 18 : 21),
              ),
      ),
      icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
    );
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: bar ? const EdgeInsets.all(7) : null,
              decoration: bar
                  ? BoxDecoration(
                      color: tone,
                      borderRadius: BorderRadius.circular(24),
                    )
                  : null,
              child: Row(
                mainAxisAlignment: inline
                    ? MainAxisAlignment.spaceBetween
                    : MainAxisAlignment.spaceEvenly,
                children: [
                  if (inline) shuffleButton,
                  skip(false),
                  Flexible(child: play),
                  skip(true),
                  if (inline) repeatButton,
                ],
              ),
            ),
            const SizedBox(height: 10),
            if (inline)
              queue
            else
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [shuffleButton, queue, repeatButton],
              ),
          ],
        ),
      ),
    );
  }
}

class StylePreviewCard extends StatelessWidget {
  const StylePreviewCard({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    required this.child,
    this.width = 312,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget child;
  final double width;

  @override
  Widget build(BuildContext context) {
    final accent = context.auraAccent;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        selected: selected,
        button: true,
        inMutuallyExclusiveGroup: true,
        child: Material(
          color: selected
              ? Color.alphaBlend(
                  accent.withValues(alpha: .07),
                  context.auraSurface,
                )
              : context.auraSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(
              color: selected
                  ? accent
                  : Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          label,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      Icon(
                        selected
                            ? Icons.check_circle_rounded
                            : Icons.radio_button_unchecked,
                        color: selected ? accent : context.auraMuted,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ExcludeSemantics(
                    child: ExcludeFocus(
                      child: IgnorePointer(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: SizedBox(width: width, child: child),
                        ),
                      ),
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

class PlayerStylePreview extends StatelessWidget {
  const PlayerStylePreview({
    super.key,
    required this.style,
    required this.selected,
    required this.onTap,
  });
  final PlayerControlStyle style;
  final bool selected;
  final VoidCallback onTap;

  static void _noop() {}
  static Future<void> _skip(bool next) async {}

  @override
  Widget build(BuildContext context) => StylePreviewCard(
    label: style.label(context),
    selected: selected,
    onTap: onTap,
    child: PlayerControls(
      style: style,
      playing: false,
      hasPrevious: true,
      hasNext: true,
      shuffle: false,
      loop: LoopMode.off,
      count: 12,
      onSkip: _skip,
      onToggle: _noop,
      onShuffle: _noop,
      onRepeat: _noop,
      onQueue: _noop,
    ),
  );
}
