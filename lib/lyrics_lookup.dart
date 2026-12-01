import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'audio_track.dart';
import 'track_lyrics.dart';

class LyricsRateLimit implements Exception {
  const LyricsRateLimit();
}

class LyricsLookup {
  static const _timeout = Duration(seconds: 15);
  static const _responseLimit = 1024 * 1024;
  static const _userAgent = 'Aura/1.0.0 (https://github.com/CristianVita/Aura)';
  static final _invalidChars = RegExp(r'[\x00-\x1f]');
  static final _whitespace = RegExp(r'\s+');
  static const _unknown = {
    '<unknown>',
    'unknown artist',
    '[unknown artist]',
    'unknown',
  };

  Future<void> _pending = Future.value();
  DateTime? _retryAfter;

  static bool canSearch(AudioTrack track) =>
      _valid(track.title) &&
      _valid(track.artist) &&
      !_unknown.contains(track.artist.trim().toLowerCase()) &&
      track.durationMs >= 1000 &&
      track.durationMs <= 3600000;

  static bool _valid(String value) =>
      value.trim().isNotEmpty &&
      value.trim().length <= 200 &&
      !_invalidChars.hasMatch(value);

  static String _comparable(Object? value) => value is String
      ? value.trim().toLowerCase().replaceAll(_whitespace, ' ')
      : '';

  Future<TrackLyrics?> search(AudioTrack track) {
    if (!canSearch(track)) return Future.value(null);
    final result = _pending.then((_) => _search(track));
    _pending = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<TrackLyrics?> _search(AudioTrack track) async {
    final now = DateTime.now();
    if (_retryAfter?.isAfter(now) == true) throw const LyricsRateLimit();
    final duration = (track.durationMs / 1000).round();
    final uri = Uri.https('lrclib.net', '/api/get', {
      'track_name': track.title.trim(),
      'artist_name': track.artist.trim(),
      'duration': '$duration',
      if (_valid(track.album)) 'album_name': track.album.trim(),
    });
    final client = http.Client();
    try {
      final request = http.Request('GET', uri)
        ..followRedirects = false
        ..headers['User-Agent'] = _userAgent
        ..headers['Accept'] = 'application/json';
      final response = await client.send(request).timeout(_timeout);
      if (response.statusCode == 404) return null;
      if (response.statusCode == 429) {
        final header = response.headers['retry-after'] ?? '';
        final seconds = int.tryParse(header);
        if (seconds != null && seconds >= 0) {
          _retryAfter = DateTime.now().add(Duration(seconds: seconds));
        } else {
          try {
            _retryAfter = HttpDate.parse(header);
          } on HttpException {
            _retryAfter = DateTime.now().add(const Duration(seconds: 60));
          }
        }
        throw const LyricsRateLimit();
      }
      if (response.statusCode != 200 ||
          (response.contentLength ?? 0) > _responseLimit) {
        throw const FormatException('Lyrics unavailable');
      }
      final data = jsonDecode(
        await readLyricsText(
          response.stream,
          limit: _responseLimit,
        ).timeout(_timeout),
      );
      if (data is! Map ||
          data['instrumental'] == true ||
          _comparable(data['trackName']) != _comparable(track.title) ||
          _comparable(data['artistName']) != _comparable(track.artist)) {
        return null;
      }
      final foundDuration = data['duration'];
      if (foundDuration is! num ||
          !foundDuration.isFinite ||
          (foundDuration - duration).abs() > 2) {
        return null;
      }

      for (final value in [data['syncedLyrics'], data['plainLyrics']]) {
        if (value is String && value.trim().isNotEmpty) {
          try {
            return TrackLyrics.parse(value);
          } on FormatException {
            // An invalid synchronized response can still have plain lyrics.
          }
        }
      }
      return null;
    } finally {
      client.close();
    }
  }
}

final lyricsLookup = LyricsLookup();
