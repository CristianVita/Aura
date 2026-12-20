import 'package:intl/intl.dart';

import 'audio_features.dart';
import 'appearance.dart';
import 'app_language.dart';
import 'navigation_preferences.dart';
import 'library_preferences.dart';
import 'audio_library.dart';

import 'dart:convert';

import 'package:flutter/widgets.dart';

import 'audio_track.dart';

enum RatingOrder { original, highest, lowest }

enum RatingStarSize { small, medium, large }

String formatRating(num rating) => rating == rating.roundToDouble()
    ? rating.toInt().toString()
    : NumberFormat('0.#', AppText.localeCode).format(rating);

bool _validRating(num value) =>
    value.isFinite && value >= 0 && value <= 5 && (value * 2) % 1 == 0;

const _trackMetadataLimit = 50000;

bool _validMetadataUri(String value, {bool allowUnavailable = false}) {
  if (value.isEmpty || value.length > 8192) return false;
  final uri = Uri.tryParse(value);
  if (uri == null ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    return false;
  }
  return switch (uri.scheme) {
    'file' => uri.path.isNotEmpty && uri.hasAbsolutePath,
    'content' => uri.host == 'media' && uri.pathSegments.isNotEmpty,
    'aura' => uri.host == 'navidrome' && uri.pathSegments.length == 2,
    'aura-backup' =>
      allowUnavailable &&
          uri.host == 'unavailable' &&
          uri.pathSegments.length == 1,
    _ => false,
  };
}

bool _validMetadataText(Object? value) =>
    value is String && value.length <= 255 && value.trim().isNotEmpty;

Map<String, String> _decodeMetadataField(Object? raw) {
  if (raw == null) return const {};
  if (raw is! Map<String, dynamic> || raw.length > _trackMetadataLimit) {
    throw const FormatException('Invalid track metadata');
  }
  return raw.map((uri, value) {
    if (!_validMetadataUri(uri, allowUnavailable: true) ||
        !_validMetadataText(value)) {
      throw const FormatException('Invalid track metadata');
    }
    return MapEntry(uri, (value as String).trim());
  });
}

class MusicPlaylist {
  MusicPlaylist({
    required this.id,
    required this.name,
    Iterable<String> tracks = const [],
  }) : tracks = List.unmodifiable(tracks.toSet());
  final String id;
  final String name;
  final List<String> tracks;
  MusicPlaylist copy({String? name, Iterable<String>? tracks}) => MusicPlaylist(
    id: id,
    name: name ?? this.name,
    tracks: tracks ?? this.tracks,
  );
  Map<String, Object> toJson() => {'id': id, 'name': name, 'tracks': tracks};
}

class MusicAlbum extends MusicPlaylist {
  MusicAlbum({required super.id, required super.name, super.tracks});

  @override
  MusicAlbum copy({String? name, Iterable<String>? tracks}) => MusicAlbum(
    id: id,
    name: name ?? this.name,
    tracks: tracks ?? this.tracks,
  );

  String get coverKey => 'aura:custom-album:$id';
}

