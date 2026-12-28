package com.laydio.music

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Base64
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.security.KeyStore
import java.security.cert.X509Certificate

/** One thing in a list: a song, album, artist or playlist. [raw] is the engine's own JSON, handed back unchanged. */
data class Entry(val kind: String, val title: String, val subtitle: String, val artwork: String?, val raw: String, val key: String)
data class Section(val title: String, val items: List<Entry>)
class SavedStation(val id: String, val name: String, val mode: String)
/** One featured collection of Explore (a genre, mood, activity, era, language...). */
data class Collection(val id: String, val title: String, val summary: String?, val category: String, val artwork: String?, val source: String)
data class Playlist(val id: String, val name: String, val tracks: List<Entry>)
data class Library(
    val liked: List<Entry> = emptyList(), val playlists: List<Playlist> = emptyList(), val recent: List<Entry> = emptyList(),
    val albums: List<Entry> = emptyList(), val artists: List<Entry> = emptyList(),
)
data class Lyrics(val timed: List<Pair<Long, String>>, val plain: String?)
data class Source(val id: String, val name: String, val enabled: Boolean)
/** The engine's play queue after a move. [moved] is false when there was nothing to move to. */
data class QueueState(val tracks: List<Entry>, val index: Int, val shuffle: Boolean, val repeat: String, val moved: Boolean, val shuffleMode: String, val upNext: Entry?, val suggested: List<Boolean>, val crossfade: Int)
data class Station(val id: String, val name: String, val facts: String, val artwork: String?, val url: String)
data class Show(val id: String, val title: String, val author: String, val artwork: String?)
data class Episode(val title: String, val summary: String, val audio: String, val artwork: String?, val published: Long?, val seconds: Int?, val chapters: String? = null)
data class ShowPage(val title: String, val author: String, val summary: String, val artwork: String?, val episodes: List<Episode>)
data class Stream(val url: String, val headers: Map<String, String>)

/** Main-thread wrapper around [Native]. The engine's main-thread work runs only while pumped, so it is pumped while answers are due. */
object Engine {
    private val main = Handler(Looper.getMainLooper())
    private var waiting = 0
    private var pumping = false
    private var started = false

    private val tick = object : Runnable {
        override fun run() {
            Native.pump()
            if (waiting > 0) main.postDelayed(this, 16) else pumping = false
        }
    }

    @Synchronized fun start(context: Context) {
        if (started) return
        started = true
        // The engine's caches go where the system can trim them and "Clear cache" reaches them: the app's cache folder, not a hidden folder inside its files.
        runCatching { android.system.Os.setenv("XDG_CACHE_HOME", context.cacheDir.absolutePath, true) }
        Native.start(context.filesDir.absolutePath.toByteArray(), certificates(context).toByteArray())
    }

    /** The system's trusted certificates as one PEM file, which the engine's networking needs. */
    private fun certificates(context: Context): String {
        val file = File(context.filesDir, "cacert.pem")
        val store = KeyStore.getInstance("AndroidCAStore").apply { load(null) }
        file.bufferedWriter().use { out ->
            for (alias in store.aliases()) {
                if (!alias.startsWith("system:")) continue
                val cert = store.getCertificate(alias) as? X509Certificate ?: continue
                out.write("-----BEGIN CERTIFICATE-----\n")
                out.write(Base64.encodeToString(cert.encoded, Base64.DEFAULT))
                out.write("-----END CERTIFICATE-----\n")
            }
        }
        return file.absolutePath
    }

    /** A failure arrives as {"error": words, "kind": case}; the words are what the person is shown. */
    private fun failureWords(text: String) = runCatching { JSONObject(text).getString("error") }.getOrDefault(text)

    private fun ask(call: (Reply) -> Unit, done: (Boolean, String) -> Unit) {
        waiting++
        call(Reply { ok, bytes ->
            waiting--
            val text = String(bytes)
            done(ok, if (ok) text else failureWords(text))
        })
        if (!pumping) {
            pumping = true
            main.post(tick)
        }
    }

    fun sources(done: (List<Source>) -> Unit) = ask({ Native.sources(it) }) { ok, json ->
        if (ok) done(JSONArray(json).objects().map { Source(it.getString("id"), it.getString("name"), it.getBoolean("enabled")) })
    }

    fun setSource(id: String, enabled: Boolean, done: (List<Source>) -> Unit) {
        Native.setSource(id.toByteArray(), enabled)
        sources(done)
    }

