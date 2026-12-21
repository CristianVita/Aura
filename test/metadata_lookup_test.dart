import 'dart:async';
import 'dart:convert';

import 'package:aura/appearance_app.dart';
import 'package:aura/audio_identification.dart';
import 'package:aura/audio_track.dart';
import 'package:aura/metadata_lookup.dart';
import 'package:aura/metadata_lookup_screen.dart';
import 'package:aura/saved_music.dart';
import 'package:aura/track_metadata_corrections.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/memory_saved_music_storage.dart';

const syntheticTrack = AudioTrack(
  id: '1',
  title: 'Synthetic',
  artist: 'Artist',
  album: 'Private album',
  durationMs: 12345,
  uri: 'content://media/external/audio/media/1',
  folder: '/private/folder',
);
Map<String, Object?> responseData() => {
  'recordings': [
    {
      'id': '12345678-1234-1234-1234-123456789abc',
      'title': 'Synthetic song',
      'first-release-date': '2001-05-01',
      'disambiguation': 'Live',
      'artist-credit': [
        {'name': 'Alpha', 'joinphrase': ' feat. '},
        {
          'artist': {'name': 'Beta'},
        },
      ],
      'releases': [
        {'title': 'Album A', 'date': '2001-05-01'},
        {'title': 'Album A', 'date': '2001-05-01'},
        {'title': 'Album B', 'date': '2002'},
      ],
    },
  ],
};
http.Response jsonResponse(Map<String, Object?> data) => http.Response(
  jsonEncode(data),
  200,
  headers: {'content-type': 'application/json'},
);

class _TestIdentification extends AudioIdentification {
  _TestIdentification() : super(clientKey: 'synthetic');
  int calls = 0;

  @override
  bool supports(AudioTrack track) => true;

  @override
  Future<List<MetadataCandidate>> identify(AudioTrack track) async {
    calls++;
    return const [
      MetadataCandidate(
        id: 'synthetic-match',
        title: 'Identified title',
        artist: 'Identified artist',
        firstReleaseDate: '',
        releases: [MetadataRelease(title: 'Possible album', date: '')],
        disambiguation: '',
      ),
    ];
  }
}

