package com.laydio.music

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import org.json.JSONObject

private val tabs = listOf("Discover", "Charts", "Browse", "Worldwide")
internal val countries = listOf("us" to "United States", "in" to "India", "gb" to "United Kingdom", "br" to "Brazil", "mx" to "Mexico", "de" to "Germany", "fr" to "France",
    "jp" to "Japan", "kr" to "South Korea", "id" to "Indonesia", "es" to "Spain", "it" to "Italy", "ca" to "Canada", "au" to "Australia", "tr" to "Turkey",
    "ng" to "Nigeria", "za" to "South Africa", "ar" to "Argentina", "sa" to "Saudi Arabia", "ph" to "Philippines")
private val genres = listOf("Pop", "Hip-Hop", "Rock", "Electronic", "R&B", "Latin", "Country", "Jazz", "Classical", "Metal", "Indie", "Dance", "Reggae", "Folk", "Blues", "Soul", "K-Pop", "Bollywood", "Afrobeats", "Lo-fi")
private val tints = listOf(0xFFFF6A1A, 0xFF3FA9FF, 0xFFB5C432, 0xFFE5334B, 0xFFBD93F9, 0xFF22E6F2, 0xFFFBBF24, 0xFF34D399)

/** Explore as on iPhone: Discover, Charts, Browse and Worldwide, all reading the shared engine. */
@Composable
fun ExploreScreen(openSearch: (String) -> Unit) {
    var tab by remember { mutableIntStateOf(0) }
    var region by remember { mutableStateOf("us") }
    Column {
        LazyRow(contentPadding = PaddingValues(horizontal = 20.dp), horizontalArrangement = Arrangement.spacedBy(24.dp)) {
            itemsIndexed(tabs) { i, name ->
                Column(Modifier.clickable { tab = i }.padding(vertical = 10.dp)) {
                    Text(name, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold, color = if (tab == i) Forge.text else Forge.secondary)
                    Box(Modifier.padding(top = 6.dp).height(3.dp).width(if (tab == i) 28.dp else 0.dp).background(Forge.accent))
                }
            }
        }
        when (tab) {
            0 -> Discover()
            1 -> Chart(region, countries.first { it.first == region }.second, onRegion = { region = it })
            2 -> Browse(openSearch)
            else -> Places { region = it; tab = 1 }
        }
    }
}

@Composable
private fun Discover() {
    val home = Model.home ?: return LinearProgressIndicator(Modifier.fillMaxWidth())
    val ranked = home.firstOrNull { it.title.startsWith("Trending now") && it.items.all { i -> i.kind == "track" } }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 170.dp)) {
        val shelves = home.filter { it !== ranked && it.items.any { i -> i.kind != "track" } }
        if (shelves.isNotEmpty()) {
            item { Text("Featured collections", Modifier.padding(20.dp, 20.dp, 20.dp, 12.dp), style = Forge.sectionTitle, color = Forge.text) }
            item {
                LazyRow(contentPadding = PaddingValues(horizontal = 20.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                    val tiles = shelves.flatMap { it.items }.filter { it.kind != "track" }
                    itemsIndexed(tiles) { i, e ->
                        Box(Modifier.width(250.dp).height(150.dp).clip(RoundedCornerShape(16.dp)).clickable { Model.open(e) }) {
                            Artwork(e.artwork, 250.dp)
                            Box(Modifier.matchParentSize().background(Brush.verticalGradient(listOf(Color.Transparent, Color.Black.copy(alpha = 0.75f)))))
                            Text(e.title, Modifier.align(Alignment.BottomStart).padding(14.dp), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, color = Color.White, maxLines = 2)
                        }
                    }
                }
            }
        }
        if (ranked != null) {
            item { Text("Trending now", Modifier.padding(20.dp, 24.dp, 20.dp, 8.dp), style = Forge.sectionTitle, color = Forge.text) }
            itemsIndexed(ranked.items) { i, _ -> EntryRow(ranked.items, i, rank = i + 1) }
        }
    }
}

