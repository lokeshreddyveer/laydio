package com.laydio.music

import android.content.ComponentName
import android.content.Context
import android.net.Uri
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.ContextCompat
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import org.json.JSONObject

/** The queue and the player. It lives as long as the app's process, so songs keep following each other in the background. */
object Playback {
    var queue by mutableStateOf<List<Entry>>(emptyList())
        private set
    var index by mutableIntStateOf(0)
        private set
    var playing by mutableStateOf(false)
        private set
    var message by mutableStateOf<String?>(null)
        private set
    var shuffle by mutableStateOf(false)
        private set
    var repeatOne by mutableStateOf(false)
    val current: Entry? get() = queue.getOrNull(index)

    val position: Long get() = player?.currentPosition ?: 0
    val duration: Long get() = player?.duration?.coerceAtLeast(0) ?: 0

    private var player: Player? = null
    private var connecting = false
    private var request = 0
    private var inOrder: List<Entry> = emptyList()
    private var loaded: Entry? = null

    private val listener = object : Player.Listener {
        override fun onIsPlayingChanged(isPlaying: Boolean) { playing = isPlaying }
        override fun onPlaybackStateChanged(state: Int) {
            if (state != Player.STATE_ENDED) return
            if (repeatOne) { player?.seekTo(0); player?.play() } else next()
        }
        override fun onPlayerError(error: PlaybackException) { message = "This song would not play." }
    }

    fun connect(context: Context) {
        if (player != null || connecting) return
        connecting = true
        val app = context.applicationContext
        val future = MediaController.Builder(app, SessionToken(app, ComponentName(app, PlaybackService::class.java))).buildAsync()
        future.addListener({
            connecting = false
            if (!future.isCancelled) player = future.get().also { it.addListener(listener); playing = it.isPlaying }
        }, ContextCompat.getMainExecutor(app))
    }

    fun play(list: List<Entry>, at: Int) {
        inOrder = list
        shuffle = false
        queue = list
        start(at)
    }

    fun jump(at: Int) = start(at)

    private fun start(at: Int) {
        remember()
        index = at
        val track = current ?: return
        message = null
        val mine = ++request
        player?.stop()
        Engine.stream(track) { stream, error ->
            if (mine != request) return@stream
            val p = player
            if (stream == null || p == null) { message = error ?: "The player is not ready."; return@stream }
            StreamHeaders.byAddress[stream.url] = stream.headers
            val metadata = MediaMetadata.Builder().setTitle(track.title).setArtist(track.subtitle).setArtworkUri(track.artwork?.let(Uri::parse)).build()
            p.setMediaItem(MediaItem.Builder().setMediaId(stream.url).setUri(stream.url).setMediaMetadata(metadata).build())
            p.prepare()
            p.play()
            loaded = track
        }
    }

    /** Adds the song that is leaving to the listening history, if it was really listened to. */
    private fun remember() {
        val track = loaded ?: return
        loaded = null
        val ms = position
        if (ms > 5_000) Engine.library("played", JSONObject().put("track", JSONObject(track.raw)).put("ms", ms)) { Model.library = it }
    }

    fun toggle() { player?.let { if (it.isPlaying) it.pause() else it.play() } }
    fun seek(ms: Long) { player?.seekTo(ms) }

    fun next() {
        if (index + 1 < queue.size) return start(index + 1)
        val last = current ?: return
        // The end of the list: carry on with similar songs.
        Engine.tracks("more", JSONObject().put("track", JSONObject(last.raw))) { more ->
            val fresh = more.orEmpty().filter { m -> queue.none { it.key == m.key } }
            if (current?.key != last.key || fresh.isEmpty()) return@tracks
            queue = queue + fresh
            inOrder = inOrder + fresh
            start(index + 1)
        }
    }

    fun previous() { if (position > 3_000 || index == 0) seek(0) else start(index - 1) }

    fun toggleShuffle() {
        val now = current ?: return
        shuffle = !shuffle
        queue = if (shuffle) listOf(now) + (queue - now).shuffled() else inOrder
        index = queue.indexOf(now).coerceAtLeast(0)
    }

    fun playNext(track: Entry) {
        if (queue.isEmpty()) return play(listOf(track), 0)
        queue = queue.toMutableList().apply { add(index + 1, track) }
        inOrder = inOrder + track
    }
}