    fun search(query: String, done: (List<Entry>) -> Unit) = ask({ Native.search(query.toByteArray(), it) }) { ok, json ->
        done(if (ok) JSONObject(json).getJSONArray("tracks").objects().map { entry("track", it) } else emptyList())
    }

    private fun call(method: String, arguments: JSONObject, done: (String?) -> Unit) =
        ask({ Native.call(method.toByteArray(), arguments.toString().toByteArray(), it) }) { ok, json -> done(if (ok) json else null) }

    fun library(method: String = "library", arguments: JSONObject = JSONObject(), done: (Library) -> Unit) = call(method, arguments) { json ->
        if (json == null) return@call
        val o = JSONObject(json)
        fun list(name: String, kind: String) = o.getJSONArray(name).objects().map { entry(kind, it) }
        val playlists = o.getJSONArray("playlists").objects().map { p ->
            Playlist(p.getString("id"), p.getString("name"), p.getJSONArray("tracks").objects().map { entry("track", it) })
        }
        done(Library(list("liked", "track"), playlists, list("recent", "track"), list("albums", "album"), list("artists", "artist")))
    }

    /** Home, search extras and artist pages: lists of titled sections. Null when the request failed. */
    fun sections(method: String, arguments: JSONObject, done: (List<Section>?) -> Unit) = call(method, arguments) { json ->
        done(json?.let { JSONArray(it).objects().map { s ->
            Section(s.getString("title"), s.getJSONArray("items").objects().map { i -> i.getString("kind").let { k -> entry(k, i.getJSONObject(k)) } })
        } })
    }

    /** A mixed list of songs, albums, artists or playlists, as a chart gives it. */
    fun items(method: String, arguments: JSONObject, done: (List<Entry>?) -> Unit) = call(method, arguments) { json ->
        done(json?.let { JSONArray(it).objects().map { i -> i.getString("kind").let { k -> entry(k, i.getJSONObject(k)) } } })
    }

    fun tracks(method: String, arguments: JSONObject, done: (List<Entry>?) -> Unit) = call(method, arguments) { json ->
        done(json?.let { JSONArray(it).objects().map { t -> entry("track", t) } })
    }

    /** Every queue rule (order, shuffle, repeat, endless playback) is the shared engine's; this only asks and reads the answer. */
    fun queue(method: String, arguments: JSONObject = JSONObject(), done: (QueueState?) -> Unit) = call("queue.$method", arguments) { json ->
        done(json?.let {
            val o = JSONObject(it)
            QueueState(o.getJSONArray("tracks").objects().map { t -> entry("track", t) }, o.optInt("index", 0), o.getBoolean("shuffle"), o.getString("repeatMode"), o.getBoolean("moved"), o.optString("shuffleMode", "smart"), o.optJSONObject("upNext")?.let { t -> entry("track", t) },
                o.optJSONArray("suggested").let { list -> (0 until (list?.length() ?: 0)).map { n -> list!!.getBoolean(n) } }, o.optInt("crossfade", 0))
        })
    }

    /** A seeded station: its name and the next songs, picked by the shared radio rules. */
    fun station(arguments: JSONObject, done: (String?, String?, List<Entry>) -> Unit) = call("radio.station", arguments) { json ->
        val o = json?.let { JSONObject(it) }
        done(o?.getString("id"), o?.getString("name"), o?.getJSONArray("tracks")?.objects()?.map { entry("track", it) } ?: emptyList())
    }

    /** The listener's stations; `radio.remove` takes one out and answers with the rest. */
    fun savedStations(remove: String? = null, done: (List<SavedStation>) -> Unit) =
        call(if (remove == null) "radio.saved" else "radio.remove", JSONObject().put("id", remove)) { json ->
            done(json?.let { JSONArray(it).objects().map { s -> SavedStation(s.getString("id"), s.getString("name"), s.getString("mode")) } }.orEmpty())
        }

    /** Thumbs up, down or "not for a while" on a station's song; answers with the thumb it now has ("" when taken back). */
    fun thumb(station: String, track: Entry, kind: String, done: (String) -> Unit) =
        call("radio.thumb", JSONObject().put("id", station).put("track", JSONObject(track.raw)).put("mode", kind)) { json ->
            if (json != null) done(JSONObject(json).getString("kind"))
        }

    fun importEqualizer(text: String, done: (JSONObject?) -> Unit) = call("equalizer.import", JSONObject().put("query", text)) { json ->
        done(json?.let { JSONObject(it) })
    }

    fun equalizer(on: Boolean, bands: List<Double>, pad: List<Double>, done: (JSONObject?) -> Unit) = call("equalizer", JSONObject().put("flag", on).put("bands", JSONArray(bands)).put("pad", JSONArray(pad))) { json ->
        done(json?.let { JSONObject(it) })
    }

