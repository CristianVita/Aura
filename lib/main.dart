import 'l10n/app_localizations.dart';
import 'app_strings.dart';
import 'audio_library.dart';

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:url_launcher/url_launcher.dart';

import 'album_progress.dart';
import 'audio_runtime.dart';
import 'app_theme.dart';
import 'app_language.dart';
import 'language_settings_screen.dart';
import 'aura_logo.dart';
import 'library_preferences.dart';
import 'library_page_settings.dart';
import 'library_catalog.dart';
import 'library_groups.dart';
import 'library_panel.dart';
import 'lyrics_screen.dart';
import 'navigation_preferences.dart';
import 'home_panel.dart';
import 'navigation_settings_screen.dart';
import 'navigation_ui.dart';
import 'appearance_app.dart';
import 'appearance_settings_screen.dart';
import 'aura_backup.dart';
import 'backup_screen.dart';
import 'audio_features.dart';

import 'audio_track.dart';
import 'navidrome_ui.dart';
import 'day_greeting.dart';
import 'playback_memory.dart';
import 'playback_memory_controller.dart';
import 'playback_memory_ui.dart';
import 'saved_music.dart';
import 'saved_music_ui.dart';
import 'search_history.dart';
import 'playback_queue.dart';
import 'player_controls.dart';
import 'mini_player.dart';
import 'player_quick_actions.dart';
import 'playback_settings_controller.dart';
import 'replay_gain.dart';
import 'sleep_timer.dart';
import 'source_folders.dart';
import 'track_artwork.dart';
import 'artwork_cache_settings.dart';
import 'track_sort_control.dart';
import 'metadata_lookup_screen.dart';
import 'track_metadata_corrections.dart';
import 'album_cover_ui.dart';
import 'album_artwork.dart';
import 'personal_albums.dart';
import 'offline_ui.dart';
import 'offline_storage.dart';
import 'background_downloads_ui.dart';
import 'generated_files_screen.dart';
import 'diagnostic_journal.dart';
import 'offline_media_settings.dart';
import 'playback_cache.dart';
import 'download_network_settings.dart';
import 'favorite_downloads.dart';
import 'offline_album_ui.dart';
import 'rename_filename.dart';
import 'rename_file_dialog.dart';
import 'rename_title_recovery.dart';

import 'package:path/path.dart' as p;

part 'search_screen.dart';
part 'settings_screen.dart';
part 'playback_settings_ui.dart';
part 'audio_features_ui.dart';

const _audioLibraryChannel = AudioLibrary();

enum _LibraryMode { songs, albums, artists, playlists, favorites, genres }

extension on _LibraryMode {
  String label(BuildContext context) => switch (this) {
    _LibraryMode.songs => context.appStrings.landingTracks,
    _LibraryMode.albums => context.appStrings.landingAlbums,
    _LibraryMode.artists => context.appStrings.landingArtists,
    _LibraryMode.genres => context.appStrings.libraryGenres,
    _LibraryMode.playlists => context.appStrings.landingPlaylists,
    _LibraryMode.favorites => context.appStrings.landingFavorites,
  };

  IconData get icon => switch (this) {
    _LibraryMode.songs => Icons.music_note_rounded,
    _LibraryMode.albums => Icons.album_rounded,
    _LibraryMode.artists => Icons.person_rounded,
    _LibraryMode.genres => Icons.style_rounded,
    _LibraryMode.playlists => Icons.queue_music_rounded,
    _LibraryMode.favorites => Icons.favorite_rounded,
  };
}

typedef _TrackSelection = Future<void> Function(
  List<AudioTrack> queue,
  int index,
);

late final AuraAudioRuntime _audioRuntime;