class SavedMusicData {
  SavedMusicData({
    Iterable<String> favorites = const [],
    Iterable<MusicPlaylist> playlists = const [],
    Iterable<MusicAlbum> albums = const [],
    Map<String, num> ratings = const {},
    Map<String, String> trackTitles = const {},
    Map<String, String> trackArtists = const {},
    Map<String, String> trackAlbums = const {},
    this.minimumRating = 0,
    this.ratingOrder = RatingOrder.original,
    this.starSize = RatingStarSize.medium,
    this.audioFeatures = const AudioFeatures(),
    this.playbackSpeed = 1,
    this.playbackVolume = 1,
    this.appearance = const AppearancePreferences(),
    this.language = AppLanguage.system,
    this.nativeLanguage = AppLanguage.system,
    NavigationPreferences? navigation,
    LibraryPagePreferences? libraryPages,
  }) : libraryPages = libraryPages ?? LibraryPagePreferences(),
       navigation = navigation ?? NavigationPreferences(),
       trackTitles = Map.unmodifiable(trackTitles),
       trackArtists = Map.unmodifiable(trackArtists),
       trackAlbums = Map.unmodifiable(trackAlbums),
       favorites = Set.unmodifiable(favorites),
       playlists = List.unmodifiable(playlists),
       albums = List.unmodifiable(albums),
       ratings = Map.unmodifiable(
         ratings.map((key, value) => MapEntry(key, value.toDouble())),
       );
  final Set<String> favorites;
  final List<MusicPlaylist> playlists;
  final List<MusicAlbum> albums;
  final Map<String, double> ratings;
  final Map<String, String> trackTitles;
  final Map<String, String> trackArtists;
  final Map<String, String> trackAlbums;
  final double minimumRating;
  final RatingOrder ratingOrder;
  final RatingStarSize starSize;
  final AudioFeatures audioFeatures;
  final double playbackSpeed;
  final double playbackVolume;
  final AppearancePreferences appearance;
  final AppLanguage language;
  // system means the user has not chosen their native language yet.
  final AppLanguage nativeLanguage;
  final NavigationPreferences navigation;
  final LibraryPagePreferences libraryPages;
  double ratingOf(String uri) => ratings[uri] ?? 0;
  AudioTrack displayTrack(AudioTrack track) => track.withDisplayMetadata(
    title: trackTitles[track.uri],
    artist: trackArtists[track.uri],
    album: trackAlbums[track.uri],
  );

  SavedMusicData copy({
    Iterable<String>? favorites,
    Iterable<MusicPlaylist>? playlists,
    Iterable<MusicAlbum>? albums,
    Map<String, num>? ratings,
    Map<String, String>? trackTitles,
    Map<String, String>? trackArtists,
    Map<String, String>? trackAlbums,
    double? minimumRating,
    RatingOrder? ratingOrder,
    RatingStarSize? starSize,
    AudioFeatures? audioFeatures,
    double? playbackSpeed,
    double? playbackVolume,
    AppearancePreferences? appearance,
    AppLanguage? language,
    AppLanguage? nativeLanguage,
    NavigationPreferences? navigation,
    LibraryPagePreferences? libraryPages,
  }) => SavedMusicData(
    favorites: favorites ?? this.favorites,
    playlists: playlists ?? this.playlists,
    albums: albums ?? this.albums,
    ratings: ratings ?? this.ratings,
    trackTitles: trackTitles ?? this.trackTitles,
    trackArtists: trackArtists ?? this.trackArtists,
    trackAlbums: trackAlbums ?? this.trackAlbums,
    minimumRating: minimumRating ?? this.minimumRating,
    ratingOrder: ratingOrder ?? this.ratingOrder,
    starSize: starSize ?? this.starSize,
    audioFeatures: audioFeatures ?? this.audioFeatures,
    playbackSpeed: playbackSpeed ?? this.playbackSpeed,
    playbackVolume: playbackVolume ?? this.playbackVolume,
    appearance: appearance ?? this.appearance,
    language: language ?? this.language,
    nativeLanguage: nativeLanguage ?? this.nativeLanguage,
    navigation: navigation ?? this.navigation,
    libraryPages: libraryPages ?? this.libraryPages,
  );

  /// Ratings change browsing only; an existing playback queue stays intact.
  List<AudioTrack> ratedTracks(Iterable<AudioTrack> tracks) {
    final result = tracks
        .where((track) => ratingOf(track.uri) >= minimumRating)
        .toList();
    if (ratingOrder != RatingOrder.original) {
      result.sort((a, b) {
        final left = ratingOf(a.uri), right = ratingOf(b.uri);
        if (left == 0 && right != 0) return 1;
        if (right == 0 && left != 0) return -1;
        final rating = ratingOrder == RatingOrder.highest
            ? right.compareTo(left)
            : left.compareTo(right);
        if (rating != 0) return rating;
        final title = a.title.toLowerCase().compareTo(b.title.toLowerCase());
        return title != 0 ? title : a.uri.compareTo(b.uri);
      });
    }
    return result;
  }

