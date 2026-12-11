package com.laydio.music

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.unit.sp
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import coil.compose.AsyncImage

private enum class Place { Listen, Explore, Radio, Podcasts, Library, Search, Sources, Downloads, Equalizer, Settings, Stats }

private val tabs = listOf(Place.Listen to ("Listen Now" to Icons.Default.PlayCircle), Place.Explore to ("Explore" to Icons.Default.Explore), Place.Radio to ("Radio" to Icons.Default.Sensors), Place.Podcasts to ("Podcasts" to Icons.Default.Mic), Place.Library to ("Your Library" to Icons.Default.LibraryMusic))

@Composable
fun App() {
    var place by remember { mutableStateOf(Place.Listen) }
    var player by remember { mutableStateOf(false) }
    var menu by remember { mutableStateOf(false) }
    val page = Model.pages.lastOrNull()
    val show = Model.shows.lastOrNull()
    val deep = page != null || show != null
    val back = { if (page != null) Model.pages.removeAt(Model.pages.lastIndex) else Model.shows.removeAt(Model.shows.lastIndex); Unit }
    BackHandler(deep) { back() }
    BackHandler(!deep && place != Place.Listen && !player) { place = Place.Listen }
    Box(Modifier.fillMaxSize().background(Forge.background)) {
        Column(Modifier.fillMaxSize().statusBarsPadding()) {
            Row(Modifier.fillMaxWidth().padding(start = if (deep) 4.dp else 20.dp, end = 8.dp, top = 8.dp, bottom = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                if (deep) IconButton({ back() }) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back", tint = Forge.text) }
                Text(
                    when { deep -> ""; place == Place.Listen -> "Listen Now"; place == Place.Explore -> "Explore"; place == Place.Radio -> "Radio"; place == Place.Podcasts -> "Podcasts"; place == Place.Library -> "Your Library"; place == Place.Search -> "Search"; place == Place.Downloads -> "Downloads"; place == Place.Equalizer -> "Equalizer"; place == Place.Settings -> "Settings"; place == Place.Stats -> "Stats"; else -> "Sources" },
                    Modifier.weight(1f), style = Forge.pageTitle, color = Forge.text, maxLines = 1,
                )
                if (!deep && place != Place.Search) IconButton({ place = Place.Search }) { Icon(Icons.Default.Search, "Search", tint = Forge.text) }
                if (deep) Spacer(Modifier.weight(1f))
                Box {
                    IconButton({ menu = true }) { Icon(Icons.Default.MoreHoriz, "More", tint = Forge.text) }
                    DropdownMenu(menu, { menu = false }, containerColor = Forge.elevated) {
                        DropdownMenuItem({ Text("Downloads") }, { menu = false; Model.pages.clear(); Model.shows.clear(); place = Place.Downloads })
                        DropdownMenuItem({ Text("Stats") }, { menu = false; Model.pages.clear(); Model.shows.clear(); place = Place.Stats })
                        DropdownMenuItem({ Text("Settings") }, { menu = false; Model.pages.clear(); Model.shows.clear(); place = Place.Settings })
                    }
                }
            }
            Box(Modifier.weight(1f).fillMaxWidth()) {
                when {
                    page != null -> if (page.collection != null) CollectionScreen(page) else PageScreen(page)
                    show != null -> ShowScreen(show)
                    place == Place.Explore -> ExploreScreen { Model.query = it; Model.search(); place = Place.Search }
                    place == Place.Radio -> RadioScreen()
                    place == Place.Podcasts -> PodcastsScreen()
                    place == Place.Listen -> HomeScreen()
                    place == Place.Search -> SearchScreen()
                    place == Place.Library -> LibraryScreen()
                    place == Place.Downloads -> DownloadsScreen()
                    place == Place.Equalizer -> EqualizerScreen()
                    place == Place.Stats -> StatsScreen()
                    place == Place.Settings -> SettingsScreen({ place = Place.Equalizer }, { Model.loadSources(); place = Place.Sources }, { place = Place.Downloads })
                    else -> SourcesScreen()
                }
            }
        }
        Column(Modifier.align(Alignment.BottomCenter).navigationBarsPadding().padding(horizontal = 12.dp, vertical = 8.dp)) {
            Playback.current?.let { MiniPlayer(it) { player = true }; Spacer(Modifier.height(8.dp)) }
            TabBar(place) { place = it; Model.pages.clear(); Model.shows.clear() }
        }
        if (player && Playback.current != null) NowPlaying({ player = false }) { player = false; Model.pages.clear(); Model.shows.clear(); place = Place.Equalizer }
        val searchFor = { name: String ->
            Model.info = null; Model.person = null; player = false; Model.pages.clear(); Model.shows.clear(); Model.query = name; Model.search(); place = Place.Search
        }
        Model.info?.let { song -> SongInfoScreen(song, { Model.info = null }) { visit -> Model.person = visit } }
        Model.person?.let { visit -> PersonScreen(visit, { Model.person = null }, searchFor) }
        if (Setup.showing) SetupScreen()
    }
}

/** The floating pill the iPhone tab bar is: glass, hairline edge, the current tab lit in the accent. */
@Composable
private fun TabBar(place: Place, select: (Place) -> Unit) {
    Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(32.dp)).background(Forge.glass).border(1.dp, Forge.line, RoundedCornerShape(32.dp)).padding(6.dp),
        horizontalArrangement = Arrangement.SpaceEvenly,
    ) {
        tabs.forEach { (target, label) ->
            val on = place == target
            Column(
                Modifier.weight(1f).clip(RoundedCornerShape(26.dp)).background(if (on) Color.White.copy(alpha = 0.08f) else Color.Transparent)
                    .clickable { select(target) }.padding(vertical = 8.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Icon(label.second, null, tint = if (on) Forge.accent else Forge.text, modifier = Modifier.size(26.dp))
                Text(label.first, style = MaterialTheme.typography.labelMedium, color = if (on) Forge.accent else Forge.text, fontWeight = FontWeight.Medium)
            }
        }
    }
}