@visibleForTesting
ValueChanged<String>? reportStartupStage;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final carRuntime = Completer<AuraAudioRuntime?>();
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    const MethodChannel('com.example.symphonium_clone/car_media')
        .setMethodCallHandler((call) async {
          if (call.method != 'getChildren') return null;
          final args = call.arguments as Map;
          final runtime = await carRuntime.future;
          final items = await runtime?.browseCar(
            args['parentId'] as String,
            page: args['page'] as int?,
            pageSize: args['size'] as int?,
          );
          return [
            for (final item in items ?? const [])
              {
                'id': item.id,
                'title': item.title,
                'artist': item.artist,
                'album': item.album,
                'playable': item.playable,
              },
          ];
        });
  }
  AppText.useLocale(
    resolveAuraLocale(
      AppLanguage.system,
      WidgetsBinding.instance.platformDispatcher.locales,
    ),
  );
  try {
    if (AudioLibrary.isWindows ||
        (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)) {
      if (AudioLibrary.isWindows) {
        await const AudioLibrary().invokeMethod<bool>('recoverRename');
      }
      await BackupRestoreService.recover(
        journal: DeviceBackupJournal(),
        saved: DeviceSavedMusicStorage(),
        memory: DevicePlaybackMemoryStorage(),
        covers: albumArtwork,
      );
    }
  } catch (_) {
    carRuntime.complete(null);
    runApp(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        localeListResolutionCallback: (locales, _) =>
            resolveAuraLocale(AppLanguage.system, locales ?? const []),
        home: Scaffold(
          body: SafeArea(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Center(
                child: Text(
                  AppText.current.uiAuraCouldNotRecoverAnInterruptedRestore,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return;
  }
  reportStartupStage?.call('backupRecoveryReady');
  final store = SavedMusicStore(DeviceSavedMusicStorage());
  await store.load();
  if (!kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      store.ready) {
    try {
      await RenameTitleRecovery(
        journal: const DeviceRenameTitleJournal(),
        saved: store,
      ).recover();
    } catch (_) {
      // Keep the journal for the next recovery attempt.
    }
  }
  AppText.useLocale(
    resolveAuraLocale(
      store.data.language,
      WidgetsBinding.instance.platformDispatcher.locales,
    ),
  );
  reportStartupStage?.call('settingsReady');
  _audioRuntime = AuraAudioRuntime(store);
  reportStartupStage?.call('audioRuntimeReady');
  try {
    await _audioRuntime.initializeService(
      onMediaServiceReady: reportStartupStage == null
          ? null
          : () => reportStartupStage?.call('mediaServiceReady'),
    );
    reportStartupStage?.call('audioReady');
    carRuntime.complete(_audioRuntime);
  } catch (_) {
    carRuntime.complete(null);
    rethrow;
  }
  runApp(const SoundLibraryApp());
}

class SoundLibraryApp extends StatefulWidget {
  const SoundLibraryApp({super.key});
  @override
  State<SoundLibraryApp> createState() => _SoundLibraryAppState();
}

class _SoundLibraryAppState extends State<SoundLibraryApp> {
  final _savedMusic = _audioRuntime.store;
  @override
  void dispose() {
    _savedMusic.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AuraAppearanceApp(
      store: _savedMusic,
      home: const NativeLanguageGate(child: PlayerShell()),
    );
  }
}

class PlayerShell extends StatefulWidget {
  const PlayerShell({super.key});

  @override
  State<PlayerShell> createState() => _PlayerShellState();
}

class _PlayerShellState extends State<PlayerShell> {
  FavoriteDownloads? _favoriteDownloads;
  final AudioPlayer _player = _audioRuntime.player;
  PlaybackSettingsController? _playbackSettings;
  final _memory = PlaybackMemoryStore(DevicePlaybackMemoryStorage());
  late final PlaybackMemoryController _memoryController;
  late final StreamSubscription<SequenceState> _sequenceSubscription;
  int _selectedTab = 0;
  bool _isScanning = false;
  bool _isLoadingLibrary = true;
  List<AudioTrack> _allTracks = const [];
  Set<String>? _selectedFolders;
  bool _isManagingSources = false;
  bool _renaming = false;
  bool _renameRecoveryRequired = false;
  List<AudioTrack> get _folderTracks {
    final saved = _audioRuntime.store.data;
    return _allTracks
        .where(
          (track) =>
              _selectedFolders == null ||
              track.uri.startsWith('aura://navidrome/') ||
              _selectedFolders!.contains(track.folder),
        )
        .map(saved.displayTrack)
        .toList(growable: false);
  }

  List<AudioTrack> get _tracks => _folderTracks
      .where(_memory.data.filters.includes)
      .toList(growable: false);
  List<AudioTrack> get _recentTracks {
    final byUri = {for (final track in _tracks) track.uri: track};
    return _memory.data.history
        .map((e) => byUri[e.uri])
        .whereType<AudioTrack>()
        .toList();
  }

  _LibraryMode _libraryMode = _LibraryMode.songs;
  bool _libraryOverview = true;
  final _searchHistory = SearchHistoryStore();
  final _albumSearch = TextEditingController();
  String? _groupFilter;

  @override
  void initState() {
    super.initState();
    unawaited(_searchHistory.load());
    if (_audioRuntime.isAndroid || AudioLibrary.isWindows) {
      _favoriteDownloads = FavoriteDownloads(
        saved: _audioRuntime.store,
        offline: AudioLibrary.offline,
        policy: AudioLibrary.downloadNetwork,
        loadTracks: () async => (await AudioLibrary.navidrome.cachedTracks())
            .map(AudioTrack.fromMap)
            .toList(growable: false),
      );
    }
    _selectedTab = _audioRuntime.store.data.navigation.start.index;
    _resetLibraryLanding(_audioRuntime.store.data.navigation.libraryLanding);
    _memory.addListener(_memoryChanged);
    _memoryController = PlaybackMemoryController(
      player: _player,
      store: _memory,
      resolveSources: _audioRuntime.sourcesForQueue,
      runQueueOperation: _audioRuntime.runQueueOperation,
      onError: () {
        diagnosticJournal.record(DiagnosticEventCode.playbackMemoryError);
        if (mounted) {
          _showMessage(context.appStrings.uiCouldNotLoadOrSaveListeningHistory);
        }
      },
    );
    _sequenceSubscription = _player.sequenceStateStream.listen((state) {
      if (!mounted) return;
      setState(() {});
    });
    _loadLibrary();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _selectedTab = SavedMusicScope.of(context).data.navigation
        .resolve(AppTab.values[_selectedTab])
        .index;
    _playbackSettings ??= PlaybackSettingsController(
      player: _player,
      store: SavedMusicScope.of(context),
      applyVolume: (volume) =>
          _audioRuntime.refreshOutputGain(userVolume: volume),
      onError: () {
        diagnosticJournal.record(DiagnosticEventCode.playbackSettingsError);
        if (mounted) {
          _showMessage(context.appStrings.uiCouldNotApplyPlaybackSettingsOrThe);
        }
      },
    );
    _audioRuntime.allowCrossfade = () =>
        _playbackSettings?.sleep.waitingForTrack != true;
  }

  void _memoryChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _openBackup() async {
    final saved = SavedMusicScope.of(context);
    final service = BackupRestoreService(
      saved: saved,
      memory: _memory,
      journal: DeviceBackupJournal(),
      covers: albumArtwork,
      beforeRestore: () async {
        await _audioRuntime.pause();
        _playbackSettings?.sleep.cancel();
        await _memoryController.flush();
        _memoryController.beginQueueChange();
      },
      afterRestore: _memoryController.endQueueChange,
      applyPreferences: () async {
        await _playbackSettings?.applyStoredPreferences();
        await _audioRuntime.applyStoredAudioPreferences();
      },
    );
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => BackupScreen(
          saved: saved,
          memory: _memory,
          service: service,
          tracks: _allTracks,
        ),
      ),
    );
  }

  Future<void> _openFilters() => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) =>
          LibraryFiltersScreen(store: _memory, tracks: _folderTracks),
    ),
  );

  Widget _routePlayerBar() => StreamBuilder<SequenceState>(
    stream: _player.sequenceStateStream,
    initialData: _player.sequenceState,
    builder: (context, snapshot) {
      final raw = audioTrackOf(snapshot.data?.currentSource);
      if (raw == null) return const SizedBox.shrink();
      final track = SavedMusicScope.of(context).data.displayTrack(raw);
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _MiniPlayer(track: track, player: _player, onTap: _openNowPlaying),
          OfflineSeekBar(
            positions: _player.positionStream,
            durations: _player.durationStream,
            initialPosition: _player.position,
            fallbackDuration: Duration(milliseconds: track.durationMs),
            onSeek: (position) => _player.seek(position),
          ),
        ],
      );
    },
  );

  Future<void> _openOfflineFiles() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => OfflineDownloadsScreen(
          store: AudioLibrary.offline,
          onPlay: _playOfflineTrack,
          onPlayAlbum: _playOfflineAlbum,
          removalState: _audioRuntime.offlineRemovalState,
          delete: _deleteOfflineDownload,
          playerBar: _routePlayerBar(),
        ),
      ),
    );
    if (mounted) await _loadLibrary(restorePlayback: false);
  }

  Future<void> _openHistory() => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => ListeningHistoryScreen(
        store: _memory,
        tracks: _tracks,
        onPlay: _playQueue,
      ),
    ),
  );

  Future<void> _loadLibrary({bool restorePlayback = true}) async {
    final report = restorePlayback ? reportStartupStage : null;
    report?.call('libraryLoadStarted');
    try {
      if (!kIsWeb &&
          defaultTargetPlatform == TargetPlatform.android &&
          _audioRuntime.store.ready) {
        try {
          await RenameTitleRecovery(
            journal: const DeviceRenameTitleJournal(),
            saved: _audioRuntime.store,
          ).recover();
        } catch (_) {
          if (mounted) _showMessage(context.appStrings.renameFileDisplayError);
        }
      }
      final rows = await _audioLibraryChannel.loadCatalog(report: report);
      final selected = await _audioLibraryChannel.invokeListMethod<String>(
        'loadSourceFolders',
      );
      report?.call('catalogRead');
      if (!mounted) return;
      setState(() {
        _selectedFolders = selected?.toSet();
        _allTracks = rows
            .whereType<Map<Object?, Object?>>()
            .map(AudioTrack.fromMap)
            .toList(growable: false);
      });
      report?.call('catalogMapped');
      if (restorePlayback) {
        await _memoryController.initialize(
          _allTracks,
          restoreQueue:
              _audioRuntime.store.data.audioFeatures.restoreQueueOnLaunch,
        );
        report?.call('playbackMemoryReady');
      }
    } on MissingPluginException {
      // Other platforms will provide their own library storage adapter.
    } catch (_) {
      if (mounted) {
        _showMessage(context.appStrings.uiCouldNotLoadTheLibraryScanYour);
      }
    } finally {
      if (mounted) setState(() => _isLoadingLibrary = false);
    }
  }

  Future<void> _manageSourceFolders() async {
    if (_isScanning || _isLoadingLibrary || _isManagingSources) return;
    _isManagingSources = true;
    try {
      final type = await showModalBottomSheet<String>(
        context: context,
        builder: (context) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.folder_open_rounded),
                title: Text(
                  AudioLibrary.isWindows
                      ? context.appStrings.uiMusicOnYourPC
                      : context.appStrings.uiMusicOnYourPhone,
                ),
                onTap: () => Navigator.pop(context, 'local'),
              ),
              ListTile(
                leading: const Icon(Icons.dns_outlined),
                title: Text(context.appStrings.uiNavidromeServer),
                subtitle: Text(context.appStrings.uiURLAndUserAccount),
                onTap: () => Navigator.pop(context, 'server'),
              ),
            ],
          ),
        ),
      );
      if (!mounted || type == null) return;
      if (type == 'server') {
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) =>
                NavidromeSourcesScreen(repository: AudioLibrary.navidrome),
          ),
        );
        if (mounted) await _loadLibrary(restorePlayback: false);
      } else {
        await _manageSourceFoldersInner();
      }
    } catch (_) {
      if (mounted) _showMessage(context.appStrings.uiCouldNotLoadMusicSources);
    } finally {
      _isManagingSources = false;
    }
  }

  Future<void> _manageSourceFoldersInner() async {
    if (AudioLibrary.isWindows) {
      final action = await showModalBottomSheet<String>(
        context: context,
        builder: (context) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.create_new_folder_outlined),
                title: Text(context.appStrings.uiAddAFolderFromYourPC),
                onTap: () => Navigator.pop(context, 'add'),
              ),
              ListTile(
                leading: const Icon(Icons.checklist_rounded),
                title: Text(context.appStrings.uiChooseVisibleFolders),
                onTap: () => Navigator.pop(context, 'visible'),
              ),
              ListTile(
                leading: const Icon(Icons.folder_off_outlined),
                title: Text(context.appStrings.uiRemoveAFolderFromTheLibrary),
                subtitle: Text(context.appStrings.uiFilesStayOnYourPC),
                onTap: () => Navigator.pop(context, 'remove'),
              ),
            ],
          ),
        ),
      );
      if (action == null || !mounted) return;
      if (action == 'remove') {
        final roots =
            await _audioLibraryChannel.invokeListMethod<String>(
              'loadAudioRoots',
            ) ??
            [];
        if (!mounted) return;
        if (roots.isEmpty) {
          _showMessage(context.appStrings.uiYouHaveNotAddedAnyFoldersYet);
          return;
        }
        final folder = await showDialog<String>(
          context: context,
          builder: (context) => SimpleDialog(
            title: Text(context.appStrings.uiRemoveFromLibrary),
            children: roots
                .map(
                  (root) => SimpleDialogOption(
                    onPressed: () => Navigator.pop(context, root),
                    child: Text(root),
                  ),
                )
                .toList(),
          ),
        );
        if (folder == null || !mounted) return;
        setState(() => _isScanning = true);
        try {
          final rows = await _audioLibraryChannel.invokeListMethod<Object?>(
            'removeAudioFolder',
            {'folder': folder},
          );
          if (!mounted) return;
          setState(
            () => _allTracks = (rows ?? [])
                .whereType<Map<Object?, Object?>>()
                .map(AudioTrack.fromMap)
                .toList(),
          );
          _showMessage(
            context.appStrings.uiFolderRemovedFromTheLibraryFilesStayed,
          );
        } catch (_) {
          if (mounted) {
            _showMessage(context.appStrings.uiCouldNotRemoveTheFolderFromThe);
          }
        } finally {
          if (mounted) setState(() => _isScanning = false);
        }
        return;
      }
      if (action == 'add') {
        setState(() => _isScanning = true);
        try {
          final rows = await _audioLibraryChannel.invokeListMethod<Object?>(
            'chooseAudioFolder',
          );
          final selected = await _audioLibraryChannel.invokeListMethod<String>(
            'loadSourceFolders',
          );
          if (rows == null || !mounted) return;
          setState(() {
            _allTracks = rows
                .whereType<Map<Object?, Object?>>()
                .map(AudioTrack.fromMap)
                .toList();
            _selectedFolders = selected?.toSet();
            _selectedTab = 1;
            _libraryMode = _LibraryMode.songs;
            _groupFilter = null;
          });
          _showMessage(context.appStrings.tracksInLibrary(_tracks.length));
        } catch (_) {
          if (mounted) {
            _showMessage(context.appStrings.uiCouldNotReadTheFolderCheckThat);
          }
        } finally {
          if (mounted) setState(() => _isScanning = false);
        }
        return;
      }
    }
    _isManagingSources = true;
    try {
      if (_allTracks.isEmpty) await _scanAudio();
      if (!mounted || _allTracks.isEmpty) return;
      final counts = <String, int>{};
      for (final track in _allTracks.where(
        (track) => !track.uri.startsWith('aura://navidrome/'),
      )) {
        counts.update(track.folder, (value) => value + 1, ifAbsent: () => 1);
      }
      for (final folder in _selectedFolders ?? <String>{}) {
        counts.putIfAbsent(folder, () => 0);
      }
      final selection = await Navigator.of(context).push<SourceFolderSelection>(
        MaterialPageRoute(
          builder: (_) => SourceFoldersScreen(
            folderCounts: counts,
            selectedFolders: _selectedFolders,
          ),
        ),
      );
      if (selection == null || !mounted) return;
      await _audioLibraryChannel.invokeMethod<void>('saveSourceFolders', {
        'folders': selection.folders?.toList(),
      });
      if (!mounted) return;
      setState(() => _selectedFolders = selection.folders);
      _showMessage(context.appStrings.sourcesSaved(_tracks.length));
    } catch (_) {
      if (mounted) {
        _showMessage(context.appStrings.uiCouldNotSaveSourcesTryAgain);
      }
    } finally {
      _isManagingSources = false;
    }
  }

  AudioTrack? get _currentTrack {
    final track = audioTrackOf(_player.sequenceState.currentSource);
    return track == null ? null : _audioRuntime.store.data.displayTrack(track);
  }

  Future<void> _playQueue(
    List<AudioTrack> queue,
    int index, {
    bool album = false,
  }) async {
    if (queue.isEmpty || index < 0 || index >= queue.length) return;
    FocusManager.instance.primaryFocus?.unfocus();
    _memoryController.beginQueueChange();
    try {
      await _audioRuntime.loadQueue(queue, index, album: album);
      _memoryController.endQueueChange();
      await _memoryController.flush();
      await _audioRuntime.play();
    } catch (_) {
      _memoryController.endQueueChange();
      if (!mounted) return;
      _showMessage(context.appStrings.uiCouldNotPlayTheTrackTryScanning);
    }
  }

  Future<bool> _deleteOfflineDownload(
    String uri, {
    required bool removeFromQueue,
  }) => _audioRuntime.removeOfflineDownload(
    uri,
    removeFromQueue: removeFromQueue,
    remove: () => AudioLibrary.offline.remove(uri),
  );

  bool _canMoveOfflineStorage() =>
      !backgroundDownloads.running &&
      !backgroundDownloads.starting &&
      !_player.sequence.any(
        (source) =>
            source is UriAudioSource &&
            source.uri.scheme == 'file' &&
            (audioTrackOf(source)?.uri.startsWith('aura://navidrome/') ??
                false),
      );

  Future<List<AudioTrack>> _playOfflineAlbum(List<AudioTrack> tracks) async {
    FocusManager.instance.primaryFocus?.unfocus();
    _memoryController.beginQueueChange();
    final List<AudioTrack> skipped;
    try {
      skipped = await _audioRuntime.loadOfflineAlbum(
        tracks,
        AudioLibrary.offline,
      );
    } finally {
      _memoryController.endQueueChange();
    }
    if (skipped.length < tracks.length) {
      await _memoryController.flush();
      await _audioRuntime.play();
    }
    return skipped;
  }

  Future<void> _playOfflineTrack(
    AudioTrack track,
    Future<Uri?> Function() resolve,
  ) async {
    FocusManager.instance.primaryFocus?.unfocus();
    _memoryController.beginQueueChange();
    try {
      await _audioRuntime.loadOfflineTrack(track, resolve);
    } finally {
      _memoryController.endQueueChange();
    }
    await _memoryController.flush();
    await _audioRuntime.play();
  }

  Future<void> _openNowPlaying() async {
    if (_currentTrack == null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.auraSurface,
      builder: (context) =>
          _NowPlayingSheet(player: _player, controls: _playbackSettings!),
    );
  }

  @override
  void dispose() {
    _albumSearch.dispose();
    _favoriteDownloads?.dispose();
    _searchHistory.dispose();
    _playbackSettings?.dispose();
    _memoryController.dispose();
    _memory.removeListener(_memoryChanged);
    _memory.dispose();
    _sequenceSubscription.cancel();
    unawaited(_audioRuntime.dispose());
    super.dispose();
  }

  void _openLibrary(_LibraryMode mode) {
    setState(() {
      _selectedTab = 1;
      _libraryMode = mode;
      _libraryOverview = false;
      _groupFilter = null;
    });
  }

  void _selectTab(int index) => setState(() {
    _selectedTab = index;
    if (index == 1) {
      _resetLibraryLanding(
        SavedMusicScope.of(context).data.navigation.libraryLanding,
      );
    }
  });

  void _resetLibraryLanding(LibraryLanding landing) {
    _libraryOverview = landing == LibraryLanding.categories;
    _groupFilter = null;
    _libraryMode = switch (landing) {
      LibraryLanding.categories || LibraryLanding.tracks => _LibraryMode.songs,
      LibraryLanding.albums => _LibraryMode.albums,
      LibraryLanding.artists => _LibraryMode.artists,
      LibraryLanding.playlists => _LibraryMode.playlists,
      LibraryLanding.favorites => _LibraryMode.favorites,
    };
  }

  void _openSearch() {
    if (!SavedMusicScope.of(context).data.navigation.hidden
        .contains(AppTab.search)) {
      setState(() => _selectedTab = 2);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (routeContext) => Scaffold(
          appBar: AppBar(title: Text(routeContext.appStrings.navigationSearch)),
          body: SearchScreen(
            tracks: _tracks,
            searchHistory: _searchHistory,
            isScanning: _isScanning,
            onAddSource: () {
              Navigator.of(routeContext).pop();
              _manageSourceFolders();
            },
            onTrackSelected: _playQueue,
          ),
        ),
      ),
    );
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  Future<void> _scanAudio() async {
    if (_isScanning || _isLoadingLibrary) return;
    setState(() => _isScanning = true);

    try {
      final hasServerTracks = _allTracks.any(
        (track) => track.uri.startsWith('aura://navidrome/'),
      );
      if (hasServerTracks) {
        for (final server in await AudioLibrary.navidrome.servers()) {
          await AudioLibrary.navidrome.connect(server);
        }
      }
      final serverOnly =
          hasServerTracks &&
          _allTracks.every(
            (track) => track.uri.startsWith('aura://navidrome/'),
          );
      final rows =
          await _audioLibraryChannel.invokeListMethod<Object?>(
            serverOnly ? 'loadLibrary' : 'scanAudio',
          ) ??
          const <Object?>[];
      final tracks = rows
          .whereType<Map<Object?, Object?>>()
          .map(AudioTrack.fromMap)
          .toList(growable: false);

      if (!mounted) return;
      setState(() {
        _allTracks = tracks;
        _selectedTab = 1;
      });
      _showMessage(
        _tracks.isEmpty
            ? context.appStrings.uiNoAudioFilesFoundOnTheDevice
            : context.appStrings.tracksInFolders(_tracks.length),
      );
    } on PlatformException catch (error) {
      if (!mounted) return;
      _showMessage(
        error.code == 'permission_denied'
            ? context.appStrings.uiAllowMusicAccessToScanYourLibrary
            : context.appStrings.uiCouldNotScanYourMusicTryAgain,
      );
    } on MissingPluginException {
      if (!mounted) return;
      _showMessage(
        context.appStrings.uiLibraryScanningIsCurrentlyAvailableOnAndroid,
      );
    } catch (_) {
      if (!mounted) return;
      _showMessage(context.appStrings.uiAProblemOccurredWhileScanningMusic);
    } finally {
      if (mounted) setState(() => _isScanning = false);
    }
  }

  Future<void> _renameTrack(AudioTrack track) async {
    if (_renaming || _isScanning || _isLoadingLibrary || _isManagingSources) {
      return;
    }
    final store = SavedMusicScope.of(context);
    if (!store.ready || !_memory.ready) return;
    final strings = context.appStrings;
    if (AudioLibrary.isWindows &&
        _player.sequence.any(
          (source) => audioTrackOf(source)?.uri == track.uri,
        )) {
      _showMessage(strings.renameFileQueueError);
      return;
    }
    String filename;
    try {
      filename = (await _audioLibraryChannel.invokeMethod<String>(
        'getAudioFileName',
        {'uri': track.uri},
      ))!;
    } catch (_) {
      if (mounted) _showMessage(strings.renameFileError);
      return;
    }
    if (!mounted) return;
    final extension = p.extension(filename);
    if (extension.isEmpty) {
      _showMessage(strings.renameFileError);
      return;
    }
    final name = await showDialog<String>(
      context: context,
      builder: (_) => RenameAudioDialog(filename: filename),
    );
    if (name == null || !mounted) return;
    final sameFilename =
        renamedAudioFilename(filename, name).toLowerCase() ==
        filename.toLowerCase();
    if (sameFilename) {
      try {
        await store.setTrackTitle(track.uri, name);
        if (mounted) _showMessage(strings.renameFileSuccess);
      } catch (_) {
        if (mounted) _showMessage(strings.renameFileError);
      }
      return;
    }
    _renaming = true;
    var locked = false;
    var recoveryFailed = false;
    var prepared = false;
    var fileRenamed = false;
    String? message;
    final titleRecovery =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.android
        ? RenameTitleRecovery(
            journal: const DeviceRenameTitleJournal(),
            saved: store,
          )
        : null;
    final navigator = Navigator.of(context, rootNavigator: true);
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const PopScope(
          canPop: false,
          child: Center(child: CircularProgressIndicator()),
        ),
      ),
    );
    try {
      if (titleRecovery != null) {
        await titleRecovery.prepare(
          uri: track.uri,
          original: filename,
          title: name,
        );
        prepared = true;
      }
      if (AudioLibrary.isWindows) {
        await _memoryController.flush();
        _memoryController.beginQueueChange();
        locked = true;
        await store.flush();
        await _memory.flush();
      }
      fileRenamed =
          await _audioLibraryChannel.invokeMethod<bool>('renameAudioFile', {
            'uri': track.uri,
            'name': name,
          }) ??
          false;
      if (titleRecovery != null) {
        if (fileRenamed) {
          final result = await titleRecovery.recover();
          if (result != RenameTitleRecoveryResult.applied) {
            throw StateError('Could not confirm renamed file');
          }
        } else {
          await titleRecovery.complete();
        }
        prepared = false;
      }
      if (AudioLibrary.isWindows) {
        await store.load();
        await _memory.load();
        if (!store.ready || !_memory.ready) throw StateError('Reload failed');
      }
      await _loadLibrary(restorePlayback: false);
      message = fileRenamed
          ? strings.renameFileSuccess
          : strings.renameFileCancelled;
    } catch (_) {
      if (titleRecovery != null && prepared) {
        try {
          final result = await titleRecovery.recover();
          if (result == RenameTitleRecoveryResult.applied) {
            fileRenamed = true;
            message = strings.renameFileSuccess;
          } else if (result == RenameTitleRecoveryResult.deferred) {
            message = fileRenamed
                ? strings.renameFileDisplayError
                : strings.renameFileError;
          }
        } catch (_) {
          message = fileRenamed
              ? strings.renameFileDisplayError
              : strings.renameFileError;
        }
      }
      if (AudioLibrary.isWindows && locked) {
        try {
          await _audioLibraryChannel.invokeMethod<bool>('recoverRename');
          await store.load();
          await _memory.load();
          if (!store.ready || !_memory.ready) {
            throw StateError('Recovery failed');
          }
          await _loadLibrary(restorePlayback: false);
        } catch (_) {
          recoveryFailed = true;
          if (mounted) setState(() => _renameRecoveryRequired = true);
        }
      }
      message ??= strings.renameFileError;
    } finally {
      if (locked && !recoveryFailed) _memoryController.endQueueChange();
      _renaming = false;
      if (navigator.mounted) navigator.pop();
      if (mounted && !recoveryFailed && message != null) _showMessage(message);
    }
  }

  Widget _page() {
    switch (_selectedTab) {
      case 0:
        return _HomeScreen(
          history: _memory.data.history,
          onOffline: _openOfflineFiles,
          onAddSource: _manageSourceFolders,
          onSearch: _openSearch,
          onBrowse: _openLibrary,
          trackCount: _tracks.length,
          tracks: _tracks,
          recentTracks: _recentTracks,
          onPlay: _playQueue,
          onHistory: _openHistory,
          isScanning: _isScanning,
        );
      case 1:
        if (_libraryOverview) {
          final tracks = _tracks;
          return _LibraryOverview(
            tracks: tracks,
            onSearch: _openSearch,
            onPlay: _playQueue,
            onBrowse: _openLibrary,
            onSources: _manageSourceFolders,
          );
        }
        if (_libraryMode == _LibraryMode.playlists ||
            _libraryMode == _LibraryMode.favorites) {
          return SavedMusicScreen(
            key: ValueKey(_libraryMode),
            tracks: _tracks,
            onPlay: _playQueue,
            initialFavorites: _libraryMode == _LibraryMode.favorites,
            listeningHistory: _memory.data.history,
          );
        }
        return _CollectionScreen(
          albumSearch: _albumSearch,
          albumTracks: _folderTracks,
          playerBar: _routePlayerBar,
          tracks: _tracks,
          hasHiddenTracks: _folderTracks.isNotEmpty,
          onFilters: _openFilters,
          isScanning: _isScanning,
          onAddSource: _scanAudio,
          onManageSources: _manageSourceFolders,
          mode: _libraryMode,
          groupFilter: _groupFilter,
          onOpenGroup: (group) => setState(() => _groupFilter = group),
          onBackToGroups: () => setState(() => _groupFilter = null),
          onAlbumSelected: (tracks, index) =>
              _playQueue(tracks, index, album: true),
          onTrackSelected: _playQueue,
        );
      case 2:
        return SearchScreen(
          tracks: _tracks,
          searchHistory: _searchHistory,
          isScanning: _isScanning,
          onAddSource: _manageSourceFolders,
          onTrackSelected: _playQueue,
        );
      default:
        return SettingsScreen(
          searchHistory: _searchHistory,
          onBackup: _openBackup,
          onGenerated: () => Navigator.of(context).push<void>(
            MaterialPageRoute(
              builder: (_) => GeneratedFilesScreen(
                saved: SavedMusicScope.of(context),
                memory: _memory,
                tracks: _allTracks,
                covers: albumArtwork,
                onBackup: _openBackup,
              ),
            ),
          ),
          onOfflineFiles: _openOfflineFiles,
          canMoveOfflineStorage: _canMoveOfflineStorage,
          controls: _playbackSettings!,
          sourceSummary: _selectedFolders == null
              ? context.appStrings.allFoldersSummary(_tracks.length)
              : context.appStrings.selectedFoldersSummary(
                  _selectedFolders!.length,
                  _tracks.length,
                ),
          onManageSources: _manageSourceFolders,
          onFilters: _openFilters,
          filtersReady: _memory.ready,
          onHistory: _openHistory,
          onScan: _scanAudio,
          isScanning: _isScanning,
        );
    }
  }

  @override
  Widget build(BuildContext context) => _RenameScope(
    onRename: _renameTrack,
    onOfflineChanged: () => unawaited(_loadLibrary(restorePlayback: false)),
    offlineRemovalState: _audioRuntime.offlineRemovalState,
    deleteOffline: _deleteOfflineDownload,
    child: _buildShell(context),
  );

  Widget _buildShell(BuildContext context) {
    if (_renameRecoveryRequired) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(context.appStrings.renameFileRecovery),
          ),
        ),
      );
    }
    final navigation = SavedMusicScope.of(context).data.navigation;
    if (AudioLibrary.isWindows && MediaQuery.sizeOf(context).width >= 900) {
      return Scaffold(
        body: SafeArea(
          child: Row(
            children: [
              AuraNavigation(
                preferences: navigation,
                selected: AppTab.values[_selectedTab],
                onSelected: (tab) => _selectTab(tab.index),
                rail: true,
                leading: Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Text(
                    'Aura',
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                      color: context.auraAccent,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  children: [
                    Expanded(
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1100),
                          child: _isLoadingLibrary
                              ? Center(
                                  child: CircularProgressIndicator(
                                    color: context.auraAccent,
                                  ),
                                )
                              : _page(),
                        ),
                      ),
                    ),
                    if (_currentTrack != null)
                      _MiniPlayer(
                        track: _currentTrack!,
                        player: _player,
                        onTap: _openNowPlaying,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      body: SafeArea(
        child: _isLoadingLibrary
            ? Center(
                child: CircularProgressIndicator(color: context.auraAccent),
              )
            : _page(),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: AuraNavigation(
          preferences: navigation,
          selected: AppTab.values[_selectedTab],
          onSelected: (tab) => _selectTab(tab.index),
          miniPlayer: _currentTrack == null
              ? null
              : _MiniPlayer(
                  track: _currentTrack!,
                  player: _player,
                  onTap: _openNowPlaying,
                  integrated: navigation.style == BottomBarStyle.integrated,
                ),
        ),
      ),
    );
  }
}

class _HomeScreen extends StatelessWidget {
  const _HomeScreen({
    required this.history,
    required this.onOffline,
    required this.onAddSource,
    required this.onSearch,
    required this.onBrowse,
    required this.trackCount,
    required this.tracks,
    required this.recentTracks,
    required this.onPlay,
    required this.onHistory,
    required this.isScanning,
  });

  final VoidCallback onAddSource;
  final VoidCallback onSearch;
  final ValueChanged<_LibraryMode> onBrowse;
  final int trackCount;
  final List<AudioTrack> tracks;
  final List<AudioTrack> recentTracks;
  final _TrackSelection onPlay;
  final VoidCallback onHistory;
  final bool isScanning;

  @override
  Widget build(BuildContext context) {
    final saved = SavedMusicScope.of(context).data;
    final s = context.appStrings;
    void open(HomeLink link) {
      switch (link) {
        case HomeLink.favorites:
          onBrowse(_LibraryMode.favorites);
        case HomeLink.playlists:
          onBrowse(_LibraryMode.playlists);
        case HomeLink.offline:
          onOffline();
        case HomeLink.five:
          final rated = tracks
              .where((t) => saved.ratingOf(t.uri) == 5)
              .toList();
          Navigator.push<void>(
            context,
            MaterialPageRoute(
              builder: (_) => Scaffold(
                appBar: AppBar(title: Text(s.homeFive)),
                body: rated.isEmpty
                    ? Center(child: Text(s.uiNoTracksMatchTheSelectedRating))
                    : ListView.builder(
                        itemCount: rated.length,
                        itemBuilder: (_, i) => _AudioTrackTile(
                          track: rated[i],
                          onTap: () => onPlay(rated, i),
                        ),
                      ),
              ),
            ),
          );
      }
    }

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
          children: [
            _TopBar(onSearch: onSearch),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: DayGreeting(
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      letterSpacing: -.5,
                    ),
                  ),
                ),
                if (trackCount > 0) ...[
                  IconButton(
                    tooltip: s.uiListeningHistory,
                    onPressed: onHistory,
                    icon: const Icon(Icons.history_rounded),
                  ),
                  IconButton(
                    tooltip: s.homeShuffle,
                    onPressed: () => onPlay(tracks.toList()..shuffle(), 0),
                    icon: Icon(
                      Icons.shuffle_rounded,
                      color: context.auraAccent,
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            if (trackCount == 0) ...[
              Text(
                s.uiWhereIsYourMusic,
                style: TextStyle(color: context.auraMuted),
              ),
              const SizedBox(height: 18),
              _SourceCard(onTap: onAddSource, isScanning: isScanning),
              const SizedBox(height: 24),
              _SectionTitle(
                title: s.uiYourLibrary,
                trailing: s.groupTracks(trackCount),
              ),
              const SizedBox(height: 14),
              _BrowseGrid(onTap: onBrowse),
              if (saved.libraryPages.homeRecent) ...[
                const SizedBox(height: 18),
                const _EmptyListeningCard(),
              ],
            ] else
              HomePanel(
                style: saved.navigation.homeStyle,
                tracks: tracks,
                recent: recentTracks,
                history: history,
                saved: saved,
                offline: const _OfflineCount(),
                onOpen: open,
                onPlay: onPlay,
                onHistory: onHistory,
                tile: (t, tap) => _AudioTrackTile(track: t, onTap: tap),
                empty: const _EmptyListeningCard(),
              ),
          ],
        ),
      ),
    );
  }

  final Iterable<ListeningEntry> history;
  final VoidCallback onOffline;
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.onSearch});

  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const AuraLogo(),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'AURA',
                style: TextStyle(
                  color: context.auraMuted,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.7,
                ),
              ),
              SizedBox(height: 3),
              Text(
                context.appStrings.uiYourLibrary,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
        IconButton.filledTonal(
          tooltip: context.appStrings.navigationSearch,
          onPressed: onSearch,
          icon: const Icon(Icons.search_rounded),
          style: IconButton.styleFrom(
            backgroundColor: context.auraSurface,
            foregroundColor: context.auraOnSurface,
          ),
        ),
      ],
    );
  }
}

