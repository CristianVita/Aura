import 'audio_track.dart';
import 'home_panel.dart';
import 'library_panel.dart';
import 'library_preferences.dart';

import 'package:flutter/material.dart';

import 'app_strings.dart';
import 'app_theme.dart';
import 'mini_player.dart';
import 'navigation_preferences.dart';
import 'player_controls.dart';
import 'navigation_ui.dart';
import 'saved_music.dart';
import 'saved_music_ui.dart' show saveMusicAction;

class NavigationSettingsScreen extends StatefulWidget {
  const NavigationSettingsScreen({super.key});
  @override
  State<NavigationSettingsScreen> createState() =>
      _NavigationSettingsScreenState();
}

class _NavigationSettingsScreenState extends State<NavigationSettingsScreen> {
  bool _busy = false;
  AppTab _preview = AppTab.home;
  Future<void> _save(NavigationPreferences next) async {
    final store = SavedMusicScope.of(context);
    setState(() => _busy = true);
    try {
      await store.setNavigation(next);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.appStrings.navigationSaveError)),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = SavedMusicScope.of(context);
    final preferences = store.data.navigation;
    final strings = context.appStrings;
    final enabled = store.ready && !_busy;
    Widget section(String title, Widget child) => Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
            child: Text(
              title,
              style: TextStyle(color: context.auraAccent, fontSize: 16),
            ),
          ),
          Card(
            margin: EdgeInsets.zero,
            child: Padding(padding: const EdgeInsets.all(16), child: child),
          ),
        ],
      ),
    );
    return Scaffold(
      appBar: AppBar(title: Text(strings.navigationTitle)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 8),
            leading: const Icon(Icons.view_day_outlined),
            title: Text(strings.navigationStyle),
            subtitle: Text(preferences.style.label(context)),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: enabled
                ? () => Navigator.push<void>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const _NavigationStyles(),
                    ),
                  )
                : null,
          ),
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 8),
            leading: const Icon(Icons.home_outlined),
            title: Text(strings.homeStyle),
            subtitle: Text(preferences.homeStyle.label(context)),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: enabled
                ? () => Navigator.push<void>(
                    context,
                    MaterialPageRoute(builder: (_) => const _HomeStyles()),
                  )
                : null,
          ),
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 8),
            leading: const Icon(Icons.library_music_outlined),
            title: Text(strings.libraryStyle),
            subtitle: Text(preferences.libraryStyle.label(context)),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: enabled
                ? () => Navigator.push<void>(
                    context,
                    MaterialPageRoute(builder: (_) => const _LibraryStyles()),
                  )
                : null,
          ),
          const SizedBox(height: 16),
          section(
            strings.navigationOrder,
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  strings.navigationHelp,
                  style: TextStyle(color: context.auraMuted),
                ),
                const SizedBox(height: 12),
                ReorderableListView(
                  shrinkWrap: true,
                  primary: false,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: false,
                  onReorderItem: (oldIndex, newIndex) {
                    if (enabled) _save(preferences.move(oldIndex, newIndex));
                  },
                  children: [
                    for (
                      var index = 0;
                      index < preferences.order.length;
                      index++
                    )
                      Builder(
                        key: ValueKey(preferences.order[index]),
                        builder: (context) {
                          final tab = preferences.order[index];
                          final required =
                              tab == AppTab.library || tab == AppTab.settings;
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(appTabIcon(tab)),
                            title: Text(appTabLabel(context, tab)),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (required)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                    ),
                                    child: Tooltip(
                                      message: strings.navigationRequired,
                                      child: const Icon(
                                        Icons.lock_outline,
                                        size: 20,
                                      ),
                                    ),
                                  )
                                else
                                  Switch(
                                    key: ValueKey('visible-${tab.name}'),
                                    value: !preferences.hidden.contains(tab),
                                    onChanged: enabled
                                        ? (visible) => _save(
                                            preferences.copy(
                                              hidden: visible
                                                  ? (preferences.hidden.toSet()
                                                      ..remove(tab))
                                                  : {
                                                      ...preferences.hidden,
                                                      tab,
                                                    },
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
              ],
            ),
          ),
          section(
            strings.navigationStart,
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButton<AppTab>(
                  key: const ValueKey('navigation-start'),
                  isExpanded: true,
                  value: preferences.start,
                  items: [
                    for (final tab in preferences.visible)
                      DropdownMenuItem(
                        value: tab,
                        child: Text(appTabLabel(context, tab)),
                      ),
                  ],
                  onChanged: enabled
                      ? (tab) {
                          if (tab != null) _save(preferences.copy(start: tab));
                        }
                      : null,
                ),
                Text(
                  strings.navigationStartHelp,
                  style: TextStyle(color: context.auraMuted),
                ),
              ],
            ),
          ),
          section(
            strings.libraryLanding,
            DropdownButton<LibraryLanding>(
              key: const ValueKey('navigation-landing'),
              isExpanded: true,
              value: preferences.libraryLanding,
              items: [
                for (final landing in LibraryLanding.values)
                  DropdownMenuItem(
                    value: landing,
                    child: Text(switch (landing) {
                      LibraryLanding.categories => strings.landingCategories,
                      LibraryLanding.tracks => strings.landingTracks,
                      LibraryLanding.albums => strings.landingAlbums,
                      LibraryLanding.artists => strings.landingArtists,
                      LibraryLanding.playlists => strings.landingPlaylists,
                      LibraryLanding.favorites => strings.landingFavorites,
                    }),
                  ),
              ],
              onChanged: enabled
                  ? (landing) {
                      if (landing != null) {
                        _save(preferences.copy(libraryLanding: landing));
                      }
                    }
                  : null,
            ),
          ),
          section(
            strings.navigationLabels,
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final labels in NavigationLabels.values)
                      ChoiceChip(
                        key: ValueKey('labels-${labels.name}'),
                        label: Text(switch (labels) {
                          NavigationLabels.adaptive => strings.labelsAdaptive,
                          NavigationLabels.hidden => strings.labelsHidden,
                          NavigationLabels.selected => strings.labelsSelected,
                          NavigationLabels.always => strings.labelsAlways,
                        }),
                        selected: preferences.labels == labels,
                        onSelected: enabled
                            ? (_) => _save(preferences.copy(labels: labels))
                            : null,
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  strings.labelsHelp,
                  style: TextStyle(color: context.auraMuted),
                ),
              ],
            ),
          ),
          section(
            strings.navigationPreview,
            AuraNavigation(
              preferences: preferences,
              selected: _preview,
              onSelected: (tab) => setState(() => _preview = tab),
            ),
          ),
          OutlinedButton.icon(
            onPressed: enabled ? () => _save(NavigationPreferences()) : null,
            icon: const Icon(Icons.restart_alt),
            label: Text(strings.resetNavigation),
          ),
        ],
      ),
    );
  }
}