@Composable
private fun Chart(region: String, name: String, onRegion: (String) -> Unit) {
    var kind by remember { mutableIntStateOf(0) }
    var rows by remember { mutableStateOf<List<Entry>?>(null) }
    var failed by remember { mutableStateOf(false) }
    val types = listOf("songs", "albums", "artists")
    LaunchedEffect(region, kind) {
        rows = null; failed = false
        Engine.items("explore.chart", JSONObject().put("name", region).put("mode", types[kind])) { rows = it.orEmpty(); failed = it == null }
    }
    Column {
        LazyRow(contentPadding = PaddingValues(horizontal = 20.dp, vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            itemsIndexed(types) { i, t ->
                Text(t.replaceFirstChar { it.uppercase() }, Modifier.clip(RoundedCornerShape(20.dp)).background(if (kind == i) Forge.accent else Forge.elevated).clickable { kind = i }.padding(horizontal = 14.dp, vertical = 8.dp),
                    color = if (kind == i) Color.Black else Forge.text, fontWeight = FontWeight.SemiBold)
            }
        }
        Text("Top in $name", Modifier.padding(20.dp, 8.dp), style = Forge.sectionTitle, color = Forge.text)
        val list = rows ?: return@Column LinearProgressIndicator(Modifier.fillMaxWidth())
        if (list.isEmpty()) Text(if (failed) "This chart could not be reached." else "Nothing on this chart.", Modifier.padding(24.dp), color = Forge.secondary)
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 170.dp)) { itemsIndexed(list) { i, _ -> EntryRow(list, i, rank = i + 1) } }
    }
}

/** The iPhone's category names (`ExploreCollectionCategory`). */
internal fun categoryTitle(raw: String) = when (raw) {
    "popular" -> "Popular playlists"; "releasedByDate" -> "Released"; "newAlbums" -> "New albums"; "newSingles" -> "New singles"; "newEPs" -> "New EPs"
    "newSoundtracks" -> "New soundtracks"; "upcoming" -> "Upcoming releases"; "fromArtists" -> "From artists"; "reissues" -> "Reissues and editions"
    "topArtists" -> "Top artists"; "mostListened" -> "Most listened"; "onTheCharts" -> "On the charts"; "themed" -> "Themed mixes"; "cultures" -> "Music cultures"
    "classicalTraditional" -> "Classical and traditional"; "independent" -> "Independent music"; "seasonal" -> "Seasonal and special"
    else -> raw.replaceFirstChar { it.uppercase() }
}

/** Browse as on iPhone: the sources' featured collections, grouped by category (genres, moods, activities, eras, languages...). */
@Composable
private fun Browse(openSearch: (String) -> Unit) {
    var all by remember { mutableStateOf<List<Collection>?>(null) }
    var failed by remember { mutableStateOf(false) }
    var pick by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(Unit) { Engine.collections { all = it.orEmpty(); failed = it == null } }
    val list = all
    if (list == null) return LinearProgressIndicator(Modifier.fillMaxWidth())
    if (list.isEmpty()) {
        Text(if (failed) "Collections could not be reached." else "No collections right now.", Modifier.padding(24.dp), color = Forge.secondary)
        return
    }
    val categories = list.map { it.category }.distinct()
    val shown = pick ?: categories.first()
    Column {
        LazyRow(contentPadding = PaddingValues(horizontal = 20.dp, vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            itemsIndexed(categories) { _, c ->
                Text(categoryTitle(c), Modifier.clip(RoundedCornerShape(20.dp)).background(if (shown == c) Forge.accent else Forge.elevated).clickable { pick = c }.padding(horizontal = 14.dp, vertical = 8.dp),
                    color = if (shown == c) Color.Black else Forge.text, fontWeight = FontWeight.SemiBold)
            }
        }
        val rows = list.filter { it.category == shown }
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(20.dp, 8.dp, 20.dp, 170.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            itemsIndexed(rows.chunked(2)) { row, pair ->
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    pair.forEachIndexed { col, c ->
                        val tint = Color(tints[(row * 2 + col) % tints.size])
                        Box(Modifier.weight(1f).height(110.dp).clip(RoundedCornerShape(14.dp)).background(Brush.linearGradient(listOf(tint.copy(alpha = 0.85f), tint.copy(alpha = 0.35f)))).clickable { Model.openCollection(c, list) }) {
                            if (c.artwork != null) BoxWithConstraints(Modifier.matchParentSize()) { Artwork(c.artwork, maxWidth) }
                            Box(Modifier.matchParentSize().background(Brush.verticalGradient(listOf(Color.Transparent, Color.Black.copy(alpha = 0.7f)))))
                            Text(c.title, Modifier.align(Alignment.BottomStart).padding(12.dp), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.ExtraBold, color = Color.White, maxLines = 2)
                        }
                    }
                    if (pair.size == 1) Spacer(Modifier.weight(1f))
                }
            }
        }
    }
}

@Composable
private fun Places(pick: (String) -> Unit) {
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 170.dp)) {
        itemsIndexed(countries) { _, (code, name) ->
            Row(Modifier.fillMaxWidth().clickable { pick(code) }.padding(horizontal = 20.dp, vertical = 16.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(name, Modifier.weight(1f), style = Forge.rowTitle, color = Forge.text)
                Text(code.uppercase(), color = Forge.secondary)
            }
        }
    }
}
