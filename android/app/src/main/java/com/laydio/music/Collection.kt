package com.laydio.music

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import org.json.JSONObject
import java.text.Normalizer

private val kindNames = listOf("track" to "Songs", "album" to "Albums", "artist" to "Artists", "playlist" to "Playlists")

private fun folded(s: String) = Normalizer.normalize(s, Normalizer.Form.NFD).replace(Regex("\\p{Mn}+"), "").lowercase()

/** "Artist · Single · 2026-11-27": who, what kind and the date the source gives. */
private fun cardLine(e: Entry): String {
    if (e.kind != "album") return e.subtitle
    val raw = runCatching { JSONObject(e.raw) }.getOrNull()
    return listOf(e.subtitle, raw?.optString("albumType").orEmpty(), raw?.optString("releaseDate").orEmpty()).filter { it.isNotEmpty() }.joinToString(" · ")
}

@Composable
private fun Pill(title: String, active: Boolean, tap: () -> Unit) =
    Text(title, Modifier.clip(RoundedCornerShape(20.dp)).background(if (active) Forge.accent else Forge.elevated).clickable(onClick = tap).padding(horizontal = 14.dp, vertical = 8.dp),
        color = if (active) Color.Black else Forge.text, fontWeight = FontWeight.SemiBold)

/** An Explore collection as on iPhone: header, Play and Shuffle for its songs, search, kind filters, order, then rows or a grid. */
@Composable
fun CollectionScreen(page: Page) {
    val collection = page.collection ?: return
    val sections = page.sections ?: return LinearProgressIndicator(Modifier.fillMaxWidth())
    val all = sections.flatMap { it.items }
    val songs = all.filter { it.kind == "track" }
    var query by remember(page) { mutableStateOf("") }
    var kind by remember(page) { mutableStateOf<String?>(null) }
    var byTitle by remember(page) { mutableStateOf(false) }
    var menu by remember { mutableStateOf(false) }

    val wanted = folded(query.trim())
    val shown = all.filter { (kind == null || it.kind == kind) && (wanted.isEmpty() || folded(it.title + " " + it.subtitle).contains(wanted)) }
        .let { list -> if (byTitle) list.sortedBy { folded(it.title) } else list }
    val kinds = kindNames.filter { (k, _) -> all.any { it.kind == k } }
    val count = when {
        all.isEmpty() -> null
        songs.isEmpty() -> "${all.size} items"
        songs.size == 1 -> "1 recording"
        else -> "${songs.size} recordings"
    }

    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 170.dp)) {
        item {
            Column(Modifier.padding(horizontal = 20.dp, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Artwork(collection.artwork, 120.dp)
                    Column(Modifier.padding(start = 16.dp)) {
                        Text(collection.title, style = Forge.sectionTitle, color = Forge.text, maxLines = 3)
                        Text(listOfNotNull(categoryTitle(collection.category), count).joinToString(" · "), style = Forge.rowSub, color = Forge.secondary)
                    }
                }
                collection.summary?.takeIf { it.isNotBlank() }?.let { Text(it, style = Forge.rowSub, color = Forge.secondary) }
                if (songs.isNotEmpty()) Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                    Button({ Playback.play(songs, 0, collection.title) }, Modifier.weight(1f), colors = ButtonDefaults.buttonColors(containerColor = Forge.accent, contentColor = Color.Black), shape = CircleShape) {
                        Icon(Icons.Default.PlayArrow, null); Text("Play", fontWeight = FontWeight.Bold)
                    }
                    Button({ Playback.play(songs.shuffled(), 0, collection.title) }, Modifier.weight(1f), colors = ButtonDefaults.buttonColors(containerColor = Forge.elevated, contentColor = Forge.text), shape = CircleShape) {
                        Icon(Icons.Default.Shuffle, null); Text("Shuffle", fontWeight = FontWeight.Bold)
                    }
                    Box {
                        IconButton({ menu = true }) { Icon(Icons.Default.MoreHoriz, "More", tint = Forge.text) }
                        DropdownMenu(menu, { menu = false }, containerColor = Forge.elevated) {
                            DropdownMenuItem({ Text("Play next") }, { songs.asReversed().forEach { Playback.playNext(it) }; menu = false })
                            DropdownMenuItem({ Text("Add to queue") }, { songs.forEach { Playback.addToQueue(it) }; menu = false })
                            DropdownMenuItem({ Text("New playlist from these songs") }, { Model.newPlaylist(collection.title, songs); menu = false })
                            Model.library.playlists.forEach { p -> DropdownMenuItem({ Text("Add to ${p.name}") }, { songs.forEach { Model.add(it, p) }; menu = false }) }
                        }
                    }
                }
            }
        }
        if (page.failed) item { Text("This collection could not be loaded.", Modifier.padding(horizontal = 20.dp), color = Forge.secondary) }
        else if (all.isEmpty()) item { Text("This collection has nothing in it right now.", Modifier.padding(horizontal = 20.dp), color = Forge.secondary) }
        else {
            item {
                BasicTextField(query, { query = it }, singleLine = true, textStyle = Forge.rowTitle.copy(color = Forge.text), cursorBrush = SolidColor(Forge.accent),
                    modifier = Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 4.dp).clip(RoundedCornerShape(12.dp)).background(Forge.elevated).padding(12.dp),
                    decorationBox = { inner ->
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Icon(Icons.Default.Search, null, tint = Forge.secondary)
                            Box(Modifier.padding(start = 10.dp)) { if (query.isEmpty()) Text("Search in this collection", color = Forge.tertiary); inner() }
                        }
                    })
            }
            item {
                LazyRow(contentPadding = PaddingValues(horizontal = 20.dp, vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    if (kinds.size > 1) {
                        item { Pill("All", kind == null) { kind = null } }
                        items(kinds) { (k, name) -> Pill(name, kind == k) { kind = k } }
                    }
                    item { Pill(if (byTitle) "Title" else "Source order", false) { byTitle = !byTitle } }
                }
            }
            if (shown.isEmpty()) item { Text("Nothing in this collection matches.", Modifier.padding(20.dp), color = Forge.secondary) }
            else if (shown.all { it.kind == "track" } || shown.all { it.kind == "artist" }) {
                itemsIndexed(shown) { i, e -> EntryRow(shown, i, rank = if (e.kind == "track") all.indexOf(e) + 1 else null) }
            } else items(shown.chunked(2)) { pair ->
                Row(Modifier.padding(horizontal = 20.dp, vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                    pair.forEach { e ->
                        Column(Modifier.weight(1f).clickable { if (e.kind == "track") Playback.play(songs, songs.indexOf(e), collection.title) else Model.open(e) }) {
                            BoxWithConstraints { Artwork(e.artwork, maxWidth, e.kind == "artist") }
                            Text(e.title, Modifier.padding(top = 8.dp), maxLines = 1, overflow = TextOverflow.Ellipsis, style = Forge.rowTitle, color = Forge.text)
                            Text(cardLine(e), maxLines = 1, overflow = TextOverflow.Ellipsis, style = Forge.rowSub, color = Forge.secondary)
                        }
                    }
                    if (pair.size == 1) Spacer(Modifier.weight(1f))
                }
            }
        }
        if (page.related.isNotEmpty()) {
            item { Text("Related collections", Modifier.padding(20.dp, 24.dp, 20.dp, 8.dp), style = Forge.sectionTitle, color = Forge.text) }
            item {
                LazyRow(contentPadding = PaddingValues(horizontal = 20.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                    items(page.related) { r ->
                        Column(Modifier.width(150.dp).clickable { Model.openCollection(r, page.related + collection) }) {
                            Artwork(r.artwork, 150.dp)
                            Text(r.title, Modifier.padding(top = 8.dp), maxLines = 2, style = Forge.rowTitle, color = Forge.text)
                        }
                    }
                }
            }
        }
    }
}
