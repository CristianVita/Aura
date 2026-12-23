import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'app_strings.dart';
import 'app_theme.dart';
import 'audio_track.dart';
import 'library_catalog.dart';
import 'library_preferences.dart';
import 'navigation_preferences.dart';
import 'playback_memory.dart';
import 'saved_music.dart';
import 'track_artwork.dart';

extension HomeStyleName on HomeStyle {
  String label(BuildContext context) => switch (this) {
    HomeStyle.spotlight => context.appStrings.homeSpotlight,
    HomeStyle.quick => context.appStrings.homeQuick,
    HomeStyle.mosaic => context.appStrings.homeMosaic,
    HomeStyle.combined => context.appStrings.homeCombined,
  };
}

List<List<AudioTrack>> topHomeAlbums(
  List<AudioTrack> tracks,
  Iterable<ListeningEntry> history,
) {
  final plays = {for (final h in history) h.uri: h.playCount};
  final groups = <(String, String), List<AudioTrack>>{};
  final counts = <(String, String), int>{};
  for (final t in tracks) {
    if (t.album.trim().isEmpty) continue;
    final key = (
      t.album,
      t.albumId.isNotEmpty
          ? t.albumId
          : t.albumArtist.isEmpty
          ? t.artist
          : t.albumArtist,
    );
    (groups[key] ??= []).add(t);
    counts[key] = (counts[key] ?? 0) + (plays[t.uri] ?? 0);
  }
  final keys = counts.keys.where((k) => counts[k]! > 0).toList()
    ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
  return [
    for (final key in keys.take(12))
      sortLibraryTracks(groups[key]!, TrackSort.albumOrder),
  ];
}

class HomePanel extends StatefulWidget {
  const HomePanel({
    super.key,
    required this.style,
    required this.tracks,
    required this.recent,
    required this.history,
    required this.saved,
    required this.offline,
    required this.onOpen,
    required this.onPlay,
    required this.onHistory,
    required this.tile,
    required this.empty,
    this.preview = false,
  });
  final HomeStyle style;
  final List<AudioTrack> tracks, recent;
  final Iterable<ListeningEntry> history;
  final SavedMusicData saved;
  final Widget offline, empty;
  final void Function(HomeLink) onOpen;
  final void Function(List<AudioTrack>, int) onPlay;
  final VoidCallback onHistory;
  final Widget Function(AudioTrack, VoidCallback) tile;
  final bool preview;
  @override
  State<HomePanel> createState() => _HomePanelState();
}

enum HomeLink { favorites, offline, playlists, five }