@Composable
fun Artwork(url: String?, size: Dp = 48.dp, round: Boolean = false) {
    Surface(Modifier.size(size).clip(if (round) CircleShape else RoundedCornerShape(if (size > 100.dp) 12.dp else 8.dp)), color = Forge.elevated) {
        if (url != null) AsyncImage(url, null, contentScale = ContentScale.Crop)
        else Icon(Icons.Default.MusicNote, null, Modifier.padding(size / 4), tint = Forge.tertiary)
    }
}

/** A song row plays its list; any other row opens its page. Cover, title and artist, a heart and the menu, as on iPhone. */
@Composable
fun EntryRow(list: List<Entry>, at: Int, rank: Int? = null) {
    val entry = list[at]
    Row(Modifier.fillMaxWidth().clickable { open(list, at) }.padding(start = 20.dp, end = 4.dp, top = 6.dp, bottom = 6.dp), verticalAlignment = Alignment.CenterVertically) {
        if (rank != null) Text(rank.toString(), Modifier.width(30.dp), color = Forge.secondary, fontWeight = FontWeight.SemiBold)
        Artwork(entry.artwork, 54.dp, round = entry.kind == "artist")
        Column(Modifier.weight(1f).padding(horizontal = 14.dp)) {
            Text(entry.title, maxLines = 1, overflow = TextOverflow.Ellipsis, style = Forge.rowTitle, color = Forge.text)
            Text(entry.subtitle, maxLines = 1, overflow = TextOverflow.Ellipsis, style = Forge.rowSub, color = Forge.secondary)
        }
        if (entry.kind == "track") {
            IconButton({ Model.like(entry) }) {
                val liked = Model.isLiked(entry)
                Icon(if (liked) Icons.Default.Favorite else Icons.Default.FavoriteBorder, "Like", tint = if (liked) Forge.accent else Forge.text)
            }
            TrackMenu(entry)
        }
    }
}