class _SourceCard extends StatelessWidget {
  const _SourceCard({required this.onTap, required this.isScanning});

  final VoidCallback onTap;
  final bool isScanning;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(26),
      child: InkWell(
        onTap: isScanning ? null : onTap,
        borderRadius: BorderRadius.circular(26),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                context.auraAccent.withValues(alpha: .2),
                context.auraSurface,
                context.auraSettingsSurface,
              ],
            ),
          ),
          child: Stack(
            children: [
              Positioned(
                right: -42,
                top: -74,
                child: Container(
                  width: 220,
                  height: 220,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: context.auraAccent.withValues(alpha: 0.08),
                  ),
                ),
              ),
              Positioned(
                right: 15,
                bottom: 4,
                child: Icon(
                  Icons.graphic_eq_rounded,
                  size: 116,
                  color: context.auraOnSurface.withValues(alpha: 0.06),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(21),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: context.auraAccent.withValues(alpha: .1),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        context.appStrings.uiSTARTWITHASOURCE,
                        style: TextStyle(
                          color: context.auraAccent,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.2,
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      context.appStrings.uiAddYourMusic,
                      style: TextStyle(
                        fontSize: 23,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.4,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      AudioLibrary.isWindows
                          ? context.appStrings.uiPCOrNavidromeServer
                          : context.appStrings.uiPhoneOrNavidromeServer,
                      style: TextStyle(color: context.auraMuted, fontSize: 14),
                    ),
                    const SizedBox(height: 15),
                    FilledButton.icon(
                      onPressed: isScanning ? null : onTap,
                      icon: isScanning
                          ? SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: context.auraOnAccent,
                              ),
                            )
                          : const Icon(Icons.add_rounded, size: 19),
                      label: Text(
                        isScanning
                            ? context.appStrings.uiScanning
                            : context.appStrings.uiAddASource,
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor: context.auraAccent,
                        foregroundColor: context.auraOnAccent,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 15,
                          vertical: 11,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, this.trailing});

  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
        ),
        const SizedBox(width: 8),
        if (trailing != null)
          Text(
            trailing!,
            style: TextStyle(color: context.auraMuted, fontSize: 12),
          ),
      ],
    );
  }
}

