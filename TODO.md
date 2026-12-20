# Aura development checklist

This checklist tracks source progress on `main`. Installable versions are listed on the [releases page](https://github.com/CristianVita/Aura/releases).

## Implemented

- [x] Load Android library snapshots directly, with the original reader as a recovery path. [Performance measurements](docs/library-performance.md)
- [x] Preview and choose Floating card, Progress ring or Quick rating for the mini-player. Each style remembers its buttons.
- [x] Preview and save an expanded player control style (Circles, Unified bar or Single row) while keeping five-star ratings.
- [x] Configure Favorites, Track information, Lyrics and ratings in the expanded player. Existing controls are visible by default.
- [x] Undo offline deletion from the track menu. The eight-second window precedes file and queue changes.
- [x] Search offline downloads by title, artist or album. Sort by title, artist, album or size and keep the selected order across visits.
- [x] Show the count and total size of visible offline results.
- [x] Search MusicBrainz or identify a local audio file by sound in configured builds. Review matches and save selected fields in Aura. Android fingerprint generation has passed a device test. [Metadata and configuration](docs/online-metadata.md)
- [x] Refresh the app icon and Android launch artwork, including the adaptive launcher icon.

## Verification

- [ ] Register Aura with AcoustID and verify a live lookup on a local audio file. Verify Windows separately with `fpcalc`. AcoustID requires an account key for lookup from January 1, 2027. [Setup](docs/online-metadata.md#build-configuration)
- [ ] Download a full album from an existing Navidrome instance, check the tracks and reported size, then play a track with the device disconnected from the network. Individual offline downloads have already been verified against a real instance.
- [ ] Check the refreshed Android launcher icon and splash screen on a physical device.
- [ ] Verify moving downloads onto removable Android storage and selecting cloud-backed artwork on a configured device.
- [ ] Review translations with native speakers.

## Proposed features

- [ ] Compare original and Aura-saved metadata and restore individual fields.
- [ ] Group offline downloads by album, with a track count and size for each group.
- [ ] Add a second metadata provider and define when automatic lookup can reuse the user's existing consent.
- [ ] Check mini-player tap targets at narrow widths and consider an optional swipe gesture in the expanded player.
- [ ] Evaluate additional offline queue policies and performance settings against a specific use case.
