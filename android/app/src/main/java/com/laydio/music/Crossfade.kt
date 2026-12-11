package com.laydio.music

import android.content.Context
import android.os.Handler
import android.os.Looper
import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer
import kotlin.math.cos
import kotlin.math.sin

/**
 * The crossfade of the iPhone app: equal-power curves, whole seconds from 1 to 10, never more than half the song. The main player moves on to
 * the next song and fades it in while a second player carries the last seconds of the old one out.
 */
class Crossfade(private val context: Context, private val main: () -> Player?) {
    private val handler = Handler(Looper.getMainLooper())
    private var tail: ExoPlayer? = null
    private var tailOf: String? = null
    private var pending: Runnable? = null
    private var step: Runnable? = null
    val fading get() = step != null

    /** Called a few times a second while a song plays and the next one is loaded behind it. [seconds] is 0 when these two songs must not fade. */
    fun tick(seconds: Int, position: Long, duration: Long, moveOn: () -> Unit) {
        if (fading || seconds <= 0 || duration <= 1_000) return
        val player = main() ?: return
        val url = player.currentMediaItem?.mediaId ?: return
        val length = minOf(seconds * 1_000L, duration / 2)
        val startAt = duration - length
        val left = startAt - position
        if (left > 8_000 || left < -length / 2) return
        if (tailOf != url) {
            release()
            tail = buildPlayer(context, focus = false).apply { setMediaItem(MediaItem.fromUri(url), maxOf(startAt, position)); prepare() }
            tailOf = url
        }
        if (left > 500 || pending != null) return
        pending = Runnable {
            pending = null
            val old = tail ?: return@Runnable
            val now = main() ?: return@Runnable
            // Not ready in time: the songs follow each other without a gap instead.
            if (old.playbackState != Player.STATE_READY || !now.playWhenReady || now.currentMediaItem?.mediaId != url) return@Runnable
            old.play()
            now.volume = 0f
            moveOn()
            ramp(minOf(length, maxOf(duration - now.currentPosition, length / 2)))
        }.also { handler.postDelayed(it, maxOf(0, left)) }
    }

    private fun ramp(length: Long) {
        val steps = maxOf(2, (length / 50).toInt())
        var s = 0
        step = object : Runnable {
            override fun run() {
                s++
                val angle = (Math.PI / 2) * s / steps
                tail?.volume = cos(angle).toFloat()
                main()?.volume = sin(angle).toFloat()
                if (s >= steps) end() else handler.postDelayed(this, 50)
            }
        }.also { handler.post(it) }
    }

    /** Pause, skip, seek or a new song: the fade is over at once and the playing song is at full volume. */
    fun end() {
        pending?.let(handler::removeCallbacks); pending = null
        step?.let(handler::removeCallbacks); step = null
        release()
        main()?.volume = 1f
    }

    private fun release() { tail?.release(); tail = null; tailOf = null }
}
