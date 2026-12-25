# Aura development checklist

This checklist tracks source progress on `main`. Installable versions are listed on the [releases page](https://github.com/CristianVita/Aura/releases).

## Implemented

- [x] Preview and select Elegant cards, Visual mosaic or Minimalist list in Library settings. Visual mosaic is the default.

- [x] Preview and select Spotlight, Quick access, Mosaic or Combined in Home screen settings. Combined is the default.

- [x] Load Android library snapshots directly, with the original reader as a recovery path. [Performance measurements](docs/library-performance.md)
- [x] Preview and select a bottom navigation style with the current mini-player. Floating pill is the default, with Accent line and Integrated bar also available.
- [x] Preview and choose Floating card, Progress ring or Quick rating for the mini-player. Each style remembers its buttons.
- [x] Preview and save an expanded player control style (Circles, Unified bar or Single row) while keeping five-star ratings.
- [x] Configure Favorites, Track information, Lyrics and ratings in the expanded player. Existing controls are visible by default.
- [x] Undo offline deletion from the track menu. The eight-second window precedes file and queue changes.
- [x] Search offline downloads by title, artist or album. Sort by title, artist, album or size and keep the selected order across visits.
- [x] Show the count and total size of visible offline results.
- [x] Group offline downloads by album, with a track count and size for each group.
- [x] Play the downloaded tracks of an album in disc and track order without streaming. Skip unavailable copies and report their count.
- [x] Review skipped offline tracks and redownload unavailable copies on request. Retry only unfinished tracks.
- [x] Check all indexed downloads locally with progress and cancellation, then offer recovery without starting playback.
- [x] Show the last completed offline check and flag changes detected when the list refreshes.
- [x] Check new and changed downloads using per-file fingerprints. Keep the last full check separate.
- [x] Preview the number and total size of files awaiting a quick check.
- [x] Search MusicBrainz or identify a local audio file by sound in configured builds. Review matches and save selected fields in Aura. Android fingerprint generation has passed a device test. [Metadata and configuration](docs/online-metadata.md)
- [x] Compare original and Aura-saved metadata and restore individual fields.
- [x] Edit title, artist, album, album artist, genre, year, track number and disc number in Aura.
- [x] Sort album tracks by disc and track number using Aura edits, with unnumbered tracks last.
- [x] Show track numbers in album rows and disc headings in multi-disc albums when disc and track sorting is active.
- [x] Play only the visible numbered tracks on a disc from its album heading.
- [x] Show the current track position in album and disc playback, including shuffle and restored sessions.
- [x] Estimate remaining album time using playback order, position, speed and eligible crossfades.
- [x] Open the queue at the playing track from album progress or the queue button, respecting shuffle and duplicate tracks.
- [x] Show a directional shortcut back to the current track only when its row is fully out of view.
- [x] Find queue entries by displayed title or artist and jump between matches without playing or reordering tracks.
- [x] Undo the latest queue removal for eight seconds. Restore the exact occurrence and shuffle position. Defer removing the current track so undo keeps playback uninterrupted.
- [x] Refresh the app icon and Android launch artwork, including the adaptive launcher icon.

## Verification

- [ ] Register Aura with AcoustID and verify a live lookup on a local audio file. Verify Windows separately with `fpcalc`. AcoustID requires an account key for lookup from January 1, 2027. [Setup](docs/online-metadata.md#build-configuration)
- [x] Download a full album from a real Navidrome instance, verify track count and size, and confirm offline playback on Android.
- [x] Preserve Android media icons in release builds. Verified PLAYING, PAUSED, notification controls and track changes on a physical device.
- [ ] Check the refreshed Android launcher icon and splash screen on a physical device.
- [ ] Verify moving downloads onto removable Android storage and selecting cloud-backed artwork on a configured device.
- [ ] Review translations with native speakers.

## Proposed features

- [ ] Offer a way to save the playback queue as a playlist in listening order.
- [ ] Show the active playback source in the expanded player so listeners can distinguish downloaded copies from streams.
- [ ] Show the visible track count and total duration beside each disc heading.
- [ ] Show the titles, artists and sizes of files awaiting a quick check when the user opens the preview.
- [ ] Add a second metadata provider and define when automatic lookup can reuse the user's existing consent.
- [ ] Check mini-player tap targets at narrow widths and consider an optional swipe gesture in the expanded player.
- [ ] Evaluate additional offline queue policies and performance settings against a specific use case.
