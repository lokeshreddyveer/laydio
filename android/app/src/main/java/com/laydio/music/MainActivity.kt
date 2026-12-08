package com.laydio.music

import android.content.ComponentName
import android.net.Uri
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import coil.compose.AsyncImage
import com.google.common.util.concurrent.ListenableFuture

class MainActivity : ComponentActivity() {
    private val model = Model()
    private var controller: ListenableFuture<MediaController>? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        Engine.start(applicationContext)
        setContent {
            val dark = isSystemInDarkTheme()
            val context = LocalContext.current
            val scheme = when {
                android.os.Build.VERSION.SDK_INT >= 31 -> if (dark) dynamicDarkColorScheme(context) else dynamicLightColorScheme(context)
                dark -> darkColorScheme()
                else -> lightColorScheme()
            }
            MaterialTheme(colorScheme = scheme) { App(model) }
        }
    }

    override fun onStart() {
        super.onStart()
        val future = MediaController.Builder(this, SessionToken(this, ComponentName(this, PlaybackService::class.java))).buildAsync()
        controller = future
        future.addListener({ if (!future.isCancelled) model.attach(future.get()) }, mainExecutor)
    }

    override fun onStop() {
        model.detach()
        controller?.let { MediaController.releaseFuture(it) }
        controller = null
        super.onStop()
    }
}

/** Screen state and the queue: the list that was tapped, in order. */
class Model {
    var query by mutableStateOf("")
    var results by mutableStateOf<List<Track>>(emptyList())
    var searching by mutableStateOf(false)
    var searched by mutableStateOf(false)
    var sources by mutableStateOf<List<Source>>(emptyList())
    var current by mutableStateOf<Track?>(null)
    var playing by mutableStateOf(false)
    var message by mutableStateOf<String?>(null)

    private var queue: List<Track> = emptyList()
    private var index = 0
    private var player: Player? = null
    private var request = 0

    private val listener = object : Player.Listener {
        override fun onIsPlayingChanged(isPlaying: Boolean) { playing = isPlaying }
        override fun onPlaybackStateChanged(state: Int) { if (state == Player.STATE_ENDED) next() }
        override fun onPlayerError(error: PlaybackException) { message = "This song would not play." }
    }

    fun attach(p: Player) { player = p; p.addListener(listener); playing = p.isPlaying }
    fun detach() { player?.removeListener(listener); player = null }

    fun search() {
        val text = query.trim()
        if (text.isEmpty()) return
        searching = true
        Engine.search(text) { if (text == query.trim()) { results = it; searching = false; searched = true } }
    }

    fun play(list: List<Track>, at: Int) {
        queue = list
        index = at
        val track = list[at]
        current = track
        message = null
        val mine = ++request
        player?.stop()
        Engine.stream(track) { stream, error ->
            if (mine != request) return@stream
            val p = player
            if (stream == null || p == null) { message = error ?: "The player is not ready."; return@stream }
            StreamHeaders.byAddress[stream.url] = stream.headers
            val metadata = MediaMetadata.Builder().setTitle(track.title).setArtist(track.artist).setArtworkUri(track.artwork?.let(Uri::parse)).build()
            p.setMediaItem(MediaItem.Builder().setMediaId(stream.url).setUri(stream.url).setMediaMetadata(metadata).build())
            p.prepare()
            p.play()
        }
    }

    fun toggle() { player?.let { if (it.isPlaying) it.pause() else it.play() } }
    fun next() { if (index + 1 < queue.size) play(queue, index + 1) }
    fun previous() { if (index > 0) play(queue, index - 1) }

    fun loadSources() = Engine.sources { sources = it }
    fun setSource(id: String, on: Boolean) = Engine.setSource(id, on) { sources = it }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun App(model: Model) {
    var tab by remember { mutableIntStateOf(0) }
    Scaffold(
        topBar = { TopAppBar(title = { Text(if (tab == 0) "Search" else "Sources") }) },
        bottomBar = {
            Column {
                model.current?.let { MiniPlayer(model, it) }
                NavigationBar {
                    NavigationBarItem(tab == 0, { tab = 0 }, { Icon(Icons.Default.Search, null) }, label = { Text("Search") })
                    NavigationBarItem(tab == 1, { tab = 1; model.loadSources() }, { Icon(Icons.Default.Tune, null) }, label = { Text("Sources") })
                }
            }
        },
    ) { padding ->
        Box(Modifier.padding(padding).fillMaxSize()) {
            if (tab == 0) SearchScreen(model) else SourcesScreen(model)
        }
    }
}

@Composable
fun SearchScreen(model: Model) {
    val focus = LocalFocusManager.current
    Column {
        OutlinedTextField(
            value = model.query,
            onValueChange = { model.query = it },
            placeholder = { Text("Songs, artists") },
            singleLine = true,
            shape = RoundedCornerShape(28.dp),
            keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
            keyboardActions = KeyboardActions(onSearch = { focus.clearFocus(); model.search() }),
            modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp),
        )
        if (model.searching) LinearProgressIndicator(Modifier.fillMaxWidth())
        if (model.searched && !model.searching && model.results.isEmpty()) {
            Text("Nothing found. Check your connection and sources.", Modifier.padding(24.dp))
        }
        LazyColumn(Modifier.fillMaxSize()) {
            itemsIndexed(model.results) { i, track ->
                ListItem(
                    headlineContent = { Text(track.title, maxLines = 1, overflow = TextOverflow.Ellipsis) },
                    supportingContent = { Text("${track.artist} · ${track.source}", maxLines = 1, overflow = TextOverflow.Ellipsis) },
                    leadingContent = { Artwork(track.artwork) },
                    modifier = Modifier.clickable { model.play(model.results, i) },
                )
            }
        }
    }
}

@Composable
fun Artwork(url: String?) {
    Surface(Modifier.size(48.dp).clip(RoundedCornerShape(8.dp)), color = MaterialTheme.colorScheme.surfaceVariant) {
        if (url != null) AsyncImage(url, null) else Icon(Icons.Default.MusicNote, null, Modifier.padding(12.dp))
    }
}

@Composable
fun MiniPlayer(model: Model, track: Track) {
    Surface(tonalElevation = 3.dp) {
        Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            Artwork(track.artwork)
            Column(Modifier.weight(1f).padding(horizontal = 12.dp)) {
                Text(track.title, maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.titleSmall)
                Text(model.message ?: track.artist, maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodySmall)
            }
            IconButton(model::previous) { Icon(Icons.Default.SkipPrevious, "Previous") }
            IconButton(model::toggle) { Icon(if (model.playing) Icons.Default.Pause else Icons.Default.PlayArrow, if (model.playing) "Pause" else "Play") }
            IconButton(model::next) { Icon(Icons.Default.SkipNext, "Next") }
        }
    }
}

@Composable
fun SourcesScreen(model: Model) {
    LazyColumn(Modifier.fillMaxSize()) {
        items(model.sources) { source ->
            ListItem(
                headlineContent = { Text(source.name) },
                trailingContent = { Switch(source.enabled, { model.setSource(source.id, it) }) },
            )
        }
    }
}
