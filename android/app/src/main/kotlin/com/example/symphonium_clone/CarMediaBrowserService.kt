package com.example.symphonium_clone

import android.content.ComponentName
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.support.v4.media.MediaBrowserCompat
import android.support.v4.media.MediaDescriptionCompat
import androidx.media.MediaBrowserServiceCompat
import com.ryanheise.audioservice.AudioService
import com.ryanheise.audioservice.AudioServicePlugin
import io.flutter.plugin.common.MethodChannel
import java.security.MessageDigest

class CarMediaBrowserService : MediaBrowserServiceCompat() {
    companion object {
        private const val ANDROID_AUTO = "com.google.android.projection.gearhead"
        private const val CHANNEL = "com.example.symphonium_clone/car_media"
        private const val ROOT = "root"
        private const val MAX_CHILDREN = 100

        // SHA-256 of the production signing certificates from the Android UAMP allowlist.
        private val androidAutoCertificates = setOf(
            "fdb00c43dbde8b51cb312aa81d3b5fa17713adb94b28f598d77f8eb89daceedf",
            "1ca8dcc0bed3cbd872d2cb791200c0292ca9975768a82d676b8b424fb65b5295",
        )
    }

    private val main = Handler(Looper.getMainLooper())
    private var playbackBrowser: MediaBrowserCompat? = null
    private var catalogChannel: MethodChannel? = null

    override fun onGetRoot(clientPackageName: String, clientUid: Int, rootHints: Bundle?): BrowserRoot? {
        if (!isTrustedHost(clientPackageName, clientUid)) return null
        if (playbackBrowser == null) main.post(::connectPlayback)
        return BrowserRoot(ROOT, null)
    }

    private fun connectPlayback() {
        if (playbackBrowser != null) return
        val engine = AudioServicePlugin.getFlutterEngine(applicationContext)
        DeviceAudioLibrary(applicationContext).attachIfNeeded(engine)
        catalogChannel = MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
        playbackBrowser = MediaBrowserCompat(
            this,
            ComponentName(this, AudioService::class.java),
            object : MediaBrowserCompat.ConnectionCallback() {
                override fun onConnected() {
                    if (sessionToken == null) playbackBrowser?.let { setSessionToken(it.sessionToken) }
                }

                override fun onConnectionFailed() {
                    playbackBrowser?.disconnect()
                    playbackBrowser = null
                }
            },
            null,
        ).also { it.connect() }
    }

    override fun onLoadChildren(parentId: String, result: Result<List<MediaBrowserCompat.MediaItem>>) {
        loadChildren(parentId, result, null)
    }

    override fun onLoadChildren(
        parentId: String,
        result: Result<List<MediaBrowserCompat.MediaItem>>,
        options: Bundle,
    ) = loadChildren(parentId, result, options)

    private fun loadChildren(
        parentId: String,
        result: Result<List<MediaBrowserCompat.MediaItem>>,
        options: Bundle?,
    ) {
        val channel = catalogChannel
        if (channel == null || parentId.length > 120) {
            result.sendResult(emptyList())
            return
        }
        result.detach()
        var completed = false
        fun finish(items: List<MediaBrowserCompat.MediaItem>) {
            if (completed) return
            completed = true
            result.sendResult(items)
        }
        val timeout = Runnable { finish(emptyList()) }
        main.postDelayed(timeout, 8_000)
        channel.invokeMethod(
            "getChildren",
            mapOf(
                "parentId" to parentId,
                "page" to options?.getInt(MediaBrowserCompat.EXTRA_PAGE, -1),
                "size" to options?.getInt(MediaBrowserCompat.EXTRA_PAGE_SIZE, -1),
            ),
            object : MethodChannel.Result {
                override fun success(value: Any?) {
                    main.removeCallbacks(timeout)
                    val rows = value as? List<*> ?: emptyList<Any>()
                    finish(rows.take(MAX_CHILDREN).mapNotNull { mediaItem(it as? Map<*, *>) })
                }

                override fun error(code: String, message: String?, details: Any?) {
                    main.removeCallbacks(timeout)
                    finish(emptyList())
                }

                override fun notImplemented() = error("unavailable", null, null)
            },
        )
    }

    private fun mediaItem(row: Map<*, *>?): MediaBrowserCompat.MediaItem? {
        val id = row?.get("id") as? String ?: return null
        val title = row["title"] as? String ?: return null
        val description = MediaDescriptionCompat.Builder()
            .setMediaId(id)
            .setTitle(title.take(256))
            .setSubtitle((row["artist"] as? String)?.take(256))
            .setDescription((row["album"] as? String)?.take(256))
            .build()
        val flag = if (row["playable"] == true) MediaBrowserCompat.MediaItem.FLAG_PLAYABLE
            else MediaBrowserCompat.MediaItem.FLAG_BROWSABLE
        return MediaBrowserCompat.MediaItem(description, flag)
    }

    @Suppress("DEPRECATION")
    private fun isTrustedHost(caller: String, uid: Int): Boolean {
        if (caller == packageName && uid == Process.myUid()) return true
        if (caller != ANDROID_AUTO || caller !in (packageManager.getPackagesForUid(uid) ?: return false)) {
            return false
        }
        return try {
            val signatures = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                val info = packageManager.getPackageInfo(caller, PackageManager.GET_SIGNING_CERTIFICATES)
                    .signingInfo ?: return false
                if (info.hasMultipleSigners()) return false
                info.signingCertificateHistory
            } else {
                packageManager.getPackageInfo(caller, PackageManager.GET_SIGNATURES)
                    .signatures?.takeIf { it.size == 1 }
            } ?: return false
            signatures.any { signature ->
                val fingerprint = MessageDigest.getInstance("SHA-256").digest(signature.toByteArray())
                    .joinToString("") { "%02x".format(it) }
                fingerprint in androidAutoCertificates
            }
        } catch (_: Exception) {
            false
        }
    }

    override fun onDestroy() {
        main.removeCallbacksAndMessages(null)
        playbackBrowser?.disconnect()
        playbackBrowser = null
        super.onDestroy()
    }
}
