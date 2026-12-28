package com.laydio.music

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateMapOf
import java.io.File
import java.net.URL
import java.security.MessageDigest
import java.util.concurrent.Executors
import org.json.JSONArray
import org.json.JSONObject

/** Songs saved on this phone, played from the file with no network. One is fetched at a time. */
object Downloads {
    private const val LIMIT = 500L * 1024 * 1024
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private var folder: File? = null
    private var app: Context? = null
    val waiting get() = pending.values.count { it.second == WAITING }

    val songs = mutableStateListOf<Entry>()
    /** Songs being fetched, or that could not be, with what to say about each. */
    val pending = mutableStateMapOf<String, Pair<Entry, String>>()
    private val attempts = HashMap<String, Int>()
    /** Never reused, so a fetch from before a remove can not match a later add. */
    private var lastAttempt = 0

    fun init(context: Context) {
        if (folder != null) return
        val dir = File(context.filesDir, "downloads").apply { mkdirs() }
        folder = dir
        app = context.applicationContext
        dir.listFiles { f -> f.name.endsWith(".part") }?.forEach { it.delete() }
        fun read(name: String) = File(dir, name).takeIf { it.exists() }?.let { f ->
            runCatching { Engine.mixTracks(JSONObject().put("tracks", JSONArray(f.readText())).toString()) }.getOrNull()
        }.orEmpty()
        songs.addAll(read("index.json").filter { file(it.key).exists() })
        // What was still waiting when the app was closed is fetched again.
        read("queue.json").forEach { add(it, askedByPerson = false) }
    }

    /** Writes down what is still waiting, and keeps the app alive for as long as something is. */
    private fun changed() {
        write("queue.json", pending.values.filter { it.second == WAITING }.map { it.first })
        DownloadService.running?.let { it.update(); return }
        val context = app ?: return
        // Refused when the app is in the background; the download still runs while the app does.
        if (waiting > 0) runCatching { context.startForegroundService(Intent(context, DownloadService::class.java)) }
    }

    private fun file(key: String) = File(folder, MessageDigest.getInstance("SHA-256").digest(key.toByteArray()).joinToString("") { "%02x".format(it) })

    /** The saved file's address, or null when the song is not on this phone. */
    fun address(track: Entry): String? = if (songs.any { it.key == track.key }) file(track.key).takeIf { it.exists() }?.let { Uri.fromFile(it).toString() } else null

    fun has(track: Entry) = songs.any { it.key == track.key }

    /** Set by the activity; asks for permission to show the progress notification (Android 13 and later). */
    var askNotifications: (() -> Unit)? = null

    fun add(track: Entry, askedByPerson: Boolean = true) {
        if (track.kind != "track" || has(track) || pending[track.key]?.second == WAITING) return
        if (askedByPerson) askNotifications?.invoke()
        // SoundCloud uploads are streamed only, never saved (as on iPhone).
        if (JSONObject(track.raw).optString("providerID").equals("soundcloud", true)) { pending[track.key] = track to STREAM_ONLY; return }
        pending[track.key] = track to WAITING
        val mine = ++lastAttempt
        attempts[track.key] = mine
        changed()
        Engine.stream(track) { stream, error ->
            if (attempts[track.key] != mine) return@stream
            if (stream == null) { pending[track.key] = track to (error ?: "No source would give this song."); changed(); return@stream }
            if (stream.url.contains("sndcdn.com") || stream.url.contains(".m3u8")) { pending[track.key] = track to STREAM_ONLY; changed(); return@stream }
            worker.execute { fetch(track, stream, mine) }
        }
    }

    private fun fetch(track: Entry, stream: Stream, attempt: Int) {
        val target = file(track.key)
        val part = File(target.path + ".part")
        val failure = runCatching {
            val request = okhttp3.Request.Builder().url(stream.url).apply { stream.headers.forEach { (k, v) -> header(k, v) } }.build()
            CleartextPolicy.client.newCall(request).execute().use { response ->
                check(response.isSuccessful) { "The source answered ${response.code}." }
                val type = response.header("Content-Type").orEmpty().lowercase()
                check("mpegurl" !in type && !type.startsWith("text/")) { STREAM_ONLY }
                val body = checkNotNull(response.body) { "The source sent nothing." }
                var total = 0L
                body.byteStream().use { input ->
                    part.outputStream().use { output ->
                        val buffer = ByteArray(64 * 1024)
                        while (true) {
                            val n = input.read(buffer)
                            if (n < 0) break
                            total += n
                            check(total <= LIMIT) { "This file is too large to save." }
                            output.write(buffer, 0, n)
                        }
                    }
                }
                val expected = body.contentLength()
                check(total > 0 && (expected < 0 || total == expected)) { "The download was cut short." }
                check(part.renameTo(target)) { "The song could not be saved." }
            }
        }.exceptionOrNull()
        if (failure != null) part.delete()
        main.post {
            // Removed while it was being fetched: nothing is kept. Removed and added again: the newer fetch owns the file.
            if (attempts[track.key] == null) { target.delete(); return@post }
            if (attempts[track.key] != attempt) return@post
            if (failure == null) { pending.remove(track.key); songs.add(0, track); save() }
            else pending[track.key] = track to ((failure as? IllegalStateException)?.message ?: "The download failed.")
            changed()
        }
    }

    fun remove(track: Entry) {
        pending.remove(track.key)
        attempts.remove(track.key)
        if (songs.removeAll { it.key == track.key }) { file(track.key).delete(); save() }
        changed()
    }

    private fun save() = write("index.json", songs)

    private fun write(name: String, list: List<Entry>) {
        val file = File(folder, name)
        val part = File(file.path + ".part")
        part.writeText(Engine.raw(list).toString())
        part.renameTo(file)
    }

    const val WAITING = "Downloading…"
    private const val STREAM_ONLY = "This source only streams; the song can't be saved."
}
