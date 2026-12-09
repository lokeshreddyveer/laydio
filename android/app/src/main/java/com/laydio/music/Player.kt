package com.laydio.music

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.Color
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
    Box(Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).background(Forge.glass).border(1.dp, Forge.line, RoundedCornerShape(18.dp)).clickable(onClick = open)) {
        Row(Modifier.fillMaxWidth().padding(start = 12.dp, end = 4.dp, top = 6.dp, bottom = 6.dp), verticalAlignment = Alignment.CenterVertically) {
            Artwork(track.artwork, 40.dp)
            Column(Modifier.weight(1f).padding(horizontal = 12.dp)) {
                Text(track.title, maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.Bold, color = Forge.text)
                Text(Playback.message ?: track.subtitle, maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodySmall, color = Forge.secondary)
            }
            PlayButton()
            IconButton(Playback::next) { Icon(Icons.Default.SkipNext, "Next", tint = Forge.text) }
        }
        val fraction = if (Playback.duration > 0) (Playback.position.toFloat() / Playback.duration).coerceIn(0f, 1f) else 0f
        Box(Modifier.align(Alignment.BottomStart).fillMaxWidth(fraction).height(2.dp).background(Forge.accent))
    }
}

@Composable
private fun PlayButton() {
    IconButton(Playback::toggle) { Icon(if (Playback.playing) Icons.Default.Pause else Icons.Default.PlayArrow, if (Playback.playing) "Pause" else "Play", tint = Forge.text) }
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
    Surface(Modifier.fillMaxSize(), color = Forge.background) {
        Column(Modifier.safeDrawingPadding().padding(horizontal = 20.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                IconButton(close) { Icon(Icons.Default.KeyboardArrowDown, "Close") }
                Spacer(Modifier.weight(1f))
                IconButton({ Model.like(track) }) { Icon(if (Model.isLiked(track)) Icons.Default.Favorite else Icons.Default.FavoriteBorder, "Like") }
                TrackMenu(track)
            }
            TabRow(pane, containerColor = Color.Transparent, contentColor = Forge.accent) {
                listOf("Playing", "Lyrics", "Up next").forEachIndexed { i, name -> Tab(pane == i, { pane = i }, text = { Text(name, color = if (pane == i) Forge.text else Forge.secondary) }) }
            }
            Box(Modifier.weight(1f).fillMaxWidth().clipToBounds(), contentAlignment = Alignment.Center) {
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
            Text(track.title, style = Forge.pageTitle, color = Forge.text, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(top = 12.dp))
            Text(Playback.message ?: track.subtitle, maxLines = 1, overflow = TextOverflow.Ellipsis, color = Forge.secondary, style = Forge.rowSub)
            val length = Playback.duration.coerceAtLeast(1)
            Slider(
                colors = SliderDefaults.colors(thumbColor = Forge.text, activeTrackColor = Forge.accent, inactiveTrackColor = Forge.lineStrong),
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
                IconButton(Playback::toggleShuffle) { Icon(Icons.Default.Shuffle, "Shuffle", tint = if (Playback.shuffle) Forge.accent else Forge.text) }
                IconButton(Playback::previous) { Icon(Icons.Default.SkipPrevious, "Previous") }
                PlayButton()
                IconButton(Playback::next) { Icon(Icons.Default.SkipNext, "Next") }
                IconButton(Playback::cycleRepeat) { Icon(if (Playback.repeat == "one") Icons.Default.RepeatOne else Icons.Default.Repeat, "Repeat", tint = if (Playback.repeat == "off") Forge.text else Forge.accent) }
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
                style = if (i == now) Forge.sectionTitle else MaterialTheme.typography.titleMedium,
                color = if (now < 0 || i == now) Forge.text else Forge.tertiary,
            )
        }
    }
}
