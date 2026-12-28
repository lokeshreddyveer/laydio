package com.laydio.music

import android.content.ComponentName
import android.content.Context
import android.net.Uri
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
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
    /** How shuffle orders the queue: "smart" or "random". */
    var shuffleMode by mutableStateOf("smart")
        private set
    /** Which queued songs Smart Shuffle mixed in. */
    var suggested by mutableStateOf<List<Boolean>>(emptyList())
        private set
    private var suggesting = false
    /** "off", "all" or "one", as the engine's queue keeps it. */
    var repeat by mutableStateOf("off")
        private set
    /** Where the queue came from (an album, a playlist), shown as "Playing from". */
    var sourceName by mutableStateOf<String?>(null)
        private set
    val current: Entry? get() = queue.getOrNull(index)

    /** The playing position, ticked while the app is open so the progress lines redraw. */
    var clock by mutableLongStateOf(0)
        private set
    val position: Long get() = player?.currentPosition ?: 0
    val duration: Long get() = player?.duration?.coerceAtLeast(0) ?: 0
    private val tickHandler = android.os.Handler(android.os.Looper.getMainLooper())
    private var ticking = false
    /** Ticks while a song plays; a pause, a seek or a new song wakes it once more so the progress lines show where it stands, and it then rests (no wake-ups while paused or closed). */
    private val ticker = object : Runnable {
        override fun run() {
            clock = position
            if (playing && kotlin.math.abs(clock - savedAt) > 5_000) keepPlace()
            if (playing) { loadAhead(); fadeIntoNext() }
            if (playing) tickHandler.postDelayed(this, 400) else ticking = false
        }
    }
    private fun wakeTicker() { if (!ticking) { ticking = true; tickHandler.removeCallbacks(ticker); ticker.run() } }

    private var player: Player? = null
    private var connecting = false
    private var request = 0
    private var loaded: Entry? = null
    /** A radio station or podcast episode: played straight from its address, outside the music queue (as on iPhone, which keeps them apart). */
    private var direct = false

    /** The song that follows by itself, as the engine's queue says. */
    private var upNext: Entry? = null
    /** The key of the song loaded behind the playing one, so the change between them has no gap (as on iPhone). */
    private var ahead: String? = null
    private var loadingAhead: String? = null
    private var fadeSeconds = 0
    private var crossfade: Crossfade? = null

    private fun fadeIntoNext() {
        if (direct || ahead == null) return
        crossfade?.tick(fadeSeconds, position, duration) {
            player?.seekToNextMediaItem()
            movedAhead()
        }
    }

    /** After a setting that changes how the queue plays. */
    fun refresh() = edit("get")

    private fun loadAhead() {
        val next = upNext ?: return
        if (direct || ahead != null || loadingAhead == next.key || loaded == null) return
        if (duration <= 0 || duration - position > 30_000) return
        loadingAhead = next.key
        val mine = request
        val saved = Downloads.address(next) ?: DeviceMusic.address(next)
        val ready: (Stream?, String?) -> Unit = ready@{ stream, _ ->
            // Something else was started, or the queue changed, while the address was being found. A failure is left to the normal start.
            if (mine != request || upNext?.key != next.key || stream == null) return@ready
            val p = player ?: return@ready
            StreamHeaders.byAddress[stream.url] = stream.headers
            p.addMediaItem(item(next, stream))
            ahead = next.key
        }
        if (saved != null) ready(Stream(saved, emptyMap()), null) else Engine.stream(next, ready)
    }

    /** Takes the loaded-ahead song out again, after the queue changed. */
    private fun dropAhead() {
        loadingAhead = null
        if (ahead == null) return
        ahead = null
        player?.let { if (it.mediaItemCount > it.currentMediaItemIndex + 1) it.removeMediaItems(it.currentMediaItemIndex + 1, it.mediaItemCount) }
    }

    private fun item(track: Entry, stream: Stream): MediaItem {
        val metadata = MediaMetadata.Builder().setTitle(track.title).setArtist(track.subtitle).setArtworkUri(track.artwork?.let(Uri::parse)).build()
        return MediaItem.Builder().setMediaId(stream.url).setUri(stream.url).setMediaMetadata(metadata).build()
    }

    /** The player moved into the loaded-ahead song by itself: only the queue and the history have to follow. */
    private fun movedAhead() {
        val key = ahead ?: return
        ahead = null
        loadingAhead = null
        // The finished song was heard to its end; the clock still holds where it was.
        remember(clock)
        player?.removeMediaItems(0, player?.currentMediaItemIndex ?: 0)
        val mine = ++request
        Engine.queue("next", JSONObject().put("flag", true)) { state ->
            if (state == null || mine != request) return@queue
            apply(state)
            if (current?.key == key) loaded = current else start()
        }
    }

    private val listener = object : Player.Listener {
        override fun onMediaItemTransition(mediaItem: MediaItem?, reason: Int) { if (reason == Player.MEDIA_ITEM_TRANSITION_REASON_AUTO) movedAhead() }
        override fun onPlayWhenReadyChanged(playWhenReady: Boolean, reason: Int) { if (!playWhenReady) crossfade?.end() }
        override fun onIsPlayingChanged(isPlaying: Boolean) { playing = isPlaying; if (!isPlaying) keepPlace() }
        override fun onPlaybackStateChanged(state: Int) {
            if (state != Player.STATE_ENDED) return
            if (direct) { keepPlace(ended = true); nextEpisode() } else move("next", JSONObject().put("flag", true))
        }
        override fun onPlayerError(error: PlaybackException) { playing = false; message = "This song would not play." }
        override fun onEvents(player: Player, events: Player.Events) {
            if (events.containsAny(Player.EVENT_IS_PLAYING_CHANGED, Player.EVENT_POSITION_DISCONTINUITY, Player.EVENT_MEDIA_ITEM_TRANSITION, Player.EVENT_PLAYBACK_STATE_CHANGED, Player.EVENT_TIMELINE_CHANGED)) wakeTicker()
        }
    }

    fun connect(context: Context) {
        if (player != null || connecting) return
        connecting = true
        val app = context.applicationContext
        crossfade = Crossfade(app) { player }
        val future = MediaController.Builder(app, SessionToken(app, ComponentName(app, PlaybackService::class.java))).buildAsync()
        future.addListener({
            connecting = false
            if (!future.isCancelled) { player = future.get().also { it.addListener(listener); playing = it.isPlaying }; wakeTicker() }
        }, ContextCompat.getMainExecutor(app))
    }

    private fun apply(state: QueueState) {
        queue = state.tracks
        if (state.upNext?.key != upNext?.key) dropAhead()
        upNext = state.upNext
        fadeSeconds = state.crossfade
        index = state.index
        shuffle = state.shuffle
        shuffleMode = state.shuffleMode
        suggested = state.suggested
        if (shuffle && shuffleMode == "smartSuggest" && !suggesting && !direct) {
            suggesting = true
            // The engine decides whether there is room for more; the answer is applied like any queue change.
            Engine.queue("suggest", JSONObject()) { next -> if (next != null) apply(next); suggesting = false }
        }
        repeat = state.repeat
        refill()
    }

    /** The id of the playing station; null when the queue is not a station. */
    var station by mutableStateOf<String?>(null)
        private set
    /** The thumb given to the playing song, if any: "up", "down" or "tired". */
    var thumb by mutableStateOf("" to "")
        private set
    private var refilling = false

    /** Starts a station from a seed: `{"query": words}` or `{"track": song}`. [done] says whether anything was found. */
    fun startStation(seed: JSONObject, mode: String, done: (Boolean) -> Unit = {}) {
        val asked = JSONObject(seed.toString()).put("mode", mode)
        val mine = ++request
        Engine.station(asked) { id, name, tracks ->
            // Something else was started while the songs were being found: that wins.
            if (mine != request) return@station done(true)
            if (name == null || tracks.isEmpty()) return@station done(false)
            play(tracks, 0, name)
            station = id
            done(true)
        }
    }

    /** Down and "not for a while" also move on to the next song, as on iPhone. */
    fun rate(kind: String) {
        val id = station ?: return
        val track = current ?: return
        Engine.thumb(id, track, kind) { now ->
            thumb = track.key to now
            if ((now == "down" || now == "tired") && current?.key == track.key) next()
            if (now == "up") Engine.library { Model.library = it }
        }
    }

    /** Fetches the next songs when fewer than five are left after the playing one. */
    private fun refill() {
        val playing = station ?: return
        if (refilling || direct || queue.size - index - 1 >= 5) return
        refilling = true
        Engine.station(JSONObject().put("id", playing).put("tracks", Engine.raw(queue)).put("to", 10)) { _, _, more ->
            refilling = false
            if (station == playing && more.isNotEmpty()) edit("add", JSONObject().put("tracks", Engine.raw(more)))
        }
    }

    /** Asks the engine's queue to move, then plays whatever it now points at. */
    private fun move(method: String, arguments: JSONObject = JSONObject(), replays: Boolean = true) {
        val mine = ++request
        Engine.queue(method, arguments) { state ->
            if (state == null || mine != request) return@queue
            apply(state)
            if (state.moved && replays) start()
        }
    }

    /** A change to the queue that leaves the current song playing. */
    private fun edit(method: String, arguments: JSONObject = JSONObject()) = Engine.queue(method, arguments) { it?.let(::apply) }

    /** Speed for podcast episodes; songs and live radio always play at normal speed. */
    var speed by mutableStateOf(1f)
        private set
    /** The episode's notes, when its feed gives any. */
    var notes by mutableStateOf("")
        private set
    /** The playing episode's chapters as (start in ms, title); empty when the feed names none. */
    var chapters by mutableStateOf<List<Pair<Long, String>>>(emptyList())
        private set

    /** An episode ended: Up Next, else the show's next one. */
    private fun nextEpisode() {
        val e = episode ?: return
        episode = null
        val mine = request
        Engine.podcast("next", e) { json ->
            if (mine != request) return@podcast
            val n = json?.let { JSONObject(it).optJSONObject("next") } ?: return@podcast
            playEpisode(n)
        }
    }

    /** Plays an episode as the engine describes it (Up Next, follow-on). */
    fun playEpisode(n: JSONObject) = playAddress(n.getString("title"), n.getString("show"), n.optString("artwork").ifEmpty { null }, n.getString("url"), n.getString("show"), "episode",
        n.optString("summary"), n.optString("feed"), n.optString("chapters").ifEmpty { null })

    /** What the engine needs to know about the playing episode, for marking it or queueing it. */
    val episodeInfo: JSONObject? get() = episode?.let { JSONObject(it.toString()) }

    /** When the sleep timer will pause playback; null when it is off. */
    var sleepAt by mutableStateOf<Long?>(null)
        private set
    private val handler = android.os.Handler(android.os.Looper.getMainLooper())
    private val sleep = Runnable { player?.pause(); sleepAt = null }

    fun setSleep(minutes: Int) {
        handler.removeCallbacks(sleep)
        sleepAt = if (minutes > 0) System.currentTimeMillis() + minutes * 60_000L else null
        if (minutes > 0) handler.postDelayed(sleep, minutes * 60_000L)
    }

    fun changeSpeed(to: Float) { speed = to; player?.setPlaybackSpeed(to) }

    fun skip(seconds: Int) { player?.let { seek((it.currentPosition + seconds * 1000L).coerceAtLeast(0)) } }

    /** Ends a station or episode and takes the player away. */
    fun close() {
        crossfade?.end()
        keepPlace()
        episode = null
        remember()
        request++
        player?.stop()
        player?.clearMediaItems()
        queue = emptyList(); index = 0; direct = false; setSleep(0)
    }

    /** The episode now in the player: its address, title, show and the show's feed, so its place can be kept. */
    private var episode: JSONObject? = null
    private var savedAt = 0L

    /** Keeps the playing episode's place, as the iPhone does while it plays, on pause and when something else starts. */
    private fun keepPlace(ended: Boolean = false) {
        val e = episode ?: return
        val length = duration
        val at = if (ended) length else position
        if (at <= 0) return
        savedAt = at
        Engine.podcast("progress", JSONObject(e.toString()).put("ms", at).put("to", length / 1000))
    }

    /** [kind] is "episode" for a podcast and "live" for a radio station. [feed] is the show's feed address. */
    fun playAddress(title: String, subtitle: String, artwork: String?, url: String, from: String, kind: String, about: String = "", feed: String = "", chaptersAt: String? = null) {
        keepPlace()
        episode = null
        remember()
        direct = true
        station = null
        ahead = null; loadingAhead = null; upNext = null
        sourceName = from
        val entry = Entry(kind, title, subtitle, artwork, url, url)
        notes = about
        chapters = emptyList()
        chaptersAt?.let { address ->
            Engine.podcast("chapters", JSONObject().put("id", address)) { json ->
                val list = json?.let { org.json.JSONArray(it) } ?: return@podcast
                if (current?.key == url) chapters = (0 until list.length()).map { list.getJSONObject(it).let { c -> c.getLong("ms") to c.getString("title") } }
            }
        }
        queue = listOf(entry); index = 0; shuffle = false; repeat = "off"; message = null
        request++
        val p = player ?: return
        crossfade?.end()
        p.stop()
        val metadata = MediaMetadata.Builder().setTitle(title).setArtist(subtitle).setArtworkUri(artwork?.let(Uri::parse)).build()
        // A station the person chose to play is streamed at the address it lists, even when that is plain http (many Icecast streams are); the address is
        // approved for that one origin. Feeds and episodes are asked for over https.
        val secure = if (kind == "live") { CleartextPolicy.approveStation(url); url } else if (url.startsWith("http://", true)) "https://" + url.substring(7) else url
        val item = MediaItem.Builder().setMediaId(url).setUri(secure).setMediaMetadata(metadata).build()
        p.setPlaybackSpeed(if (kind == "episode") speed else 1f)
        if (kind != "episode") { p.setMediaItem(item); p.prepare(); p.play(); return }
        val info = JSONObject().put("id", url).put("name", title).put("query", subtitle).put("mode", feed).put("image", artwork).put("chapters", chaptersAt)
        val mine = request
        Engine.podcast("place", info) { json ->
            if (mine != request) return@podcast
            val start = json?.let { JSONObject(it).optLong("ms") } ?: 0
            // The start position goes in with the item: a seek sent separately is lost while the service is still taking the item.
            p.setMediaItem(item, start)
            episode = info; savedAt = start
            p.prepare(); p.play()
        }
    }

    fun play(list: List<Entry>, at: Int, from: String? = null) {
        keepPlace()
        episode = null
        direct = false
        station = null
        sourceName = from
        move("play", JSONObject().put("tracks", Engine.raw(list)).put("index", at).apply { from?.let { put("name", it) } })
    }

    /** "Shuffle Play": the shared shuffle engine picks the opener and the order. */
    fun playShuffled(list: List<Entry>, from: String? = null) {
        keepPlace()
        episode = null
        direct = false
        station = null
        sourceName = from
        move("play", JSONObject().put("tracks", Engine.raw(list)).put("flag", true).apply { from?.let { put("name", it) } })
    }

    fun chooseShuffle(mode: String) = edit("shuffleMode", JSONObject().put("mode", mode))
    fun reshuffle() = edit("reshuffle")

    fun jump(at: Int) = move("jump", JSONObject().put("to", at))

    private fun start() {
        crossfade?.end()
        remember()
        val track = current ?: return
        message = null
        val mine = ++request
        ahead = null; loadingAhead = null
        player?.stop()
        // A saved song plays from its file, with no source asked.
        val saved = Downloads.address(track) ?: DeviceMusic.address(track)
        val ask: ((Stream?, String?) -> Unit) -> Unit = { done -> if (saved != null) done(Stream(saved, emptyMap()), null) else Engine.stream(track, done) }
        ask { stream, error ->
            if (mine != request) return@ask
            val p = player
            if (stream == null || p == null) { message = error ?: "The player is not ready."; return@ask }
            StreamHeaders.byAddress[stream.url] = stream.headers
            p.setMediaItem(item(track, stream))
            p.setPlaybackSpeed(1f)
            p.prepare()
            p.play()
            loaded = track
        }
    }

    /** Adds the song that is leaving to the listening history, if it was really listened to. */
    private fun remember(ms: Long = position) {
        val track = loaded ?: return
        loaded = null
        if (track.kind == "track" && ms > 5_000) { ListenBrainz.listened(track, ms); LastFm.listened(track, ms) }
        if (track.kind == "track" && ms > 5_000) Engine.library("played", JSONObject().put("track", JSONObject(track.raw)).put("ms", ms)) { Model.library = it }
    }

    /** After a failure the player is idle, so Play prepares it again before playing. */
    fun toggle() { player?.let { if (it.isPlaying) it.pause() else { if (it.playbackState == Player.STATE_IDLE) { message = null; it.prepare() }; it.play() } } }
    fun seek(ms: Long) { crossfade?.end(); player?.seekTo(ms); if (episode != null) handler.post { keepPlace() } }

    fun next() { if (!direct) move("next") }

    fun previous() { if (direct || position > 3_000 || index == 0) seek(0) else move("previous") }

    fun toggleShuffle() = edit("shuffle", JSONObject().put("flag", !shuffle))

    fun cycleRepeat() = edit("repeat", JSONObject().put("mode", when (repeat) { "off" -> "all"; "all" -> "one"; else -> "off" }))

    fun playNext(track: Entry) = playNext(listOf(track))

    fun addToQueue(track: Entry) = addToQueue(listOf(track))

    /** One engine call for the whole list; the engine takes arrays, and the local queue only updates when the answer arrives. */
    fun playNext(tracks: List<Entry>) {
        if (tracks.isEmpty()) return
        if (queue.isEmpty()) play(tracks, 0) else edit("playNext", JSONObject().put("tracks", Engine.raw(tracks)))
    }

    fun addToQueue(tracks: List<Entry>) {
        if (tracks.isEmpty()) return
        if (queue.isEmpty()) play(tracks, 0) else edit("add", JSONObject().put("tracks", Engine.raw(tracks)))
    }
}
