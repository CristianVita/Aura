import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'app_strings.dart';
import 'app_theme.dart';
import 'audio_track.dart';
import 'evening_painter.dart';
import 'library_catalog.dart';
import 'library_page_settings.dart';
import 'library_preferences.dart';
import 'navigation_preferences.dart';
import 'saved_music.dart';

extension LibraryStyleName on LibraryStyle {
  String label(BuildContext context) => switch (this) {
    LibraryStyle.cards => context.appStrings.libraryCards,
    LibraryStyle.mosaic => context.appStrings.libraryMosaic,
    LibraryStyle.minimal => context.appStrings.libraryMinimal,
  };
}

Map<LibrarySection, int> libraryCounts(
  List<AudioTrack> tracks,
  SavedMusicData saved,
) {
  final albums = <String>{}, artists = <String>{}, genres = <String>{};
  var count = 0;
  for (final track in tracks) {
    if (saved.ratingOf(track.uri) < saved.minimumRating) continue;
    count++;
    albums.add(track.album);
    artists.add(track.artist);
    genres.add(track.genre.trim());
  }
  return {
    LibrarySection.tracks: count,
    LibrarySection.albums: albums.length + saved.albums.length,
    LibrarySection.artists: artists.length,
    LibrarySection.genres: genres.length,
    LibrarySection.playlists: saved.playlists.length,
    LibrarySection.favorites: saved.favorites.length,
  };
}

class LibraryPanel extends StatelessWidget {
  const LibraryPanel({
    super.key,
    required this.style,
    required this.preferences,
    required this.counts,
    required this.onOpen,
  });
  final LibraryStyle style;
  final LibraryPagePreferences preferences;
  final Map<LibrarySection, int> counts;
  final ValueChanged<LibrarySection> onOpen;