    fun settings(method: String, arguments: JSONObject = JSONObject(), done: (JSONObject?, String?) -> Unit) = ask({ Native.call("settings.$method".toByteArray(), arguments.toString().toByteArray(), it) }) { ok, json ->
        if (ok) done(JSONObject(json), null) else done(null, json)
    }

    fun credits(track: Entry, askSources: Boolean, done: (SongCredits?) -> Unit) = call("song.credits", JSONObject().put("track", JSONObject(track.raw)).put("flag", askSources)) { json ->
        done(json?.let {
            val o = JSONObject(it)
            val lists = o.getJSONArray("lists").objects().map { l -> CreditList(l.getString("title"), l.getJSONArray("people").objects().map { p -> p.getString("name") to p.getString("role") }) }
            val sources = o.getJSONArray("sources").let { s -> (0 until s.length()).map { i -> s.getString(i) } }
            SongCredits(lists, o.optString("film").ifEmpty { null }, o.optString("album").ifEmpty { null }, sources)
        })
    }

    fun listenBrainz(method: String, arguments: JSONObject, done: (JSONObject?, String?) -> Unit) = ask({ Native.call("listenbrainz.$method".toByteArray(), arguments.toString().toByteArray(), it) }) { ok, json ->
        if (ok) done(JSONObject(json), null) else done(null, json)
    }

    fun taste(method: String, arguments: JSONObject, done: (JSONObject?) -> Unit) = call("taste.$method", arguments) { done(it?.let(::JSONObject)) }

    /** Suggested or searched artists, as the engine's own artist objects. */
    fun tasteArtists(arguments: JSONObject, done: (List<JSONObject>) -> Unit) = call("taste.artists", arguments) { json ->
        val list = json?.let { org.json.JSONArray(it) }
        done((0 until (list?.length() ?: 0)).mapNotNull { list!!.getJSONObject(it).optJSONObject("artist") })
    }

    /** A picture for a card that came without one, found by the iPhone's rules; null when nothing could be verified. */
    fun picture(id: String, name: String, done: (String?) -> Unit) = call("picture", JSONObject().put("id", id).put("name", name)) { json ->
        done(json?.let { JSONObject(it).optString("url").ifEmpty { null } })
    }

    fun podcast(method: String, arguments: JSONObject, done: (String?) -> Unit = {}) = call("podcast.$method", arguments, done)

    fun lastFm(method: String, arguments: JSONObject, done: (JSONObject?, String?) -> Unit) = ask({ Native.call("lastfm.$method".toByteArray(), arguments.toString().toByteArray(), it) }) { ok, json ->
        if (ok) done(JSONObject(json), null) else done(null, json)
    }

    /** A person's page, or a film's: both come back as a header and shelves. */
    fun page(film: Boolean, name: String, id: String?, role: String?, askSources: Boolean, done: (Person?) -> Unit) =
        call(if (film) "film" else "person", JSONObject().put("name", name).put("id", id).put("mode", role).put("flag", askSources)) { json ->
            done(json?.let {
                val o = JSONObject(it)
                fun text(from: JSONObject, key: String) = from.optString(key).ifEmpty { null }
                val roles = o.getJSONArray("roles").objects().map { r -> r.getString("id") to r.getString("title") }
                val shelves = o.getJSONArray("shelves").objects().map { s ->
                    PersonShelf(s.getString("title"), s.getInt("total"), s.getJSONArray("entries").objects().map { e ->
                        PersonEntry(e.getString("id"), e.getString("name"), e.getString("kind"), e.getString("detail"), text(e, "image"))
                    })
                }
                Person(o.getString("id"), o.getString("name"), text(o, "otherName"), text(o, "about"), text(o, "image"), roles, o.getString("role"), shelves,
                    o.optJSONObject("artist")?.let { a -> entry("artist", a) })
            })
        }

    fun server(method: String, arguments: JSONObject, done: (JSONObject?) -> Unit) = call("server.$method", arguments) { json -> done(json?.let { JSONObject(it) }) }

    fun stats(range: String, done: (ListeningStats?) -> Unit) = call("stats", JSONObject().put("mode", range)) { json ->
        done(json?.let {
            val o = JSONObject(it)
            ListeningStats(o.getLong("seconds"), o.getInt("plays"), o.getInt("songs"), o.getInt("artists"), o.getInt("streak"), o.getInt("bestStreak"),
                o.getJSONArray("topSongs").objects().map { s -> entry("track", s.getJSONObject("track")) to s.getInt("plays") },
                o.getJSONArray("topArtists").objects().map { a -> a.getString("name") to a.getInt("plays") })
        })
    }