  String encode() => jsonEncode({
    'version': 1,
    'favorites': favorites.toList(),
    'playlists': playlists.map((p) => p.toJson()).toList(),
    'albums': albums.map((p) => p.toJson()).toList(),
    'ratings': ratings,
    'trackTitles': trackTitles,
    if (trackArtists.isNotEmpty) 'trackArtists': trackArtists,
    if (trackAlbums.isNotEmpty) 'trackAlbums': trackAlbums,
    'minimumRating': minimumRating,
    'ratingOrder': ratingOrder.name,
    'starSize': starSize.name,
    'audioFeatures': audioFeatures.toJson(),
    'playbackSpeed': playbackSpeed,
    'playbackVolume': playbackVolume,
    'appearance': appearance.toJson(),
    'language': language.name,
    'nativeLanguage': nativeLanguage.name,
    'navigation': navigation.toJson(),
    'libraryPages': libraryPages.toJson(),
  });
  factory SavedMusicData.decode(String value) {
    final root = jsonDecode(value) as Map<String, dynamic>;
    if (root['version'] != 1) {
      throw const FormatException('Unsupported saved music version');
    }
    final favorites = (root['favorites'] as List).cast<String>();
    final playlists = (root['playlists'] as List).map((row) {
      final p = row as Map<String, dynamic>;
      final name = p['name'] as String;
      final id = p['id'] as String;
      if (name.trim().isEmpty || id.isEmpty) {
        throw const FormatException('Invalid playlist');
      }
      return MusicPlaylist(
        id: id,
        name: name,
        tracks: (p['tracks'] as List).cast<String>(),
      );
    }).toList();
    if (playlists.map((p) => p.id).toSet().length != playlists.length) {
      throw const FormatException('Duplicate playlist IDs');
    }
    final albums = (root['albums'] as List? ?? []).map((row) {
      final p = row as Map<String, dynamic>;
      final name = p['name'] as String;
      final id = p['id'] as String;
      final tracks = (p['tracks'] as List).cast<String>();
      if (name.trim().isEmpty ||
          name.length > 80 ||
          id.isEmpty ||
          id.length > 200 ||
          tracks.length > 10000 ||
          tracks.any((uri) => uri.isEmpty || uri.length > 8192)) {
        throw const FormatException('Invalid album');
      }
      return MusicAlbum(id: id, name: name, tracks: tracks);
    }).toList();
    if (albums.length > 1000 ||
        albums.map((p) => p.id).toSet().length != albums.length) {
      throw const FormatException('Invalid album IDs');
    }
    final ratings = (root['ratings'] as Map<String, dynamic>? ?? {}).map((
      uri,
      value,
    ) {
      if (uri.isEmpty || value is! num || !_validRating(value) || value == 0) {
        throw const FormatException('Invalid track rating');
      }
      return MapEntry(uri, value.toDouble());
    });
    final trackTitles = (root['trackTitles'] as Map<String, dynamic>? ?? {})
        .map((uri, value) {
          if (uri.isEmpty ||
              uri.length > 8192 ||
              value is! String ||
              value.trim().isEmpty ||
              value.length > 255) {
            throw const FormatException('Invalid track title');
          }
          return MapEntry(uri, value);
        });
    if (trackTitles.length > 50000) {
      throw const FormatException('Too many track titles');
    }
    final minimum = root['minimumRating'] ?? 0;
    if (minimum is! num || !_validRating(minimum)) {
      throw const FormatException('Invalid rating filter');
    }
    final speed = root['playbackSpeed'] ?? 1;
    final volume = root['playbackVolume'] ?? 1;
    if (speed is! num ||
        !speed.isFinite ||
        speed < .5 ||
        speed > 2 ||
        volume is! num ||
        !volume.isFinite ||
        volume < 0 ||
        volume > 1) {
      throw const FormatException('Invalid playback preferences');
    }
    return SavedMusicData(
      language: AppLanguage.values.byName(root['language'] as String? ?? 'ro'),
      nativeLanguage: AppLanguage.values.firstWhere(
        (language) => language.name == root['nativeLanguage'],
        orElse: () => AppLanguage.system,
      ),
      libraryPages: LibraryPagePreferences.fromJson(
        root['libraryPages'] as Map<String, dynamic>? ?? {},
      ),
      navigation: NavigationPreferences.fromJson(
        root['navigation'] as Map<String, dynamic>? ?? {},
      ),
      appearance: AppearancePreferences.fromJson(
        root['appearance'] as Map<String, dynamic>? ?? {},
      ),
      audioFeatures: AudioFeatures.fromJson(
        root['audioFeatures'] as Map<String, dynamic>? ?? {},
      ),
      playbackSpeed: speed.toDouble(),
      playbackVolume: volume.toDouble(),
      favorites: favorites,
      playlists: playlists,
      albums: albums,
      ratings: ratings,
      trackTitles: trackTitles,
      trackArtists: _decodeMetadataField(root['trackArtists']),
      trackAlbums: _decodeMetadataField(root['trackAlbums']),
      minimumRating: minimum.toDouble(),
      ratingOrder: RatingOrder.values.byName(
        root['ratingOrder'] as String? ?? 'original',
      ),
      starSize: RatingStarSize.values.byName(
        root['starSize'] as String? ?? 'medium',
      ),
    );
  }
}

