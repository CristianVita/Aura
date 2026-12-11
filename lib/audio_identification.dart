import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import 'audio_library.dart';
import 'audio_track.dart';
import 'metadata_lookup.dart';
import 'musicbrainz_gate.dart';

enum AudioIdentificationFailure {
  notConfigured,
  accountRequired,
  unsupported,
  unavailable,
  rateLimited,
}

class AudioIdentificationException implements Exception {
  const AudioIdentificationException(this.reason);
  final AudioIdentificationFailure reason;
}

class AudioIdentification {
  AudioIdentification({
    String clientKey = const String.fromEnvironment('AURA_ACOUSTID_CLIENT_KEY'),
    Future<Map<Object?, Object?>?> Function(Uri uri)? fingerprintLookup,
    http.Client Function()? clientFactory,
    FlutterSecureStorage? storage,
    this.timeout = const Duration(seconds: 15),
  }) : _clientKey = clientKey.trim(),
       _fingerprintLookup = fingerprintLookup ?? _readFingerprint,
       _clientFactory = clientFactory ?? http.Client.new,
       _storage = storage ?? const FlutterSecureStorage();

  static const _userKeyName = 'aura.acoustid.userKey';
  static const _maxResponseBytes = 1024 * 1024;
  static const _fpcalc = String.fromEnvironment('AURA_FPCALC_PATH');
  static final _keyPattern = RegExp(r'^[A-Za-z0-9_-]{1,128}$');
  static final _fingerprintPattern = RegExp(r'^[A-Za-z0-9_+/=-]{12,20000}$');
  static final _recordingId = RegExp(
    r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$',
    caseSensitive: false,
  );
  static final _releaseDate = RegExp(r'^\d{4}(?:-\d{2}(?:-\d{2})?)?$');
  final String _clientKey;
  final Future<Map<Object?, Object?>?> Function(Uri) _fingerprintLookup;
  final http.Client Function() _clientFactory;
  final FlutterSecureStorage _storage;
  final MusicBrainzGate _gate = MusicBrainzGate();
  final Duration timeout;

  bool get isConfigured => _keyPattern.hasMatch(_clientKey);

  bool supports(AudioTrack track) {
    final uri = Uri.tryParse(track.uri);
    if (kIsWeb || uri == null || uri.hasQuery || uri.hasFragment) return false;
    return switch (defaultTargetPlatform) {
      TargetPlatform.android =>
        (uri.scheme == 'content' && uri.authority == 'media') ||
            (uri.scheme == 'file' && uri.authority.isEmpty),
      TargetPlatform.windows => uri.scheme == 'file' && uri.authority.isEmpty,
      _ => false,
    };
  }

  Future<void> setUserKey(String? value) async {
    final key = value?.trim() ?? '';
    if (key.isEmpty) {
      await _storage.delete(key: _userKeyName);
    } else {
      if (!_keyPattern.hasMatch(key)) {
        throw const FormatException('Invalid AcoustID user key');
      }
      await _storage.write(key: _userKeyName, value: key);
    }
  }

  Future<List<MetadataCandidate>> identify(AudioTrack track) async {
    if (!isConfigured) {
      throw const AudioIdentificationException(
        AudioIdentificationFailure.notConfigured,
      );
    }
    if (!supports(track)) {
      throw const AudioIdentificationException(
        AudioIdentificationFailure.unsupported,
      );
    }
    try {
      final result = await _fingerprintLookup(Uri.parse(track.uri))
          .timeout(const Duration(seconds: 35));
      final fingerprint = result?['fingerprint'];
      final duration = result?['duration'];
      if (fingerprint is! String ||
          !_fingerprintPattern.hasMatch(fingerprint) ||
          duration is! int ||
          duration <= 0 ||
          duration > 24 * 60 * 60) {
        throw const AudioIdentificationException(
          AudioIdentificationFailure.unsupported,
        );
      }
      final userKey = await _storage.read(key: _userKeyName).timeout(timeout);
      return await _gate.run(
        () => _lookup(fingerprint, duration, userKey),
        const Duration(milliseconds: 350),
      );
    } on AudioIdentificationException {
      rethrow;
    } on MissingPluginException {
      throw const AudioIdentificationException(
        AudioIdentificationFailure.unsupported,
      );
    } catch (_) {
      throw const AudioIdentificationException(
        AudioIdentificationFailure.unavailable,
      );
    }
  }

