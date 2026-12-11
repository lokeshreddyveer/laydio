package com.laydio.music

import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.MoreHoriz
import androidx.compose.material.icons.Icons
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp

/** An opened podcast show; [page] is null while it loads. */
class ShowState(val show: Show) {
    var page by mutableStateOf<ShowPage?>(null)
    var failed by mutableStateOf(false)
}

private val genres = listOf(null to "All shows", 1489 to "News", 1318 to "Technology", 1303 to "Comedy", 1321 to "Business", 1545 to "Sports", 1324 to "Society & Culture",
    1488 to "True Crime", 1304 to "Education", 1307 to "Health & Fitness", 1301 to "Arts", 1309 to "TV & Film", 1487 to "History", 1533 to "Science", 1310 to "Music")

private val radioKinds = listOf("popular" to "Popular", "tag:news" to "News", "tag:pop" to "Pop", "tag:rock" to "Rock", "tag:jazz" to "Jazz", "tag:classical" to "Classical",
    "language:hindi" to "Hindi", "language:telugu" to "Telugu", "language:tamil" to "Tamil", "language:english" to "English", "language:spanish" to "Spanish")

@Composable
private fun Chips(items: List<String>, selected: Int, pick: (Int) -> Unit) {
    LazyRow(contentPadding = PaddingValues(horizontal = 20.dp, vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        items(items.size) { i ->
            val on = i == selected
            Text(items[i], Modifier.clip(RoundedCornerShape(20.dp)).background(if (on) Forge.accent else Forge.elevated).clickable { pick(i) }.padding(horizontal = 14.dp, vertical = 8.dp),
                color = if (on) Color.Black else Forge.text, fontWeight = FontWeight.SemiBold)
        }
    }
}

private val stationModes = listOf("familiar" to "Familiar", "mixed" to "Mixed", "discover" to "Discover", "newlyReleased" to "Newly released",
    "deepCuts" to "Deep cuts", "crowdFaves" to "Crowd favourites", "artistOnly" to "Artist only")
private val stationBlurbs = listOf("Mostly songs you know", "Songs you know and new ones", "Mostly new songs", "The latest songs from the artists on this station",
    "Lesser-known songs from the artists on this station", "The songs most people play on this station", "Only the artists you started this station from")

/** A station from an artist, song, genre or mood, in one of the iPhone's seven modes. */
@Composable
private fun StationStarter() {
    var words by remember { mutableStateOf("") }
    var mode by remember { mutableIntStateOf(1) }
    var busy by remember { mutableStateOf(false) }
    var nothing by remember { mutableStateOf(false) }
    val start = {
        if (words.isNotBlank() && !busy) {
            busy = true; nothing = false
            Playback.startStation(org.json.JSONObject().put("query", words.trim()), stationModes[mode].first) { busy = false; nothing = !it }
        }
    }
    Column {
        Text("Start a station", Modifier.padding(start = 20.dp, top = 8.dp), style = Forge.sectionTitle, color = Forge.text)
        OutlinedTextField(words, { words = it; nothing = false }, Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 8.dp), singleLine = true,
            placeholder = { Text("Artist, song, genre or mood") },
            keyboardOptions = androidx.compose.foundation.text.KeyboardOptions(imeAction = androidx.compose.ui.text.input.ImeAction.Go),
            keyboardActions = androidx.compose.foundation.text.KeyboardActions(onGo = { start() }),
            trailingIcon = { TextButton({ start() }, enabled = words.isNotBlank() && !busy) { Text("Play") } })
        Chips(stationModes.map { it.second }, mode) { mode = it }
        Text(if (nothing) "Nothing to play here yet." else stationBlurbs[mode], Modifier.padding(horizontal = 20.dp), style = Forge.rowSub, color = Forge.secondary)
        if (busy) LinearProgressIndicator(Modifier.fillMaxWidth().padding(top = 8.dp))
        YourStations()
        Text("Live radio", Modifier.padding(start = 20.dp, top = 20.dp), style = Forge.sectionTitle, color = Forge.text)
    }
}

