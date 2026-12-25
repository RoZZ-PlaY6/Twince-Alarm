package com.twince.alarm

import android.content.Context
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaPlayer
import android.net.Uri
import android.provider.OpenableColumns
import java.io.File
import java.io.FileInputStream
import java.util.UUID

object ImportedAlarmSounds {
    private const val SCHEME = "twince-alarm-sound"
    private fun directory(context: Context) = File(context.filesDir, "alarm_sounds")
    private fun prefs(context: Context) = context.getSharedPreferences("imported_alarm_sounds", Context.MODE_PRIVATE)

    fun list(context: Context): List<HashMap<String, String>> = prefs(context).all.entries
        .sortedBy { it.key }
        .mapNotNull { entry ->
            val id = entry.key
            val name = entry.value as? String ?: return@mapNotNull null
            if (!File(directory(context), id).isFile) return@mapNotNull null
            hashMapOf("name" to name, "uri" to "$SCHEME://sound/$id")
        }

    fun importSound(context: Context, uri: Uri): HashMap<String, String> {
        val id = UUID.randomUUID().toString()
        val dir = directory(context)
        check(dir.isDirectory || dir.mkdirs()) { "Could not create sound storage" }
        val file = File(dir, id)
        try {
            val name = context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
                if (it.moveToFirst()) it.getString(0) else null
            }?.trim()?.takeIf { it.isNotEmpty() } ?: "Imported sound"
            val input = context.contentResolver.openInputStream(uri) ?: error("Could not read the selected file")
            input.use { source ->
                file.outputStream().use { target ->
                    val buffer = ByteArray(8192)
                    var total = 0L
                    while (true) {
                        val count = source.read(buffer)
                        if (count < 0) break
                        total += count
                        target.write(buffer, 0, count)
                    }
                    require(total > 0) { "The selected file is empty" }
                }
            }
            val extractor = MediaExtractor()
            try {
                FileInputStream(file).use { extractor.setDataSource(it.fd) }
                require((0 until extractor.trackCount).any { extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true }) { "The file does not contain supported audio" }
            } finally {
                extractor.release()
            }
            val player = MediaPlayer()
            try {
                FileInputStream(file).use { player.setDataSource(it.fd) }
                player.prepare()
                require(player.duration > 0) { "The sound file is empty or damaged" }
            } finally {
                player.release()
            }
            check(prefs(context).edit().putString(id, name).commit()) { "Could not save the imported sound" }
            return hashMapOf("name" to name, "uri" to "$SCHEME://sound/$id")
        } catch (error: Exception) {
            file.delete()
            throw error
        }
    }

    fun setDataSource(context: Context, player: MediaPlayer, uri: Uri) {
        if (uri.scheme != SCHEME) {
            player.setDataSource(context.applicationContext, uri)
            return
        }
        val id = uri.lastPathSegment.orEmpty()
        require(uri.host == "sound" && runCatching { UUID.fromString(id).toString() == id }.getOrDefault(false)) { "Invalid imported sound" }
        require(prefs(context).contains(id)) { "Imported sound is unavailable" }
        FileInputStream(File(directory(context), id)).use { player.setDataSource(it.fd) }
    }
}