private fun open(list: List<Entry>, at: Int) {
    val entry = list[at]
    if (entry.kind != "track") return Model.open(entry)
    if (Model.searched) Model.remember(Model.query)
    val songs = list.filter { it.kind == "track" }
    Playback.play(songs, songs.indexOf(entry), Model.pages.lastOrNull()?.entry?.title)
}

@Composable
fun TrackMenu(track: Entry) {
    var menu by remember { mutableStateOf(false) }
    var naming by remember { mutableStateOf(false) }
    Box {
        IconButton({ menu = true }) { Icon(Icons.Default.MoreHoriz, "More", tint = Forge.text) }
        DropdownMenu(menu, { menu = false }, containerColor = Forge.elevated) {
            DropdownMenuItem({ Text("Play next") }, { Playback.playNext(track); menu = false })
            DropdownMenuItem({ Text("Add to queue") }, { Playback.addToQueue(track); menu = false })
            DropdownMenuItem({ Text("Song info") }, { Model.info = track; menu = false })
            DropdownMenuItem({ Text("Start radio") }, { Playback.startStation(org.json.JSONObject().put("track", org.json.JSONObject(track.raw)), "mixed"); menu = false })
            DropdownMenuItem({ Text(if (Downloads.has(track)) "Remove download" else "Download") }, { if (Downloads.has(track)) Downloads.remove(track) else Downloads.add(track); menu = false })
            DropdownMenuItem({ Text(if (Model.isLiked(track)) "Remove from Liked" else "Like") }, { Model.like(track); menu = false })
            Model.library.playlists.forEach { p -> DropdownMenuItem({ Text("Add to ${p.name}") }, { Model.add(track, p); menu = false }) }
            DropdownMenuItem({ Text("New playlist…") }, { menu = false; naming = true })
        }
    }
    if (naming) NameDialog({ naming = false }) { Model.newPlaylist(it, track) }
}

@Composable
fun NameDialog(close: () -> Unit, done: (String) -> Unit) {
    var name by remember { mutableStateOf("") }
    AlertDialog(
        onDismissRequest = close,
        title = { Text("New playlist") },
        text = { OutlinedTextField(name, { name = it }, singleLine = true, placeholder = { Text("Name") }) },
        confirmButton = { TextButton({ done(name.trim()); close() }, enabled = name.isNotBlank()) { Text("Create") } },
        dismissButton = { TextButton(close) { Text("Cancel") } },
    )
}

private fun LazyListScope.header(title: String) {
    if (title.isNotEmpty()) item { Text(title, Modifier.padding(20.dp, 24.dp, 20.dp, 12.dp), style = Forge.sectionTitle, color = Forge.text) }
}

@Composable
private fun Shelf(items: List<Entry>) {
    LazyRow(contentPadding = PaddingValues(horizontal = 20.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
        itemsIndexed(items) { i, entry ->
            Column(Modifier.width(150.dp).clickable { open(items, i) }) {
                Artwork(entry.artwork, 150.dp, entry.kind == "artist")
                Text(entry.title, maxLines = 1, overflow = TextOverflow.Ellipsis, style = Forge.rowTitle, color = Forge.text, modifier = Modifier.padding(top = 8.dp))
                Text(entry.subtitle, maxLines = 1, overflow = TextOverflow.Ellipsis, style = Forge.rowSub, color = Forge.secondary)
            }
        }
    }
}

@Composable
private fun Loading() = LinearProgressIndicator(Modifier.fillMaxWidth())

@Composable
fun HomeScreen() {
    val home = Model.home ?: return Loading()
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 170.dp)) {
        if (home.isEmpty()) item {
            Column(Modifier.padding(24.dp)) {
                Text("Nothing to show yet. Search for a song, or check your connection and sources.")
                TextButton({ Model.home = null; Model.loadHome() }) { Text("Try again") }
            }
        }
        home.forEach { section ->
            header(section.title)
            item { Shelf(section.items) }
        }
    }
}

