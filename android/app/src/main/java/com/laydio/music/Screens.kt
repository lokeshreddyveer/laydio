package com.laydio.music

import androidx.activity.compose.BackHandler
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
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import coil.compose.AsyncImage

private val tabs = listOf("Home" to Icons.Default.Home, "Search" to Icons.Default.Search, "Library" to Icons.Default.LibraryMusic, "Sources" to Icons.Default.Tune)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun App() {
    var tab by remember { mutableIntStateOf(0) }
    var player by remember { mutableStateOf(false) }
    val page = Model.pages.lastOrNull()
    BackHandler(page != null) { Model.pages.removeAt(Model.pages.lastIndex) }
    Box(Modifier.fillMaxSize()) {
        Scaffold(
            topBar = {
                TopAppBar(
                    title = { Text(page?.entry?.title ?: tabs[tab].first, maxLines = 1, overflow = TextOverflow.Ellipsis) },
                    navigationIcon = {
                        if (page != null) IconButton({ Model.pages.removeAt(Model.pages.lastIndex) }) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back") }
                    },
                )
            },
            bottomBar = {
                Column {
                    Playback.current?.let { MiniPlayer(it) { player = true } }
                    NavigationBar {
                        tabs.forEachIndexed { i, (name, icon) ->
                            NavigationBarItem(tab == i, {
                                tab = i
                                Model.pages.clear()
                                if (i == 3) Model.loadSources()
                            }, { Icon(icon, null) }, label = { Text(name) })
                        }
                    }
                }
            },
        ) { padding ->
            Box(Modifier.padding(padding).fillMaxSize()) {
                when {
                    page != null -> PageScreen(page)
                    tab == 0 -> HomeScreen()
                    tab == 1 -> SearchScreen()
                    tab == 2 -> LibraryScreen()
                    else -> SourcesScreen()
                }
            }
        }
        if (player && Playback.current != null) NowPlaying { player = false }
    }
}

@Composable
fun Artwork(url: String?, size: Dp = 48.dp, round: Boolean = false) {
    Surface(Modifier.size(size).clip(if (round) CircleShape else RoundedCornerShape(8.dp)), color = MaterialTheme.colorScheme.surfaceVariant) {
        if (url != null) AsyncImage(url, null, contentScale = ContentScale.Crop)
        else Icon(Icons.Default.MusicNote, null, Modifier.padding(size / 4))
    }
}

/** A song row plays its list; any other row opens its page. */
@Composable
fun EntryRow(list: List<Entry>, at: Int) {
    val entry = list[at]
    ListItem(
        headlineContent = { Text(entry.title, maxLines = 1, overflow = TextOverflow.Ellipsis) },
        supportingContent = { Text(entry.subtitle, maxLines = 1, overflow = TextOverflow.Ellipsis) },
        leadingContent = { Artwork(entry.artwork, round = entry.kind == "artist") },
        trailingContent = { if (entry.kind == "track") TrackMenu(entry) },
        modifier = Modifier.clickable { open(list, at) },
    )
}

private fun open(list: List<Entry>, at: Int) {
    val entry = list[at]
    if (entry.kind != "track") return Model.open(entry)
    val songs = list.filter { it.kind == "track" }
    Playback.play(songs, songs.indexOf(entry))
}

@Composable
fun TrackMenu(track: Entry) {
    var menu by remember { mutableStateOf(false) }
    var naming by remember { mutableStateOf(false) }
    Box {
        IconButton({ menu = true }) { Icon(Icons.Default.MoreVert, "More") }
        DropdownMenu(menu, { menu = false }) {
            DropdownMenuItem({ Text("Play next") }, { Playback.playNext(track); menu = false })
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
    if (title.isNotEmpty()) item { Text(title, Modifier.padding(16.dp, 16.dp, 16.dp, 8.dp), style = MaterialTheme.typography.titleMedium) }
}

@Composable
private fun Shelf(items: List<Entry>) {
    LazyRow(contentPadding = PaddingValues(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        itemsIndexed(items) { i, entry ->
            Column(Modifier.width(140.dp).clickable { open(items, i) }) {
                Artwork(entry.artwork, 140.dp, entry.kind == "artist")
                Text(entry.title, maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodyMedium, modifier = Modifier.padding(top = 6.dp))
                Text(entry.subtitle, maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodySmall)
            }
        }
    }
}

@Composable
private fun Loading() = LinearProgressIndicator(Modifier.fillMaxWidth())

@Composable
fun HomeScreen() {
    val home = Model.home ?: return Loading()
    LazyColumn(Modifier.fillMaxSize()) {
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
        LazyColumn(Modifier.fillMaxSize()) {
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
    LazyColumn(Modifier.fillMaxSize()) {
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
    LazyColumn(Modifier.fillMaxSize()) {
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
    LazyColumn(Modifier.fillMaxSize()) {
        items(Model.sources) { source ->
            ListItem(
                headlineContent = { Text(source.name) },
                trailingContent = { Switch(source.enabled, { Model.setSource(source.id, it) }) },
            )
        }
    }
}