abstract class SavedMusicStorage {
  Future<String?> read();
  Future<void> write(String json);
}

class DeviceSavedMusicStorage implements SavedMusicStorage {
  static const _channel = AudioLibrary();
  @override
  Future<String?> read() => _channel.invokeMethod<String>('loadSavedMusic');
  @override
  Future<void> write(String json) =>
      _channel.invokeMethod<void>('saveSavedMusic', {'json': json});
}

class SavedMusicStore extends ChangeNotifier {
  SavedMusicStore(this.storage);
  final SavedMusicStorage storage;
  SavedMusicData _data = SavedMusicData();
  SavedMusicData get data => _data;
  AppLanguage? _languagePreview;
  AppLanguage get effectiveLanguage => _languagePreview ?? _data.language;

  // Previews never enter serialized data, including concurrent music edits.
  void previewLanguage(AppLanguage? language) {
    _languagePreview = language;
    _notify();
  }

  bool ready = false;
  bool loadFailed = false;
  bool _disposed = false;
  int _counter = 0;
  Future<void> _pending = Future.value();

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> load() async {
    ready = false;
    loadFailed = false;
    _notify();
    try {
      final saved = await storage.read();
      _data = saved == null ? SavedMusicData() : SavedMusicData.decode(saved);
      ready = true;
    } catch (_) {
      loadFailed = true;
    }
    _notify();
  }

  Future<void> _update(SavedMusicData Function(SavedMusicData) change) {
    final operation = _pending.then((_) async {
      if (!ready) throw StateError('Saved music unavailable');
      final next = change(_data);
      // Publish only after durable storage succeeds. A failed write cannot
      // erase previous state or poison the next queued edit.
      await storage.write(next.encode());
      _data = next;
      _notify();
    });
    _pending = operation.catchError((Object _) {});
    return operation;
  }

  Future<void> replaceData(SavedMusicData next) =>
      _update((_) => SavedMusicData.decode(next.encode()));

  Future<void> flush() => _pending;

  Future<void> setTrackTitle(String uri, String title) => _update((data) {
    if (uri.isEmpty ||
        uri.length > 8192 ||
        title.trim().isEmpty ||
        title.length > 255) {
      throw ArgumentError('Invalid track title');
    }
    return data.copy(trackTitles: {...data.trackTitles, uri: title.trim()});
  });

  Future<void> setTrackMetadata(
    String uri, {
    String? title,
    String? artist,
    String? album,
  }) => _update((data) {
    final chosen = [title, artist, album].nonNulls;
    if (!_validMetadataUri(uri) ||
        chosen.isEmpty ||
        !chosen.every(_validMetadataText)) {
      throw ArgumentError('Invalid track metadata');
    }
    Map<String, String>? field(Map<String, String> previous, String? value) {
      if (value == null) return null;
      if (previous.length >= _trackMetadataLimit &&
          !previous.containsKey(uri)) {
        throw StateError('Too many track metadata entries');
      }
      return {...previous, uri: value.trim()};
    }

    return data.copy(
      trackTitles: field(data.trackTitles, title),
      trackArtists: field(data.trackArtists, artist),
      trackAlbums: field(data.trackAlbums, album),
    );
  });

