import 'dart:io';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:flutter/foundation.dart';

import 'audio_library.dart';
import 'replay_gain.dart';

final _id3Padding = RegExp(r'^\x00+|\x00+$');

Future<ReplayGain> readLocalReplayGain(Uri uri) async {
  try {
    final file = switch (uri.scheme) {
      'file' => File.fromUri(uri),
      'content' when !kIsWeb && Platform.isAndroid => await _mediaStoreFile(
        uri,
      ),
      _ => null,
    };
    if (file != null) return await compute(_readTags, file.path);
  } catch (_) {
    // Permission failures and unsupported or damaged tags leave gain at unity.
  }
  return ReplayGain.absent;
}

Future<File?> _mediaStoreFile(Uri uri) async {
  final path = await const AudioLibrary().invokeMethod<String>(
    'getAudioFilePath',
    {'uri': uri.toString()},
  );
  return path == null || path.isEmpty ? null : File(path);
}

ReplayGain _readTags(String path) {
  final metadata = readAllMetadata(File(path), getImage: false);
  final ReplayGain? gain;
  if (metadata is VorbisMetadata) {
    gain = ReplayGain.parse({
      'trackGain': metadata.replayGainTrackGain.firstOrNull,
      'albumGain': metadata.replayGainAlbumGain.firstOrNull,
      'trackPeak': metadata.replayGainTrackPeak.firstOrNull,
      'albumPeak': metadata.replayGainAlbumPeak.firstOrNull,
    });
  } else {
    final entries = switch (metadata) {
      Mp3Metadata m => m.customMetadata,
      ApeMetadata m => m.unknowns,
      _ => const <String, String>{},
    };
    final tags = entries.map(
      (key, value) =>
          MapEntry(key.toUpperCase(), value.replaceAll(_id3Padding, '')),
    );
    gain = ReplayGain.parse({
      'trackGain': tags['REPLAYGAIN_TRACK_GAIN'],
      'albumGain': tags['REPLAYGAIN_ALBUM_GAIN'],
      'trackPeak': tags['REPLAYGAIN_TRACK_PEAK'],
      'albumPeak': tags['REPLAYGAIN_ALBUM_PEAK'],
    });
  }
  return gain ?? ReplayGain.absent;
}