/** The stations the listener has started: tap to play again, with their thumbs remembered. */
@Composable
private fun YourStations() {
    var saved by remember { mutableStateOf(emptyList<SavedStation>()) }
    var all by remember { mutableStateOf(false) }
    // A newly started station changes the list.
    LaunchedEffect(Playback.station) { Engine.savedStations { saved = it } }
    if (saved.isEmpty()) return
    Text("Your stations", Modifier.padding(start = 20.dp, top = 20.dp, bottom = 4.dp), style = Forge.sectionTitle, color = Forge.text)
    saved.take(if (all) saved.size else 3).forEach { s ->
        Row(Modifier.fillMaxWidth().clickable { Playback.startStation(org.json.JSONObject().put("id", s.id), s.mode) }.padding(start = 20.dp, end = 4.dp), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f).padding(vertical = 8.dp)) {
                Text(s.name, maxLines = 1, overflow = TextOverflow.Ellipsis, style = Forge.rowTitle, color = if (Playback.station == s.id) Forge.accent else Forge.text)
                Text(stationModes.firstOrNull { it.first == s.mode }?.second ?: s.mode, style = Forge.rowSub, color = Forge.secondary)
            }
            IconButton({ Engine.savedStations(remove = s.id) { saved = it } }) { Icon(Icons.Default.Close, "Remove station", tint = Forge.secondary) }
        }
    }
    if (saved.size > 3) TextButton({ all = !all }, Modifier.padding(start = 8.dp)) { Text(if (all) "Show less" else "Show all ${saved.size}") }
}

@Composable
fun RadioScreen() {
    var kind by remember { mutableIntStateOf(0) }
    var stations by remember { mutableStateOf<List<Station>?>(null) }
    var failed by remember { mutableStateOf(false) }
    LaunchedEffect(kind) {
        stations = null; failed = false
        val (mode, name) = radioKinds[kind].first.split(":").let { it[0] to it.getOrElse(1) { "" } }
        Engine.stations(mode, name) { stations = it.orEmpty(); failed = it == null }
    }
    val list = stations
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 170.dp)) {
            item { StationStarter() }
            item { Chips(radioKinds.map { it.second }, kind) { kind = it } }
            if (list == null) item { LinearProgressIndicator(Modifier.fillMaxWidth()) }
            else if (list.isEmpty()) item { Text(if (failed) "The radio directory could not be reached." else "No stations found.", Modifier.padding(24.dp), color = Forge.secondary) }
            items(list.orEmpty()) { s ->
                Row(Modifier.fillMaxWidth().clickable { Playback.playAddress(s.name, s.facts.ifEmpty { "Live radio" }, s.artwork, s.url, "Radio", "live") }.padding(start = 20.dp, end = 12.dp, top = 6.dp, bottom = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                    Artwork(s.artwork, 54.dp)
                    Column(Modifier.weight(1f).padding(horizontal = 14.dp)) {
                        Text(s.name, maxLines = 1, overflow = TextOverflow.Ellipsis, style = Forge.rowTitle, color = Forge.text)
                        Text(s.facts, maxLines = 1, overflow = TextOverflow.Ellipsis, style = Forge.rowSub, color = Forge.secondary)
                    }
                    Text("LIVE", color = Forge.accent, fontWeight = FontWeight.ExtraBold, style = MaterialTheme.typography.labelSmall)
                }
            }
    }
}

private class Unfinished(val url: String, val title: String, val show: String, val feed: String, val artwork: String?, val secondsLeft: Int)

/** The shows the person follows and the episodes they began and did not finish. */
private object PodcastHome {
    var following by mutableStateOf(emptyList<Show>())
    var unfinished by mutableStateOf(emptyList<Unfinished>())

    fun load() = Engine.podcast("home", org.json.JSONObject(), ::read)

    fun follow(feed: String, on: Boolean, done: (Boolean) -> Unit) = Engine.podcast("follow", org.json.JSONObject().put("id", feed).put("flag", on)) { read(it); done(it != null) }

    private fun read(json: String?) {
        val o = json?.let { org.json.JSONObject(it) } ?: return
        fun org.json.JSONObject.text(key: String) = optString(key).ifEmpty { null }
        val shows = o.getJSONArray("following")
        following = (0 until shows.length()).map { shows.getJSONObject(it).let { s -> Show(s.getString("id"), s.getString("title"), s.optString("author"), s.text("artwork")) } }
        val began = o.getJSONArray("unfinished")
        unfinished = (0 until began.length()).map { began.getJSONObject(it).let { e -> Unfinished(e.getString("url"), e.getString("title"), e.optString("show"), e.optString("feed"), e.text("artwork"), e.optInt("secondsLeft")) } }
    }
}