_LibraryMode? _modeOf(LibrarySection section) => switch (section) {
  LibrarySection.albums => _LibraryMode.albums,
  LibrarySection.artists => _LibraryMode.artists,
  LibrarySection.tracks => _LibraryMode.songs,
  LibrarySection.playlists => _LibraryMode.playlists,
  LibrarySection.favorites => _LibraryMode.favorites,
  LibrarySection.sources => null,
  LibrarySection.genres => _LibraryMode.genres,
};

class _BrowseGrid extends StatelessWidget {
  const _BrowseGrid({required this.onTap});
  final ValueChanged<_LibraryMode> onTap;
  @override
  Widget build(BuildContext context) {
    final items = LibrarySection.values
        .where((s) => s != LibrarySection.sources)
        .toList();
    return LayoutBuilder(
      builder: (context, constraints) => GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: items.length,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: libraryGridColumns(
            constraints.maxWidth,
            3,
            MediaQuery.textScalerOf(context).scale(12) / 12,
          ),
          mainAxisExtent: 88 + MediaQuery.textScalerOf(context).scale(12) * 2,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
        ),
        itemBuilder: (context, index) {
          final section = items[index];
          final item = _modeOf(section)!;
          return Material(
            color: context.auraSurface,
            borderRadius: BorderRadius.circular(8),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => onTap(item),
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(item.icon, color: context.auraAccent, size: 26),
                    const SizedBox(height: 16),
                    Text(
                      librarySectionLabel(context, section),
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _LibraryOverview extends StatelessWidget {
  const _LibraryOverview({
    required this.tracks,
    required this.onBrowse,
    required this.onSources,
    required this.onSearch,
    required this.onPlay,
  });
  final List<AudioTrack> tracks;
  final ValueChanged<_LibraryMode> onBrowse;
  final VoidCallback onSources, onSearch;
  final _TrackSelection onPlay;
  @override
  Widget build(BuildContext context) {
    final saved = SavedMusicScope.of(context).data;
    final strings = context.appStrings;
    final counts = libraryCounts(tracks, saved);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 920),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    strings.uiLibrary,
                    style: Theme.of(context).textTheme.headlineSmall
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  tooltip: strings.navigationSearch,
                  onPressed: onSearch,
                  icon: const Icon(Icons.search_rounded),
                ),
                IconButton(
                  tooltip: strings.homeShuffle,
                  onPressed: counts[LibrarySection.tracks] == 0
                      ? null
                      : () => onPlay(saved.ratedTracks(tracks)..shuffle(), 0),
                  color: context.auraAccent,
                  icon: const Icon(Icons.shuffle_rounded),
                ),
              ],
            ),
            Text(
              strings.groupTracks(counts[LibrarySection.tracks]!),
              style: TextStyle(color: context.auraMuted, fontSize: 13),
            ),
            const SizedBox(height: 14),
            LibraryPanel(
              style: saved.navigation.libraryStyle,
              preferences: saved.libraryPages,
              counts: counts,
              onOpen: (section) {
                if (section == LibrarySection.sources) {
                  onSources();
                  return;
                }
                onBrowse(_modeOf(section)!);
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _OfflineCount extends StatefulWidget {
  const _OfflineCount();
  @override
  State<_OfflineCount> createState() => _OfflineCountState();
}

class _OfflineCountState extends State<_OfflineCount> {
  final store = AudioLibrary.offline;
  late Future<int> count;
  Timer? debounce;
  Future<int> load() async => (await store.mediaUsage()).tracks;
  void refresh() {
    debounce?.cancel();
    debounce = Timer(const Duration(milliseconds: 600), () {
      setState(() => count = load());
    });
  }

  @override
  void initState() {
    super.initState();
    count = load();
    store.addListener(refresh);
  }

  @override
  void dispose() {
    debounce?.cancel();
    store.removeListener(refresh);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<int>(
    future: count,
    builder: (_, snapshot) => Text(
      snapshot.hasData ? context.appStrings.groupTracks(snapshot.data!) : '—',
    ),
  );
}

class _EmptyListeningCard extends StatelessWidget {
  const _EmptyListeningCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: context.auraSurface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: context.auraOnSurface.withValues(alpha: 0.04),
        ),
      ),
      child: Row(
        children: [
          Icon(Icons.history_rounded, color: context.auraMuted, size: 24),
          SizedBox(width: 13),
          Expanded(
            child: Text(
              context.appStrings.uiYourListeningHistoryWillAppearHere,
              style: TextStyle(color: context.auraMuted, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}

class _CollectionScreen extends StatelessWidget {
  const _CollectionScreen({
    required this.albumSearch,
    required this.albumTracks,
    required this.playerBar,
    required this.tracks,
    required this.isScanning,
    required this.onAddSource,
    required this.onManageSources,
    required this.mode,
    required this.groupFilter,
    required this.onOpenGroup,
    required this.onBackToGroups,
    required this.onAlbumSelected,
    required this.onTrackSelected,
    required this.hasHiddenTracks,
    required this.onFilters,
  });

  final List<AudioTrack> tracks;
  final TextEditingController albumSearch;
  final List<AudioTrack> albumTracks;
  final Widget Function() playerBar;
  final bool isScanning;
  final VoidCallback onAddSource;
  final VoidCallback onManageSources;
  final _LibraryMode mode;
  final bool hasHiddenTracks;
  final VoidCallback onFilters;
  final String? groupFilter;
  final ValueChanged<String> onOpenGroup;
  final VoidCallback onBackToGroups;
  final _TrackSelection onAlbumSelected;
  final _TrackSelection onTrackSelected;

  @override
  Widget build(BuildContext context) {
    if (tracks.isEmpty && mode != _LibraryMode.albums) {
      return _SimplePage(
        eyebrow: context.appStrings.uiYOURCOLLECTION,
        title: context.appStrings.uiLibrary178,
        message: hasHiddenTracks
            ? context.appStrings.uiNoTracksMatchTheSelectedFilters
            : context.appStrings.uiChooseMusicFoldersToSeeTracksIn,
        icon: Icons.library_music_outlined,
        actionLabel: hasHiddenTracks
            ? context.appStrings.uiChangeFilters
            : isScanning
            ? context.appStrings.uiScanning
            : context.appStrings.uiChooseFolders,
        onAction: hasHiddenTracks
            ? onFilters
            : isScanning
            ? null
            : onManageSources,
      );
    }

    final store = SavedMusicScope.of(context);
    final saved = store.data;
    void openAlbum(String id) {
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => PersonalAlbumScreen(
            albumId: id,
            store: store,
            tracks: albumTracks,
            onPlay: onAlbumSelected,
            playerBar: playerBar(),
          ),
        ),
      );
    }

    Future<void> createAlbum() async {
      final id = await Navigator.of(context).push<String>(
        MaterialPageRoute(
          builder: (_) =>
              PersonalAlbumEditor(store: store, tracks: albumTracks),
        ),
      );
      if (id != null && context.mounted) openAlbum(id);
    }

    final pagePreferences = switch (mode) {
      _LibraryMode.artists => saved.libraryPages.artists,
      _LibraryMode.genres => saved.libraryPages.genres,
      _ => saved.libraryPages.albums,
    };
    String groupOf(AudioTrack track) => switch (mode) {
      _LibraryMode.artists => track.artist,
      _LibraryMode.genres => track.genre.trim(),
      _ => track.album,
    };
    final ratedTracks = saved.ratedTracks(tracks);
    final unsortedTracks = groupFilter == null
        ? ratedTracks
        : ratedTracks
              .where((track) {
                final value = groupOf(track);
                return value == groupFilter;
              })
              .toList(growable: false);
    int compareRatings(AudioTrack a, AudioTrack b) {
      final left = saved.ratingOf(a.uri), right = saved.ratingOf(b.uri);
      if (left == 0 && right != 0) return 1;
      if (right == 0 && left != 0) return -1;
      return saved.ratingOrder == RatingOrder.highest
          ? right.compareTo(left)
          : left.compareTo(right);
    }

    final inAlbum = mode == _LibraryMode.albums && groupFilter != null;
    final sort = saved.libraryPages.trackSortFor(inAlbum: inAlbum);
    final filteredTracks = sortLibraryTracks(
      unsortedTracks,
      sort,
      primary: saved.ratingOrder == RatingOrder.original
          ? null
          : compareRatings,
    );
    final numbered = inAlbum && sort == TrackSort.albumOrder;
    final showDiscs = numbered && filteredTracks.any((t) => t.discNumber > 1);
    final showGroups = mode != _LibraryMode.songs && groupFilter == null;
    final groups = <String, List<AudioTrack>>{};
    if (showGroups) {
      for (final track in ratedTracks) {
        final value = groupOf(track);
        groups.putIfAbsent(value, () => []).add(track);
      }
    }

    return NestedScrollView(
      key: ValueKey((mode, groupFilter)),
      headerSliverBuilder: (context, innerBoxIsScrolled) => [
        SliverToBoxAdapter(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 12, 14, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            context.appStrings.uiYOURCOLLECTION,
                            style: TextStyle(
                              color: context.auraAccent,
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.6,
                            ),
                          ),
                          SizedBox(height: 5),
                          Text(
                            groupFilter == ''
                                ? context.appStrings.unknownGroup
                                : groupFilter ?? mode.label(context),
                            style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (mode == _LibraryMode.albums &&
                        groupFilter != null &&
                        groupFilter!.trim().isNotEmpty)
                      AlbumCoverButton(album: groupFilter!),
                    if (groupFilter != null)
                      IconButton.filledTonal(
                        tooltip: context.appStrings.backToPage(
                          mode.label(context).toLowerCase(),
                        ),
                        onPressed: onBackToGroups,
                        icon: const Icon(Icons.arrow_back_rounded),
                      ),
                    IconButton.filledTonal(
                      tooltip: context.appStrings.uiScanAgain,
                      onPressed: isScanning ? null : onAddSource,
                      icon: isScanning
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.refresh_rounded),
                    ),
                    IconButton(
                      tooltip: context.appStrings.uiChooseFolders,
                      onPressed: isScanning ? null : onManageSources,
                      icon: const Icon(Icons.folder_open_rounded),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 0, 22, 12),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    showGroups
                        ? context.appStrings.groupCount(
                            groups.length +
                                (mode == _LibraryMode.albums
                                    ? saved.albums.length
                                    : 0),
                          )
                        : context.appStrings.foundTracks(filteredTracks.length),
                    style: TextStyle(color: context.auraMuted, fontSize: 13),
                  ),
                ),
              ),
              if ((mode == _LibraryMode.albums ||
                      mode == _LibraryMode.artists ||
                      mode == _LibraryMode.genres) &&
                  groupFilter != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 0, 22, 12),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: OfflineAlbumAction(
                      store: AudioLibrary.offline,
                      tracks: albumTracks
                          .where((track) => groupOf(track) == groupFilter)
                          .toList(),
                      group: switch (mode) {
                        _LibraryMode.artists => OfflineDownloadGroup.artist,
                        _LibraryMode.genres => OfflineDownloadGroup.genre,
                        _ => OfflineDownloadGroup.album,
                      },
                    ),
                  ),
                ),
              if (groupFilter != null && pagePreferences.showSummary)
                LibraryGroupSummary(tracks: filteredTracks, icon: mode.icon),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 22),
                child: RatingViewControls(),
              ),
              if (!showGroups)
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 8, 22, 14),
                  child: TrackSortControl(store: store, inAlbum: inAlbum),
                ),
            ],
          ),
        ),
      ],
      body: filteredTracks.isEmpty && !showGroups
          ? Center(
              child: Text(context.appStrings.uiNoTracksMatchTheSelectedRating),
            )
          : showGroups
          ? mode == _LibraryMode.albums
                ? AlbumSearchGroups(
                    groups: groups,
                    preferences: pagePreferences,
                    controller: albumSearch,
                    onOpen: onOpenGroup,
                    albums: saved.albums,
                    tracks: albumTracks,
                    onCreateAlbum: createAlbum,
                    onOpenAlbum: (album) => openAlbum(album.id),
                  )
                : LibraryGroups(
                    groups: groups,
                    preferences: pagePreferences,
                    icon: mode.icon,
                    onOpen: onOpenGroup,
                  )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 18),
              itemCount: filteredTracks.length,
              separatorBuilder: (context, index) => const SizedBox(height: 2),
              itemBuilder: (context, index) {
                final track = filteredTracks[index];
                final tile = _AudioTrackTile(
                  track: track,
                  showTrackNumber: numbered,
                  onTap: () => (inAlbum ? onAlbumSelected : onTrackSelected)(
                    filteredTracks,
                    index,
                  ),
                );
                if (!showDiscs) return tile;
                final disc = albumDiscSection(track);
                if (index > 0 &&
                    albumDiscSection(filteredTracks[index - 1]) == disc) {
                  return tile;
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        12,
                        index == 0 ? 8 : 18,
                        12,
                        8,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Semantics(
                              header: true,
                              child: Text(
                                disc == null
                                    ? context.appStrings.albumUnnumberedTracks
                                    : context.appStrings.albumDiscHeading(
                                        context.number(disc),
                                      ),
                                key: ValueKey(
                                  disc == null
                                      ? 'album-unnumbered'
                                      : 'album-disc-$disc',
                                ),
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                          ),
                          if (disc != null)
                            IconButton(
                              tooltip: context.appStrings.playOnlyDisc(
                                context.number(disc),
                              ),
                              icon: const Icon(Icons.play_arrow_rounded),
                              onPressed: () => onAlbumSelected(
                                albumDiscQueue(filteredTracks, disc),
                                0,
                              ),
                            ),
                        ],
                      ),
                    ),
                    tile,
                  ],
                );
              },
            ),
    );
  }
}