class _HomePanelState extends State<HomePanel> {
  int tab = 0;
  Widget label(String value, double size, [Color? color]) => Text(
    value,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(fontSize: size, color: color, fontWeight: FontWeight.w600),
  );
  Widget hero() {
    final s = context.appStrings;
    final byUri = {for (final t in widget.tracks) t.uri: t};
    var title = s.homeMix;
    var queue = <AudioTrack>[];
    for (final pl in widget.saved.playlists) {
      queue = pl.tracks
          .map((uri) => byUri[uri])
          .whereType<AudioTrack>()
          .toList();
      if (queue.isNotEmpty) {
        title = pl.name;
        break;
      }
    }
    if (queue.isEmpty) {
      queue = widget.tracks
          .where(
            (t) =>
                widget.saved.favorites.contains(t.uri) ||
                widget.saved.ratingOf(t.uri) >= 4,
          )
          .take(50)
          .toList();
      if (queue.isEmpty) queue = widget.tracks.take(50).toList();
    }
    void play() => widget.onPlay(queue, 0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(21),
      child: SizedBox(
        height: 166,
        child: Stack(
          fit: StackFit.expand,
          children: [
            RepaintBoundary(child: CustomPaint(painter: _Evening())),
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: play,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(17, 10, 78, 16),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.bottomStart,
                    child: SizedBox(
                      width: 240,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'AURA',
                            style: TextStyle(
                              color: Color(0xffffda8b),
                              fontSize: 12,
                              letterSpacing: 2,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          label(title, 24, Colors.white),
                          label(
                            s.groupTracks(queue.length),
                            14,
                            Colors.white70,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              right: 14,
              bottom: 14,
              child: IconButton.filled(
                tooltip: s.previewButton,
                style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: play,
                icon: const Icon(Icons.play_arrow_rounded, size: 30),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget shortcut(HomeLink link, bool small, int count) {
    final s = context.appStrings;
    final (text, icon, tint) = switch (link) {
      HomeLink.favorites => (
        s.landingFavorites,
        Icons.favorite_rounded,
        const Color(0xfffc8ba4),
      ),
      HomeLink.offline => (
        s.uiOfflineFiles,
        Icons.download_for_offline_rounded,
        const Color(0xff68cbbb),
      ),
      HomeLink.playlists => (
        s.landingPlaylists,
        Icons.queue_music_rounded,
        const Color(0xffbaa0ff),
      ),
      HomeLink.five => (s.homeFive, Icons.star_rounded, context.auraAccent),
    };
    final color = small
        ? context.auraAccent
        : Theme.of(context).brightness == Brightness.light
        ? Color.alphaBlend(Colors.black38, tint)
        : tint;
    return Expanded(
      child: Material(
        color: Color.alphaBlend(
          tint.withValues(alpha: .11),
          context.auraSurface,
        ),
        clipBehavior: Clip.antiAlias,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          key: ValueKey(link),
          onTap: () => widget.onOpen(link),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: small ? 6 : 11,
              vertical: small ? 14 : 11,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, color: color, size: small ? 19 : 24),
                SizedBox(width: small ? 4 : 9),
                Flexible(
                  fit: small ? FlexFit.loose : FlexFit.tight,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: label(text, small ? 12 : 15),
                      ),
                      if (!small)
                        DefaultTextStyle(
                          style: TextStyle(
                            color: context.auraMuted,
                            fontSize: 12,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          child: link == HomeLink.offline
                              ? widget.offline
                              : Text(
                                  link == HomeLink.playlists
                                      ? context.number(count)
                                      : s.groupTracks(count),
                                ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget cover(AudioTrack t) {
    if (widget.preview) {
      final color = [
        Colors.deepOrange,
        Colors.teal,
        Colors.indigo,
      ][widget.tracks.indexOf(t) % 3];
      return DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [color.shade300, color.shade900],
          ),
        ),
        child: const Center(
          child: Icon(Icons.album_rounded, color: Colors.white70, size: 44),
        ),
      );
    }
    return FittedBox(
      fit: BoxFit.cover,
      child: TrackArtwork(
        uri: t.artworkUri.toString(),
        cacheKey: t.artworkKey,
        album: t.artworkAlbum,
        size: 180,
      ),
    );
  }

  Widget art(
    AudioTrack t,
    VoidCallback tap, {
    bool album = false,
    bool small = false,
  }) {
    final title = album ? t.album : t.displayTitle;
    final artist = album && t.albumArtist.isNotEmpty ? t.albumArtist : t.artist;
    return Material(
      color: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: tap,
        child: small
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AspectRatio(
                    aspectRatio: 1,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(13),
                      child: cover(t),
                    ),
                  ),
                  const SizedBox(height: 5),
                  label(title, 14),
                  label(artist, 12, context.auraMuted),
                ],
              )
            : AspectRatio(
                aspectRatio: 1,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    cover(t),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.transparent, Colors.black87],
                          stops: [.28, 1],
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(11),
                      child: Align(
                        alignment: AlignmentDirectional.bottomStart,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: SizedBox(
                            width: 142,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                label(title, 16, Colors.white),
                                label(artist, 13, Colors.white70),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }

  Widget mosaic() {
    final s = context.appStrings;
    final showRecent = widget.saved.libraryPages.homeRecent;
    final active = !showRecent && tab == 0 ? 1 : tab;
    final tracks = active == 1
        ? (widget.tracks.where((t) => t.modifiedSeconds > 0).toList()
            ..sort((a, b) => b.modifiedSeconds.compareTo(a.modifiedSeconds)))
        : widget.recent;
    final albums = active == 2
        ? topHomeAlbums(widget.tracks, widget.history)
        : <List<AudioTrack>>[];
    final items = active == 2
        ? [
            for (final a in albums)
              art(a.first, () => widget.onPlay(a, 0), album: true),
          ]
        : [
            for (final (i, t) in tracks.take(12).indexed)
              art(t, () => widget.onPlay(tracks, i)),
          ];
    return Column(
      children: [
        Row(
          children: [
            for (final (i, text) in [
              s.homeRecentTab,
              s.homeUpdated,
              s.homeTopAlbums,
            ].indexed)
              if (i != 0 || showRecent)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: ChoiceChip(
                      showCheckmark: false,
                      selected: active == i,
                      onSelected: (_) => setState(() => tab = i),
                      padding: EdgeInsets.zero,
                      label: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: label(text, 13),
                        ),
                      ),
                    ),
                  ),
                ),
          ],
        ),
        const SizedBox(height: 12),
        if (items.isEmpty)
          if (active == 1)
            Text(s.uiNoTracksMatchTheSelectedFilters)
          else
            widget.empty
        else
          LayoutBuilder(
            builder: (_, c) {
              final cols = (c.maxWidth / 155).floor().clamp(2, 5);
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final item in items)
                    SizedBox(
                      width: (c.maxWidth - 12 * (cols - 1)) / cols - .01,
                      child: item,
                    ),
                ],
              );
            },
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.appStrings, saved = widget.saved;
    final small = widget.style == HomeStyle.spotlight;
    final favorites = widget.tracks
        .where((t) => saved.favorites.contains(t.uri))
        .toList();
    final recent = widget.recent;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.style == HomeStyle.mosaic)
          mosaic()
        else ...[
          if (small || widget.style == HomeStyle.combined) ...[
            hero(),
            const SizedBox(height: 14),
          ],
          Row(
            children: [
              shortcut(HomeLink.favorites, small, favorites.length),
              const SizedBox(width: 9),
              shortcut(HomeLink.offline, small, 0),
              if (small) ...[
                const SizedBox(width: 9),
                shortcut(HomeLink.playlists, true, 0),
              ],
            ],
          ),
          if (!small) ...[
            const SizedBox(height: 9),
            Row(
              children: [
                shortcut(HomeLink.playlists, false, saved.playlists.length),
                const SizedBox(width: 9),
                shortcut(
                  HomeLink.five,
                  false,
                  widget.tracks.where((t) => saved.ratingOf(t.uri) == 5).length,
                ),
              ],
            ),
          ],
          if (saved.libraryPages.homeRecent) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: label(s.uiRecentlyPlayed, 18)),
                TextButton(
                  onPressed: widget.onHistory,
                  child: Text(s.uiSeeAll),
                ),
              ],
            ),
            if (recent.isEmpty)
              widget.empty
            else if (small)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (int i = 0; i < 3; i++)
                    Expanded(
                      child: i >= recent.length
                          ? const SizedBox()
                          : Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 3,
                              ),
                              child: art(
                                recent[i],
                                () => widget.onPlay(recent, i),
                                small: true,
                              ),
                            ),
                    ),
                ],
              )
            else
              for (final (i, t) in recent.take(5).indexed)
                widget.tile(t, () => widget.onPlay(recent, i)),
          ],
        ],
        if (saved.libraryPages.homeFavorites && favorites.isNotEmpty) ...[
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(child: label(s.uiFavoriteTracks, 18)),
              IconButton(
                tooltip: s.uiAllFavorites,
                onPressed: () => widget.onOpen(HomeLink.favorites),
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
          for (final (i, t) in favorites.take(3).indexed)
            widget.tile(t, () => widget.onPlay(favorites, i)),
        ],
      ],
    );
  }
}

