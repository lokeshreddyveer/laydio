package com.laydio.music

import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.ForwardingPlayer
import androidx.media3.common.Player
import android.content.Context
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.DefaultAudioSink
import androidx.media3.datasource.ResolvingDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService

/** Request headers a stream needs, kept by address until the player asks for it. */
object StreamHeaders {
    /** Only the few addresses in use (current, next, crossfade partner); older ones are dropped so cookies and tokens do not pile up. */
    val byAddress: MutableMap<String, Map<String, String>> = java.util.Collections.synchronizedMap(
        object : LinkedHashMap<String, Map<String, String>>(16, 0.75f, true) {
            override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, Map<String, String>>) = size > 16
        }
    )
}

/** A player as the app uses it: stream headers, the equalizer on its output. [focus] is false for the second player of a crossfade. */
fun buildPlayer(context: Context, focus: Boolean): ExoPlayer {
    // Every request goes through CleartextPolicy: https unless the person approved that address.
    val http = androidx.media3.datasource.okhttp.OkHttpDataSource.Factory(CleartextPolicy.client)
    val data = ResolvingDataSource.Factory(DefaultDataSource.Factory(context, http)) { spec ->
        StreamHeaders.byAddress[spec.uri.toString()]?.let { spec.withAdditionalHeaders(it) } ?: spec
    }
    ToneControl.init(context.applicationContext)
    // The decoded audio passes through the equalizer on its way out.
    val renderers = object : DefaultRenderersFactory(context) {
        override fun buildAudioSink(context: Context, enableFloatOutput: Boolean, enableAudioTrackPlaybackParams: Boolean): AudioSink =
            DefaultAudioSink.Builder(context).setAudioProcessors(arrayOf(ToneProcessor())).build()
    }
    return ExoPlayer.Builder(context, renderers)
        .setMediaSourceFactory(DefaultMediaSourceFactory(data))
        .setAudioAttributes(AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MUSIC).build(), focus)
        .setHandleAudioBecomingNoisy(true)
        .setWakeMode(C.WAKE_MODE_NETWORK)
        .build()
}

/** Background playback with the system's media controls. */
class PlaybackService : MediaSessionService() {
    private var session: MediaSession? = null

    override fun onCreate() {
        super.onCreate()
        val player = buildPlayer(this, focus = true)
        val pictures = androidx.media3.datasource.DataSourceBitmapLoader(
            com.google.common.util.concurrent.MoreExecutors.listeningDecorator(java.util.concurrent.Executors.newSingleThreadExecutor()),
            androidx.media3.datasource.okhttp.OkHttpDataSource.Factory(CleartextPolicy.client)
        )
        session = MediaSession.Builder(this, QueuePlayer(player)).setCallback(OwnControllers(packageName)).setBitmapLoader(pictures).build()
    }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo) = session

    override fun onDestroy() {
        session?.run { player.release(); release() }
        session = null
        super.onDestroy()
    }
}

/** The app itself and the system's own controllers get everything; any other installed app can connect but cannot read or control playback. */
private class OwnControllers(private val own: String) : MediaSession.Callback {
    override fun onConnect(session: MediaSession, controller: MediaSession.ControllerInfo): MediaSession.ConnectionResult =
        if (controller.packageName == own || controller.isTrusted) MediaSession.ConnectionResult.AcceptedResultBuilder(session).build()
        else MediaSession.ConnectionResult.AcceptedResultBuilder(session)
            .setAvailablePlayerCommands(Player.Commands.EMPTY)
            .setAvailableSessionCommands(androidx.media3.session.SessionCommands.EMPTY)
            .build()
}

/** The player holds one song at a time; next and previous on the lock screen and headphones move through the app's queue. */
private class QueuePlayer(player: Player) : ForwardingPlayer(player) {
    private val extra = intArrayOf(COMMAND_SEEK_TO_NEXT, COMMAND_SEEK_TO_PREVIOUS)
    override fun getAvailableCommands(): Player.Commands = super.getAvailableCommands().buildUpon().addAll(*extra).build()
    override fun isCommandAvailable(command: Int) = command in extra || super.isCommandAvailable(command)
    override fun seekToNext() = Playback.next()
    override fun seekToPrevious() = Playback.previous()
}
