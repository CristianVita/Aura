package com.example.symphonium_clone

import android.Manifest
import android.content.ContentUris
import android.content.Context
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.util.AtomicFile
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors
import java.util.WeakHashMap
import org.json.JSONArray
import org.json.JSONObject

/** Device media and persisted state shared by the activity and the car service. */
internal class DeviceAudioLibrary(private val context: Context) {
    companion object {
        const val CHANNEL = "com.example.symphonium_clone/audio_library"
        val queryExecutor = Executors.newSingleThreadExecutor()
        private val artworkExecutor = Executors.newFixedThreadPool(2)
        private val fingerprintExecutor = Executors.newSingleThreadExecutor()
        private val attached = WeakHashMap<FlutterEngine, Unit>()
        private val stateFiles = mapOf(
            "SavedMusic" to "saved_music.json",
            "PlaybackMemory" to "playback_memory.json",
            "ServerCache" to "server_library.json",
            "BackupJournal" to "backup_restore_journal.json",
            "RenameTitleJournal" to "rename_title_journal.json",
        )
    }

    private val main = Handler(Looper.getMainLooper())

    fun attachIfNeeded(engine: FlutterEngine) {
        if (engine !in attached) attach(engine)
    }

    fun attach(engine: FlutterEngine, activityHandler: MethodChannel.MethodCallHandler? = null) {
        attached[engine] = Unit
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "loadLibrary", "loadDeviceLibrary" -> loadLibrary(result)
                "loadLibrarySnapshot" -> loadLibrarySnapshot(result)
                "identifyAudioFingerprint" -> {
                    val uri = call.argument<String>("uri")?.let(Uri::parse)
                    if (uri == null) {
                        result.error("fingerprint_failed", "Missing audio file", null)
                    } else fingerprintExecutor.execute {
                        try {
                            val fingerprint = AudioFingerprint(context).identify(uri)
                            main.post { result.success(fingerprint) }
                        } catch (_: Exception) {
                            main.post {
                                result.error("fingerprint_failed", "Could not read the audio file", null)
                            }
                        }
                    }
                }
                "loadSavedMusic", "loadPlaybackMemory", "loadServerCache", "loadBackupJournal", "loadRenameTitleJournal" -> {
                    val fileName = stateFiles.getValue(call.method.removePrefix("load"))
                    queryExecutor.execute {
                        try {
                            val file = AtomicFile(File(context.filesDir, fileName))
                            val saved = try {
                                file.openRead().bufferedReader().use { it.readText() }
                            } catch (_: java.io.FileNotFoundException) { null }
                            main.post { result.success(saved) }
                        } catch (error: Exception) {
                            main.post { result.error("saved_music_load_failed", error.localizedMessage, null) }
                        }
                    }
                }
                "saveSavedMusic", "savePlaybackMemory", "saveServerCache", "saveBackupJournal", "saveRenameTitleJournal" -> {
                    val fileName = stateFiles.getValue(call.method.removePrefix("save"))
                    val json = call.argument<String>("json")
                    if (json == null) {
                        result.error("invalid_data", "Missing saved music", null)
                    } else queryExecutor.execute {
                        try {
                            check(JSONObject(json).getInt("version") == 1)
                            val file = AtomicFile(File(context.filesDir, fileName))
                            val output = file.startWrite()
                            try {
                                output.write(json.toByteArray(Charsets.UTF_8))
                                file.finishWrite(output)
                            } catch (error: Exception) {
                                file.failWrite(output)
                                throw error
                            }
                            main.post { result.success(null) }
                        } catch (error: Exception) {
                            main.post { result.error("saved_music_save_failed", error.localizedMessage, null) }
                        }
                    }
                }
                "loadArtwork" -> {
                    val source = call.argument<String>("uri")
                    artworkExecutor.execute {
                        val bytes = source?.let { loadArtwork(it) }
                        main.post { result.success(bytes) }
                    }
                }
                "loadSourceFolders" -> {
                    try {
                        val saved = context.getSharedPreferences("library_sources", Context.MODE_PRIVATE)
                            .getString("folders", null)
                        val folders = saved?.let {
                            val array = JSONArray(it)
                            (0 until array.length()).map { index -> array.getString(index) }
                        }
                        result.success(folders)
                    } catch (error: Exception) {
                        result.error("sources_load_failed", error.localizedMessage, null)
                    }
                }
                "saveSourceFolders" -> {
                    val folders = call.argument<List<String>>("folders")
                    queryExecutor.execute {
                        val editor = context.getSharedPreferences("library_sources", Context.MODE_PRIVATE).edit()
                        if (folders == null) editor.remove("folders")
                        else editor.putString("folders", JSONArray(folders).toString())
                        val saved = editor.commit()
                        main.post {
                            if (saved) result.success(null)
                            else result.error("save_failed", "Could not save source folders", null)
                        }
                    }
                }
                else -> if (activityHandler == null) result.notImplemented()
                    else activityHandler.onMethodCall(call, result)
            }
        }
    }

    private fun loadArtwork(source: String): ByteArray? {
        val uri = Uri.parse(source)
        if (!hasAudioAccess() || uri.scheme != "content" || uri.authority != "${context.packageName}.artwork") {
            return null
        }
        return try {
            context.contentResolver.openInputStream(uri)?.use { it.readBytes() }
        } catch (_: Exception) {
            null
        }
    }

    fun hasAudioAccess(): Boolean {
        val permission = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            Manifest.permission.READ_MEDIA_AUDIO
        } else {
            Manifest.permission.READ_EXTERNAL_STORAGE
        }
        return context.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED
    }

    fun libraryFile() = AtomicFile(File(context.filesDir, "audio_library.json"))

    fun saveLibrary(tracks: List<Map<String, Any>>) {
        val data = JSONObject()
            .put("version", 3)
            .put("tracks", JSONArray(tracks))
            .toString().toByteArray(Charsets.UTF_8)
        val file = libraryFile()
        val output = file.startWrite()
        try {
            output.write(data)
            file.finishWrite(output)
        } catch (error: Exception) {
            file.failWrite(output)
            throw error
        }
    }

    private fun loadLibrarySnapshot(result: MethodChannel.Result) {
        queryExecutor.execute {
            try {
                val bytes = if (hasAudioAccess()) {
                    try {
                        libraryFile().openRead().use { it.readBytes() }
                    } catch (_: java.io.FileNotFoundException) {
                        null
                    }
                } else {
                    null
                }
                main.post { result.success(bytes) }
            } catch (error: Exception) {
                main.post { result.error("load_failed", error.localizedMessage, null) }
            }
        }
    }

    private fun loadLibrary(result: MethodChannel.Result) {
        queryExecutor.execute {
            try {
                if (!hasAudioAccess()) {
                    main.post { result.success(emptyList<Map<String, Any>>()) }
                    return@execute
                }
                val cached = try {
                    val data = libraryFile().openRead().bufferedReader().use { it.readText() }
                    val root = JSONObject(data)
                    check(root.getInt("version") == 3)
                    val rows = root.getJSONArray("tracks")
                    (0 until rows.length()).map { index ->
                        val row = rows.getJSONObject(index)
                        mapOf<String, Any>(
                            "id" to row.getString("id"),
                            "title" to row.getString("title"),
                            "artist" to row.getString("artist"),
                            "album" to row.getString("album"),
                            "albumArtist" to row.optString("albumArtist", ""),
                            "genre" to row.optString("genre", ""),
                            "year" to row.optInt("year", 0).takeIf { it in 1..9999 }.let { it ?: 0 },
                            "trackNumber" to (validMetadataIndex(row.optInt("trackNumber")) ?: 0),
                            "discNumber" to (validMetadataIndex(row.optInt("discNumber")) ?: 0),
                            "durationMs" to row.getLong("durationMs"),
                            "uri" to row.getString("uri"),
                            "folder" to row.getString("folder"),
                            "modifiedSeconds" to row.getLong("modifiedSeconds"),
                        )
                    }
                } catch (_: Exception) {
                    null
                }
                // Seed the cache on upgrade or recover a missing/damaged cache.
                val tracks = cached ?: readAudioTracks().also { saveLibrary(it) }
                main.post { result.success(tracks) }
            } catch (error: Exception) {
                main.post { result.error("load_failed", error.localizedMessage, null) }
            }
        }
    }

    fun readAudioTracks(): List<Map<String, Any>> {
        val collection = MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
        val projection = mutableListOf(
            MediaStore.Audio.Media._ID,
            MediaStore.Audio.Media.TITLE,
            MediaStore.Audio.Media.ARTIST,
            MediaStore.Audio.Media.ALBUM,
            MediaStore.Audio.AudioColumns.TRACK,
            MediaStore.Audio.AudioColumns.YEAR,
            MediaStore.Audio.Media.DURATION,
            MediaStore.MediaColumns.DATE_MODIFIED,
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q)
                MediaStore.MediaColumns.RELATIVE_PATH else MediaStore.MediaColumns.DATA,
        ).apply {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                add(MediaStore.Audio.AudioColumns.GENRE)
                add(MediaStore.MediaColumns.ALBUM_ARTIST)
                add(MediaStore.MediaColumns.CD_TRACK_NUMBER)
                add(MediaStore.MediaColumns.DISC_NUMBER)
            }
        }.toTypedArray()
        val selection = "${MediaStore.Audio.Media.IS_MUSIC} != 0"
        val sortOrder = "${MediaStore.Audio.Media.TITLE} COLLATE NOCASE ASC"
        val tracks = mutableListOf<Map<String, Any>>()

        context.contentResolver.query(collection, projection, selection, null, sortOrder)?.use { cursor ->
            val idColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media._ID)
            val titleColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.TITLE)
            val artistColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ARTIST)
            val albumColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ALBUM)
            val combinedTrackColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.AudioColumns.TRACK)
            val albumArtistColumn = cursor.getColumnIndex(MediaStore.MediaColumns.ALBUM_ARTIST)
            val trackNumberColumn = cursor.getColumnIndex(MediaStore.MediaColumns.CD_TRACK_NUMBER)
            val discNumberColumn = cursor.getColumnIndex(MediaStore.MediaColumns.DISC_NUMBER)
            val yearColumn = cursor.getColumnIndex(MediaStore.Audio.AudioColumns.YEAR)
            val durationColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DURATION)
            val modifiedColumn = cursor.getColumnIndexOrThrow(MediaStore.MediaColumns.DATE_MODIFIED)
            val folderColumn = cursor.getColumnIndexOrThrow(
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) MediaStore.MediaColumns.RELATIVE_PATH else MediaStore.MediaColumns.DATA
            )
            val genreColumn = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) cursor.getColumnIndex(MediaStore.Audio.AudioColumns.GENRE) else -1

            while (cursor.moveToNext()) {
                val id = cursor.getLong(idColumn)
                val title = cursor.getString(titleColumn).orEmpty()
                if (title.isBlank()) continue

                val artist = cursor.getString(artistColumn)
                    .orEmpty()
                    .takeUnless { it == "<unknown>" }
                    .orEmpty()
                val album = cursor.getString(albumColumn)
                    .orEmpty()
                    .takeUnless { it == "<unknown>" }
                    .orEmpty()
                val albumArtist = if (albumArtistColumn < 0) "" else {
                    cursor.getString(albumArtistColumn).orEmpty().takeUnless { it == "<unknown>" }.orEmpty()
                }
                // Legacy TRACK combines the disc and track as disc * 1000 + track.
                val combinedTrack = cursor.getInt(combinedTrackColumn).coerceAtLeast(0)
                val trackNumber = (if (trackNumberColumn < 0) null else parseMetadataIndex(cursor.getString(trackNumberColumn)))
                    ?: combinedTrack % 1000
                val discNumber = (if (discNumberColumn < 0) null else parseMetadataIndex(cursor.getString(discNumberColumn)))
                    ?: validMetadataIndex(combinedTrack / 1000) ?: 0
                val duration = cursor.getLong(durationColumn)
                val contentUri = ContentUris.withAppendedId(collection, id).toString()
                val path = cursor.getString(folderColumn).orEmpty()
                val folder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    path.trimEnd('/')
                } else {
                    File(path).parent.orEmpty()
                }

                tracks += mapOf(
                    "id" to id.toString(),
                    "title" to title,
                    "artist" to artist,
                    "album" to album,
                    "albumArtist" to albumArtist,
                    "genre" to if (genreColumn >= 0) cursor.getString(genreColumn).orEmpty() else "",
                    "year" to if (yearColumn >= 0) cursor.getInt(yearColumn).takeIf { it in 1..9999 }.let { it ?: 0 } else 0,
                    "trackNumber" to trackNumber,
                    "discNumber" to discNumber,
                    "durationMs" to duration,
                    "uri" to contentUri,
                    "folder" to folder,
                    "modifiedSeconds" to cursor.getLong(modifiedColumn),
                )
            }
        }

        return tracks
    }

    private fun validMetadataIndex(value: Int): Int? = value.takeIf { it in 1..9999 }

    private fun parseMetadataIndex(value: String?): Int? =
        value?.substringBefore('/')?.trim()?.toIntOrNull()?.let(::validMetadataIndex)

}
