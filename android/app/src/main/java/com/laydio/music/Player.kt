package com.laydio.music

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.delay

@Composable
fun MiniPlayer(track: Entry, open: () -> Unit) {
    Surface(tonalElevation = 3.dp, modifier = Modifier.clickable(onClick = open)) {
        Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            Artwork(track.artwork)
            Column(Modifier.weight(1f).padding(horizontal = 12.dp)) {
                Text(track.title, maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.titleSmall)
                Text(Playback.message ?: track.subtitle, maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodySmall)
            }
            PlayButton()
            IconButton(Playback::next) { Icon(Icons.Default.SkipNext, "Next") }
        }
    }
}

@Composable
private fun PlayButton() {
    IconButton(Playback::toggle) { Icon(if (Playback.playing) Icons.Default.Pause else Icons.Default.PlayArrow, if (Playback.playing) "Pause" else "Play") }
}

private fun time(ms: Long) = "%d:%02d".format(ms / 60_000, ms / 1_000 % 60)

@Composable
fun NowPlaying(close: () -> Unit) {
    val track = Playback.current ?: return
    BackHandler(onBack = close)
    var pane by remember { mutableIntStateOf(0) }
    var position by remember { mutableLongStateOf(0) }
    var dragging by remember { mutableStateOf<Float?>(null) }
    var lyrics by remember { mutableStateOf<Lyrics?>(null) }
    var loadingLyrics by remember { mutableStateOf(true) }
    // Runs only while this screen is open.
    LaunchedEffect(Unit) { while (true) { position = Playback.position; delay(300) } }
    LaunchedEffect(track.key, pane == 1) {
        if (pane != 1) return@LaunchedEffect
        lyrics = null
        loadingLyrics = true
        Engine.lyrics(track) { if (Playback.current?.key == track.key) { lyrics = it; loadingLyrics = false } }
    }
    Surface(Modifier.fillMaxSize()) {
        Column(Modifier.safeDrawingPadding().padding(horizontal = 20.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                IconButton(close) { Icon(Icons.Default.KeyboardArrowDown, "Close") }
                Spacer(Modifier.weight(1f))
                IconButton({ Model.like(track) }) { Icon(if (Model.isLiked(track)) Icons.Default.Favorite else Icons.Default.FavoriteBorder, "Like") }
                TrackMenu(track)
            }
            TabRow(pane) {
                listOf("Playing", "Lyrics", "Up next").forEachIndexed { i, name -> Tab(pane == i, { pane = i }, text = { Text(name) }) }
            }
            Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) {
                when (pane) {
                    0 -> BoxWithConstraints(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { Artwork(track.artwork, minOf(maxWidth, maxHeight) - 24.dp) }
                    1 -> LyricsPane(lyrics, loadingLyrics, position)
                    else -> LazyColumn(Modifier.fillMaxSize()) {
                        itemsIndexed(Playback.queue) { i, entry ->
                            ListItem(
                                headlineContent = { Text(entry.title, maxLines = 1, overflow = TextOverflow.Ellipsis, fontWeight = if (i == Playback.index) FontWeight.Bold else null) },
                                supportingContent = { Text(entry.subtitle, maxLines = 1, overflow = TextOverflow.Ellipsis) },
                                modifier = Modifier.clickable { Playback.jump(i) },
                            )
                        }
                    }
                }
            }
            Text(track.title, style = MaterialTheme.typography.titleLarge, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(Playback.message ?: track.subtitle, maxLines = 1, overflow = TextOverflow.Ellipsis)
            val length = Playback.duration.coerceAtLeast(1)
            Slider(
                value = dragging ?: (position.toFloat() / length).coerceIn(0f, 1f),
                onValueChange = { dragging = it },
                onValueChangeFinished = { dragging?.let { Playback.seek((it * length).toLong()) }; dragging = null },
            )
            Row(Modifier.fillMaxWidth()) {
                Text(time(position), style = MaterialTheme.typography.labelSmall)
                Spacer(Modifier.weight(1f))
                Text(time(Playback.duration), style = MaterialTheme.typography.labelSmall)
            }
            Row(Modifier.fillMaxWidth().padding(bottom = 16.dp), Arrangement.SpaceEvenly, Alignment.CenterVertically) {
                IconToggleButton(Playback.shuffle, { Playback.toggleShuffle() }) { Icon(Icons.Default.Shuffle, "Shuffle") }
                IconButton(Playback::previous) { Icon(Icons.Default.SkipPrevious, "Previous") }
                PlayButton()
                IconButton(Playback::next) { Icon(Icons.Default.SkipNext, "Next") }
                IconToggleButton(Playback.repeatOne, { Playback.repeatOne = it }) { Icon(Icons.Default.RepeatOne, "Repeat this song") }
            }
        }
    }
}

@Composable
private fun LyricsPane(lyrics: Lyrics?, loading: Boolean, position: Long) {
    if (loading) return CircularProgressIndicator()
    if (lyrics == null) return Text("No lyrics found.")
    val lines = lyrics.timed.ifEmpty { lyrics.plain.orEmpty().lines().map { -1L to it } }
    val now = if (lyrics.timed.isEmpty()) -1 else lines.indexOfLast { it.first <= position }
    val state = rememberLazyListState()
    LaunchedEffect(now) { if (now >= 0) state.animateScrollToItem((now - 3).coerceAtLeast(0)) }
    LazyColumn(Modifier.fillMaxSize(), state) {
        itemsIndexed(lines) { i, (at, text) ->
            Text(
                text,
                Modifier.fillMaxWidth().clickable(enabled = at >= 0) { Playback.seek(at) }.padding(vertical = 6.dp),
                textAlign = TextAlign.Center,
                style = if (i == now) MaterialTheme.typography.titleLarge else MaterialTheme.typography.bodyLarge,
                color = if (now < 0 || i == now) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}