class _AudioTrackTile extends StatelessWidget {
  const _AudioTrackTile({
    required this.track,
    required this.onTap,
    this.showTrackNumber = false,
  });

  final bool showTrackNumber;

  final AudioTrack track;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final seconds = track.durationMs ~/ 1000;
    final title = Text(
      track.displayTitle,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontWeight: FontWeight.w600),
    );
    final number = showTrackNumber && track.trackNumber > 0
        ? context.number(track.trackNumber)
        : null;
    final duration =
        '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
    final details = [
      if (track.artist.isNotEmpty) track.artist,
      if (track.album.isNotEmpty) track.album,
    ].join(' · ');

    return Card(
      color: context.auraSurface,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ListTile(
        onTap: onTap,
        onLongPress: () => _showTrackDetails(context, track),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
        leading: TrackArtwork(
          uri: track.artworkUri.toString(),
          cacheKey: track.artworkKey,
          album: track.artworkAlbum,
          size: 46,
        ),
        title: number == null
            ? title
            : Row(
                children: [
                  Text(
                    number,
                    key: ValueKey(('album-track-number', track.uri)),
                    semanticsLabel:
                        '${context.appStrings.metadataTrackNumber} $number',
                    style: TextStyle(color: context.auraMuted),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: title),
                ],
              ),
        subtitle: Row(
          children: [
            Expanded(
              child: Text(
                details.isEmpty ? context.appStrings.uiUnknownArtist : details,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: context.auraMuted, fontSize: 12),
              ),
            ),
            TrackRatingBadge(uri: track.uri),
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              duration,
              style: TextStyle(color: context.auraMuted, fontSize: 12),
            ),
            SavedTrackActions(track: track),
          ],
        ),
      ),
    );
  }
}