    fun stations(mode: String, name: String = "", done: (List<Station>?) -> Unit) = call("radio.list", JSONObject().put("mode", mode).put("name", name)) { json ->
        done(json?.let { JSONArray(it).objects().map { o ->
            val facts = listOfNotNull(o.optString("country").ifEmpty { null }, o.optJSONArray("tags")?.let { t -> (0 until minOf(2, t.length())).joinToString(", ") { t.getString(it) } }?.ifEmpty { null }).joinToString(" · ")
            Station(o.getString("id"), o.getString("name"), facts, o.optString("favicon").ifEmpty { null }, o.getString("stream"))
        } })
    }

    private fun shows(json: String?) = json?.let { JSONArray(it).objects().map { o -> Show(o.getString("id"), o.getString("title"), o.optString("author"), o.optString("artwork").ifEmpty { null }) } }
    fun topShows(genre: Int?, done: (List<Show>?) -> Unit) = call("podcast.top", JSONObject().apply { genre?.let { put("to", it) } }) { done(shows(it)) }
    fun searchShows(query: String, done: (List<Show>?) -> Unit) = call("podcast.search", JSONObject().put("query", query)) { done(shows(it)) }
    fun show(id: String, done: (ShowPage?) -> Unit) = call("podcast.show", JSONObject().put("id", id)) { json ->
        done(json?.let {
            val o = JSONObject(it)
            ShowPage(o.getString("title"), o.optString("author"), o.optString("summary"), o.optString("artwork").ifEmpty { null },
                o.getJSONArray("episodes").objects().map { e ->
                    Episode(e.getString("title"), e.optString("summary"), e.getString("audio"), e.optString("artwork").ifEmpty { null },
                        if (e.has("published")) e.getLong("published") else null, if (e.has("seconds")) e.getInt("seconds") else null, e.optString("chapters").ifEmpty { null })
                })
        })
    }

    fun raw(tracks: List<Entry>) = JSONArray(tracks.map { JSONObject(it.raw) })

    fun lyrics(track: Entry, done: (Lyrics?) -> Unit) = call("lyrics", JSONObject().put("track", JSONObject(track.raw))) { json ->
        if (json == null || !json.startsWith("{")) return@call done(null)
        val o = JSONObject(json)
        val timed = o.optJSONArray("synced")?.objects()?.map { it.getLong("timeMs") to it.getString("text") } ?: emptyList()
        done(Lyrics(timed, o.optString("plain").ifEmpty { null }))
    }

    fun collections(done: (List<Collection>?) -> Unit) = call("explore.collections", JSONObject()) { json ->
        done(json?.let { JSONArray(it).objects().map { c -> Collection(c.getString("id"), c.getString("title"), c.optString("summary").ifEmpty { null }, c.getString("category"), c.optString("artwork").ifEmpty { null }, c.optString("source")) } })
    }

    /** The songs inside a mix card, as the engine packed them. */
    fun mixTracks(raw: String): List<Entry> = JSONObject(raw).getJSONArray("tracks").objects().map { entry("track", it) }

    private fun entry(kind: String, o: JSONObject): Entry {
        val artists = o.optJSONArray("artists")?.objects()?.joinToString(", ") { it.optString("name") } ?: ""
        val subtitle = when (kind) {
            "track" -> artists
            "album" -> artists.ifEmpty { "Album" }
            "playlist" -> o.optString("owner").ifEmpty { "Playlist" }
            "mix" -> o.optString("subtitle").ifEmpty { "Mix" }
            else -> "Artist"
        }
        return Entry(
            kind = kind,
            title = o.optString("title").ifEmpty { o.optString("name") },
            subtitle = subtitle,
            artwork = o.optJSONArray("thumbnails")?.objects()?.lastOrNull()?.optString("url"),
            raw = o.toString(),
            key = o.getString("providerID") + ":" + o.getString("id"),
        )
    }

    fun stream(track: Entry, done: (Stream?, String?) -> Unit) = ask({ Native.stream(track.raw.toByteArray(), it) }) { ok, json ->
        if (!ok) return@ask done(null, json)
        val o = JSONObject(json)
        val headers = o.optJSONObject("headers")
        done(Stream(o.getString("url"), headers?.keys()?.asSequence()?.associateWith { headers.getString(it) } ?: emptyMap()), null)
    }

    private fun JSONArray.objects(): List<JSONObject> = (0 until length()).map { getJSONObject(it) }
}