@Composable
fun SearchScreen() {
    val focus = LocalFocusManager.current
    val requester = remember { androidx.compose.ui.focus.FocusRequester() }
    LaunchedEffect(Unit) { if (Model.query.isEmpty()) requester.requestFocus() }
    // Searches as the person types, once they pause.
    LaunchedEffect(Model.query) {
        if (Model.query.trim().length < 2) return@LaunchedEffect
        kotlinx.coroutines.delay(450)
        Model.search()
    }
    Column {
        androidx.compose.foundation.text.BasicTextField(
            value = Model.query,
            onValueChange = { Model.query = it },
            singleLine = true,
            textStyle = androidx.compose.ui.text.TextStyle(color = Forge.text, fontSize = 17.sp),
            cursorBrush = androidx.compose.ui.graphics.SolidColor(Forge.accent),
            keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
            keyboardActions = KeyboardActions(onSearch = { focus.clearFocus(); Model.search(); Model.remember(Model.query) }),
            modifier = Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 8.dp).focusRequester(requester),
            decorationBox = { inner ->
                Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(Forge.elevated).padding(horizontal = 14.dp, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.Default.Search, null, tint = Forge.secondary)
                    Box(Modifier.weight(1f).padding(start = 10.dp)) {
                        if (Model.query.isEmpty()) Text("Songs, artists, albums", color = Forge.secondary, fontSize = 17.sp)
                        inner()
                    }
                    if (Model.query.isNotEmpty()) IconButton({ Model.query = ""; Model.results = emptyList(); Model.extras = emptyList(); Model.searched = false }, Modifier.size(24.dp)) { Icon(Icons.Default.Close, "Clear", tint = Forge.secondary) }
                }
            },
        )
        if (Model.searching) Loading()
        if (Model.query.isBlank() && Model.recentSearches.isNotEmpty()) {
            LazyColumn(Modifier.fillMaxSize()) {
                item { Text("Recent searches", Modifier.padding(20.dp, 16.dp, 20.dp, 8.dp), style = Forge.sectionTitle, color = Forge.text) }
                items(Model.recentSearches) { r ->
                    Row(Modifier.fillMaxWidth().clickable { Model.query = r; Model.search() }.padding(horizontal = 20.dp, vertical = 14.dp), verticalAlignment = Alignment.CenterVertically) {
                        Icon(Icons.Default.History, null, tint = Forge.secondary)
                        Text(r, Modifier.weight(1f).padding(start = 14.dp), color = Forge.text, style = Forge.rowTitle)
                        Icon(Icons.Default.NorthWest, null, tint = Forge.tertiary)
                    }
                }
            }
        }
        if (Model.searched && !Model.searching && Model.results.isEmpty() && Model.extras.isEmpty()) {
            Text("Nothing found. Check your connection and sources.", Modifier.padding(24.dp), color = Forge.secondary)
        }
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 170.dp)) {
            Model.extras.forEach { header(it.title); item { Shelf(it.items) } }
            if (Model.results.isNotEmpty()) header("Songs")
            itemsIndexed(Model.results) { i, _ -> EntryRow(Model.results, i) }
        }
    }
}