  Future<void> toggleFavorite(String uri) => _update((data) {
    final favorites = {...data.favorites};
    if (!favorites.remove(uri)) favorites.add(uri);
    return data.copy(favorites: favorites);
  });

  Future<void> setRating(String uri, num rating) => _update((data) {
    if (uri.isEmpty || !_validRating(rating)) {
      throw ArgumentError('Invalid rating');
    }
    final ratings = {...data.ratings};
    if (rating == 0) {
      ratings.remove(uri);
    } else {
      ratings[uri] = rating.toDouble();
    }
    return data.copy(ratings: ratings);
  });

  Future<void> setRatingView({double? minimum, RatingOrder? order}) =>
      _update((data) {
        if (minimum != null && !_validRating(minimum)) {
          throw ArgumentError('Invalid rating filter');
        }
        return data.copy(minimumRating: minimum, ratingOrder: order);
      });

  Future<void> setStarSize(RatingStarSize size) =>
      _update((data) => data.copy(starSize: size));

  Future<void> setLanguage(AppLanguage language) =>
      _update((data) => data.copy(language: language));

  Future<void> setNativeLanguage(AppLanguage language) {
    if (language == AppLanguage.system) {
      throw ArgumentError('Native language must be explicit');
    }
    return _update(
      (data) => data.copy(nativeLanguage: language, language: language),
    );
  }

  Future<void> setAppearance(AppearancePreferences preferences) =>
      _update((data) {
        final validated = AppearancePreferences.fromJson(preferences.toJson());
        return data.copy(appearance: validated);
      });

  Future<void> setLibraryPages(LibraryPagePreferences preferences) => _update(
    (data) => data.copy(
      libraryPages: LibraryPagePreferences.fromJson(preferences.toJson()),
    ),
  );

  Future<void> setOfflineSort(OfflineSort sort) => _update(
    (data) =>
        data.copy(libraryPages: data.libraryPages.copy(offlineSort: sort)),
  );

  Future<void> setNavigation(NavigationPreferences preferences) =>
      _update((data) {
        final validated = NavigationPreferences.fromJson(preferences.toJson());
        return data.copy(navigation: validated);
      });

  Future<void> setPlaybackPreferences({double? speed, double? volume}) =>
      _update((data) {
        if ((speed != null && (!speed.isFinite || speed < .5 || speed > 2)) ||
            (volume != null &&
                (!volume.isFinite || volume < 0 || volume > 1))) {
          throw ArgumentError('Invalid playback preferences');
        }
        return data.copy(playbackSpeed: speed, playbackVolume: volume);
      });

  Future<void> setAudioFeatures(AudioFeatures features) => _update(
    (data) =>
        data.copy(audioFeatures: AudioFeatures.fromJson(features.toJson())),
  );

  Future<void> setMiniPlayerStyle(MiniPlayerStyle style) => _update(
    (data) => data.copy(
      audioFeatures: data.audioFeatures.copy(miniPlayerStyle: style),
    ),
  );

  Future<void> setMiniPlayerButtons({
    bool? previous,
    bool? favorite,
    bool? next,
  }) => _update((data) {
    final features = data.audioFeatures;
    final buttons = features
        .buttonsFor(features.miniPlayerStyle)
        .copy(previous: previous, favorite: favorite, next: next);
    return data.copy(
      audioFeatures: switch (features.miniPlayerStyle) {
        MiniPlayerStyle.floatingCard => features.copy(
          showMiniPrevious: buttons.previous,
          showMiniFavorite: buttons.favorite,
          showMiniNext: buttons.next,
        ),
        MiniPlayerStyle.progressRing => features.copy(ringButtons: buttons),
        MiniPlayerStyle.quickRating => features.copy(ratingButtons: buttons),
      },
    );
  });

  Future<void> setExpandedPlayerDisplay({
    PlayerControlStyle? style,
    bool? volume,
    bool? favorite,
    bool? trackInfo,
    bool? lyrics,
    bool? rating,
  }) => _update(
    (data) => data.copy(
      audioFeatures: data.audioFeatures.copy(
        showPlayerVolume: volume,
        showPlayerFavorite: favorite,
        showPlayerTrackInfo: trackInfo,
        showPlayerLyrics: lyrics,
        showPlayerRating: rating,
        playerControlStyle: style,
      ),
    ),
  );

