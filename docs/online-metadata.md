# Online song information

From a track's details, choose **Find track information**. If you know the title, review or edit the title and optional artist, then press Search. For a local file, use **Identify track** to look it up by sound. Aura explains what it shares before starting audio identification.

The text search sends the entered title and optional artist to MusicBrainz over HTTPS. Audio identification sends the fingerprint and duration to AcoustID. Audio files, paths and Navidrome credentials stay on the device. Both paths show possible matches. Review a match, select the fields to keep, and press **Save in Aura**. Album selection is optional because the same recording can appear on multiple releases. Saved values are local to Aura and included in its JSON backup.

MusicBrainz text searches are serialized and spaced at least 1.1 seconds apart. A failed or empty sound lookup leaves the manual text search available.

Track information shows the source value and the value saved in Aura for each corrected field. **Restore original** removes the selected correction so Aura uses the file or server value again. An unspecified source value becomes unspecified again. The other fields keep their saved values.

**Edit track information** opens the local editor. Title, artist and album are visible first. **More information** contains album artist, genre, year, track number and disc number. **Save in Aura** applies the edited fields together. Clearing a field uses its original value. To pick up newly supported source tags from older catalog entries, rescan local files or refresh the Navidrome source.

## Build configuration

- Register Aura as an application with [AcoustID](https://acoustid.org/new-application) and pass its application key at build time with `--dart-define=AURA_ACOUSTID_CLIENT_KEY=...`. An unconfigured build still offers text search. AcoustID requires personal keys for lookups starting 1 January 2027. Aura can accept an account key when the service requests one and stores it in the device's secure storage.
- Android decodes local media with Android's codecs and builds its fingerprint with the pinned Chromaprint source in CMake. Windows requires a trusted local `fpcalc.exe` and an absolute build-time path passed with `--dart-define=AURA_FPCALC_PATH=...`.

## Additional providers

Keep the confirmed Aura values independent of the provider. A future lookup can try another authorized provider when the first one has no useful match. Identify the recording before enriching individual fields. Use an exact identity where available, expose conflicting values for review, and confirm the release separately when the recording appears on multiple albums. If a provider needs audio instead of a fingerprint, explain that transfer and get separate confirmation before sending it.

MusicBrainz service documentation: [search](https://musicbrainz.org/doc/MusicBrainz_API/Search), [rate limits](https://musicbrainz.org/doc/MusicBrainz_API/Rate_Limiting). Its public service has separate terms for commercial use.
