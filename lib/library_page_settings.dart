import 'package:flutter/material.dart';

import 'app_strings.dart';
import 'app_theme.dart';
import 'library_preferences.dart';
import 'saved_music.dart';
import 'saved_music_ui.dart' show saveMusicAction;
import 'search_history.dart';

enum LibraryPageKind { library, albums, artists, genres }

String librarySectionLabel(BuildContext context, LibrarySection section) =>
    switch (section) {
      LibrarySection.albums => context.appStrings.landingAlbums,
      LibrarySection.artists => context.appStrings.landingArtists,
      LibrarySection.tracks => context.appStrings.landingTracks,
      LibrarySection.playlists => context.appStrings.landingPlaylists,
      LibrarySection.favorites => context.appStrings.landingFavorites,
      LibrarySection.sources => context.appStrings.librarySources,
      LibrarySection.genres => context.appStrings.libraryGenres,
    };

String searchFieldLabel(BuildContext context, SearchField field) {
  final strings = context.appStrings;
  return switch (field) {
    SearchField.title => strings.uiTitle,
    SearchField.artist => strings.uiArtist,
    SearchField.album => strings.uiAlbum,
    SearchField.genre => strings.trackSortGenre,
    SearchField.year => strings.trackSortYear,
  };
}

class LibraryPageSettings extends StatefulWidget {
  const LibraryPageSettings({super.key, required this.page});
  final LibraryPageKind page;
  @override
  State<LibraryPageSettings> createState() => _LibraryPageSettingsState();
}