class _Evening extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 330, size.height / 166);
    const area = Rect.fromLTWH(0, 0, 330, 166);
    final paint = Paint();
    canvas.drawRect(
      area,
      paint
        ..shader = const RadialGradient(
          center: Alignment(.52, -.2),
          radius: 1.28,
          colors: [
            Color(0xffffdf93),
            Color(0xffe08344),
            Color(0xff894045),
            Color(0xff241e32),
          ],
          stops: [0, .27, .54, 1],
        ).createShader(area),
    );
    paint.shader = null;
    final rand = math.Random(32);
    canvas.drawCircle(
      const Offset(250, 61),
      32,
      paint..color = const Color(0xffffe8ac),
    );
    for (int i = 0; i < 42; i++) {
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(rand.nextDouble() * 330, rand.nextDouble() * 82),
          width: rand.nextDouble() * 114,
          height: rand.nextDouble() * 3,
        ),
        paint..color = const Color(0x20ffdfac),
      );
    }
    for (int j = 0; j < 3; j++) {
      final path = Path()..moveTo(0, 166);
      for (int x = 0; x <= 330; x += 2) {
        path.lineTo(
          x.toDouble(),
          69 +
              j * 20 +
              15 * math.sin(x / 32 + j * 2) +
              7 * math.sin(x / 12) +
              rand.nextDouble() * 5,
        );
      }
      canvas.drawPath(
        path
          ..lineTo(330, 166)
          ..close(),
        paint
          ..color = const [
            Color(0xff974945),
            Color(0xff603239),
            Color(0xff382331),
          ][j],
      );
    }
    const dark = Color(0xff201a24);
    canvas.drawPath(
      Path()
        ..moveTo(90, 166)
        ..lineTo(185, 102)
        ..lineTo(211, 77)
        ..lineTo(252, 90)
        ..lineTo(330, 125)
        ..lineTo(330, 166)
        ..close(),
      paint..color = dark,
    );
    for (final (x, y, w) in [
      (198.0, 66.0, 10.0),
      (209.0, 52.0, 12.0),
      (222.0, 43.0, 10.0),
      (233.0, 63.0, 13.0),
      (245.0, 70.0, 7.0),
    ]) {
      canvas.drawRect(Rect.fromLTWH(x, y, w, 97 - y), paint..color = dark);
      canvas.drawPath(
        Path()
          ..moveTo(x - 2, y)
          ..lineTo(x + w / 2, y - w * 2.15)
          ..lineTo(x + w + 2, y)
          ..close(),
        paint,
      );
      for (int k = 0; k < 2; k++) {
        canvas.drawRect(
          Rect.fromLTWH(x + 3, y + 4 + k * 8, 1.4, 3),
          paint..color = const Color(0xffffda8b),
        );
      }
    }
    for (int i = 0; i < 80; i++) {
      final x = rand.nextDouble() * 330,
          h = (x < 56 || x > 296 ? 102 : 43) * rand.nextDouble() + 14;
      for (int k = 0; k < 6; k++) {
        final y = 151 - h + k * h * .14, w = h * (.06 + k * .019);
        canvas.drawPath(
          Path()
            ..moveTo(x, y)
            ..lineTo(x - w, y + h * .34)
            ..lineTo(x + w, y + h * .34)
            ..close(),
          paint..color = const Color(0xff13141c),
        );
      }
    }
    canvas.drawRect(
      area,
      paint
        ..shader = const LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [Colors.transparent, Color(0x10000000), Color(0xee0d0e13)],
          stops: [0, .34, .86],
        ).createShader(area),
    );
  }

  @override
  bool shouldRepaint(_Evening oldDelegate) => false;
}
