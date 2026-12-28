package com.laydio.music

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.*
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import org.json.JSONObject

class MainActivity : ComponentActivity() {
    private var askedForNotifications = false
    private val notificationPermission = registerForActivityResult(androidx.activity.result.contract.ActivityResultContracts.RequestPermission()) { }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Asked once, the first time a download starts; the system stops showing the prompt after repeated refusals.
        Downloads.askNotifications = {
            val needed = android.os.Build.VERSION.SDK_INT >= 33 &&
                checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) != android.content.pm.PackageManager.PERMISSION_GRANTED
            if (needed && !askedForNotifications) {
                askedForNotifications = true
                notificationPermission.launch(android.Manifest.permission.POST_NOTIFICATIONS)
            }
        }
        enableEdgeToEdge(statusBarStyle = androidx.activity.SystemBarStyle.dark(android.graphics.Color.TRANSPARENT), navigationBarStyle = androidx.activity.SystemBarStyle.dark(android.graphics.Color.TRANSPARENT))
        Engine.start(applicationContext)
        Playback.connect(applicationContext)
        Model.init(applicationContext)
        Model.refresh()
        setContent {
            LaydioTheme { App() }
        }
    }
}

/** An opened album, artist or playlist. [sections] is null while it loads. */
class Page(val entry: Entry) {
    /** Set when the page is an Explore collection: the collection, and the others to suggest beside it. */
    var collection: Collection? = null
    var related: List<Collection> = emptyList()
    var sections by mutableStateOf<List<Section>?>(null)
    var failed by mutableStateOf(false)
}

/** Screen state. */
object Model {
    var recentSearches by mutableStateOf<List<String>>(emptyList())
    private var prefs: android.content.SharedPreferences? = null

    fun init(context: android.content.Context) {
        Downloads.init(context.applicationContext)
        ToneControl.init(context.applicationContext)
        ListenBrainz.init(context.applicationContext)
        LastFm.init(context.applicationContext)
        Setup.init(context.applicationContext)
        Pictures.init(context.applicationContext)
        Servers.init(context.applicationContext)
        prefs = context.getSharedPreferences("laydio", android.content.Context.MODE_PRIVATE)
        recentSearches = prefs?.getString("recent", "")?.split("\n")?.filter { it.isNotBlank() } ?: emptyList()
    }

    fun remember(text: String) {
        val t = text.trim()
        if (t.isEmpty()) return
        recentSearches = (listOf(t) + recentSearches.filter { !it.equals(t, true) }).take(10)
        prefs?.edit()?.putString("recent", recentSearches.joinToString("\n"))?.apply()
    }

    var query by mutableStateOf("")
    var results by mutableStateOf<List<Entry>>(emptyList())
    var extras by mutableStateOf<List<Section>>(emptyList())
    var searching by mutableStateOf(false)
    var searched by mutableStateOf(false)
    var home by mutableStateOf<List<Section>?>(null)
    var library by mutableStateOf(Library())
    var sources by mutableStateOf<List<Source>>(emptyList())
    val pages = mutableStateListOf<Page>()
    /** The song whose info page is open. */
    var info by mutableStateOf<Entry?>(null)
    var person by mutableStateOf<Visit?>(null)
    val shows = mutableStateListOf<ShowState>()

    fun openShow(show: Show) {
        val state = ShowState(show)
        shows.add(state)
        Engine.show(show.id) { state.page = it; state.failed = it == null }
    }

    fun refresh() {
        Engine.library { library = it }
        if (home == null) loadHome()
    }

    fun loadHome() = Engine.sections("home", JSONObject()) { home = it.orEmpty() }

    fun search() {
        val text = query.trim()
        if (text.isEmpty()) return
        searching = true
        extras = emptyList()
        Engine.search(text) { if (text == query.trim()) { results = it; searching = false; searched = true } }
        Engine.sections("find", JSONObject().put("query", text)) { if (text == query.trim()) extras = it.orEmpty() }
    }

    fun openCollection(c: Collection, siblings: List<Collection> = emptyList()) {
        val page = Page(Entry("collection", c.title, c.source, c.artwork, c.id, c.id))
        page.collection = c
        page.related = siblings.filter { it.category == c.category && it.id != c.id }.take(12)
        pages.add(page)
        Engine.items("explore.collection", JSONObject().put("id", c.id)) { page.sections = listOf(Section("", it.orEmpty())); page.failed = it == null }
    }

    fun open(entry: Entry) {
        val page = Page(entry)
        pages.add(page)
        if (entry.kind == "mix") { page.sections = listOf(Section("", Engine.mixTracks(entry.raw))); return }
        val arguments = JSONObject().put(entry.kind, JSONObject(entry.raw))
        if (entry.kind == "artist") {
            Engine.sections("artist", arguments) { page.sections = it.orEmpty(); page.failed = it == null }
        } else {
            Engine.tracks(entry.kind, arguments) { page.sections = listOf(Section("", it.orEmpty())); page.failed = it == null }
        }
    }

    private fun change(method: String, arguments: JSONObject) = Engine.library(method, arguments) { library = it }

    fun isLiked(track: Entry) = library.liked.any { it.key == track.key }
    fun like(track: Entry) = change("like", JSONObject().put("track", JSONObject(track.raw)))
    fun keep(entry: Entry) = change(if (entry.kind == "artist") "follow" else "saveAlbum", JSONObject().put(entry.kind, JSONObject(entry.raw)))
    fun newPlaylist(name: String, track: Entry?) = change("newPlaylist", JSONObject().put("name", name).apply { track?.let { put("track", JSONObject(it.raw)) } })
    fun add(track: Entry, to: Playlist) = change("addToPlaylist", JSONObject().put("id", to.id).put("track", JSONObject(track.raw)))
    fun newPlaylist(name: String, tracks: List<Entry>) = change("newPlaylist", JSONObject().put("name", name).put("tracks", org.json.JSONArray(tracks.map { JSONObject(it.raw) })))
    fun delete(playlist: Playlist) = change("deletePlaylist", JSONObject().put("id", playlist.id))

    fun loadSources() = Engine.sources { sources = it }
    fun setSource(id: String, on: Boolean) = Engine.setSource(id, on) { sources = it; loadHome() }
}