class _LibraryPageSettingsState extends State<LibraryPageSettings> {
  bool _busy = false;
  Future<void> _save(LibraryPagePreferences next) async {
    setState(() => _busy = true);
    try {
      await SavedMusicScope.of(context).setLibraryPages(next);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.appStrings.pageSaveError)),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = SavedMusicScope.of(context);
    final prefs = store.data.libraryPages;
    final strings = context.appStrings;
    final enabled = store.ready && !_busy;
    final library = widget.page == LibraryPageKind.library;
    final group = switch (widget.page) {
      LibraryPageKind.artists => prefs.artists,
      LibraryPageKind.genres => prefs.genres,
      _ => prefs.albums,
    };
    void saveGroup(GroupPagePreferences value) => _save(switch (widget.page) {
      LibraryPageKind.artists => prefs.copy(artists: value),
      LibraryPageKind.genres => prefs.copy(genres: value),
      _ => prefs.copy(albums: value),
    });
    Widget heading(String title) => Padding(
      padding: const EdgeInsets.fromLTRB(8, 20, 8, 12),
      child: Text(
        title,
        style: TextStyle(color: context.auraAccent, fontSize: 16),
      ),
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(switch (widget.page) {
          LibraryPageKind.library => strings.libraryPageTitle,
          LibraryPageKind.albums => strings.albumPageTitle,
          LibraryPageKind.artists => strings.artistPageTitle,
          LibraryPageKind.genres => strings.uiGenrePage,
        }),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (library) ...[
            heading(strings.categoryOrder),
            Text(strings.categoryHelp),
            ReorderableListView(
              shrinkWrap: true,
              primary: false,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              onReorderItem: (oldIndex, newIndex) {
                if (enabled) _save(prefs.move(oldIndex, newIndex));
              },
              children: [
                for (var index = 0; index < prefs.order.length; index++)
                  Builder(
                    key: ValueKey(prefs.order[index]),
                    builder: (context) {
                      final section = prefs.order[index];
                      final visible = !prefs.hidden.contains(section);
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(librarySectionLabel(context, section)),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Switch(
                              key: ValueKey('category-${section.name}'),
                              value: visible,
                              onChanged:
                                  enabled &&
                                      (!visible || prefs.visible.length > 1)
                                  ? (value) => _save(
                                      prefs.copy(
                                        hidden: value
                                            ? (prefs.hidden.toSet()
                                                ..remove(section))
                                            : {...prefs.hidden, section},
                                      ),
                                    )
                                  : null,
                            ),
                            IgnorePointer(
                              ignoring: !enabled,
                              child: ReorderableDragStartListener(
                                index: index,
                                child: const Padding(
                                  padding: EdgeInsets.all(8),
                                  child: Icon(Icons.drag_handle),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
              ],
            ),
          ] else ...[
            heading(strings.pageLayout),
            Wrap(
              spacing: 8,
              children: [
                for (final layout in GroupLayout.values)
                  ChoiceChip(
                    key: ValueKey('layout-${layout.name}'),
                    label: Text(
                      layout == GroupLayout.list
                          ? strings.layoutList
                          : strings.layoutGrid,
                    ),
                    selected: group.layout == layout,
                    onSelected: enabled
                        ? (_) => saveGroup(group.copy(layout: layout))
                        : null,
                  ),
              ],
            ),
            heading(strings.pageSort),
            DropdownButton<GroupSort>(
              key: const ValueKey('group-sort'),
              isExpanded: true,
              value: group.sort,
              items: [
                for (final sort in GroupSort.values)
                  DropdownMenuItem(
                    value: sort,
                    child: Text(switch (sort) {
                      GroupSort.name => strings.sortName,
                      GroupSort.nameDescending => strings.sortNameDescending,
                      GroupSort.trackCount => strings.sortTrackCount,
                    }),
                  ),
              ],
              onChanged: enabled
                  ? (sort) {
                      if (sort != null) saveGroup(group.copy(sort: sort));
                    }
                  : null,
            ),
          ],
          if (library || group.layout == GroupLayout.grid) ...[
            heading(strings.pageColumns),
            Wrap(
              spacing: 8,
              children: [
                for (final count in [2, 3, 4])
                  ChoiceChip(
                    key: ValueKey('columns-$count'),
                    label: Text('$count'),
                    selected:
                        (library ? prefs.columns : group.columns) == count,
                    onSelected: enabled
                        ? (_) {
                            if (library) {
                              _save(prefs.copy(columns: count));
                            } else {
                              saveGroup(group.copy(columns: count));
                            }
                          }
                        : null,
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              strings.pageColumnsHelp,
              style: TextStyle(color: context.auraMuted),
            ),
          ],
          if (!library) ...[
            const SizedBox(height: 16),
            SwitchListTile(
              key: const ValueKey('group-summary'),
              contentPadding: EdgeInsets.zero,
              title: Text(strings.pageSummary),
              subtitle: Text(strings.pageSummaryHelp),
              value: group.showSummary,
              onChanged: enabled
                  ? (value) => saveGroup(group.copy(showSummary: value))
                  : null,
            ),
          ],
          const SizedBox(height: 24),
          OutlinedButton.icon(
            icon: const Icon(Icons.restart_alt),
            label: Text(strings.pageReset),
            onPressed: enabled
                ? () {
                    if (library) {
                      _save(
                        prefs.copy(
                          order: LibrarySection.values,
                          hidden: [],
                          columns: 3,
                        ),
                      );
                    } else {
                      saveGroup(const GroupPagePreferences());
                    }
                  }
                : null,
          ),
        ],
      ),
    );
  }
}

class HomePageSettings extends StatefulWidget {
  const HomePageSettings({super.key});
  @override
  State<HomePageSettings> createState() => _HomePageSettingsState();
}

class _HomePageSettingsState extends State<HomePageSettings> {
  bool _busy = false;
  Future<void> _save(LibraryPagePreferences next) async {
    setState(() => _busy = true);
    try {
      await SavedMusicScope.of(context).setLibraryPages(next);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.appStrings.pageSaveError)),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = SavedMusicScope.of(context);
    final prefs = store.data.libraryPages;
    final enabled = store.ready && !_busy;
    final strings = context.appStrings;
    return Scaffold(
      appBar: AppBar(title: Text(strings.uiHomePage)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SwitchListTile(
            key: const ValueKey('home-favorites'),
            title: Text(strings.uiFavoriteTracks),
            value: prefs.homeFavorites,
            onChanged: enabled
                ? (value) => _save(prefs.copy(homeFavorites: value))
                : null,
          ),
          SwitchListTile(
            key: const ValueKey('home-recent'),
            title: Text(strings.uiRecentlyPlayed),
            value: prefs.homeRecent,
            onChanged: enabled
                ? (value) => _save(prefs.copy(homeRecent: value))
                : null,
          ),
          const SizedBox(height: 24),
          OutlinedButton.icon(
            key: const ValueKey('home-reset'),
            icon: const Icon(Icons.restart_alt),
            label: Text(strings.pageReset),
            onPressed: enabled
                ? () => _save(prefs.copy(homeFavorites: true, homeRecent: true))
                : null,
          ),
        ],
      ),
    );
  }
}

class SearchPageSettings extends StatefulWidget {
  const SearchPageSettings({super.key, this.history});
  final SearchHistoryStore? history;
  @override
  State<SearchPageSettings> createState() => _SearchPageSettingsState();
}

class _SearchPageSettingsState extends State<SearchPageSettings> {
  bool _busy = false;
  bool _savingHistory = false;
  Future<void> _save(LibraryPagePreferences next) async {
    setState(() => _busy = true);
    try {
      await SavedMusicScope.of(context).setLibraryPages(next);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.appStrings.pageSaveError)),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = SavedMusicScope.of(context);
    final prefs = store.data.libraryPages;
    final enabled = store.ready && !_busy;
    final strings = context.appStrings;
    return Scaffold(
      appBar: AppBar(title: Text(strings.uiSearchPage)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          for (final field in SearchField.values)
            SwitchListTile(
              key: ValueKey('search-default-${field.name}'),
              title: Text(searchFieldLabel(context, field)),
              value: prefs.searchFields.contains(field),
              onChanged:
                  enabled &&
                      (!prefs.searchFields.contains(field) ||
                          prefs.searchFields.length > 1)
                  ? (value) {
                      final fields = prefs.searchFields.toSet();
                      if (value) {
                        fields.add(field);
                      } else {
                        fields.remove(field);
                      }
                      _save(prefs.copy(searchFields: fields));
                    }
                  : null,
            ),
          SwitchListTile(
            key: const ValueKey('search-default-favorites'),
            title: Text(strings.uiFavoritesOnly),
            value: prefs.searchFavoritesOnly,
            onChanged: enabled
                ? (value) => _save(prefs.copy(searchFavoritesOnly: value))
                : null,
          ),
          if (widget.history case final history?)
            ListenableBuilder(
              listenable: history,
              builder: (context, _) => SwitchListTile(
                key: const ValueKey('persistent-search-history'),
                title: Text(strings.searchHistoryPersist),
                subtitle: Text(strings.searchHistoryPersistDescription),
                value: history.persistent,
                onChanged: !history.ready || _savingHistory
                    ? null
                    : (value) async {
                        setState(() => _savingHistory = true);
                        await saveMusicAction(
                          context,
                          () => history.setPersistent(value),
                        );
                        if (mounted) setState(() => _savingHistory = false);
                      },
              ),
            ),
          const SizedBox(height: 24),
          OutlinedButton.icon(
            key: const ValueKey('search-reset'),
            icon: const Icon(Icons.restart_alt),
            label: Text(strings.pageReset),
            onPressed: enabled
                ? () => _save(
                    prefs.copy(
                      searchFields: SearchField.defaults,
                      searchFavoritesOnly: false,
                    ),
                  )
                : null,
          ),
        ],
      ),
    );
  }
}