  Future<void> setMiniPlayerSwipe(bool value) => _update(
    (data) => data.copy(
      audioFeatures: data.audioFeatures.copy(miniSwipeToSkip: value),
    ),
  );

  Future<void> setAdvancedDisplayAndPlayback({
    bool? showMiniProgress,
    bool? restoreQueueOnLaunch,
  }) => _update(
    (data) => data.copy(
      audioFeatures: data.audioFeatures.copy(
        showMiniProgress: showMiniProgress,
        restoreQueueOnLaunch: restoreQueueOnLaunch,
      ),
    ),
  );

  String _validName(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed.length > 80) {
      throw ArgumentError('Invalid name');
    }
    return trimmed;
  }

  List<String> _validAlbumTracks(Iterable<String> tracks) {
    final result = tracks.toSet().toList();
    if (result.length > 10000 ||
        result.any((uri) => uri.isEmpty || uri.length > 8192)) {
      throw ArgumentError('Invalid album tracks');
    }
    return result;
  }

  Future<String> createAlbum(
    String name, {
    Iterable<String> tracks = const [],
  }) async {
    final clean = _validName(name);
    final uris = _validAlbumTracks(tracks);
    final id = '${DateTime.now().microsecondsSinceEpoch}-${_counter++}';
    await _update((data) {
      if (data.albums.length >= 1000) throw StateError('Too many albums');
      return data.copy(
        albums: [
          ...data.albums,
          MusicAlbum(id: id, name: clean, tracks: uris),
        ],
      );
    });
    return id;
  }

  Future<void> updateAlbum(
    String id, {
    String? name,
    Iterable<String>? tracks,
  }) => _update((data) {
    final clean = name == null ? null : _validName(name);
    final uris = tracks == null ? null : _validAlbumTracks(tracks);
    if (!data.albums.any((album) => album.id == id)) {
      throw StateError('Album removed');
    }
    return data.copy(
      albums: data.albums.map(
        (album) =>
            album.id == id ? album.copy(name: clean, tracks: uris) : album,
      ),
    );
  });

  Future<void> deleteAlbum(String id) => _update(
    (data) => data.copy(albums: data.albums.where((album) => album.id != id)),
  );

  Future<String> createPlaylist(
    String name, {
    Iterable<String> tracks = const [],
  }) async {
    final clean = _validName(name);
    final id = '${DateTime.now().microsecondsSinceEpoch}-${_counter++}';
    await _update(
      (data) => data.copy(
        playlists: [
          ...data.playlists,
          MusicPlaylist(id: id, name: clean, tracks: tracks),
        ],
      ),
    );
    return id;
  }

  Future<void> _editPlaylist(
    String id,
    MusicPlaylist Function(MusicPlaylist) edit,
  ) => _update((data) {
    if (!data.playlists.any((p) => p.id == id)) {
      throw StateError('Playlist removed');
    }
    return data.copy(
      playlists: data.playlists.map((p) => p.id == id ? edit(p) : p),
    );
  });
  Future<void> renamePlaylist(String id, String name) =>
      _editPlaylist(id, (p) => p.copy(name: _validName(name)));
  Future<void> addTrack(String id, String uri) =>
      _editPlaylist(id, (p) => p.copy(tracks: [...p.tracks, uri]));
  Future<void> removeTrack(String id, String uri) =>
      _editPlaylist(id, (p) => p.copy(tracks: p.tracks.where((t) => t != uri)));
  Future<void> setTracks(String id, Iterable<String> uris) =>
      _editPlaylist(id, (p) => p.copy(tracks: uris));
  Future<void> deletePlaylist(String id) => _update(
    (data) => data.copy(playlists: data.playlists.where((p) => p.id != id)),
  );

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class SavedMusicScope extends InheritedNotifier<SavedMusicStore> {
  const SavedMusicScope({
    super.key,
    required SavedMusicStore store,
    required super.child,
  }) : super(notifier: store);
  static SavedMusicStore of(BuildContext context) => maybeOf(context)!;
  static SavedMusicStore? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SavedMusicScope>()?.notifier;
}