void main() {
  testWidgets(
    'manual editor saves all descriptive fields and resets selected values',
    (tester) async {
      tester.view.physicalSize = const Size(440, 1500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const track = AudioTrack(
        id: 'editor',
        uri: 'content://media/external/audio/media/9',
        title: 'Source title',
        artist: 'Source artist',
        album: '',
        genre: 'Source genre',
        year: 2001,
        trackNumber: 8,
        discNumber: 1,
        durationMs: 2000,
      );
      final saved = SavedMusicStore(MemorySavedMusicStorage());
      await saved.load();
      await tester.pumpWidget(
        AuraAppearanceApp(
          store: saved,
          locale: const Locale('en'),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) =>
                        TrackMetadataEditScreen(track: track, store: saved),
                  ),
                ),
                child: const Text('Open manual editor'),
              ),
            ),
          ),
        ),
      );
      Future<void> open() async {
        await tester.tap(find.text('Open manual editor'));
        await tester.pumpAndSettle();
      }

      Finder input(TrackMetadataField field) =>
          find.byKey(ValueKey('edit-metadata-${field.name}'));
      Future<void> edit(TrackMetadataField field, String value) =>
          tester.enterText(input(field), value);
      Future<void> tapVisible(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await open();
      expect(input(TrackMetadataField.title), findsOneWidget);
      expect(input(TrackMetadataField.artist), findsOneWidget);
      expect(input(TrackMetadataField.album), findsOneWidget);
      expect(input(TrackMetadataField.genre).hitTestable(), findsNothing);
      await tapVisible(find.text('More information'));
      for (final (field, value) in [
        (TrackMetadataField.title, 'Correct title'),
        (TrackMetadataField.artist, 'Correct artist'),
        (TrackMetadataField.album, 'Correct album'),
        (TrackMetadataField.albumArtist, 'Correct album artist'),
        (TrackMetadataField.genre, 'Correct genre'),
        (TrackMetadataField.year, '0'),
        (TrackMetadataField.trackNumber, '5'),
        (TrackMetadataField.discNumber, '2'),
      ]) {
        await edit(field, value);
      }
      await tapVisible(find.text('Save in Aura'));
      expect(find.text('Enter a number from 1 to 9999.'), findsOneWidget);
      expect(saved.data.displayTrack(track).displayTitle, 'Source title');

      await edit(TrackMetadataField.year, '1996');
      await tapVisible(find.text('Save in Aura'));
      expect(find.text('Open manual editor'), findsOneWidget);
      final edited = saved.data.displayTrack(track);
      expect(edited.displayTitle, 'Correct title');
      expect(edited.artist, 'Correct artist');
      expect(edited.album, 'Correct album');
      expect(edited.albumArtist, 'Correct album artist');
      expect(edited.genre, 'Correct genre');
      expect(edited.year, 1996);
      expect(edited.trackNumber, 5);
      expect(edited.discNumber, 2);

      await open();
      await tapVisible(find.byKey(const ValueKey('reset-metadata-album')));
      await tapVisible(find.text('More information'));
      await tapVisible(
        find.byKey(const ValueKey('reset-metadata-trackNumber')),
      );
      await tapVisible(find.text('Save in Aura'));
      final reset = saved.data.displayTrack(track);
      expect(reset.album, isEmpty);
      expect(reset.trackNumber, 8);
      expect(reset.discNumber, 2);
      expect(reset.albumArtist, 'Correct album artist');
      expect(reset.displayTitle, 'Correct title');
      await tester.pumpWidget(const SizedBox());
      saved.dispose();
    },
  );

  testWidgets('compare and restore track metadata one field at a time', (
    tester,
  ) async {
    const track = AudioTrack(
      id: 'without-album',
      uri: 'aura://navidrome/example/without-album',
      title: 'Source title',
      artist: 'Source artist',
      album: '',
      durationMs: 2000,
    );
    final storage = MemorySavedMusicStorage();
    final saved = SavedMusicStore(storage);
    await saved.load();
    await saved.setTrackMetadata(
      track.uri,
      title: 'Aura title',
      artist: 'Aura artist',
      album: 'Aura album',
    );
    await tester.pumpWidget(
      AuraAppearanceApp(
        store: saved,
        locale: const Locale('en'),
        home: Scaffold(
          body: ListView(
            children: const [TrackMetadataCorrections(track: track)],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Original · Source title'), findsOneWidget);
    expect(find.text('Saved in Aura · Aura title'), findsOneWidget);
    expect(find.text('Original · Not specified'), findsOneWidget);
    expect(find.text('Saved in Aura · Aura album'), findsOneWidget);

    Finder card(TrackMetadataField field) => find.byKey(ValueKey(field));
    Future<void> restore(TrackMetadataField field) async {
      final button = find.descendant(
        of: card(field),
        matching: find.widgetWithText(TextButton, 'Restore original'),
      );
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    storage.failNextWrite = true;
    await restore(TrackMetadataField.artist);
    expect(find.text('Saved in Aura · Aura artist'), findsOneWidget);
    expect(saved.data.displayTrack(track).artist, 'Aura artist');
    await restore(TrackMetadataField.artist);
    expect(saved.data.displayTrack(track).artist, 'Source artist');
    expect(card(TrackMetadataField.artist), findsNothing);
    expect(saved.data.displayTrack(track).displayTitle, 'Aura title');
    expect(saved.data.displayTrack(track).album, 'Aura album');

    await restore(TrackMetadataField.album);
    final reopened = SavedMusicStore(storage);
    await reopened.load();
    expect(reopened.data.displayTrack(track).album, isEmpty);
    expect(reopened.data.displayTrack(track).displayTitle, 'Aura title');
    reopened.dispose();

    await restore(TrackMetadataField.title);
    expect(saved.data.displayTrack(track).displayTitle, 'Source title');
    expect(find.text('Restore original'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    saved.dispose();
  });

  testWidgets('audio match needs consent and saves only confirmed fields', (
    tester,
  ) async {
    final saved = SavedMusicStore(MemorySavedMusicStorage());
    await saved.load();
    final identification = _TestIdentification();
    await tester.pumpWidget(
      AuraAppearanceApp(
        store: saved,
        locale: const Locale('en'),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => MetadataLookupScreen(
                    track: syntheticTrack,
                    identification: identification,
                  ),
                ),
              ),
              child: const Text('Open metadata'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open metadata'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('metadata-identify')));
    await tester.pumpAndSettle();
    expect(identification.calls, 0);
    await tester.tap(
      find.widgetWithText(FilledButton, 'Identify track').hitTestable(),
    );
    await tester.pumpAndSettle();
    expect(identification.calls, 1);
    expect(saved.data.displayTrack(syntheticTrack).displayTitle, 'Synthetic');
    final review = find.widgetWithText(TextButton, 'Is this the track?');
    if (review.hitTestable().evaluate().isEmpty) {
      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();
    }
    await tester.tap(review.hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(CheckboxListTile, 'Identified artist'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save in Aura'));
    await tester.pumpAndSettle();
    final track = saved.data.displayTrack(syntheticTrack);
    expect(track.displayTitle, 'Identified title');
    expect(track.artist, 'Artist');
    expect(track.album, 'Private album');
    expect(find.text('Open metadata'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    saved.dispose();
  });

  test(
    'request sends only opted-in fields to MusicBrainz and parses candidates',
    () async {
      var requests = 0;
      final lookup = MusicBrainzLookup(
        minimumInterval: Duration.zero,
        clientFactory: () => MockClient((request) async {
          requests++;
          expect(request.method, 'GET');
          expect(request.url.scheme, 'https');
          expect(request.url.host, 'musicbrainz.org');
          expect(request.url.path, '/ws/2/recording/');
          expect(request.followRedirects, isFalse);
          expect(request.headers['User-Agent'], contains('Aura/1.0.0'));
          expect(request.url.queryParameters['fmt'], 'json');
          expect(request.url.queryParameters['limit'], '10');
          final query = request.url.queryParameters['query']!;
          expect(query, contains(r'recording:"A \"quoted\" title"'));
          expect(query, contains('artist:"Someone"'));
          expect(request.url.toString(), isNot(contains('Private')));
          expect(request.url.toString(), isNot(contains('content%3A')));
          expect(request.url.toString(), isNot(contains('Navidrome')));
          return jsonResponse(responseData());
        }),
      );
      final candidates = await lookup.search(
        title: 'A "quoted" title',
        artist: 'Someone',
      );
      expect(requests, 1);
      expect(candidates.single.title, 'Synthetic song');
      expect(candidates.single.artist, 'Alpha feat. Beta');
      expect(candidates.single.firstReleaseDate, '2001-05-01');
      expect(candidates.single.releases.map((release) => release.title), [
        'Album A',
        'Album B',
      ]);
      expect(candidates.single.disambiguation, 'Live');
    },
  );

  test('invalid input, errors, redirects and oversized responses do not leak or retry', () async {
    var requests = 0;
    final lookup = MusicBrainzLookup(
      minimumInterval: Duration.zero,
      clientFactory: () => MockClient((request) async {
        requests++;
        final query = request.url.queryParameters['query']!;
        if (query.contains('busy')) return http.Response('', 503);
        if (query.contains('redirect')) {
          return http.Response(
            '',
            302,
            headers: {'location': 'https://example.invalid/'},
          );
        }
        if (query.contains('malformed')) return http.Response('not json', 200);
        return http.Response(
          'x' * (MusicBrainzLookup.maxResponseBytes + 1),
          200,
        );
      }),
    );
    Future<void> fails(String query, MetadataLookupFailure reason) =>
        expectLater(
          lookup.search(title: query),
          throwsA(
            isA<MetadataLookupException>().having(
              (e) => e.reason,
              'reason',
              reason,
            ),
          ),
        );
    await fails('', MetadataLookupFailure.invalidQuery);
    await fails('bad\nline', MetadataLookupFailure.invalidQuery);
    expect(requests, 0);
    await fails('busy', MetadataLookupFailure.rateLimited);
    await fails('redirect', MetadataLookupFailure.unavailable);
    await fails('malformed', MetadataLookupFailure.invalidResponse);
    await fails('large', MetadataLookupFailure.invalidResponse);
    expect(requests, 4);
  });

  test(
    'concurrent searches are serialized and resume after a failed request',
    () async {
      final first = Completer<http.Response>();
      var calls = 0;
      final lookup = MusicBrainzLookup(
        minimumInterval: Duration.zero,
        clientFactory: () => MockClient((request) {
          calls++;
          if (calls == 1) return first.future;
          return Future.value(jsonResponse(responseData()));
        }),
      );
      final one = lookup.search(title: 'one');
      final two = lookup.search(title: 'two');
      await Future<void>.delayed(Duration.zero);
      expect(calls, 1);
      first.complete(http.Response('', 503));
      await expectLater(one, throwsA(isA<MetadataLookupException>()));
      expect(await two, hasLength(1));
      expect(calls, 2);
    },
  );

  testWidgets(
    'no lookup occurs before explicit tap; editable query and results are read-only',
    (tester) async {
      final saved = SavedMusicStore(MemorySavedMusicStorage());
      await saved.load();
      var requests = 0;
      final lookup = MusicBrainzLookup(
        minimumInterval: Duration.zero,
        clientFactory: () => MockClient((request) async {
          requests++;
          expect(
            request.url.queryParameters['query'],
            contains('recording:"Selected title"'),
          );
          expect(
            request.url.queryParameters['query'],
            contains('artist:"Selected artist"'),
          );
          return jsonResponse(responseData());
        }),
      );
      await tester.pumpWidget(
        AuraAppearanceApp(
          store: saved,
          locale: const Locale('en'),
          home: MetadataLookupScreen(track: syntheticTrack, lookup: lookup),
        ),
      );
      await tester.pumpAndSettle();
      expect(requests, 0);
      expect(find.textContaining('your IP address'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('metadata-title')),
        'Selected title',
      );
      await tester.enterText(
        find.byKey(const ValueKey('metadata-artist')),
        'Selected artist',
      );
      await tester.ensureVisible(find.byKey(const ValueKey('metadata-search')));
      await tester.tap(find.byKey(const ValueKey('metadata-search')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
      expect(requests, 1);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.drag(find.byType(ListView), const Offset(0, -600));
      await tester.pumpAndSettle();
      expect(find.text('Synthetic song'), findsOneWidget);
      expect(find.text('Alpha feat. Beta'), findsOneWidget);
      expect(find.textContaining('First release: 2001-05-01'), findsOneWidget);
      expect(saved.data.favorites, isEmpty);
      expect(syntheticTrack.title, 'Synthetic');
      await tester.pumpWidget(const SizedBox());
      saved.dispose();
    },
  );
}
