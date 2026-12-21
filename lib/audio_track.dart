import 'app_language.dart';

import 'package:just_audio/just_audio.dart';
import 'package:audio_service/audio_service.dart';

import 'replay_gain.dart';

int metadataIndex(Object? value) {
  final number = value is int ? value : int.tryParse(value?.toString() ?? '');
  return number != null && number > 0 && number <= 9999 ? number : 0;
}

int metadataYear(Object? value) => metadataIndex(value);

enum TrackMetadataField {
  title,
  artist,
  album,
  albumArtist,
  genre,
  year,
  trackNumber,
  discNumber;

  static const additional = [albumArtist, genre, year, trackNumber, discNumber];

  bool get isNumber =>
      this == year || this == trackNumber || this == discNumber;
}

class AudioTrack {
  const AudioTrack({
    required this.id,
    required this.title,
    required String artist,
    required String album,
    required this.durationMs,
    required this.uri,
    this.folder = '',
    this.modifiedSeconds = 0,
    this.albumId = '',
    this.coverId = '',
    String albumArtist = '',
    String genre = '',
    int year = 0,
    int trackNumber = 0,
    int discNumber = 0,
    this.replayGain,
    this.displayTitleOverride,
    this.artistOverride,
    this.albumOverride,
    this.artworkAlbumOverride,
    this.additionalMetadata = const {},
  }) : originalArtist = artist,
       originalAlbum = album,
       originalAlbumArtist = albumArtist,
       originalGenre = genre,
       originalYear = year,
       originalTrackNumber = trackNumber,
       originalDiscNumber = discNumber;

  final String id;
  final String title;
  final String originalArtist;
  final String originalAlbum;
  final int durationMs;
  final String uri;
  final String folder;
  final int modifiedSeconds;
  final String albumId;
  final String coverId;
  final String originalAlbumArtist;
  final String originalGenre;
  final int originalYear;
  final int originalTrackNumber;
  final int originalDiscNumber;
  final ReplayGain? replayGain;
  final String? displayTitleOverride;
  final String? artistOverride;
  final String? albumOverride;
  final String? artworkAlbumOverride;
  final Map<TrackMetadataField, String> additionalMetadata;
  String get artist => artistOverride ?? originalArtist;
  String get album => albumOverride ?? originalAlbum;
  String get albumArtist =>
      additionalMetadata[TrackMetadataField.albumArtist] ?? originalAlbumArtist;
  String get genre =>
      additionalMetadata[TrackMetadataField.genre] ?? originalGenre;
  int get year =>
      int.tryParse(additionalMetadata[TrackMetadataField.year] ?? '') ??
      originalYear;
  int get trackNumber =>
      int.tryParse(additionalMetadata[TrackMetadataField.trackNumber] ?? '') ??
      originalTrackNumber;
  int get discNumber =>
      int.tryParse(additionalMetadata[TrackMetadataField.discNumber] ?? '') ??
      originalDiscNumber;
  String get artworkAlbum => artworkAlbumOverride ?? album;
  String get displayTitle => displayTitleOverride?.trim().isNotEmpty == true
      ? displayTitleOverride!
      : title.trim().isEmpty
      ? AppText.current.uiUntitledTrack
      : title;

  String originalMetadata(TrackMetadataField field) => switch (field) {
    TrackMetadataField.title => title,
    TrackMetadataField.artist => originalArtist,
    TrackMetadataField.album => originalAlbum,
    TrackMetadataField.albumArtist => originalAlbumArtist,
    TrackMetadataField.genre => originalGenre,
    TrackMetadataField.year => originalYear > 0 ? '$originalYear' : '',
    TrackMetadataField.trackNumber =>
      originalTrackNumber > 0 ? '$originalTrackNumber' : '',
    TrackMetadataField.discNumber =>
      originalDiscNumber > 0 ? '$originalDiscNumber' : '',
  };

  AudioTrack withDisplayTitle(String? value) => withDisplayMetadata(
    title: value,
    artist: artistOverride,
    album: albumOverride,
    additional: additionalMetadata,
  );

  AudioTrack withDisplayMetadata({
    String? title,
    String? artist,
    String? album,
    Map<TrackMetadataField, String> additional = const {},
  }) => _withOverrides(
    title: title,
    artist: artist,
    album: album,
    artworkAlbum: artworkAlbumOverride,
    additional: additional,
  );

  AudioTrack withArtworkAlbum(String? value) => _withOverrides(
    title: displayTitleOverride,
    artist: artistOverride,
    album: albumOverride,
    artworkAlbum: value,
    additional: additionalMetadata,
  );