@Composable
fun PageScreen(page: Page) {
    val sections = page.sections ?: return Loading()
    val songs = sections.flatMap { it.items }.filter { it.kind == "track" }
    val entry = page.entry
    val kept = (Model.library.albums + Model.library.artists).any { it.key == entry.key }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 170.dp)) {
        item {
            Column(Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 8.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                Artwork(entry.artwork, 240.dp, entry.kind == "artist")
                Text(entry.title, Modifier.padding(top = 16.dp), style = Forge.pageTitle, color = Forge.text, textAlign = androidx.compose.ui.text.style.TextAlign.Center)
                Text(listOfNotNull(entry.subtitle.ifEmpty { null }, if (songs.isNotEmpty()) "${songs.size} songs" else null).joinToString(" · "), color = Forge.secondary, style = Forge.rowSub)
                Row(Modifier.padding(top = 16.dp), horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                    Button({ Playback.play(songs, 0, entry.title) }, enabled = songs.isNotEmpty(), colors = ButtonDefaults.buttonColors(containerColor = Forge.accent, contentColor = Color.Black), shape = CircleShape) {
                        Icon(Icons.Default.PlayArrow, null); Text("Play", fontWeight = FontWeight.Bold)
                    }
                    Button({ Playback.play(songs.shuffled(), 0, entry.title) }, enabled = songs.isNotEmpty(), colors = ButtonDefaults.buttonColors(containerColor = Forge.elevated, contentColor = Forge.text), shape = CircleShape) {
                        Icon(Icons.Default.Shuffle, null); Text("Shuffle", fontWeight = FontWeight.Bold)
                    }
                    if (entry.kind == "album" || entry.kind == "artist") IconButton({ Model.keep(entry) }) {
                        Icon(if (kept) Icons.Default.Check else Icons.Default.Add, if (entry.kind == "artist") "Follow" else "Save", tint = if (kept) Forge.accent else Forge.text)
                    }
                }
                if (!page.failed && songs.isEmpty() && entry.kind != "artist") Text("No songs on this page.", Modifier.padding(top = 12.dp), color = Forge.secondary)
                if (page.failed) Text("This page would not load.", Modifier.padding(top = 12.dp), color = Forge.secondary)
            }
        }
        sections.forEach { section ->
            header(section.title)
            if (section.items.all { it.kind == "track" }) itemsIndexed(section.items) { i, _ -> EntryRow(section.items, i, rank = if (entry.kind == "album") i + 1 else null) }
            else item { Shelf(section.items) }
        }
    }
}

@Composable
fun DownloadsScreen() {
    val waiting = Downloads.pending.values.toList()
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 170.dp)) {
        if (Downloads.songs.isEmpty() && waiting.isEmpty()) item { Text("Songs you download play here without a connection. Choose Download from a song's menu.", Modifier.padding(24.dp), color = Forge.secondary) }
        items(waiting, key = { "waiting:" + it.first.key }) { (track, state) ->
            Row(Modifier.fillMaxWidth().padding(start = 20.dp, end = 4.dp, top = 6.dp, bottom = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                Artwork(track.artwork, 54.dp)
                Column(Modifier.weight(1f).padding(horizontal = 14.dp)) {
                    Text(track.title, maxLines = 1, overflow = TextOverflow.Ellipsis, style = Forge.rowTitle, color = Forge.text)
                    Text(state, maxLines = 2, style = Forge.rowSub, color = Forge.secondary)
                }
                TextButton({ Downloads.remove(track) }) { Text("Remove", color = Forge.accent) }
            }
        }
        itemsIndexed(Downloads.songs.toList()) { i, _ -> EntryRow(Downloads.songs.toList(), i) }
    }
}

private val libraryTabs = listOf("Playlists", "Songs", "Albums", "Artists", "Recently played", "On this phone")

