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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import coil.compose.AsyncImage

private enum class Place { Listen, Explore, Radio, Podcasts, Library, Search, Sources }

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
                    when { deep -> ""; place == Place.Listen -> "Listen Now"; place == Place.Explore -> "Explore"; place == Place.Radio -> "Radio"; place == Place.Podcasts -> "Podcasts"; place == Place.Library -> "Your Library"; place == Place.Search -> "Search"; else -> "Sources" },
                    Modifier.weight(1f), style = Forge.pageTitle, color = Forge.text, maxLines = 1,
                )
                if (!deep && place != Place.Search) IconButton({ place = Place.Search }) { Icon(Icons.Default.Search, "Search", tint = Forge.text) }
                if (deep) Spacer(Modifier.weight(1f))
                Box {
                    IconButton({ menu = true }) { Icon(Icons.Default.MoreHoriz, "More", tint = Forge.text) }
                    DropdownMenu(menu, { menu = false }, containerColor = Forge.elevated) {
                        DropdownMenuItem({ Text("Sources") }, { menu = false; Model.pages.clear(); Model.shows.clear(); Model.loadSources(); place = Place.Sources })
                    }
                }
            }
            Box(Modifier.weight(1f).fillMaxWidth()) {
                when {
                    page != null -> PageScreen(page)
                    show != null -> ShowScreen(show)
                    place == Place.Explore -> ExploreScreen { Model.query = it; Model.search(); place = Place.Search }
                    place == Place.Radio -> RadioScreen()
                    place == Place.Podcasts -> PodcastsScreen()
                    place == Place.Listen -> HomeScreen()
                    place == Place.Search -> SearchScreen()
                    place == Place.Library -> LibraryScreen()
                    else -> SourcesScreen()
                }
            }
        }
        Column(Modifier.align(Alignment.BottomCenter).navigationBarsPadding().padding(horizontal = 12.dp, vertical = 8.dp)) {
            Playback.current?.let { MiniPlayer(it) { player = true }; Spacer(Modifier.height(8.dp)) }
            TabBar(place) { place = it; Model.pages.clear(); Model.shows.clear() }
        }
        if (player && Playback.current != null) NowPlaying { player = false }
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
    Column {
        OutlinedTextField(
            value = Model.query,
            onValueChange = { Model.query = it },
            placeholder = { Text("Songs, artists, albums") },
            singleLine = true,
            shape = RoundedCornerShape(28.dp),
            keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
            keyboardActions = KeyboardActions(onSearch = { focus.clearFocus(); Model.search() }),
            modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp),
        )
        if (Model.searching) Loading()
        if (Model.searched && !Model.searching && Model.results.isEmpty() && Model.extras.isEmpty()) {
            Text("Nothing found. Check your connection and sources.", Modifier.padding(24.dp))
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
            Column(Modifier.fillMaxWidth().padding(16.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                Artwork(entry.artwork, 180.dp, entry.kind == "artist")
                Row(Modifier.padding(top = 12.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Button({ Playback.play(songs, 0) }, enabled = songs.isNotEmpty()) { Text("Play") }
                    OutlinedButton({ Playback.play(songs.shuffled(), 0) }, enabled = songs.isNotEmpty()) { Text("Shuffle") }
                    if (entry.kind == "album") OutlinedButton({ Model.keep(entry) }) { Text(if (kept) "Saved" else "Save") }
                    if (entry.kind == "artist") OutlinedButton({ Model.keep(entry) }) { Text(if (kept) "Following" else "Follow") }
                }
                if (page.failed) Text("This page would not load.", Modifier.padding(top = 12.dp))
            }
        }
        sections.forEach { section ->
            header(section.title)
            if (section.items.all { it.kind == "track" }) itemsIndexed(section.items) { i, _ -> EntryRow(section.items, i) }
            else item { Shelf(section.items) }
        }
    }
}

@Composable
fun LibraryScreen() {
    val library = Model.library
    var naming by remember { mutableStateOf(false) }
    var openList by remember { mutableStateOf<String?>(null) }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 170.dp)) {
        item { TextButton({ naming = true }, Modifier.padding(horizontal = 8.dp)) { Text("New playlist") } }
        items(library.playlists, key = { it.id }) { playlist ->
            val shown = openList == playlist.id
            Column {
                ListItem(
                    headlineContent = { Text(playlist.name) },
                    supportingContent = { Text("${playlist.tracks.size} songs") },
                    leadingContent = { Artwork(playlist.tracks.firstOrNull()?.artwork) },
                    trailingContent = { if (shown) IconButton({ Model.delete(playlist) }) { Icon(Icons.Default.Delete, "Delete playlist") } },
                    modifier = Modifier.clickable { openList = if (shown) null else playlist.id },
                )
                if (shown) playlist.tracks.indices.forEach { EntryRow(playlist.tracks, it) }
            }
        }
        if (library.liked.isNotEmpty()) {
            header("Liked songs")
            itemsIndexed(library.liked) { i, _ -> EntryRow(library.liked, i) }
        }
        if (library.albums.isNotEmpty()) { header("Albums"); item { Shelf(library.albums) } }
        if (library.artists.isNotEmpty()) { header("Artists"); item { Shelf(library.artists) } }
        if (library.recent.isNotEmpty()) {
            header("Recently played")
            itemsIndexed(library.recent) { i, _ -> EntryRow(library.recent, i) }
        }
        if (library == Library()) item { Text("Songs you like and playlists you make appear here.", Modifier.padding(24.dp)) }
    }
    if (naming) NameDialog({ naming = false }) { Model.newPlaylist(it, null) }
}

@Composable
fun SourcesScreen() {
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 170.dp)) {
        items(Model.sources) { source ->
            ListItem(
                headlineContent = { Text(source.name) },
                trailingContent = { Switch(source.enabled, { Model.setSource(source.id, it) }) },
            )
        }
    }
}