  AudioTrack _withOverrides({
    String? title,
    String? artist,
    String? album,
    String? artworkAlbum,
    required Map<TrackMetadataField, String> additional,
  }) => AudioTrack(
    id: id,
    title: this.title,
    artist: originalArtist,
    album: originalAlbum,
    durationMs: durationMs,
    uri: uri,
    folder: folder,
    modifiedSeconds: modifiedSeconds,
    albumId: albumId,
    coverId: coverId,
    albumArtist: originalAlbumArtist,
    genre: originalGenre,
    year: originalYear,
    trackNumber: originalTrackNumber,
    discNumber: originalDiscNumber,
    replayGain: replayGain,
    displayTitleOverride: title,
    artistOverride: artist,
    albumOverride: album,
    artworkAlbumOverride: artworkAlbum,
    additionalMetadata: Map.unmodifiable(additional),
  );
  String get displayArtist =>
      artist.trim().isEmpty ? AppText.current.uiUnknownArtist : artist;
  String get artworkKey =>
      '$uri:$modifiedSeconds${coverId.isEmpty ? '' : ':$coverId'}';
  Uri get artworkUri => Uri.parse(uri).scheme == 'aura'
      ? Uri.parse(uri).replace(
          pathSegments: [Uri.parse(uri).pathSegments.first, coverId],
          queryParameters: {'artwork': 'true'},
        )
      : Uri.parse(uri).scheme == 'file'
      ? Uri.parse(uri)
      : Uri(
          scheme: 'content',
          host: 'com.example.symphonium_clone.artwork',
          path: '/$id/$modifiedSeconds',
        );

  MediaItem toMediaItem() => MediaItem(
    id: uri,
    title: displayTitle,
    artist: displayArtist,
    album: album.isEmpty ? null : album,
    artUri: Uri.parse(uri).scheme == 'aura' ? null : artworkUri,
    duration: durationMs > 0 ? Duration(milliseconds: durationMs) : null,
    extras: {
      'trackId': id,
      'originalTitle': title,
      'displayTitleOverride': displayTitleOverride,
      'artistOverride': ?artistOverride,
      'albumOverride': ?albumOverride,
      'artworkAlbumOverride': artworkAlbumOverride,
      'originalArtist': originalArtist,
      'originalAlbum': originalAlbum,
      'folder': folder,
      'modifiedSeconds': modifiedSeconds,
      'albumId': albumId,
      'coverId': coverId,
      'albumArtist': originalAlbumArtist,
      'genre': originalGenre,
      'year': originalYear,
      'trackNumber': originalTrackNumber,
      'discNumber': originalDiscNumber,
      for (final entry in additionalMetadata.entries)
        '${entry.key.name}Override': entry.value,
      'replayGain': ?replayGain?.toJson(),
    },
  );

  factory AudioTrack.fromMap(Map<Object?, Object?> map) {
    return AudioTrack(
      id: map['id']?.toString() ?? '',
      title: map['title']?.toString() ?? '',
      artist: map['artist']?.toString() ?? '',
      album: map['album']?.toString() ?? '',
      durationMs: (map['durationMs'] as num?)?.toInt() ?? 0,
      uri: map['uri']?.toString() ?? '',
      folder: map['folder']?.toString() ?? '',
      modifiedSeconds: (map['modifiedSeconds'] as num?)?.toInt() ?? 0,
      albumId: map['albumId'] as String? ?? '',
      coverId: map['coverId'] as String? ?? '',
      albumArtist: map['albumArtist'] as String? ?? '',
      genre: map['genre'] as String? ?? '',
      year: metadataYear(map['year']),
      trackNumber: metadataIndex(map['trackNumber']),
      discNumber: metadataIndex(map['discNumber']),
      replayGain: ReplayGain.parse(map['replayGain']),
    );
  }
}

AudioTrack? audioTrackOf(IndexedAudioSource? source) {
  final item = source?.tag;
  if (item is! MediaItem) return null;
  return AudioTrack(
    id:
        item.extras?['trackId']?.toString() ??
        Uri.parse(item.id).pathSegments.last,
    title: item.extras?['originalTitle'] as String? ?? item.title,
    artist: item.extras?['originalArtist'] as String? ?? item.artist ?? '',
    album: item.extras?['originalAlbum'] as String? ?? item.album ?? '',
    durationMs: item.duration?.inMilliseconds ?? 0,
    uri: item.id,
    folder: item.extras?['folder']?.toString() ?? '',
    modifiedSeconds: (item.extras?['modifiedSeconds'] as num?)?.toInt() ?? 0,
    albumId: item.extras?['albumId'] as String? ?? '',
    coverId: item.extras?['coverId'] as String? ?? '',
    albumArtist: item.extras?['albumArtist'] as String? ?? '',
    genre: item.extras?['genre'] as String? ?? '',
    year: metadataYear(item.extras?['year']),
    trackNumber: metadataIndex(item.extras?['trackNumber']),
    discNumber: metadataIndex(item.extras?['discNumber']),
    replayGain: ReplayGain.parse(item.extras?['replayGain']),
    displayTitleOverride: item.extras?['displayTitleOverride'] as String?,
    artistOverride: item.extras?['artistOverride'] as String?,
    albumOverride: item.extras?['albumOverride'] as String?,
    artworkAlbumOverride: item.extras?['artworkAlbumOverride'] as String?,
    additionalMetadata: Map.unmodifiable({
      for (final field in TrackMetadataField.additional)
        if (item.extras?['${field.name}Override'] case final String value)
          field: value,
    }),
  );
}
