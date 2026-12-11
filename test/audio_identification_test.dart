import 'dart:convert';

import 'package:aura/audio_identification.dart';
import 'package:aura/audio_track.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const local = AudioTrack(
  id: 'media123',
  uri: 'content://media/external/audio/media/123',
  title: 'Private file name',
  artist: '',
  album: '',
  durationMs: 180000,
);
const recording = {
  'id': 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee',
  'title': 'Fixture recording',
  'artists': [
    {'name': 'Fixture artist'},
  ],
  'releases': [
    {'title': 'Fixture album', 'date': '2020-03-04'},
  ],
  'releasegroups': [
    {'title': 'Fixture album'},
    {'title': 'Fixture compilation'},
  ],
};

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.example.symphonium_clone/audio_library');

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    FlutterSecureStorage.setMockInitialValues({});
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      expect(call.method, 'identifyAudioFingerprint');
      expect(call.arguments, {'uri': local.uri});
      return {'fingerprint': 'test_fingerprint', 'duration': 180};
    });
  });

  tearDown(() {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  test('sends the fingerprint and duration, keeping keys in headers', () async {
    final service = AudioIdentification(
      clientKey: 'fixture_app',
      clientFactory: () => MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.followRedirects, isFalse);
        expect(request.url.toString(), 'https://api.acoustid.org/v2/lookup');
        expect(request.headers['acoustid-app-key'], 'fixture_app');
        expect(request.headers['acoustid-user-key'], 'fixture_user');
        expect(request.bodyFields, {
          'format': 'json',
          'duration': '180',
          'fingerprint': 'test_fingerprint',
          'meta': 'recordings releasegroups releases',
        });
        return http.Response(
          jsonEncode({
            'status': 'ok',
            'results': [
              {
                'recordings': [recording],
              },
              {
                'recordings': [recording],
              },
            ],
          }),
          200,
        );
      }),
    );
    await service.setUserKey('fixture_user');
    final match = (await service.identify(local)).single;
    expect(match.title, 'Fixture recording');
    expect(match.artist, 'Fixture artist');
    expect(match.releases.map((release) => release.title), [
      'Fixture album',
      'Fixture compilation',
    ]);
    expect(match.releases.first.date, '2020-03-04');
  });

  test('recognizes the account requirement and honors rate limits', () async {
    Future<void> check(
      int status,
      String body,
      AudioIdentificationFailure expected,
    ) async {
      final service = AudioIdentification(
        clientKey: 'fixture_app',
        clientFactory: () =>
            MockClient((_) async => http.Response(body, status)),
      );
      await expectLater(
        service.identify(local),
        throwsA(
          isA<AudioIdentificationException>().having(
            (error) => error.reason,
            'reason',
            expected,
          ),
        ),
      );
    }

    await check(
      400,
      '{"status":"error","error":{"code":21}}',
      AudioIdentificationFailure.accountRequired,
    );
    await check(429, '', AudioIdentificationFailure.rateLimited);
  });
}