class PlaylistPageSettings extends StatefulWidget {
  const PlaylistPageSettings({super.key});
  @override
  State<PlaylistPageSettings> createState() => _PlaylistPageSettingsState();
}

class _PlaylistPageSettingsState extends State<PlaylistPageSettings> {
  bool _busy = false;
  Future<void> _save(LibraryPagePreferences next) async {
    setState(() => _busy = true);
    try {
      await SavedMusicScope.of(context).setLibraryPages(next);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.appStrings.pageSaveError)),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = SavedMusicScope.of(context);
    final prefs = store.data.libraryPages;
    final enabled = store.ready && !_busy;
    final strings = context.appStrings;
    return Scaffold(
      appBar: AppBar(title: Text(strings.uiPlaylistPage)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(strings.pageSort),
          DropdownButton<PlaylistSort>(
            key: const ValueKey('playlist-sort'),
            isExpanded: true,
            value: prefs.playlistSort,
            items: [
              for (final sort in PlaylistSort.values)
                DropdownMenuItem(
                  value: sort,
                  child: Text(switch (sort) {
                    PlaylistSort.original => strings.uiDefaultOrder,
                    PlaylistSort.name => strings.sortName,
                    PlaylistSort.nameDescending => strings.sortNameDescending,
                    PlaylistSort.trackCount => strings.sortTrackCount,
                  }),
                ),
            ],
            onChanged: enabled
                ? (sort) {
                    if (sort != null) _save(prefs.copy(playlistSort: sort));
                  }
                : null,
          ),
          SwitchListTile(
            key: const ValueKey('playlist-count'),
            title: Text(strings.sortTrackCount),
            value: prefs.playlistShowCount,
            onChanged: enabled
                ? (value) => _save(prefs.copy(playlistShowCount: value))
                : null,
          ),
          const SizedBox(height: 24),
          OutlinedButton.icon(
            key: const ValueKey('playlist-reset'),
            icon: const Icon(Icons.restart_alt),
            label: Text(strings.pageReset),
            onPressed: enabled
                ? () => _save(
                    prefs.copy(
                      playlistSort: PlaylistSort.original,
                      playlistShowCount: true,
                    ),
                  )
                : null,
          ),
        ],
      ),
    );
  }
}
