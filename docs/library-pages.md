# Library, album and artist page preferences

Open **Setări → Interfață → Setări pagini**. The Home, Library, Album, Artist, Genre, Playlist and Search entries are available.

- Home: independently show or hide favorite tracks and recently played. Reset restores both without changing other pages. Core browsing and source shortcuts remain available.
- Playlist: sort the playlist list by its original order, name or track count, and show or hide track counts. Sorting never changes stored playlists or the tracks and playback order within them. Reset affects only these options.
- Search: select the default searchable fields and whether to search favorites only. Title, artist and album are selected by default. Genre and exact metadata year are optional. Reset restores the default fields and disables the favorites filter.
- Library: reorder seven categories, hide/show them, and choose 2–4 phone columns. At least one category stays visible. Hidden categories remain reachable from other shortcuts and hiding does not delete music.
- Album, Artist and Genre: independent list/cover-grid layouts, 2–4 preferred phone columns, name ascending/descending or track-count sorting, and an optional artwork/duration/track-count summary when opening a group.
- Wider windows add columns automatically. Large text reduces the column count for readability. Group headers scroll with their content on short screens.
- Reset restores only the selected page. Album resets leave Artist and Library preferences intact.

Artwork comes from the existing first-track artwork provider, with an icon fallback. Artist grids use representative track/album artwork, not downloaded artist portraits. Custom cover import remains separate future work. Group identity and playback queues retain existing behavior; sorting groups does not reorder a track queue or change ratings.

Settings are validated and stored in saved music. Backup settings restoration includes them only when opted in; old saved data and backups receive defaults. Defaults are the six library categories in the existing order, three library columns, two group columns, list layout, alphabetical group order and enabled summaries. Labels use the application's twenty ARB language catalogs.

Unit/widget tests cover legacy data, invalid settings, immutable category order, visibility constraints, deterministic sorting, stable group callbacks, large text/narrow grids, independent page reset, failed writes, concurrent rating edits and backup settings opt-in. Device tests never use live Android integration entrypoints.

Validation: all 97 unit/widget tests and analysis passed. Android arm64 and Windows x64 release builds succeeded. On OnePlus 8T, the album grid with three columns and count sorting survived process restart, group detail/summary opened correctly, category drag/hiding and two-column browsing worked, and the Artist settings page opened independently. Test preferences were reset afterward. The live installation retained its 153-track library and existing paused queue after private metadata backup and install -r.

Genre browsing groups tracks by their stored genre and includes an unknown group when it is absent. A rescan is required to add genres to existing local caches; refresh Navidrome sources to update cached server tracks. Android 11 and later use the MediaStore genre column; earlier Android versions currently leave local genres unknown. Windows reads the first genre tag and Navidrome uses the server-provided genre. Multiple genre tags are not split into separate groups. Genre metadata and names are personal media data and are not translated.
Album browsing includes an instant search by album or artist; the query remains available when returning from an album.

Track lists in Collection and album/artist/genre details have a persistent track-sort preference: library order, title, metadata year, artist, album, genre or duration. Sorting is a view operation and does not reorder existing playback queues, personal albums, playlists, source files or server data. The order is ascending; missing values go last and ties preserve the current order. If rating order is enabled, it remains the primary sort and the chosen metadata field breaks ties. The preference is included when the user opts to restore settings.

Album details also offer **Disc and track number**. This option uses the effective Aura metadata and takes precedence over rating order. Numbered tracks sort by disc and then track number. A missing disc number is treated as disc 1. Unnumbered tracks follow in their existing relative order. The album option is saved separately from the general track sort and applies to new playback started from the album list.

With this sort active, each numbered track shows its number beside the title. When a disc above 1 is present, headings mark the start of each numbered disc and a separate **Tracks without a number** section keeps unnumbered tracks out of the last disc. Use the play button on a disc heading to replace the queue with the visible numbered tracks on that disc, starting with the first. Tapping a track still starts playback in the full filtered album. Changing the sort hides the numbers, headings and disc controls.

Year values come from Android MediaStore, the Windows metadata reader and Navidrome's song year (falling back to the album year). The year tag is not guaranteed to be the original release date. Local caches created before year support require a rescan; Navidrome cached rows need a source refresh. Downloaded records from older versions can still be played and report an unknown year until re-downloaded. Android below 11 still lacks local genre support. All server access used for scanning is read-only.

## Smart playlists

The Playlists page includes three automatic lists. Highly rated tracks have at least four stars and are ordered by rating. Recently played tracks are ordered by their last play. Most played tracks are ordered by count, with recency breaking ties. The latter two use Aura's retained listening history of up to 100 tracks. Each list uses currently visible tracks and updates as ratings, listening history or filters change. Starting playback uses the displayed order.

## Recent searches

The optional **Keep searches between sessions** setting is available under Search page settings. It saves the latest 12 distinct queries submitted with the search action or used to select a result. It starts off. Removing a query removes its saved entry, and turning the setting off clears the saved history. Aura keeps the terms on the device and excludes them from its own backup files.

## Lyrics

Open **Lyrics** from the full player. Import a UTF-8 `.lrc` or `.txt` file for the current track. Timestamped LRC files show the current line as playback progresses. A TXT file can also attach an existing transcript to a recording. Aura stores the text for the current track's URI and can open it offline.

**Search online** sends the title, artist, duration and album (when available) to LRCLIB. The search starts when the button is pressed. Review the result and choose **Save** to attach it. Tracks without a match or an imported text can be played as usual. [LRCLIB API documentation](https://lrclib.net/docs)
