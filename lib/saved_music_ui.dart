import 'app_strings.dart';
import 'app_theme.dart';

import 'package:flutter/material.dart';

import 'audio_track.dart';
import 'audio_library.dart';
import 'offline_album_ui.dart';
import 'playback_memory.dart';
import 'saved_music.dart';
import 'smart_playlists.dart';
import 'library_preferences.dart';
import 'track_artwork.dart';

class TrackRating extends StatefulWidget {
  const TrackRating({super.key, required this.uri, this.compact = false});
  final bool compact;
  static double starSize(BuildContext context) =>
      switch (SavedMusicScope.of(context).data.starSize) {
        RatingStarSize.small => 24.0,
        RatingStarSize.medium => 32.0,
        RatingStarSize.large => 40.0,
      };
  final String uri;
  @override
  State<TrackRating> createState() => _TrackRatingState();
}

class _TrackRatingState extends State<TrackRating> {
  bool _busy = false;
  double? _preview;
  Future<void> _save(SavedMusicStore store, num rating) async {
    setState(() => _busy = true);
    await saveMusicAction(context, () => store.setRating(widget.uri, rating));
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final store = SavedMusicScope.of(context);
    final rating = _preview ?? store.data.ratingOf(widget.uri);
    final enabled = store.ready && !_busy;
    final iconSize = TrackRating.starSize(context);
    final cellWidth = widget.compact ? 48.0 : iconSize + 8;
    final width = cellWidth * 5;
    void preview(Offset position) {
      final x = Directionality.of(context) == TextDirection.rtl
          ? width - position.dx
          : position.dx;
      setState(() => _preview = ((x / width * 10).ceil() / 2).clamp(0.0, 5.0));
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!widget.compact)
          Text(
            rating == 0
                ? context.appStrings.uiUnrated
                : context.appStrings.yourRating(formatRating(rating)),
            style: TextStyle(color: context.auraMuted, fontSize: 12),
          ),
        Wrap(
          alignment: WrapAlignment.center,
          children: [
            Semantics(
              label: context.appStrings.uiSwipeToRate,
              value: context.appStrings.ratingOutOfFive(formatRating(rating)),
              increasedValue: formatRating((rating + .5).clamp(0, 5)),
              decreasedValue: formatRating((rating - .5).clamp(0, 5)),
              onIncrease: enabled && rating < 5
                  ? () => _save(store, rating + .5)
                  : null,
              onDecrease: enabled && rating > 0
                  ? () => _save(store, rating - .5)
                  : null,
              child: GestureDetector(
                key: const ValueKey('rating-drag-area'),
                behavior: HitTestBehavior.opaque,
                onHorizontalDragStart: enabled
                    ? (details) => preview(details.localPosition)
                    : null,
                onHorizontalDragUpdate: enabled
                    ? (details) => preview(details.localPosition)
                    : null,
                onHorizontalDragCancel: () => setState(() => _preview = null),
                onHorizontalDragEnd: enabled
                    ? (_) async {
                        final next = _preview;
                        if (next != null) await _save(store, next);
                        if (mounted) setState(() => _preview = null);
                      }
                    : null,
                child: SizedBox(
                  width: width,
                  height: 48,
                  child: Row(
                    children: [
                      for (var star = 1; star <= 5; star++)
                        SizedBox(
                          width: cellWidth,
                          child: IconButton(
                            padding: EdgeInsets.zero,
                            tooltip: widget.compact && rating == star
                                ? context.appStrings.uiClearRating
                                : star == 1
                                ? context.appStrings.uiGive1Star
                                : context.appStrings.giveStars(star),
                            iconSize: iconSize,
                            icon: SizedBox(
                              width: iconSize,
                              height: iconSize,
                              child: Stack(
                                children: [
                                  Icon(
                                    Icons.star,
                                    color: context.auraRating.withValues(
                                      alpha: .22,
                                    ),
                                  ),
                                  if (rating >= star - .5)
                                    ClipRect(
                                      key: ValueKey('rating-fill-$star'),
                                      child: Align(
                                        alignment:
                                            AlignmentDirectional.centerStart,
                                        widthFactor: rating >= star ? 1 : .5,
                                        child: Icon(
                                          Icons.star,
                                          color: context.auraRating,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            onPressed: enabled
                                ? () => _save(
                                    store,
                                    widget.compact && rating == star ? 0 : star,
                                  )
                                : null,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            if (!widget.compact)
              IconButton(
                tooltip: context.appStrings.uiClearRating,
                icon: const Icon(Icons.clear_rounded, size: 18),
                onPressed: enabled && rating != 0
                    ? () => _save(store, 0)
                    : null,
              ),
          ],
        ),
      ],
    );
  }
}

class TrackRatingBadge extends StatelessWidget {
  const TrackRatingBadge({super.key, required this.uri});
  final String uri;
  @override
  Widget build(BuildContext context) {
    final rating = SavedMusicScope.of(context).data.ratingOf(uri);
    return rating == 0
        ? const SizedBox.shrink()
        : Text(
            '★ ${formatRating(rating)}',
            semanticsLabel: context.appStrings.ratingDescription(
              formatRating(rating),
            ),
            style: TextStyle(color: context.auraRating, fontSize: 12),
          );
  }
}

class RatingSizeSettings extends StatelessWidget {
  const RatingSizeSettings({super.key});
  @override
  Widget build(BuildContext context) {
    final store = SavedMusicScope.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(context.appStrings.uiStarSize, style: TextStyle(fontSize: 16)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                for (final size in RatingStarSize.values)
                  ChoiceChip(
                    label: Text(switch (size) {
                      RatingStarSize.small => context.appStrings.uiSmall,
                      RatingStarSize.medium => context.appStrings.uiMedium,
                      RatingStarSize.large => context.appStrings.uiLarge,
                    }),
                    selected: store.data.starSize == size,
                    onSelected: store.ready
                        ? (_) => saveMusicAction(
                            context,
                            () => store.setStarSize(size),
                          )
                        : null,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              context.appStrings.uiSwipeAcrossTheStarsToRateIn,
              style: TextStyle(color: context.auraMuted, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> showTrackRating(BuildContext context, AudioTrack track) =>
    showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        contentPadding: const EdgeInsets.all(16),
        title: Text(
          track.displayTitle,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        content: TrackRating(key: ValueKey(track.uri), uri: track.uri),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.appStrings.uiClose),
          ),
        ],
      ),
    );

class RatingViewControls extends StatelessWidget {
  const RatingViewControls({super.key});
  @override
  Widget build(BuildContext context) {
    final store = SavedMusicScope.of(context);
    final data = store.data;
    return Row(
      children: [
        Expanded(
          child: PopupMenuButton<double>(
            tooltip: context.appStrings.uiFilterByRating,
            enabled: store.ready,
            initialValue: data.minimumRating,
            onSelected: (value) => saveMusicAction(
              context,
              () => store.setRatingView(minimum: value),
            ),
            itemBuilder: (_) => [
              for (var step = 0; step <= 10; step++)
                CheckedPopupMenuItem(
                  value: step / 2,
                  checked: data.minimumRating == step / 2,
                  child: Text(
                    step == 0
                        ? context.appStrings.uiAllRatings
                        : step == 10
                        ? context.appStrings.uiOnly5Stars
                        : context.appStrings.minimumStars(
                            formatRating(step / 2),
                          ),
                  ),
                ),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  Icon(Icons.star_rounded, color: context.auraAccent, size: 18),
                  const SizedBox(width: 7),
                  Flexible(
                    child: Text(
                      data.minimumRating == 0
                          ? context.appStrings.uiAllRatings
                          : context.appStrings.minimumRating(
                              formatRating(data.minimumRating),
                            ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const Icon(Icons.arrow_drop_down),
                ],
              ),
            ),
          ),
        ),
        PopupMenuButton<RatingOrder>(
          tooltip: context.appStrings.uiSortByRating,
          enabled: store.ready,
          initialValue: data.ratingOrder,
          onSelected: (value) =>
              saveMusicAction(context, () => store.setRatingView(order: value)),
          icon: Icon(
            Icons.sort_rounded,
            color: data.ratingOrder == RatingOrder.original
                ? context.auraMuted
                : context.auraAccent,
          ),
          itemBuilder: (_) => [
            CheckedPopupMenuItem(
              value: RatingOrder.original,
              checked: data.ratingOrder == RatingOrder.original,
              child: Text(context.appStrings.uiDefaultOrder),
            ),
            CheckedPopupMenuItem(
              value: RatingOrder.highest,
              checked: data.ratingOrder == RatingOrder.highest,
              child: Text(context.appStrings.uiHighestRatingFirst),
            ),
            CheckedPopupMenuItem(
              value: RatingOrder.lowest,
              checked: data.ratingOrder == RatingOrder.lowest,
              child: Text(context.appStrings.uiLowestRatingFirst),
            ),
          ],
        ),
      ],
    );
  }
}

String _trackCount(BuildContext context, int count) =>
    context.appStrings.groupTracks(count);

Future<bool> saveMusicAction(
  BuildContext context,
  Future<void> Function() action,
) async {
  try {
    await action();
    return true;
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.appStrings.uiCouldNotSaveTheChangeTryAgain),
        ),
      );
    }
    return false;
  }
}

Future<String?> _askName(BuildContext context, {String? initial}) =>
    showDialog<String>(
      context: context,
      builder: (_) => _PlaylistNameDialog(initial: initial),
    );

class _PlaylistNameDialog extends StatefulWidget {
  const _PlaylistNameDialog({this.initial});
  final String? initial;
  @override
  State<_PlaylistNameDialog> createState() => _PlaylistNameDialogState();
}

class _PlaylistNameDialogState extends State<_PlaylistNameDialog> {
  late final controller = TextEditingController(text: widget.initial);
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.initial == null
          ? context.appStrings.uiNewPlaylist
          : context.appStrings.uiRenamePlaylist,
    ),
    content: TextField(
      controller: controller,
      autofocus: true,
      maxLength: 80,
      decoration: InputDecoration(labelText: context.appStrings.uiPlaylistName),
      onSubmitted: (value) {
        if (value.trim().isNotEmpty) Navigator.pop(context, value.trim());
      },
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.appStrings.uiCancel228),
      ),
      ValueListenableBuilder<TextEditingValue>(
        valueListenable: controller,
        builder: (context, value, _) => FilledButton(
          onPressed: value.text.trim().isEmpty
              ? null
              : () => Navigator.pop(context, value.text.trim()),
          child: Text(context.appStrings.uiSave),
        ),
      ),
    ],
  );
}

class SavedTrackActions extends StatelessWidget {
  const SavedTrackActions({
    super.key,
    required this.track,
    this.showPlaylist = true,
  });
  final AudioTrack track;
  final bool showPlaylist;

  @override
  Widget build(BuildContext context) {
    final store = SavedMusicScope.of(context);
    final favorite = store.data.favorites.contains(track.uri);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: favorite
              ? context.appStrings.uiRemoveFromFavorites
              : context.appStrings.uiAddToFavorites,
          icon: Icon(
            favorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
            color: favorite ? context.auraAccent : context.auraMuted,
            size: 22,
          ),
          onPressed: !store.ready
              ? null
              : () => saveMusicAction(
                  context,
                  () => store.toggleFavorite(track.uri),
                ),
        ),
        if (showPlaylist)
          IconButton(
            tooltip: context.appStrings.uiAddToPlaylist,
            icon: const Icon(Icons.playlist_add_rounded, size: 22),
            onPressed: !store.ready
                ? null
                : () => _addToPlaylist(context, store, track),
          ),
      ],
    );
  }
}

Future<void> _addToPlaylist(
  BuildContext context,
  SavedMusicStore store,
  AudioTrack track,
) async {
  final selected = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .6,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(20),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      context.appStrings.uiAddToPlaylist,
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: context.appStrings.uiClose,
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            ListTile(
              leading: const Icon(Icons.add),
              title: Text(context.appStrings.uiNewPlaylist),
              onTap: () => Navigator.pop(context, 'new'),
            ),
            Expanded(
              child: ListView(
                children: [
                  for (final p in store.data.playlists)
                    ListTile(
                      leading: const Icon(Icons.queue_music),
                      title: Text(p.name),
                      subtitle: Text(
                        p.tracks.contains(track.uri)
                            ? context.appStrings.uiTrackIsAlreadyInThisPlaylist
                            : _trackCount(context, p.tracks.length),
                      ),
                      enabled: !p.tracks.contains(track.uri),
                      onTap: () => Navigator.pop(context, p.id),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
  if (selected == null || !context.mounted) return;
  bool saved;
  if (selected == 'new') {
    final name = await _askName(context);
    if (name == null || !context.mounted) return;
    saved = await saveMusicAction(context, () async {
      await store.createPlaylist(name, tracks: [track.uri]);
    });
  } else {
    saved = await saveMusicAction(
      context,
      () => store.addTrack(selected, track.uri),
    );
  }
  if (saved && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(context.appStrings.uiTrackAddedToPlaylist)),
    );
  }
}

class SavedMusicScreen extends StatefulWidget {
  const SavedMusicScreen({
    super.key,
    required this.tracks,
    required this.onPlay,
    this.initialFavorites = false,
    this.listeningHistory,
  });
  final List<AudioTrack> tracks;
  final Future<void> Function(List<AudioTrack>, int) onPlay;
  final bool initialFavorites;
  final List<ListeningEntry>? listeningHistory;
  @override
  State<SavedMusicScreen> createState() => _SavedMusicScreenState();
}

class _SavedMusicScreenState extends State<SavedMusicScreen> {
  String? _selectedId;
  SmartPlaylist? _selectedSmart;
  late bool _favorites = widget.initialFavorites;
  bool _busy = false;

  void _backToPlaylists() => setState(() {
    _selectedId = null;
    _selectedSmart = null;
    _favorites = false;
  });

  String _smartTitle(BuildContext context, SmartPlaylist playlist) =>
      switch (playlist) {
        SmartPlaylist.highlyRated => context.appStrings.smartHighlyRated,
        SmartPlaylist.recentlyPlayed => context.appStrings.uiRecentlyPlayed,
        SmartPlaylist.mostPlayed => context.appStrings.smartMostPlayed,
      };

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    await saveMusicAction(context, action);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _create(SavedMusicStore store) async {
    final name = await _askName(context);
    if (name == null || !mounted) return;
    await _run(() async {
      final id = await store.createPlaylist(name);
      if (mounted) {
        setState(() {
          _selectedId = id;
          _favorites = false;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = SavedMusicScope.of(context);
    if (!store.ready) {
      return Center(
        child: store.loadFailed
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(context.appStrings.uiCouldNotLoadFavoritesAndPlaylists),
                  TextButton(
                    onPressed: store.load,
                    child: Text(context.appStrings.uiTryAgain),
                  ),
                ],
              )
            : const CircularProgressIndicator(),
      );
    }
    final preferences = store.data.libraryPages;
    final indexed = store.data.playlists.indexed.toList();
    if (preferences.playlistSort != PlaylistSort.original) {
      indexed.sort((a, b) {
        final name = a.$2.name.toLowerCase().compareTo(b.$2.name.toLowerCase());
        final comparison = switch (preferences.playlistSort) {
          PlaylistSort.original => 0,
          PlaylistSort.name => name,
          PlaylistSort.nameDescending => -name,
          PlaylistSort.trackCount => b.$2.tracks.length.compareTo(
            a.$2.tracks.length,
          ),
        };
        return comparison != 0 ? comparison : a.$1.compareTo(b.$1);
      });
    }
    final playlists = indexed.map((entry) => entry.$2).toList(growable: false);
    final selected = playlists.where((p) => p.id == _selectedId).firstOrNull;
    final smart = _selectedSmart;
    final history = widget.listeningHistory;
    final detail = _favorites || selected != null || smart != null;
    final uris = _favorites
        ? store.data.favorites.toList()
        : selected?.tracks ?? <String>[];
    final byUri = {for (final track in widget.tracks) track.uri: track};
    final tracks = smart == null
        ? uris.map((uri) => byUri[uri]).whereType<AudioTrack>().toList()
        : smartPlaylistTracks(smart, byUri, store.data, history ?? const []);
    final missing = smart == null ? uris.length - tracks.length : 0;
    return PopScope(
      canPop: !detail || widget.initialFavorites,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && detail) {
          _backToPlaylists();
        }
      },
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 8, 8),
            child: Row(
              children: [
                if (detail && !widget.initialFavorites)
                  IconButton(
                    tooltip: context.appStrings.uiBackToPlaylists,
                    onPressed: _backToPlaylists,
                    icon: const Icon(Icons.arrow_back),
                  ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 10),
                    child: Text(
                      _favorites
                          ? context.appStrings.landingFavorites
                          : smart != null
                          ? _smartTitle(context, smart)
                          : selected?.name ??
                                context.appStrings.landingPlaylists,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                if (!detail)
                  IconButton(
                    tooltip: context.appStrings.uiNewPlaylist,
                    onPressed: _busy ? null : () => _create(store),
                    icon: const Icon(Icons.add),
                  ),
                if (selected != null)
                  PopupMenuButton<String>(
                    tooltip: context.appStrings.uiPlaylistOptions,
                    enabled: !_busy,
                    onSelected: (action) async {
                      if (action == 'rename') {
                        final name = await _askName(
                          context,
                          initial: selected.name,
                        );
                        if (name != null && mounted) {
                          await _run(
                            () => store.renamePlaylist(selected.id, name),
                          );
                        }
                      } else {
                        final confirmed = await showDialog<bool>(
                          context: context,
                          builder: (context) => AlertDialog(
                            title: Text(context.appStrings.uiDeletePlaylist),
                            content: Text(
                              context.appStrings.uiAudioFilesStayOnThePhone,
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(context, false),
                                child: Text(context.appStrings.uiCancel228),
                              ),
                              FilledButton(
                                onPressed: () => Navigator.pop(context, true),
                                child: Text(context.appStrings.uiDelete),
                              ),
                            ],
                          ),
                        );
                        if (confirmed == true && mounted) {
                          await _run(() async {
                            await store.deletePlaylist(selected.id);
                            if (mounted) setState(() => _selectedId = null);
                          });
                        }
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'rename',
                        child: Text(context.appStrings.uiRename),
                      ),
                      PopupMenuItem(
                        value: 'delete',
                        child: Text(context.appStrings.uiDeletePlaylist363),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          if (!detail)
            Expanded(
              child: ListView(
                children: [
                  ListTile(
                    leading: Icon(Icons.favorite, color: context.auraAccent),
                    title: Text(context.appStrings.landingFavorites),
                    subtitle: preferences.playlistShowCount
                        ? Text(
                            context.appStrings.savedTrackCount(
                              store.data.favorites.length,
                            ),
                          )
                        : null,
                    onTap: () => setState(() => _favorites = true),
                  ),
                  const Divider(),
                  if (history != null) ...[
                    Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        16,
                        8,
                        16,
                        4,
                      ),
                      child: Text(
                        context.appStrings.smartPlaylists,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                    for (final playlist in SmartPlaylist.values)
                      ListTile(
                        key: ValueKey(playlist),
                        leading: Icon(switch (playlist) {
                          SmartPlaylist.highlyRated => Icons.star_outline,
                          SmartPlaylist.recentlyPlayed => Icons.history,
                          SmartPlaylist.mostPlayed => Icons.bar_chart,
                        }, color: context.auraAccent),
                        title: Text(_smartTitle(context, playlist)),
                        subtitle: preferences.playlistShowCount
                            ? Text(
                                _trackCount(
                                  context,
                                  smartPlaylistTracks(
                                    playlist,
                                    byUri,
                                    store.data,
                                    history,
                                  ).length,
                                ),
                              )
                            : null,
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => setState(() => _selectedSmart = playlist),
                      ),
                    const Divider(),
                  ],
                  if (playlists.isEmpty)
                    Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        context.appStrings.uiCreateYourFirstPlaylistWithOrFrom,
                      ),
                    ),
                  for (final p in playlists)
                    ListTile(
                      leading: Icon(
                        Icons.queue_music,
                        color: context.auraAccent,
                      ),
                      title: Text(p.name),
                      subtitle: preferences.playlistShowCount
                          ? Text(_trackCount(context, p.tracks.length))
                          : null,
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => setState(() => _selectedId = p.id),
                    ),
                ],
              ),
            )
          else ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      context.appStrings.availableTrackCount(tracks.length),
                      style: TextStyle(color: context.auraMuted),
                    ),
                  ),
                  if (selected != null)
                    TextButton.icon(
                      icon: const Icon(Icons.playlist_add),
                      label: Text(context.appStrings.uiAddTracks),
                      onPressed: _busy
                          ? null
                          : () async {
                              final picked = await Navigator.push<Set<String>>(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => _TrackPicker(
                                    tracks: widget.tracks,
                                    selected: selected.tracks.toSet(),
                                  ),
                                ),
                              );
                              if (picked != null && mounted) {
                                await _run(
                                  () => store.setTracks(selected.id, picked),
                                );
                              }
                            },
                    ),
                ],
              ),
            ),
            if (selected != null)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 8,
                ),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: OfflineAlbumAction(
                    store: AudioLibrary.offline,
                    tracks: tracks,
                    group: OfflineDownloadGroup.playlist,
                  ),
                ),
              ),
            if (missing > 0)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  missing == 1
                      ? context.appStrings.uiATrackIsOutsideTheSelectedFolders
                      : context.appStrings.missingTrackCount(missing),
                  style: TextStyle(fontSize: 12, color: context.auraMuted),
                ),
              ),
            if (tracks.isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                  child: FilledButton.icon(
                    icon: const Icon(Icons.play_arrow),
                    label: Text(context.appStrings.uiPlayAll),
                    onPressed: () => widget.onPlay(tracks, 0),
                  ),
                ),
              ),
            Expanded(
              child: tracks.isEmpty
                  ? Center(
                      child: Text(
                        _favorites
                            ? context.appStrings.uiTapATracksHeartToSaveIt
                            : smart != null
                            ? context
                                  .appStrings
                                  .uiNoTracksMatchTheSelectedFilters
                            : context.appStrings.uiAddTracksToThisPlaylist,
                      ),
                    )
                  : ListView.builder(
                      itemCount: tracks.length,
                      itemBuilder: (context, index) {
                        final track = tracks[index];
                        return ListTile(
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
                            track.displayArtist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () => widget.onPlay(tracks, index),
                          onLongPress: () => showTrackRating(context, track),
                          trailing: selected == null
                              ? SavedTrackActions(track: track)
                              : Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    SavedTrackActions(
                                      track: track,
                                      showPlaylist: false,
                                    ),
                                    IconButton(
                                      tooltip: context
                                          .appStrings
                                          .uiRemoveFromPlaylist,
                                      icon: const Icon(
                                        Icons.remove_circle_outline,
                                      ),
                                      onPressed: _busy
                                          ? null
                                          : () => _run(
                                              () => store.removeTrack(
                                                selected.id,
                                                track.uri,
                                              ),
                                            ),
                                    ),
                                  ],
                                ),
                        );
                      },
                    ),
            ),
          ],
        ],
      ),
    );
  }
}