@Composable
fun LibraryScreen() {
    val library = Model.library
    var naming by remember { mutableStateOf(false) }
    var tab by remember { mutableIntStateOf(0) }
    var openList by remember { mutableStateOf<String?>(null) }
    Column {
        LazyRow(contentPadding = PaddingValues(horizontal = 20.dp, vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            itemsIndexed(libraryTabs) { i, name ->
                Text(name, Modifier.clip(RoundedCornerShape(20.dp)).background(if (tab == i) Forge.accent else Forge.elevated).clickable { tab = i }.padding(horizontal = 14.dp, vertical = 8.dp),
                    color = if (tab == i) Color.Black else Forge.text, fontWeight = FontWeight.SemiBold)
            }
        }
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 170.dp)) {
            when (tab) {
                5 -> {
                    item { DeviceMusicHeader() }
                    val files = DeviceMusic.songs.orEmpty()
                    itemsIndexed(files) { i, _ -> EntryRow(files, i) }
                }
                0 -> {
                    item {
                        Row(Modifier.fillMaxWidth().clickable { naming = true }.padding(horizontal = 20.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                            Box(Modifier.size(54.dp).clip(RoundedCornerShape(8.dp)).background(Forge.elevated), contentAlignment = Alignment.Center) { Icon(Icons.Default.Add, null, tint = Forge.accent) }
                            Text("New playlist", Modifier.padding(start = 14.dp), style = Forge.rowTitle, color = Forge.accent)
                        }
                    }
                    items(library.playlists, key = { it.id }) { playlist ->
                        val shown = openList == playlist.id
                        Column {
                            Row(Modifier.fillMaxWidth().clickable { openList = if (shown) null else playlist.id }.padding(start = 20.dp, end = 4.dp, top = 6.dp, bottom = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                                Artwork(playlist.tracks.firstOrNull()?.artwork, 54.dp)
                                Column(Modifier.weight(1f).padding(horizontal = 14.dp)) {
                                    Text(playlist.name, maxLines = 1, overflow = TextOverflow.Ellipsis, style = Forge.rowTitle, color = Forge.text)
                                    Text("${playlist.tracks.size} songs", style = Forge.rowSub, color = Forge.secondary)
                                }
                                if (shown) IconButton({ Playback.play(playlist.tracks, 0, playlist.name) }) { Icon(Icons.Default.PlayArrow, "Play", tint = Forge.accent) }
                                if (shown) IconButton({ Model.delete(playlist) }) { Icon(Icons.Default.Delete, "Delete playlist", tint = Forge.text) }
                            }
                            if (shown) playlist.tracks.indices.forEach { i -> EntryRow(playlist.tracks, i) }
                        }
                    }
                    if (library.playlists.isEmpty()) item { Text("Playlists you make appear here.", Modifier.padding(24.dp), color = Forge.secondary) }
                }
                1 -> {
                    if (library.liked.isEmpty()) item { Text("Songs you like appear here.", Modifier.padding(24.dp), color = Forge.secondary) }
                    itemsIndexed(library.liked) { i, _ -> EntryRow(library.liked, i) }
                }
                2 -> grid(library.albums, "Albums you save appear here.")
                3 -> grid(library.artists, "Artists you follow appear here.")
                else -> {
                    if (library.recent.isEmpty()) item { Text("Songs you play appear here.", Modifier.padding(24.dp), color = Forge.secondary) }
                    itemsIndexed(library.recent) { i, _ -> EntryRow(library.recent, i) }
                }
            }
        }
    }
    if (naming) NameDialog({ naming = false }) { Model.newPlaylist(it, null) }
}

private fun LazyListScope.grid(list: List<Entry>, empty: String) {
    if (list.isEmpty()) item { Text(empty, Modifier.padding(24.dp), color = Forge.secondary) }
    items(list.chunked(2)) { pair ->
        Row(Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            pair.forEach { e ->
                Column(Modifier.weight(1f).clickable { Model.open(e) }) {
                    BoxWithConstraints { Artwork(e.artwork, maxWidth, e.kind == "artist") }
                    Text(e.title, maxLines = 1, overflow = TextOverflow.Ellipsis, style = Forge.rowTitle, color = Forge.text, modifier = Modifier.padding(top = 8.dp))
                    Text(e.subtitle, maxLines = 1, overflow = TextOverflow.Ellipsis, style = Forge.rowSub, color = Forge.secondary)
                }
            }
            if (pair.size == 1) Spacer(Modifier.weight(1f))
        }
    }
}

@Composable
fun SourcesScreen() {
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 170.dp)) {
        items(Model.sources) { source ->
            Row(Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(source.name, Modifier.weight(1f), style = Forge.rowTitle, color = Forge.text)
                Switch(source.enabled, { Model.setSource(source.id, it) }, colors = SwitchDefaults.colors(checkedTrackColor = Forge.accent, checkedThumbColor = Color.Black))
            }
        }
    }
}