Future<void> _togglePlayback(BuildContext context, AudioPlayer player) async {
  try {
    final duration = player.duration;
    final atEnd =
        player.processingState == ProcessingState.completed ||
        (duration != null &&
            duration > Duration.zero &&
            player.position >= duration);
    if (atEnd) {
      await player.seek(Duration.zero);
      await _audioRuntime.play();
    } else if (player.playing) {
      await _audioRuntime.pause();
    } else {
      await _audioRuntime.play();
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.appStrings.uiCouldNotResumeTheTrackTrySelecting,
          ),
        ),
      );
    }
  }
}

class _RenameScope extends InheritedWidget {
  const _RenameScope({
    required this.onRename,
    required this.onOfflineChanged,
    required this.offlineRemovalState,
    required this.deleteOffline,
    required super.child,
  });
  final Future<void> Function(AudioTrack) onRename;
  final VoidCallback onOfflineChanged;
  final OfflineRemovalState Function(String) offlineRemovalState;
  final OfflineDelete deleteOffline;
  static _RenameScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_RenameScope>();
  @override
  bool updateShouldNotify(_RenameScope oldWidget) => false;
}

Future<void> _showTrackDetails(BuildContext context, AudioTrack track) {
  final rename = _RenameScope.maybeOf(context);
  final seconds = track.durationMs ~/ 1000;
  final duration = seconds > 0
      ? '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}'
      : context.appStrings.uiUnknownDuration;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.auraSurface,
    builder: (context) {
      final saved = SavedMusicScope.of(context);
      final displayed = saved.data.displayTrack(track);
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      context.appStrings.uiTrackInformation,
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: context.appStrings.uiClose,
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                displayed.displayTitle,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 12),
              TextButton.icon(
                key: const ValueKey('edit-metadata-action'),
                icon: const Icon(Icons.edit_outlined),
                label: Text(context.appStrings.metadataEditInformation),
                onPressed: !saved.ready
                    ? null
                    : () {
                        final navigator = Navigator.of(context);
                        navigator.pop();
                        navigator.push<void>(
                          MaterialPageRoute(
                            builder: (_) => TrackMetadataEditScreen(
                              track: track,
                              store: saved,
                            ),
                          ),
                        );
                      },
              ),
              TextButton.icon(
                key: const ValueKey('online-metadata-action'),
                icon: const Icon(Icons.travel_explore_rounded),
                label: Text(context.appStrings.metadataFindInformation),
                onPressed: () {
                  final navigator = Navigator.of(context);
                  navigator.pop();
                  navigator.push<void>(
                    MaterialPageRoute(
                      builder: (_) => MetadataLookupScreen(track: displayed),
                    ),
                  );
                },
              ),
              TrackMetadataCorrections(track: track),
              if (rename != null &&
                  ((AudioLibrary.isWindows &&
                          Uri.tryParse(track.uri)?.scheme == 'file') ||
                      (!kIsWeb &&
                          defaultTargetPlatform == TargetPlatform.android &&
                          Uri.tryParse(track.uri)?.scheme == 'content')))
                TextButton.icon(
                  key: const ValueKey('rename-audio-file'),
                  icon: const Icon(Icons.drive_file_rename_outline),
                  label: Text(context.appStrings.renameFileTitle),
                  onPressed: () {
                    Navigator.pop(context);
                    unawaited(rename.onRename(track));
                  },
                ),
              if (Uri.tryParse(track.uri)?.scheme == 'aura')
                OfflineTrackAction(
                  store: AudioLibrary.offline,
                  track: track,
                  onChanged: rename?.onOfflineChanged,
                  removalState: rename?.offlineRemovalState,
                  delete: rename?.deleteOffline,
                ),
              Center(
                child: TrackRating(key: ValueKey(track.uri), uri: track.uri),
              ),
              for (final detail in [
                (context.appStrings.uiArtist, displayed.displayArtist),
                (
                  context.appStrings.uiAlbum,
                  displayed.album.isEmpty
                      ? context.appStrings.uiUnknownAlbum
                      : displayed.album,
                ),
                (context.appStrings.uiDuration, duration),
                (
                  context.appStrings.uiFolder,
                  track.folder.isEmpty
                      ? context.appStrings.uiUnknownFolder
                      : track.folder,
                ),
              ])
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        detail.$1,
                        style: TextStyle(
                          color: context.auraMuted,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 4),
                      SelectableText(detail.$2),
                    ],
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}

