package app.voicelab.trainer

import android.app.Activity
import android.content.ContentResolver
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.OpenableColumns
import android.widget.Toast
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Share → Voice Lab (and Open with) for audio files. Copies each shared file
 * into the app's cache, hands it to the app, brings the app forward and
 * closes. It's separate from MainActivity because choosing another icon
 * switches MainActivity off; this one is always on.
 */
class ShareActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val uris = sharedUris(intent)
        if (uris.isEmpty()) {
            finish()
            return
        }
        // The read permission lasts while this activity runs, so copy now,
        // off the main thread.
        Thread {
            val copies = uris.mapIndexedNotNull { i, uri -> copy(uri, i) }
            runOnUiThread {
                if (copies.size < uris.size) {
                    Toast.makeText(
                        applicationContext,
                        "Voice Lab couldn’t open the shared file",
                        Toast.LENGTH_LONG,
                    ).show()
                }
                if (copies.isNotEmpty()) {
                    IncomingFiles.add(copies)
                    // The enabled launcher activity (it depends on the icon).
                    packageManager.getLaunchIntentForPackage(packageName)?.let {
                        it.addFlags(
                            Intent.FLAG_ACTIVITY_NEW_TASK or
                                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                                Intent.FLAG_ACTIVITY_SINGLE_TOP,
                        )
                        startActivity(it)
                    }
                }
                finish()
            }
        }.start()
    }

    private fun sharedUris(intent: Intent?): List<Uri> {
        val found = when (intent?.action) {
            Intent.ACTION_SEND -> listOfNotNull(stream(intent))
            Intent.ACTION_SEND_MULTIPLE -> streams(intent)
            Intent.ACTION_VIEW -> listOfNotNull(intent.data)
            else -> emptyList()
        }
        // Only content from other apps; never a file path, which could point
        // anywhere, including this app's own storage.
        return found.filter { it.scheme == ContentResolver.SCHEME_CONTENT }.take(20)
    }

    @Suppress("DEPRECATION")
    private fun stream(intent: Intent): Uri? =
        if (Build.VERSION.SDK_INT >= 33) {
            intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            intent.getParcelableExtra(Intent.EXTRA_STREAM)
        }

    @Suppress("DEPRECATION")
    private fun streams(intent: Intent): List<Uri> =
        (if (Build.VERSION.SDK_INT >= 33) {
            intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)
        }) ?: emptyList()

    private fun displayName(uri: Uri): String? = try {
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { c -> if (c.moveToFirst() && !c.isNull(0)) c.getString(0) else null }
    } catch (e: Exception) {
        null
    }

    /** Copies [uri] to cache/incoming/<time>-<i>/<name>; null if it can't. */
    private fun copy(uri: Uri, i: Int): Map<String, String>? {
        val name = (displayName(uri) ?: uri.lastPathSegment ?: "")
            .replace(Regex("[/\\\\\\p{Cntrl}]"), "_")
            .trim()
            .trimStart('.')
            .take(120)
            .ifEmpty { "Shared recording" }
        val folder = File(cacheDir, "incoming/${System.currentTimeMillis()}-$i")
        return try {
            folder.mkdirs()
            val file = File(folder, name)
            contentResolver.openInputStream(uri)?.use { input ->
                file.outputStream().use { input.copyTo(it) }
            } ?: return null
            mapOf("path" to file.path, "name" to name)
        } catch (e: Exception) {
            folder.deleteRecursively()
            null
        }
    }
}

/**
 * Shared files waiting for the Dart side, which collects them with "take"
 * on the voice_lab/incoming channel; "incoming" tells it more arrived.
 */
object IncomingFiles {
    private val pending = mutableListOf<Map<String, String>>()
    private var channel: MethodChannel? = null

    @Synchronized
    fun add(files: List<Map<String, String>>) {
        pending.addAll(files)
        nudge()
    }

    @Synchronized
    private fun take(): List<Map<String, String>> = pending.toList().also { pending.clear() }

    fun attach(channel: MethodChannel) {
        this.channel = channel
        channel.setMethodCallHandler { call, result ->
            if (call.method == "take") result.success(take()) else result.notImplemented()
        }
    }

    fun detach(channel: MethodChannel) {
        if (this.channel === channel) this.channel = null
        channel.setMethodCallHandler(null)
    }

    @Synchronized
    fun nudge() {
        if (pending.isNotEmpty()) channel?.invokeMethod("incoming", null)
    }
}