class _TrackPicker extends StatefulWidget {
  const _TrackPicker({required this.tracks, required this.selected});
  final List<AudioTrack> tracks;
  final Set<String> selected;
  @override
  State<_TrackPicker> createState() => _TrackPickerState();
}

class _TrackPickerState extends State<_TrackPicker> {
  late final _selected = {...widget.selected};
  String _query = '';
  @override
  Widget build(BuildContext context) {
    final matches = widget.tracks
        .where(
          (t) => '${t.title} ${t.artist} ${t.album}'.toLowerCase().contains(
            _query,
          ),
        )
        .toList();
    return Scaffold(
      appBar: AppBar(
        title: Text(context.appStrings.uiAddTracks),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, _selected),
            child: Text(context.appStrings.uiSave),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: TextField(
                decoration: InputDecoration(
                  labelText: context.appStrings.uiSearchForATrack,
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (query) =>
                    setState(() => _query = query.trim().toLowerCase()),
              ),
            ),
            Text(context.appStrings.selectedTrackCount(_selected.length)),
            Expanded(
              child: ListView.builder(
                itemCount: matches.length,
                itemBuilder: (context, index) {
                  final track = matches[index];
                  return CheckboxListTile(
                    title: Text(
                      track.displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      track.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    value: _selected.contains(track.uri),
                    onChanged: (checked) => setState(() {
                      if (checked == true) {
                        _selected.add(track.uri);
                      } else {
                        _selected.remove(track.uri);
                      }
                    }),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