class _MiniPlayer extends StatelessWidget {
  const _MiniPlayer({
    this.integrated = false,
    required this.track,
    required this.player,
    required this.onTap,
  });

  final AudioTrack track;
  final AudioPlayer player;
  final VoidCallback onTap;
  final bool integrated;

  Future<void> _swipeToSkip(BuildContext context, bool next) async {
    if (next ? !player.hasNext : !player.hasPrevious) return;
    try {
      await _audioRuntime.skip(next);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.appStrings.uiPlaybackIsUnavailable)),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final features = SavedMusicScope.of(context).data.audioFeatures;
    final style = features.miniPlayerStyle;
    return StreamBuilder<PlayerState>(
      stream: player.playerStateStream,
      initialData: player.playerState,
      builder: (context, snapshot) {
        final state = snapshot.data!;
        return MiniPlayerPanel(
          integrated: integrated,
          player: player,
          track: track,
          style: style,
          buttons: features.buttonsFor(style),
          showProgress: features.showMiniProgress,
          playing:
              state.playing &&
              state.processingState != ProcessingState.completed,
          onOpen: onTap,
          onToggle: () => _togglePlayback(context, player),
          onSkip: _audioRuntime.skip,
          onSwipe: features.miniSwipeToSkip
              ? (next) => _swipeToSkip(context, next)
              : null,
        );
      },
    );
  }
}

