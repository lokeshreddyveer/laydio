package com.laydio.music

import android.content.Intent
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage

private val speeds = listOf(0.5f, 0.75f, 1f, 1.25f, 1.5f, 1.75f, 2f, 2.5f, 3f)
private fun speedName(s: Float) = (if (s % 1f == 0f) s.toInt().toString() else s.toString()) + "×"

/**
 * A podcast's or radio station's own full screen, as on iPhone. An episode has its place, skips of 15 and 30 seconds, speed, sleep timer
 * and notes; a live station has play and the sleep timer. No lyrics, shuffle or repeat: none of them mean anything here.
 */
@Composable
fun SpokenNowPlaying(item: Entry, close: () -> Unit) {
    val episode = item.kind == "episode"
    var menu by remember { mutableStateOf(false) }
    var speedMenu by remember { mutableStateOf(false) }
    var sleepMenu by remember { mutableStateOf(false) }
    var notes by remember { mutableStateOf(false) }
    val context = LocalContext.current
    val soft = Color.White.copy(alpha = 0.85f)
    Box(Modifier.fillMaxSize().background(Color(0xFF050506))) {
        item.artwork?.let { AsyncImage(it, null, Modifier.fillMaxSize().blur(80.dp).alpha(0.3f), contentScale = ContentScale.Crop) }
        Column(Modifier.fillMaxSize().safeDrawingPadding().padding(horizontal = 24.dp)) {
            Row(Modifier.fillMaxWidth().height(52.dp), verticalAlignment = Alignment.CenterVertically) {
                IconButton(close) { Icon(Icons.Default.KeyboardArrowDown, "Close Now Playing", Modifier.size(30.dp), tint = soft) }
                Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                    Text(if (episode) "PODCAST" else "LIVE RADIO", fontSize = 10.sp, fontWeight = FontWeight.ExtraBold, letterSpacing = 1.1.sp, color = Color.White.copy(alpha = 0.55f))
                    Text(if (episode) item.subtitle else item.title, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = soft, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
                Box {
                    IconButton({ menu = true }) { Icon(Icons.Default.MoreHoriz, "More", tint = soft) }
                    DropdownMenu(menu, { menu = false }, containerColor = Forge.elevated) {
                        if (episode) DropdownMenuItem({ Text("Play from Beginning") }, { Playback.seek(0); menu = false })
                        DropdownMenuItem({ Text(if (episode) "Share Episode" else "Share Station") }, {
                            menu = false
                            context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_SUBJECT, item.title).putExtra(Intent.EXTRA_TEXT, item.key), null))
                        })
                        DropdownMenuItem({ Text(if (episode) "Close Episode" else "Stop Radio") }, { menu = false; close(); Playback.close() })
                    }
                }
            }
            Box(Modifier.weight(1f).fillMaxWidth().padding(vertical = 8.dp), contentAlignment = Alignment.Center) {
                if (notes) Text(Playback.notes.ifBlank { "This episode has no notes." }, Modifier.fillMaxSize().verticalScroll(rememberScrollState()), color = soft)
                else BoxWithConstraints(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    Artwork(item.artwork, minOf(maxWidth, maxHeight))
                    if (item.artwork.isNullOrEmpty()) Icon(if (episode) Icons.Default.Mic else Icons.Default.Sensors, null, Modifier.size(96.dp), tint = Forge.secondary)
                }
            }
            Text(item.title, fontSize = 22.sp, fontWeight = FontWeight.Bold, color = Color.White, maxLines = 3, overflow = TextOverflow.Ellipsis)
            Text(Playback.message?.let { if (episode) "This episode couldn't be played. Check your connection." else "This station couldn't be played." } ?: item.subtitle,
                Modifier.padding(top = 4.dp, bottom = 8.dp), color = Forge.accent, maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (episode) Scrubber()
            Row(Modifier.fillMaxWidth().padding(vertical = 14.dp), Arrangement.SpaceEvenly, Alignment.CenterVertically) {
                if (episode) IconButton({ Playback.skip(-15) }, Modifier.size(60.dp)) { Skip(Icons.Default.Replay, "15", "Skip back 15 seconds") }
                IconButton(Playback::toggle, Modifier.size(78.dp).clip(CircleShape).background(Color.White)) {
                    Icon(if (Playback.playing) Icons.Default.Pause else Icons.Default.PlayArrow, if (Playback.playing) "Pause" else "Play", Modifier.size(40.dp), tint = Color.Black)
                }
                if (episode) IconButton({ Playback.skip(30) }, Modifier.size(60.dp)) { Skip(Icons.Default.Replay, "30", "Skip forward 30 seconds", forward = true) }
            }
            Row(Modifier.fillMaxWidth().padding(bottom = 8.dp), Arrangement.SpaceBetween, Alignment.CenterVertically) {
                if (episode) Box {
                    TextButton({ speedMenu = true }) { Text(speedName(Playback.speed), color = soft, fontWeight = FontWeight.Bold) }
                    DropdownMenu(speedMenu, { speedMenu = false }, containerColor = Forge.elevated) {
                        speeds.forEach { s -> DropdownMenuItem({ Text((if (s == Playback.speed) "✓ " else "") + speedName(s)) }, { Playback.changeSpeed(s); speedMenu = false }) }
                    }
                }
                Box {
                    val left = Playback.sleepAt?.let { ((it - System.currentTimeMillis()).coerceAtLeast(0) + 59_999) / 60_000 }
                    TextButton({ sleepMenu = true }) {
                        Icon(Icons.Default.Bedtime, "Sleep Timer", tint = if (left != null) Forge.accent else soft)
                        // Reading the clock keeps the minutes current while something plays.
                        if (left != null && Playback.clock >= 0) Text(" $left min", color = Forge.accent)
                    }
                    DropdownMenu(sleepMenu, { sleepMenu = false }, containerColor = Forge.elevated) {
                        DropdownMenuItem({ Text("Off") }, { Playback.setSleep(0); sleepMenu = false })
                        listOf(5, 10, 15, 30, 45, 60).forEach { m -> DropdownMenuItem({ Text("$m minutes") }, { Playback.setSleep(m); sleepMenu = false }) }
                    }
                }
                if (episode) IconButton({ notes = !notes }) { Icon(Icons.Default.Notes, "Episode Notes", tint = if (notes) Forge.accent else soft) }
            }
        }
    }
}

@Composable
private fun Skip(icon: androidx.compose.ui.graphics.vector.ImageVector, seconds: String, label: String, forward: Boolean = false) {
    Box(contentAlignment = Alignment.Center) {
        Icon(icon, label, Modifier.size(44.dp).graphicsLayer { scaleX = if (forward) -1f else 1f }, tint = Color.White)
        Text(seconds, fontSize = 11.sp, fontWeight = FontWeight.Bold, color = Color.White)
    }
}
