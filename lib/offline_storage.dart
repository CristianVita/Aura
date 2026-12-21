import 'package:flutter/foundation.dart';

import 'audio_track.dart';
import 'offline_check_report.dart';

enum OfflineRemovalState { available, queued, current }

class OfflineMediaUsage {
  const OfflineMediaUsage({required this.tracks, required this.bytes});
  final int tracks;
  final int bytes;
}

abstract class OfflineStorage extends ChangeNotifier {
  bool get supportsMoving => false;
  bool get moving => false;
  bool get updating => moving;
  Future<String> storagePath() async => throw UnsupportedError('Unavailable');
  Future<bool> moveStorage(
    String? destination, {
    required bool Function() canMove,
  }) async => throw UnsupportedError('Unavailable');
  bool busy(String uri);
  Future<bool> hasRecord(String uri);
  Future<Uri?> localUri(String uri);
  Future<List<Map<String, Object?>>> cachedTracks();
  Future<List<Map<String, Object?>>> checkIndex() => cachedTracks();
  OfflineCheckReport? _lastCheck;
  Future<OfflineCheckReport?> lastCheck() async => _lastCheck;
  Future<void> saveCheck(OfflineCheckReport report) async {
    _lastCheck = report;
  }

  Future<OfflineMediaUsage> mediaUsage() async =>
      throw UnsupportedError('Unavailable');
  Future<void> download(AudioTrack track);
  Future<void> redownload(
    AudioTrack track, {
    required bool Function() canReplace,
  }) async => throw UnsupportedError('Unavailable');
  Future<void> remove(String uri);
}