class _AlbumProgressLabel extends StatelessWidget {
  const _AlbumProgressLabel({
    required this.player,
    required this.progress,
    required this.time,
  });
  final AudioPlayer player;
  final ({int position, int total}) progress;
  final AlbumTime? time;

  @override
  Widget build(BuildContext context) {
    final strings = context.appStrings;
    final label = strings.albumProgressLabel(
      context.number(progress.position),
      context.number(progress.total),
    );
    Widget display(String? remaining) => Tooltip(
      message: strings.playQueueCount(progress.total),
      child: TextButton.icon(
        key: const ValueKey('now-playing-album-progress'),
        onPressed: () => showPlaybackQueue(context, player),
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        icon: const Icon(Icons.queue_music_rounded, size: 18),
        label: Text(remaining == null ? label : '$label · $remaining'),
      ),
    );
    final estimate = time;
    if (estimate == null) return display(null);
    return StreamBuilder<double>(
      stream: player.speedStream,
      builder: (context, _) => StreamBuilder<Duration?>(
        stream: player.durationStream,
        builder: (context, _) {
          final duration = player.duration;
          final speed = player.speed;
          int? remaining(Duration position) =>
              estimate.secondsLeft(position, duration: duration, speed: speed);
          return StreamBuilder<int?>(
            stream: player.positionStream.map(remaining).distinct(),
            initialData: remaining(player.position),
            builder: (context, snapshot) {
              final seconds = snapshot.connectionState == ConnectionState.active
                  ? snapshot.data
                  : remaining(player.position);
              if (seconds == null) return display(null);
              return display(
                seconds <= 60
                    ? strings.albumSecondsLeft(seconds)
                    : strings.albumMinutesLeft((seconds + 59) ~/ 60),
              );
            },
          );
        },
      ),
    );
  }
}

class _NowPlayingSheet extends StatelessWidget {
  const _NowPlayingSheet({required this.player, required this.controls});
  final PlaybackSettingsController controls;

  final AudioPlayer player;

  String _format(Duration duration) {
    final seconds = duration.inSeconds;
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            24,
            14,
            24,
            24 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: StreamBuilder<SequenceState>(
            stream: player.sequenceStateStream,
            initialData: player.sequenceState,
            builder: (context, snapshot) {
              final original = audioTrackOf(snapshot.data?.currentSource);
              final track = original == null
                  ? null
                  : SavedMusicScope.of(context).data.displayTrack(original);
              if (track == null) {
                return Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(context.appStrings.uiTheQueueIsEmpty),
                );
              }
              final features = SavedMusicScope.of(context).data.audioFeatures;
              final sequence = snapshot.data ?? player.sequenceState;
              final progress = albumProgress(sequence);
              final panel = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          track.displayTitle,
                          key: const ValueKey('now-playing-title'),
                          textAlign: TextAlign.start,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (features.showPlayerFavorite)
                        SavedTrackActions(track: track, showPlaylist: false),
                      if (features.showPlayerTrackInfo)
                        IconButton(
                          tooltip: context.appStrings.uiTrackInformation,
                          onPressed: () => _showTrackDetails(context, track),
                          icon: Icon(
                            Icons.info_outline_rounded,
                            color: context.auraMuted,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 7),
                  Text(
                    track.displayArtist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: context.auraMuted, fontSize: 15),
                  ),
                  if (track.album.isNotEmpty || progress != null) ...[
                    const SizedBox(height: 5),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        if (track.album.isNotEmpty)
                          Text(
                            track.album,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: context.auraMuted,
                              fontSize: 13,
                            ),
                          ),
                        if (progress != null)
                          _AlbumProgressLabel(
                            player: player,
                            progress: progress,
                            time: AlbumTime.from(
                              sequence,
                              crossfadeSeconds: features.crossfadeSeconds,
                            ),
                          ),
                      ],
                    ),
                  ],
                  if (features.showPlayerLyrics)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton.icon(
                        icon: const Icon(Icons.lyrics_outlined),
                        label: Text(context.appStrings.lyricsTitle),
                        onPressed: () => Navigator.of(context).push<void>(
                          MaterialPageRoute(
                            builder: (_) => LyricsScreen(player: player),
                          ),
                        ),
                      ),
                    ),
                  StreamBuilder<Duration>(
                    stream: player.positionStream,
                    builder: (context, positionSnapshot) {
                      final position = positionSnapshot.data ?? Duration.zero;
                      return StreamBuilder<Duration?>(
                        stream: player.durationStream,
                        builder: (context, durationSnapshot) {
                          final duration =
                              durationSnapshot.data ??
                              Duration(milliseconds: track.durationMs);
                          final max = duration.inMilliseconds > 0
                              ? duration.inMilliseconds.toDouble()
                              : 1.0;
                          final value = position.inMilliseconds
                              .toDouble()
                              .clamp(0.0, max);
                          return Column(
                            children: [
                              Slider(
                                value: value,
                                max: max,
                                onChanged: duration.inMilliseconds <= 0
                                    ? null
                                    : (next) => player.seek(
                                        Duration(milliseconds: next.round()),
                                      ),
                                activeColor: context.auraAccent,
                                inactiveColor: context.auraMuted.withValues(
                                  alpha: .2,
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                ),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      _format(position),
                                      style: TextStyle(
                                        color: context.auraMuted,
                                        fontSize: 12,
                                      ),
                                    ),
                                    Text(
                                      _format(duration),
                                      style: TextStyle(
                                        color: context.auraMuted,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          );
                        },
                      );
                    },
                  ),
                  if (features.showPlayerRating) ...[
                    const SizedBox(height: 12),
                    TrackRating(key: ValueKey(track.uri), uri: track.uri),
                  ],
                  const SizedBox(height: 14),
                  StreamBuilder<PlayerState>(
                    stream: player.playerStateStream,
                    initialData: player.playerState,
                    builder: (context, snapshot) {
                      final state = snapshot.data!;
                      return PlaybackOptions(
                        player: player,
                        style: features.playerControlStyle,
                        playing:
                            state.playing &&
                            state.processingState != ProcessingState.completed,
                        onToggle: () => _togglePlayback(context, player),
                        onSkip: _audioRuntime.skip,
                      );
                    },
                  ),
                  if (features.showPlayerVolume)
                    _PlayerVolumeControl(controls: controls),
                  _PlaybackQuickSettings(controls: controls),
                ],
              );
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(
                        color: context.auraMuted.withValues(alpha: .4),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final viewport = MediaQuery.sizeOf(context);
                      final width = constraints.maxWidth;
                      final wideCover = math.min(
                        320.0,
                        math.min(width * .36, viewport.height * .58),
                      );
                      final panelWidth = math.max(
                        320.0,
                        MediaQuery.textScalerOf(context).scale(240),
                      );
                      final sideBySide =
                          viewport.width > viewport.height &&
                          width >= 560 &&
                          width - wideCover - 24 >= panelWidth;
                      final cover = TrackArtwork(
                        key: const ValueKey('now-playing-artwork'),
                        uri: track.artworkUri.toString(),
                        cacheKey: track.artworkKey,
                        album: track.artworkAlbum,
                        size: sideBySide ? wideCover : math.min(width, 380.0),
                        radius: 12,
                        fallbackIcon: Icons.graphic_eq_rounded,
                      );
                      if (sideBySide) {
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            cover,
                            const SizedBox(width: 24),
                            Expanded(child: panel),
                          ],
                        );
                      }
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [cover, const SizedBox(height: 20), panel],
                      );
                    },
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _SimplePage extends StatelessWidget {
  const _SimplePage({
    required this.eyebrow,
    required this.title,
    required this.message,
    required this.icon,
    this.actionLabel,
    this.onAction,
  });

  final String eyebrow;
  final String title;
  final String message;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: context.auraAccent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(24),
              ),
              child: Icon(icon, color: context.auraAccent, size: 34),
            ),
            const SizedBox(height: 24),
            Text(
              eyebrow,
              style: TextStyle(
                color: context.auraAccent,
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.7,
              ),
            ),
            const SizedBox(height: 9),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: context.auraMuted, height: 1.5),
            ),
            if (actionLabel != null) ...[
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: onAction,
                icon: const Icon(Icons.add_rounded),
                label: Text(actionLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
