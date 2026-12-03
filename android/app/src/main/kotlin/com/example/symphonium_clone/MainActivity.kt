package com.example.symphonium_clone

import android.Manifest
import android.app.Activity
import android.app.RecoverableSecurityException
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.MediaStore
import android.net.Uri
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import org.json.JSONObject

class MainActivity : AudioServiceActivity() {
    private val permissionRequestCode = 4281
    private val library by lazy { DeviceAudioLibrary(applicationContext) }
    private val queryExecutor get() = DeviceAudioLibrary.queryExecutor
    private var pendingPermissionResult: MethodChannel.Result? = null
    private val testPermissionCode = 4284
    private var pendingTestPermission: MethodChannel.Result? = null
    private val renamePermissionCode = 4282
    private val renameIntentCode = 4283
    private var pendingRename: Triple<Uri, String, MethodChannel.Result>? = null
    private var renameConsentAttempted = false

    override fun onResume() {
        super.onResume()
        preferHighRefreshRate()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) preferHighRefreshRate()
    }

    @Suppress("DEPRECATION")
    private fun preferHighRefreshRate() {
        // Request a supported rate without locking the resolution or a mode ID.
        // Android retains control for power saving, thermal limits and user settings.
        val screen = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) display
            else windowManager.defaultDisplay
        screen ?: return
        val current = screen.mode
        val preferred = screen.supportedModes
            .filter { it.physicalWidth == current.physicalWidth &&
                it.physicalHeight == current.physicalHeight && it.refreshRate <= 144.5f }
            .maxOfOrNull { it.refreshRate } ?: return
        val attributes = window.attributes
        if (attributes.preferredRefreshRate != preferred) {
            attributes.preferredRefreshRate = preferred
            window.attributes = attributes
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        BackgroundDownloadBridge.attach(this, flutterEngine)

        library.attach(flutterEngine) { call, result ->
            when (call.method) {
                "requestSyntheticReadPermission" -> {
                    if (!packageName.endsWith(".integration")) {
                        result.notImplemented()
                    } else if (library.hasAudioAccess()) {
                        result.success(true)
                    } else if (pendingTestPermission != null) {
                        result.error("busy", "Permission request pending", null)
                    } else {
                        pendingTestPermission = result
                        val permission = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU)
                            Manifest.permission.READ_MEDIA_AUDIO else Manifest.permission.READ_EXTERNAL_STORAGE
                        requestPermissions(arrayOf(permission), testPermissionCode)
                    }
                }
                "getAudioFileName" -> {
                    val uri = call.argument<String>("uri")
                    queryExecutor.execute {
                        try {
                            val name = audioFilename(Uri.parse(uri ?: ""))
                            runOnUiThread { result.success(name) }
                        } catch (error: Exception) {
                            runOnUiThread { result.error("filename_failed", "Cannot read file name", null) }
                        }
                    }
                }
                "getAudioFilePath" -> {
                    val uri = Uri.parse(call.argument<String>("uri") ?: "")
                    queryExecutor.execute {
                        val path = mediaStoreAudioPath(uri)
                        runOnUiThread { result.success(path) }
                    }
                }
                "renameAudioFile" -> {
                    val uri = Uri.parse(call.argument<String>("uri") ?: "")
                    val name = call.argument<String>("name") ?: ""
                    if (pendingRename != null) {
                        result.error("rename_busy", "Rename in progress", null)
                    } else {
                        pendingRename = Triple(uri, name, result)
                        renameConsentAttempted = false
                        beginRename()
                    }
                }
                "scanAudio" -> requestAudioAccessAndScan(result)
                else -> result.notImplemented()
            }
        }
    }

    private fun requestAudioAccessAndScan(result: MethodChannel.Result) {
        if (pendingPermissionResult != null) {
            result.error("scan_in_progress", "A music scan is already in progress.", null)
            return
        }

        val permission = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            Manifest.permission.READ_MEDIA_AUDIO
        } else {
            Manifest.permission.READ_EXTERNAL_STORAGE
        }

        if (checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED) {
            scanAudio(result)
        } else {
            pendingPermissionResult = result
            requestPermissions(arrayOf(permission), permissionRequestCode)
        }
    }

    @Deprecated("Deprecated in Android, but required for this permission flow.")
    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == BackgroundDownloadBridge.PERMISSION) {
            BackgroundDownloadBridge.permissionResult(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            return
        }
        if (requestCode == testPermissionCode) {
            pendingTestPermission?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            pendingTestPermission = null
            return
        }
        if (requestCode == renamePermissionCode) {
            if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) performRename()
            else finishRename(false, null)
            return
        }
        if (requestCode != permissionRequestCode) return

        val result = pendingPermissionResult ?: return
        pendingPermissionResult = null
        if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) {
            scanAudio(result)
        } else {
            result.error(
                "permission_denied",
                "Audio permission was not granted.",
                null,
            )
        }
    }

    private fun audioFilename(uri: Uri): String {
        require(library.hasAudioAccess() && uri.scheme == "content" && uri.authority == "media")
        require(uri.toString().startsWith("content://media/external/audio/media/"))
        contentResolver.query(uri, arrayOf(MediaStore.MediaColumns.DISPLAY_NAME), null, null, null)?.use {
            if (it.moveToFirst()) return it.getString(0) ?: throw IllegalStateException("Missing name")
        }
        throw IllegalStateException("Track unavailable")
    }

    private fun finishRename(success: Boolean, error: String?) {
        val result = pendingRename?.third ?: return
        pendingRename = null
        if (error == null) result.success(success) else result.error("rename_failed", error, null)
    }

    private fun beginRename() {
        val request = pendingRename ?: return
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q &&
            checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE), renamePermissionCode)
            return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            try {
                // Verify the URI before opening the system write dialog.
                audioFilename(request.first)
                val action = MediaStore.createWriteRequest(contentResolver, listOf(request.first))
                startIntentSenderForResult(action.intentSender, renameIntentCode, null, 0, 0, 0)
            } catch (error: Exception) {
                finishRename(false, "Cannot request write access")
            }
        } else performRename()
    }

    @Deprecated("Activity result required by Flutter's activity")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == renameIntentCode) {
            if (resultCode == Activity.RESULT_OK) performRename() else finishRename(false, null)
        }
    }

    private fun updateRenamedCache(uri: Uri) {
        val root = try {
            JSONObject(library.libraryFile().openRead().bufferedReader().use { it.readText() })
        } catch (_: java.io.FileNotFoundException) { return }
        val rows = root.getJSONArray("tracks")
        val title = contentResolver.query(uri, arrayOf(MediaStore.Audio.Media.TITLE), null, null, null)?.use {
            if (it.moveToFirst()) it.getString(0) else null
        }
        for (index in 0 until rows.length()) {
            val row = rows.getJSONObject(index)
            if (row.optString("uri") == uri.toString()) {
                if (!title.isNullOrEmpty()) row.put("title", title)
                break
            }
        }
        val output = library.libraryFile().startWrite()
        try {
            output.write(root.toString().toByteArray(Charsets.UTF_8))
            library.libraryFile().finishWrite(output)
        } catch (error: Exception) {
            library.libraryFile().failWrite(output)
            throw error
        }
    }

    private fun performRename() {
        val request = pendingRename ?: return
        queryExecutor.execute {
            try {
                val (uri, stem, _) = request
                val current = audioFilename(uri)
                val dot = current.lastIndexOf('.')
                require(dot > 0 && stem.isNotBlank() && stem.length <= 240 &&
                    !stem.endsWith(".") && !stem.endsWith(" ") &&
                    !stem.any { it.code < 32 || it in "\\/<>:\"|?*" })
                val newName = stem + current.substring(dot)
                require(!newName.equals(current, ignoreCase = true))
                val folderColumn = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q)
                    MediaStore.MediaColumns.RELATIVE_PATH else MediaStore.MediaColumns.DATA
                val folder = contentResolver.query(uri, arrayOf(folderColumn), null, null, null)?.use {
                    if (!it.moveToFirst()) throw IllegalStateException("Track unavailable")
                    val value = it.getString(0).orEmpty()
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) value else File(value).parent.orEmpty()
                } ?: throw IllegalStateException("Track unavailable")
                val candidateSelection = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q)
                    "${MediaStore.MediaColumns.DISPLAY_NAME} = ? COLLATE NOCASE AND $folderColumn = ? COLLATE NOCASE"
                else "$folderColumn = ? COLLATE NOCASE"
                val candidateArgs = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q)
                    arrayOf(newName, folder) else arrayOf(File(folder, newName).path)
                contentResolver.query(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
                    arrayOf(MediaStore.Audio.Media._ID), candidateSelection, candidateArgs, null)?.use { cursor ->
                    while (cursor.moveToNext()) {
                        if (cursor.getLong(0).toString() != uri.lastPathSegment)
                            throw IllegalStateException("File already exists")
                    }
                } ?: throw IllegalStateException("Cannot check collisions")
                val updated = contentResolver.update(uri,
                    ContentValues().apply { put(MediaStore.MediaColumns.DISPLAY_NAME, newName) }, null, null)
                check(updated == 1)
                // The URI remains stable; update only this cached row.
                try { updateRenamedCache(uri) } catch (_: Exception) { /* The rename already succeeded. */ }
                runOnUiThread { finishRename(true, null) }
            } catch (error: SecurityException) {
                if (Build.VERSION.SDK_INT == Build.VERSION_CODES.Q && error is RecoverableSecurityException && !renameConsentAttempted) {
                    renameConsentAttempted = true
                    runOnUiThread {
                        try { startIntentSenderForResult(error.userAction.actionIntent.intentSender, renameIntentCode, null, 0, 0, 0) }
                        catch (_: Exception) { finishRename(false, "Cannot request write access") }
                    }
                } else runOnUiThread { finishRename(false, "Access denied") }
            } catch (error: Exception) {
                runOnUiThread { finishRename(false, "Could not rename file") }
            }
        }
    }

    private fun scanAudio(result: MethodChannel.Result) {
        queryExecutor.execute {
            try {
                val tracks = library.readAudioTracks()
                library.saveLibrary(tracks)
                runOnUiThread { result.success(tracks) }
            } catch (error: Exception) {
                runOnUiThread {
                    result.error("scan_failed", error.localizedMessage, null)
                }
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun mediaStoreAudioPath(uri: Uri): String? {
        val parts = uri.pathSegments
        if (uri.scheme != "content" || uri.authority != MediaStore.AUTHORITY ||
            parts.size != 4 || parts[1] != "audio" || parts[2] != "media" ||
            parts[3].toLongOrNull() == null) return null
        return try {
            contentResolver.query(uri, arrayOf(MediaStore.MediaColumns.DATA), null, null, null)?.use {
                if (it.moveToFirst()) it.getString(0) else null
            }
        } catch (_: RuntimeException) {
            null
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        library.attach(flutterEngine)
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