  @override
  Widget build(BuildContext context) {
    final sections = preferences.visible;
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    return LayoutBuilder(
      builder: (context, c) {
        final cols = style == LibraryStyle.minimal
            ? 1
            : libraryGridColumns(
                c.maxWidth,
                preferences.columns,
                scale,
              ).clamp(1, math.max(1, (c.maxWidth / 126).floor())).toInt();
        const gap = 10.0;
        final width = (c.maxWidth - gap * (cols - 1)) / cols;
        final height =
            (width * .76).clamp(113.0, 148.0) + math.max(0.0, scale - 1) * 38;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (int n = 0; n < sections.length; n += cols) ...[
              if (n != 0 && style != LibraryStyle.minimal)
                const SizedBox(height: gap),
              Row(
                children: [
                  for (
                    int i = n;
                    i < math.min(n + cols, sections.length);
                    i++
                  ) ...[
                    if (i != n) const SizedBox(width: gap),
                    Expanded(
                      child: category(
                        context,
                        sections[i],
                        height,
                        sections.length - n == 1 &&
                            sections[i] == LibrarySection.sources,
                        i,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ],
        );
      },
    );
  }

  Widget category(
    BuildContext context,
    LibrarySection section,
    double height,
    bool single,
    int position,
  ) {
    final (icon, tint, id) = switch (section) {
      LibrarySection.tracks => (
        Icons.music_note_rounded,
        context.auraAccent,
        0,
      ),
      LibrarySection.albums => (
        Icons.album_outlined,
        const Color(0xff8cc8ef),
        1,
      ),
      LibrarySection.artists => (
        Icons.mic_none_rounded,
        const Color(0xffac9be9),
        2,
      ),
      LibrarySection.genres => (
        Icons.sell_outlined,
        const Color(0xff85d6be),
        3,
      ),
      LibrarySection.playlists => (
        Icons.queue_music_rounded,
        const Color(0xffefa37b),
        4,
      ),
      LibrarySection.favorites => (
        Icons.favorite_rounded,
        const Color(0xfff794a8),
        5,
      ),
      LibrarySection.sources => (
        Icons.folder_open_rounded,
        context.auraAccent,
        6,
      ),
    };
    final minimal = style == LibraryStyle.minimal;
    final mosaic = style == LibraryStyle.mosaic;
    final number = counts[section];
    final label = librarySectionLabel(context, section);
    final key = ValueKey(section);
    void open() => onOpen(section);
    if (minimal || single) {
      return Material(
        color: minimal ? Colors.transparent : context.auraSurface,
        borderRadius: BorderRadius.circular(minimal ? 0 : 17),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: key,
          onTap: open,
          child: Container(
            decoration: BoxDecoration(
              border: minimal && position > 0
                  ? Border(
                      top: BorderSide(
                        color: Theme.of(context).dividerColor
                            .withValues(alpha: .15),
                      ),
                    )
                  : null,
            ),
            constraints: BoxConstraints(minHeight: minimal ? 62 : 54),
            padding: EdgeInsets.symmetric(
              horizontal: minimal ? 6 : 14,
              vertical: 10,
            ),
            child: Row(
              children: [
                Icon(icon, color: context.auraAccent),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    label,
                    style: const TextStyle(
                      fontWeight: FontWeight.w500,
                      fontSize: 16,
                    ),
                  ),
                ),
                if (number != null)
                  Text(
                    context.number(number),
                    style: TextStyle(color: context.auraMuted),
                  ),
                const SizedBox(width: 8),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 19,
                  color: context.auraMuted,
                ),
              ],
            ),
          ),
        ),
      );
    }
    final foreground = mosaic ? Colors.white : context.auraOnSurface;
    final accent = Theme.of(context).brightness == Brightness.dark
        ? tint
        : Color.alphaBlend(Colors.black45, tint);
    return SizedBox(
      height: height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (mosaic) ...[
              RepaintBoundary(
                child: FittedBox(
                  fit: BoxFit.cover,
                  alignment: const Alignment(0, -.18),
                  child: CustomPaint(
                    size: const Size(320, 270),
                    painter: _ShelfCover(id),
                  ),
                ),
              ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Color(0x52000000),
                      Color(0xf3090a0c),
                    ],
                    stops: [0, .4, 1],
                  ),
                ),
              ),
            ] else
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: AlignmentDirectional.topStart,
                    end: AlignmentDirectional.bottomEnd,
                    colors: [
                      Color.alphaBlend(
                        tint.withValues(alpha: .19),
                        context.auraSurface,
                      ),
                      context.auraSurface,
                    ],
                  ),
                ),
              ),
            Material(
              color: Colors.transparent,
              child: InkWell(
                key: key,
                onTap: open,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Container(
                            width: mosaic ? 31 : 36,
                            height: mosaic ? 31 : 36,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(
                                mosaic ? 18 : 12,
                              ),
                              color: mosaic
                                  ? Colors.black54
                                  : accent.withValues(alpha: .14),
                            ),
                            child: Icon(
                              icon,
                              color: mosaic ? Colors.white : accent,
                              size: mosaic ? 18 : 22,
                            ),
                          ),
                          if (!mosaic)
                            Icon(
                              Icons.north_east_rounded,
                              size: 17,
                              color: context.auraMuted,
                            ),
                        ],
                      ),
                      Expanded(
                        child: Align(
                          alignment: AlignmentDirectional.bottomStart,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  label,
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                    color: foreground,
                                  ),
                                ),
                                if (number != null)
                                  Text(
                                    context.number(number),
                                    style: TextStyle(
                                      color: mosaic
                                          ? Colors.white
                                          : context.auraMuted,
                                      fontSize: 13,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ShelfCover extends CustomPainter {
  _ShelfCover(this.id);
  final int id;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 320, size.height / 270);
    if (id == 0 || id == 5) {
      if (id == 5) {
        canvas.translate(320, 0);
        canvas.scale(-1, 1);
        canvas.saveLayer(
          const Rect.fromLTWH(0, 0, 320, 270),
          Paint()
            ..colorFilter = const ColorFilter.mode(
              Color(0xffe04160),
              BlendMode.modulate,
            ),
        );
      }
      EveningPainter().paint(canvas, const Size(320, 270));
      if (id == 5) canvas.restore();
      return;
    }
    final (sky, glow, ground) = switch (id) {
      6 => (0xff183833, 0xff88cca9, 0xff162725),
      1 => (0xff10263f, 0xff6edcc0, 0xff132739),
      2 => (0xff37132c, 0xffff8163, 0xff2e1128),
      3 => (0xff454576, 0xffffcb7f, 0xff492b51),
      _ => (0xff152549, 0xffa8bbfe, 0xff15192f),
    };
    const area = Rect.fromLTWH(0, 0, 320, 270);
    final p = Paint()
      ..shader = RadialGradient(
        center: const Alignment(.27, -.32),
        radius: .79,
        colors: [Color(glow), Color(sky)],
      ).createShader(area);
    canvas.drawRect(area, p);
    p.shader = null;
    final rand = math.Random(32 + id);
    for (int j = 0; j < 90; j++) {
      canvas.drawCircle(
        Offset(rand.nextDouble() * 320, rand.nextDouble() * 140),
        rand.nextDouble(),
        p..color = Colors.white54,
      );
    }
    if (id == 1) {
      for (int j = 0; j < 80; j++) {
        final y = j.toDouble();
        canvas.drawPath(
          Path()
            ..moveTo(0, 20 + y)
            ..cubicTo(145, 134 - y, 175, 5 + y, 320, 56 - y * .7),
          p
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = const Color(0x3351ffda),
        );
      }
      p.style = PaintingStyle.fill;
    } else {
      canvas.drawCircle(
        const Offset(203, 93),
        47,
        p..color = const Color(0xffffe6b7),
      );
      if (id == 2 || id == 4) {
        canvas.drawCircle(
          Offset(id == 2 ? 194 : 213, 86),
          42,
          p..color = Color(sky),
        );
      }
    }
    for (int j = 0; j < 6; j++) {
      final path = Path()..moveTo(0, 270);
      double noise = 0;
      for (double x = 0; x <= 320; x++) {
        noise = noise * .93 + rand.nextDouble() * 4 - 2;
        path.lineTo(x, 130 + 21 * j + math.sin(x / 49 + j + id) * 31 + noise);
      }
      canvas.drawPath(
        path
          ..lineTo(320, 270)
          ..close(),
        p..color = Color.lerp(Color(glow), Color(ground), .42 + .115 * j)!,
      );
    }
  }

  @override
  bool shouldRepaint(_ShelfCover old) => old.id != id;
}