  static Future<Map<Object?, Object?>?> _readFingerprint(Uri uri) async {
    if (defaultTargetPlatform == TargetPlatform.android) {
      return const AudioLibrary().invokeMethod<Map<Object?, Object?>>(
        'identifyAudioFingerprint',
        {'uri': uri.toString()},
      );
    }

    // The Windows build accepts the path to a trusted, installed Chromaprint
    // tool. Never search the song folder or launch a command via a shell.
    final executable = File(_fpcalc);
    if (!RegExp(r'^[A-Za-z]:[\\/]').hasMatch(_fpcalc) ||
        !await executable.exists()) {
      throw const AudioIdentificationException(
        AudioIdentificationFailure.unsupported,
      );
    }
    final process = await Process.start(executable.path, [
      '-json',
      '-length',
      '120',
      uri.toFilePath(windows: true),
    ]);
    try {
      final output = await Future.wait<Object>([
        _collect(process.stdout, 32768),
        process.stderr.drain<void>().then((_) => 0),
        process.exitCode,
      ]).timeout(const Duration(seconds: 25));
      if (output[2] != 0) return null;
      final decoded = jsonDecode(utf8.decode(output[0] as List<int>));
      final duration = decoded is Map ? decoded['duration'] : null;
      if (decoded is! Map ||
          duration is! num ||
          !duration.isFinite ||
          duration <= 0 ||
          duration > 24 * 60 * 60) {
        return null;
      }
      return {
        'fingerprint': decoded['fingerprint'],
        'duration': duration.round(),
      };
    } finally {
      process.kill();
    }
  }

  Future<List<MetadataCandidate>> _lookup(
    String fingerprint,
    int duration,
    String? userKey,
  ) async {
    final client = _clientFactory();
    try {
      final request =
          http.Request('POST', Uri.https('api.acoustid.org', '/v2/lookup'))
            ..followRedirects = false
            ..headers['Acoustid-App-Key'] = _clientKey
            ..headers['Accept'] = 'application/json'
            ..bodyFields = {
              'format': 'json',
              'duration': duration.toString(),
              'fingerprint': fingerprint,
              'meta': 'recordings releasegroups releases',
            };
      if (userKey != null && _keyPattern.hasMatch(userKey)) {
        request.headers['Acoustid-User-Key'] = userKey;
      }
      final response = await client.send(request).timeout(timeout);
      if (response.statusCode == 429 || response.statusCode == 503) {
        throw const AudioIdentificationException(
          AudioIdentificationFailure.rateLimited,
        );
      }
      if ((response.contentLength ?? 0) > _maxResponseBytes) {
        throw const FormatException('AcoustID response too large');
      }
      final bytes = await _collect(
        response.stream,
        _maxResponseBytes,
      ).timeout(timeout);
      final data = jsonDecode(utf8.decode(bytes));
      final error = data is Map ? data['error'] : null;
      if (error is Map && error['code'] == 21) {
        throw const AudioIdentificationException(
          AudioIdentificationFailure.accountRequired,
        );
      }
      if (response.statusCode != 200 ||
          data is! Map ||
          data['status'] != 'ok' ||
          data['results'] is! List) {
        throw const FormatException('Invalid AcoustID response');
      }
      return _parse(data['results'] as List);
    } finally {
      client.close();
    }
  }

  static Future<List<int>> _collect(Stream<List<int>> stream, int limit) async {
    final bytes = <int>[];
    await for (final chunk in stream) {
      if (bytes.length + chunk.length > limit) {
        throw const FormatException('Audio identification output too large');
      }
      bytes.addAll(chunk);
    }
    return bytes;
  }

  static String _clean(Object? value) {
    if (value is! String) return '';
    final text = value.replaceAll(RegExp(r'[\x00-\x1f]'), ' ').trim();
    return text.length > 300 ? text.substring(0, 300) : text;
  }

  static List<MetadataCandidate> _parse(List<dynamic> results) {
    final candidates = <MetadataCandidate>[];
    final seen = <String>{};
    for (final result in results.take(10)) {
      if (result is! Map || result['recordings'] is! List) continue;
      for (final recording in (result['recordings'] as List).take(10)) {
        if (recording is! Map) continue;
        final id = _clean(recording['id']);
        final title = _clean(recording['title']);
        if (title.isEmpty || !_recordingId.hasMatch(id) || !seen.add(id)) {
          continue;
        }
        final artistRows = recording['artists'];
        final artists = artistRows is List
            ? [
                for (final row in artistRows.take(12))
                  if (row is Map && _clean(row['name']).isNotEmpty)
                    _clean(row['name']),
              ]
            : const <String>[];
        final releases = <MetadataRelease>[];
        final releaseNames = <String>{};
        for (final container in ['releases', 'releasegroups']) {
          final rows = recording[container];
          if (rows is! List) continue;
          for (final release in rows.take(50)) {
            if (release is! Map || releases.length >= 6) break;
            final name = _clean(release['title']);
            final date = _clean(release['date']);
            if (name.isNotEmpty && releaseNames.add(name.toLowerCase())) {
              releases.add(
                MetadataRelease(
                  title: name,
                  date: _releaseDate.hasMatch(date) ? date : '',
                ),
              );
            }
          }
        }
        candidates.add(
          MetadataCandidate(
            id: id,
            title: title,
            artist: _clean(artists.join(' & ')),
            firstReleaseDate: '',
            releases: List.unmodifiable(releases),
            disambiguation: '',
          ),
        );
        if (candidates.length == 10) return List.unmodifiable(candidates);
      }
    }
    return List.unmodifiable(candidates);
  }
}

final audioIdentification = AudioIdentification();