class _LibraryStyles extends StatelessWidget {
  const _LibraryStyles();
  @override
  Widget build(BuildContext context) {
    final store = SavedMusicScope.of(context);
    final prefs = store.data.navigation;
    return Scaffold(
      appBar: AppBar(title: Text(context.appStrings.libraryStyle)),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            for (final style in LibraryStyle.values)
              StylePreviewCard(
                key: ValueKey(style),
                label: style.label(context),
                selected: prefs.libraryStyle == style,
                width: 336,
                onTap: () {
                  if (!store.ready ||
                      store.data.navigation.libraryStyle == style) {
                    return;
                  }
                  saveMusicAction(
                    context,
                    () => store.setNavigation(
                      store.data.navigation.copy(libraryStyle: style),
                    ),
                  );
                },
                child: LibraryPanel(
                  style: style,
                  preferences: store.data.libraryPages,
                  counts: const {
                    LibrarySection.tracks: 2486,
                    LibrarySection.albums: 214,
                    LibrarySection.artists: 128,
                    LibrarySection.genres: 24,
                    LibrarySection.playlists: 16,
                    LibrarySection.favorites: 186,
                  },
                  onOpen: (_) {},
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _HomeStyles extends StatelessWidget {
  const _HomeStyles();
  @override
  Widget build(BuildContext context) {
    final store = SavedMusicScope.of(context);
    final prefs = store.data.navigation;
    final tracks = [
      for (final name in ['Afterglow', 'Northern Lights', 'Low Tide', 'Echoes'])
        AudioTrack(
          id: name,
          title: name,
          artist: 'Mira Vale',
          album: name,
          durationMs: 192000,
          uri: name,
        ),
    ];
    final sample = SavedMusicData(
      favorites: {tracks.first.uri},
      ratings: {tracks.last.uri: 5},
      playlists: [
        MusicPlaylist(
          id: 'preview',
          name: 'Golden Hour',
          tracks: tracks.map((t) => t.uri),
        ),
      ],
    );
    return Scaffold(
      appBar: AppBar(title: Text(context.appStrings.homeStyle)),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            for (final style in HomeStyle.values)
              StylePreviewCard(
                key: ValueKey(style),
                label: style.label(context),
                selected: prefs.homeStyle == style,
                width: 336,
                onTap: () {
                  if (!store.ready || prefs.homeStyle == style) return;
                  saveMusicAction(
                    context,
                    () => store.setNavigation(prefs.copy(homeStyle: style)),
                  );
                },
                child: HomePanel(
                  style: style,
                  tracks: tracks,
                  recent: style == HomeStyle.mosaic
                      ? tracks
                      : tracks.take(3).toList(),
                  history: const [],
                  saved: sample,
                  preview: true,
                  offline: Text(context.appStrings.groupTracks(4)),
                  onOpen: (_) {},
                  onPlay: (_, _) {},
                  onHistory: () {},
                  empty: const SizedBox.shrink(),
                  tile: (track, _) => ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      Icons.album_rounded,
                      color: context.auraAccent,
                    ),
                    title: Text(track.title),
                    subtitle: Text(track.artist),
                    trailing: const Text('3:12'),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _NavigationStyles extends StatelessWidget {
  const _NavigationStyles();

  @override
  Widget build(BuildContext context) {
    final store = SavedMusicScope.of(context);
    final prefs = store.data.navigation;
    final features = store.data.audioFeatures;
    final mini = features.miniPlayerStyle;
    return Scaffold(
      appBar: AppBar(title: Text(context.appStrings.navigationStyle)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          for (final style in BottomBarStyle.values)
            StylePreviewCard(
              key: ValueKey(style),
              label: style.label(context),
              width: MediaQuery.sizeOf(context).width.clamp(280.0, 380.0),
              selected: prefs.style == style,
              onTap: () {
                if (!store.ready || prefs.style == style) return;
                saveMusicAction(
                  context,
                  () => store.setNavigation(prefs.copy(style: style)),
                );
              },
              child: AuraNavigation(
                preferences: prefs.copy(style: style),
                selected: AppTab.library,
                onSelected: (_) {},
                miniPlayer: MiniPlayerPanel.preview(
                  integrated: style == BottomBarStyle.integrated,
                  style: mini,
                  buttons: features.buttonsFor(mini),
                  showProgress: features.showMiniProgress,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