@Composable
fun PodcastsScreen() {
    var genre by remember { mutableIntStateOf(0) }
    var shows by remember { mutableStateOf<List<Show>?>(null) }
    var failed by remember { mutableStateOf(false) }
    var words by remember { mutableStateOf("") }
    var asked by remember { mutableStateOf("") }
    var found by remember { mutableStateOf<List<Show>?>(null) }
    LaunchedEffect(genre) {
        shows = null; failed = false
        Engine.topShows(genres[genre].first) { shows = it.orEmpty(); failed = it == null }
    }
    LaunchedEffect(asked) {
        found = null
        if (asked.isNotEmpty()) { val mine = asked; Engine.searchShows(mine) { if (mine == asked) { found = it.orEmpty(); failed = it == null } } }
    }
    LaunchedEffect(Playback.playing) { PodcastHome.load() }
    val searching = asked.isNotEmpty()
    val list = if (searching) found else shows
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 170.dp)) {
        item {
            OutlinedTextField(words, { words = it; if (it.isBlank()) asked = "" }, Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 4.dp), singleLine = true,
                placeholder = { Text("Search podcasts") },
                keyboardOptions = androidx.compose.foundation.text.KeyboardOptions(imeAction = androidx.compose.ui.text.input.ImeAction.Search),
                keyboardActions = androidx.compose.foundation.text.KeyboardActions(onSearch = { asked = words.trim() }),
                trailingIcon = { if (words.isNotEmpty()) IconButton({ words = ""; asked = "" }) { Icon(Icons.Default.Close, "Clear search", tint = Forge.secondary) } })
        }
        if (!searching && PodcastHome.unfinished.isNotEmpty()) {
            item { Text("Continue listening", Modifier.padding(20.dp, 8.dp), style = Forge.sectionTitle, color = Forge.text) }
            item {
                LazyRow(contentPadding = PaddingValues(horizontal = 20.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                    items(PodcastHome.unfinished) { e ->
                        Column(Modifier.width(150.dp).clickable { Playback.playAddress(e.title, e.show, e.artwork, e.url, e.show, "episode", "", e.feed) }) {
                            Artwork(e.artwork, 150.dp)
                            Text(e.title, Modifier.padding(top = 8.dp), maxLines = 2, overflow = TextOverflow.Ellipsis, style = Forge.rowTitle, color = Forge.text)
                            Text(if (e.secondsLeft > 0) "${(e.secondsLeft + 59) / 60} min left" else e.show, maxLines = 1, style = Forge.rowSub, color = Forge.secondary)
                        }
                    }
                }
            }
        }
        if (!searching && PodcastHome.following.isNotEmpty()) {
            item { Text("Your shows", Modifier.padding(20.dp, 20.dp, 20.dp, 8.dp), style = Forge.sectionTitle, color = Forge.text) }
            item {
                LazyRow(contentPadding = PaddingValues(horizontal = 20.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                    items(PodcastHome.following) { s ->
                        Column(Modifier.width(120.dp).clickable { Model.openShow(s) }) {
                            Artwork(s.artwork, 120.dp)
                            Text(s.title, Modifier.padding(top = 8.dp), maxLines = 2, overflow = TextOverflow.Ellipsis, style = Forge.rowTitle, color = Forge.text)
                        }
                    }
                }
            }
        }
        if (!searching) item { Chips(genres.map { it.second }, genre) { genre = it } }
        if (list == null) item { LinearProgressIndicator(Modifier.fillMaxWidth()) }
        else if (list.isEmpty()) item { Text(if (failed) "The podcast directory could not be reached." else "No shows found.", Modifier.padding(24.dp), color = Forge.secondary) }
        items(list.orEmpty()) { s ->
            Row(Modifier.fillMaxWidth().clickable { Model.openShow(s) }.padding(start = 20.dp, end = 12.dp, top = 6.dp, bottom = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                Artwork(s.artwork, 64.dp)
                Column(Modifier.weight(1f).padding(horizontal = 14.dp)) {
                    Text(s.title, maxLines = 2, overflow = TextOverflow.Ellipsis, style = Forge.rowTitle, color = Forge.text)
                    Text(s.author, maxLines = 1, overflow = TextOverflow.Ellipsis, style = Forge.rowSub, color = Forge.secondary)
                }
            }
        }
    }
}

@Composable
fun ShowScreen(state: ShowState) {
    val page = state.page ?: return if (state.failed) Text("This show would not load.", Modifier.padding(24.dp), color = Forge.secondary) else LinearProgressIndicator(Modifier.fillMaxWidth())
    // Which episodes are finished or part-heard; asked again when playback starts or stops.
    var places by remember { mutableStateOf(emptyMap<String, String>()) }
    LaunchedEffect(page, Playback.playing) {
        Engine.podcast("places", org.json.JSONObject().put("query", page.episodes.joinToString("\n") { it.audio })) { json ->
            val list = json?.let { org.json.JSONArray(it) } ?: return@podcast
            places = (0 until list.length()).map { list.getJSONObject(it) }.associate {
                it.getString("url") to if (it.optBoolean("played")) "Played" else "${(it.optInt("secondsLeft") + 59) / 60} min left"
            }
        }
    }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 170.dp)) {
        item {
            Column(Modifier.fillMaxWidth().padding(20.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                Artwork(page.artwork ?: state.show.artwork, 200.dp)
                Text(page.title, Modifier.padding(top = 14.dp), style = Forge.sectionTitle, color = Forge.text)
                Text(page.author, color = Forge.secondary)
                val followed = PodcastHome.following.any { it.id == state.show.id }
                var busy by remember { mutableStateOf(false) }
                LaunchedEffect(Unit) { PodcastHome.load() }
                Button({ busy = true; PodcastHome.follow(state.show.id, !followed) { busy = false } }, Modifier.padding(top = 10.dp), enabled = !busy,
                    colors = ButtonDefaults.buttonColors(containerColor = if (followed) Forge.elevated else Forge.accent, contentColor = if (followed) Forge.text else androidx.compose.ui.graphics.Color.Black)) {
                    Text(if (followed) "Following" else "Follow", fontWeight = FontWeight.Bold)
                }
                if (page.summary.isNotBlank()) Text(page.summary, Modifier.padding(top = 10.dp), maxLines = 4, overflow = TextOverflow.Ellipsis, color = Forge.secondary, style = Forge.rowSub)
            }
        }
        items(page.episodes) { e ->
            Row(Modifier.fillMaxWidth().clickable { Playback.playAddress(e.title, page.title, e.artwork ?: page.artwork, e.audio, page.title, "episode", e.summary, state.show.id, e.chapters) }.padding(start = 20.dp, end = 12.dp, top = 8.dp, bottom = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text(e.title, maxLines = 2, overflow = TextOverflow.Ellipsis, style = Forge.rowTitle, color = Forge.text)
                    val minutes = places[e.audio] ?: e.seconds?.let { "${it / 60} min" }
                    Text(listOfNotNull(e.published?.let { java.text.DateFormat.getDateInstance(java.text.DateFormat.MEDIUM).format(java.util.Date(it)) }, minutes).joinToString(" · "), style = Forge.rowSub, color = Forge.secondary)
                }
                Box {
                    var more by remember { mutableStateOf(false) }
                    val info = { org.json.JSONObject().put("id", e.audio).put("name", e.title).put("query", page.title).put("mode", state.show.id).put("image", e.artwork ?: page.artwork).put("chapters", e.chapters) }
                    val done = places[e.audio] == "Played"
                    IconButton({ more = true }) { Icon(Icons.Default.MoreHoriz, "More", tint = Forge.secondary) }
                    DropdownMenu(more, { more = false }, containerColor = Forge.elevated) {
                        DropdownMenuItem({ Text("Play Next") }, { more = false; Engine.podcast("queue", info().put("to", 2)) })
                        DropdownMenuItem({ Text("Add to Up Next") }, { more = false; Engine.podcast("queue", info().put("to", 1)) })
                        DropdownMenuItem({ Text(if (done) "Mark as Unplayed" else "Mark as Played") }, {
                            more = false
                            Engine.podcast("mark", info().put("flag", !done)) { places = if (done) places - e.audio else places + (e.audio to "Played") }
                        })
                    }
                }
            }
        }
    }
}
