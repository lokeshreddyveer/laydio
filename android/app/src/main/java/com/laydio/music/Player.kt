package com.laydio.music

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.blur
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.unit.sp
import androidx.compose.material.icons.automirrored.filled.QueueMusic
import coil.compose.AsyncImage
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
        val fraction = if (Playback.duration > 0) (Playback.clock.toFloat() / Playback.duration).coerceIn(0f, 1f) else 0f
        Box(Modifier.align(Alignment.BottomStart).fillMaxWidth(fraction).height(2.dp).background(Forge.accent))
    }
}

@Composable
private fun PlayButton() {
    IconButton(Playback::toggle) { Icon(if (Playback.playing) Icons.Default.Pause else Icons.Default.PlayArrow, if (Playback.playing) "Pause" else "Play", tint = Forge.text) }
}

private fun time(ms: Long) = "%d:%02d".format(ms / 60_000, ms / 1_000 % 60)

@Composable
fun NowPlaying(close: () -> Unit, equalizer: () -> Unit) {
    val track = Playback.current ?: return
    BackHandler(onBack = close)
    if (track.kind != "track") return SpokenNowPlaying(track, close)
    var mode by remember { mutableIntStateOf(0) } // 0 artwork, 1 lyrics, 2 queue
    var lyrics by remember { mutableStateOf<Lyrics?>(null) }
    var loadingLyrics by remember { mutableStateOf(true) }
    var menu by remember { mutableStateOf(false) }
    var sleepMenu by remember { mutableStateOf(false) }
    var playlistMenu by remember { mutableStateOf(false) }
    var naming by remember { mutableStateOf(false) }
    val position = Playback.clock
    LaunchedEffect(track.key, mode == 1) {
        if (mode != 1) return@LaunchedEffect
        lyrics = null
        loadingLyrics = true
        Engine.lyrics(track) { if (Playback.current?.key == track.key) { lyrics = it; loadingLyrics = false } }
    }
    if (naming) NameDialog({ naming = false }) { Model.newPlaylist(it, track) }
    Box(Modifier.fillMaxSize().background(Color(0xFF050506))) {
        // The cover's own light, soft behind everything, as on iPhone.
        track.artwork?.let { AsyncImage(it, null, Modifier.fillMaxSize().blur(90.dp).alpha(0.45f), contentScale = ContentScale.Crop) }
        Box(Modifier.fillMaxSize().background(Brush.verticalGradient(listOf(Color.Black.copy(alpha = 0.25f), Color.Black.copy(alpha = 0.7f)))))
        Column(Modifier.fillMaxSize().safeDrawingPadding().padding(horizontal = 24.dp)) {
            Row(Modifier.fillMaxWidth().height(52.dp), verticalAlignment = Alignment.CenterVertically) {
                IconButton(close) { Icon(Icons.Default.KeyboardArrowDown, "Close Now Playing", tint = Color.White.copy(alpha = 0.85f), modifier = Modifier.size(30.dp)) }
                Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                    Text("PLAYING FROM", fontSize = 10.sp, fontWeight = FontWeight.ExtraBold, letterSpacing = 1.1.sp, color = Color.White.copy(alpha = 0.55f))
                    Text(Playback.sourceName ?: track.subtitle, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = Color.White.copy(alpha = 0.9f), maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
                Box {
                    IconButton({ menu = true }) { Icon(Icons.Default.MoreHoriz, "More player actions", tint = Color.White.copy(alpha = 0.85f)) }
                    DropdownMenu(menu, { menu = false }, containerColor = Forge.elevated) {
                        DropdownMenuItem({ Text("Play next") }, { Playback.playNext(track); menu = false })
                        DropdownMenuItem({ Text("Add to queue") }, { Playback.addToQueue(track); menu = false })
                        if (Playback.station != null) {
                            val given = Playback.thumb.takeIf { it.first == track.key }?.second
                            DropdownMenuItem({ Text(if (given == "up") "Undo thumbs up" else "More like this") }, { Playback.rate("up"); menu = false })
                            DropdownMenuItem({ Text("Not on this station") }, { Playback.rate("down"); menu = false })
                            DropdownMenuItem({ Text("Not for a while") }, { Playback.rate("tired"); menu = false })
                        }
                        DropdownMenuItem({ Text("Song info") }, { Model.info = track; menu = false })
                        DropdownMenuItem({ Text("Start radio") }, { Playback.startStation(org.json.JSONObject().put("track", org.json.JSONObject(track.raw)), "mixed"); menu = false })
                        DropdownMenuItem({ Text(if (Downloads.has(track)) "Remove download" else "Download") }, { if (Downloads.has(track)) Downloads.remove(track) else Downloads.add(track); menu = false })
                        DropdownMenuItem({ Text(if (Model.isLiked(track)) "Remove from Liked" else "Like") }, { Model.like(track); menu = false })
                        DropdownMenuItem({ Text("Add to playlist…") }, { menu = false; playlistMenu = true })
                        val artist = remember(track.key) { runCatching { org.json.JSONObject(track.raw).getJSONArray("artists").getJSONObject(0).getString("name") }.getOrNull() }
                        if (artist != null) DropdownMenuItem({ Text("Go to artist") }, { menu = false; Model.person = Visit(artist, null, false) })
                        HorizontalDivider()
                        DropdownMenuItem({ Text(if (Playback.sleepAt != null) "Sleep Timer (on)" else "Sleep Timer") }, { menu = false; sleepMenu = true })
                        fun mark(mode: String) = if (Playback.shuffle && Playback.shuffleMode == mode) "✓ " else ""
                        DropdownMenuItem({ Text(mark("smart") + "Smart shuffle order") }, { menu = false; Playback.chooseShuffle("smart") })
                        DropdownMenuItem({ Text(mark("random") + "True random") }, { menu = false; Playback.chooseShuffle("random") })
                        DropdownMenuItem({ Text(mark("smartSuggest") + "Smart Shuffle with suggestions") }, { menu = false; Playback.chooseShuffle("smartSuggest") })
                        if (Playback.shuffle) DropdownMenuItem({ Text("Reshuffle") }, { menu = false; Playback.reshuffle() })
                        DropdownMenuItem({ Text("Sound and effects") }, { menu = false; equalizer() })
                        DropdownMenuItem({ Text("Stop playback") }, { menu = false; close(); Playback.close() })
                    }
                    DropdownMenu(sleepMenu, { sleepMenu = false }, containerColor = Forge.elevated) {
                        DropdownMenuItem({ Text("Off") }, { Playback.setSleep(0); sleepMenu = false })
                        listOf(5, 10, 15, 30, 45, 60).forEach { m -> DropdownMenuItem({ Text("$m minutes") }, { Playback.setSleep(m); sleepMenu = false }) }
                    }
                    DropdownMenu(playlistMenu, { playlistMenu = false }, containerColor = Forge.elevated) {
                        DropdownMenuItem({ Text("New playlist…") }, { playlistMenu = false; naming = true })
                        Model.library.playlists.forEach { p -> DropdownMenuItem({ Text(p.name) }, { Model.add(track, p); playlistMenu = false }) }
                    }
                }
            }
            if (mode == 0) {
                Box(Modifier.weight(1f).fillMaxWidth().padding(vertical = 8.dp), contentAlignment = Alignment.Center) {
                    BoxWithConstraints(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { Artwork(track.artwork, minOf(maxWidth, maxHeight)) }
                }
            } else {
                Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).background(Color.White.copy(alpha = 0.09f)).clickable { mode = 0 }.padding(10.dp), verticalAlignment = Alignment.CenterVertically) {
                    Artwork(track.artwork, 52.dp)
                    Column(Modifier.weight(1f).padding(horizontal = 12.dp)) {
                        Text(track.title, fontWeight = FontWeight.ExtraBold, fontSize = 17.sp, color = Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Text(track.subtitle, fontSize = 14.sp, color = Color.White.copy(alpha = 0.65f), maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                    Heart(track)
                }
                Box(Modifier.weight(1f).fillMaxWidth().clipToBounds()) {
                    if (mode == 1) LyricsPane(lyrics, loadingLyrics, position) else QueuePane()
                }
            }
            if (mode == 0) {
                Row(Modifier.fillMaxWidth().padding(top = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Text(track.title, fontSize = 24.sp, fontWeight = FontWeight.ExtraBold, color = Color.White, maxLines = 2, overflow = TextOverflow.Ellipsis)
                        Text(Playback.message ?: track.subtitle, fontSize = 17.sp, fontWeight = FontWeight.Medium, color = Color.White.copy(alpha = 0.72f), maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                    Heart(track)
                }
            }
            Scrubber()
            Row(Modifier.fillMaxWidth().padding(vertical = 10.dp), Arrangement.SpaceBetween, Alignment.CenterVertically) {
                IconButton(Playback::toggleShuffle) { Icon(Icons.Default.Shuffle, "Shuffle", tint = if (Playback.shuffle) Forge.accent else Color.White) }
                IconButton(Playback::previous, Modifier.size(56.dp)) { Icon(Icons.Default.SkipPrevious, "Previous", tint = Color.White, modifier = Modifier.size(40.dp)) }
                IconButton(Playback::toggle, Modifier.size(76.dp)) { Icon(if (Playback.playing) Icons.Default.Pause else Icons.Default.PlayArrow, if (Playback.playing) "Pause" else "Play", tint = Color.White, modifier = Modifier.size(56.dp)) }
                IconButton(Playback::next, Modifier.size(56.dp)) { Icon(Icons.Default.SkipNext, "Next", tint = Color.White, modifier = Modifier.size(40.dp)) }
                IconButton(Playback::cycleRepeat) { Icon(if (Playback.repeat == "one") Icons.Default.RepeatOne else Icons.Default.Repeat, "Repeat", tint = if (Playback.repeat == "off") Color.White else Forge.accent) }
            }
            Row(Modifier.fillMaxWidth().padding(bottom = 8.dp), Arrangement.SpaceBetween, Alignment.CenterVertically) {
                ModeButton(Icons.Default.FormatQuote, "Lyrics", mode == 1) { mode = if (mode == 1) 0 else 1 }
                ModeButton(Icons.AutoMirrored.Filled.QueueMusic, "Queue", mode == 2) { mode = if (mode == 2) 0 else 2 }
            }
        }
    }
}

@Composable
internal fun Scrubber() {
    var dragging by remember { mutableStateOf<Float?>(null) }
    val position = Playback.clock
    val length = Playback.duration.coerceAtLeast(1)
    val fraction = dragging ?: (position.toFloat() / length).coerceIn(0f, 1f)
    BoxWithConstraints(Modifier.fillMaxWidth().height(28.dp).padding(top = 6.dp)
        .pointerInput(length) {
            detectTapGestures { Playback.seek((it.x / size.width * length).toLong()) }
        }
        .pointerInput(length) {
            detectHorizontalDragGestures(
                onDragStart = { dragging = (it.x / size.width).coerceIn(0f, 1f) },
                onDragEnd = { dragging?.let { f -> Playback.seek((f * length).toLong()) }; dragging = null },
                onDragCancel = { dragging = null },
            ) { change, _ -> dragging = (change.position.x / size.width).coerceIn(0f, 1f) }
        }, contentAlignment = Alignment.CenterStart) {
        val h = if (dragging != null) 10.dp else 5.dp
        Box(Modifier.fillMaxWidth().height(h).clip(CircleShape).background(Color.White.copy(alpha = 0.18f)))
        Box(Modifier.fillMaxWidth(fraction).height(h).clip(CircleShape).background(if (dragging != null) Forge.accent else Color.White.copy(alpha = 0.85f)))
    }
    Row(Modifier.fillMaxWidth()) {
        Text(time((fraction * length).toLong()), fontSize = 12.sp, color = Color.White.copy(alpha = 0.6f))
        Spacer(Modifier.weight(1f))
        Text(time(Playback.duration), fontSize = 12.sp, color = Color.White.copy(alpha = 0.6f))
    }
}

@Composable
private fun Heart(track: Entry) {
    val liked = Model.isLiked(track)
    IconButton({ Model.like(track) }) { Icon(if (liked) Icons.Default.Favorite else Icons.Default.FavoriteBorder, "Like", tint = if (liked) Forge.accent else Color.White) }
}

@Composable
private fun ModeButton(icon: androidx.compose.ui.graphics.vector.ImageVector, label: String, on: Boolean, click: () -> Unit) {
    IconButton(click, Modifier.size(48.dp).clip(RoundedCornerShape(14.dp)).background(if (on) Color.White.copy(alpha = 0.16f) else Color.Transparent)) {
        Icon(icon, label, tint = Color.White.copy(alpha = if (on) 1f else 0.75f))
    }
}

@Composable
private fun QueuePane() {
    val state = rememberLazyListState(Playback.index)
    LazyColumn(Modifier.fillMaxSize(), state) {
        itemsIndexed(Playback.queue) { i, entry ->
            Row(Modifier.fillMaxWidth().clickable { Playback.jump(i) }.padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                Artwork(entry.artwork, 46.dp)
                Column(Modifier.weight(1f).padding(horizontal = 12.dp)) {
                    Text(entry.title, maxLines = 1, overflow = TextOverflow.Ellipsis, fontWeight = FontWeight.SemiBold, color = if (i == Playback.index) Forge.accent else Color.White.copy(alpha = if (i < Playback.index) 0.5f else 1f))
                    Text((if (Playback.suggested.getOrNull(i) == true) "Suggested · " else "") + entry.subtitle, maxLines = 1, overflow = TextOverflow.Ellipsis, fontSize = 13.sp, color = Color.White.copy(alpha = 0.6f))
                }
            }
        }
    }
}

@Composable
private fun LyricsPane(lyrics: Lyrics?, loading: Boolean, position: Long) {
    if (loading) return CircularProgressIndicator()
    if (lyrics == null) return Text("No lyrics found.", color = Forge.secondary, modifier = Modifier.padding(top = 12.dp))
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
                color = if (now < 0 || i == now) Color.White else Color.White.copy(alpha = 0.4f),
            )
        }
    }
}
