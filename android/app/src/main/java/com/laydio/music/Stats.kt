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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp

class ListeningStats(val seconds: Long, val plays: Int, val songs: Int, val artists: Int, val streak: Int, val bestStreak: Int,
                     val topSongs: List<Pair<Entry, Int>>, val topArtists: List<Pair<String, Int>>)

private val ranges = listOf("week" to "7 days", "month" to "30 days", "year" to "12 months", "all" to "All time")

/** What has been played on this phone, counted by the same rules as on iPhone. */
@Composable
fun StatsScreen() {
    var range by remember { mutableIntStateOf(1) }
    var stats by remember { mutableStateOf<ListeningStats?>(null) }
    LaunchedEffect(range) { stats = null; Engine.stats(ranges[range].first) { stats = it } }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 170.dp)) {
        item {
            LazyRow(contentPadding = PaddingValues(horizontal = 20.dp, vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                itemsIndexed(ranges) { i, r ->
                    Text(r.second, Modifier.clip(RoundedCornerShape(20.dp)).background(if (range == i) Forge.accent else Forge.elevated).clickable { range = i }.padding(horizontal = 14.dp, vertical = 8.dp),
                        color = if (range == i) Color.Black else Forge.text, fontWeight = FontWeight.SemiBold)
                }
            }
        }
        val s = stats ?: run { item { LinearProgressIndicator(Modifier.fillMaxWidth()) }; return@LazyColumn }
        if (s.plays == 0) { item { Text("Nothing played in this time yet.", Modifier.padding(24.dp), color = Forge.secondary) }; return@LazyColumn }
        item {
            val minutes = s.seconds / 60
            Column(Modifier.padding(horizontal = 20.dp, vertical = 12.dp)) {
                Text(if (minutes >= 60) "${minutes / 60} h ${minutes % 60} min" else "$minutes min", style = Forge.pageTitle, color = Forge.accent)
                Text("listened · ${count(s.plays, "play")} · ${count(s.songs, "song")} · ${count(s.artists, "artist")}", color = Forge.secondary, style = Forge.rowSub)
                Text("Streak: ${count(s.streak, "day")} · best ${count(s.bestStreak, "day")}", Modifier.padding(top = 4.dp), color = Forge.secondary, style = Forge.rowSub)
            }
        }
        if (s.topArtists.isNotEmpty()) item { Text("Top artists", Modifier.padding(20.dp, 16.dp, 20.dp, 8.dp), style = Forge.sectionTitle, color = Forge.text) }
        itemsIndexed(s.topArtists) { i, (name, plays) ->
            Row(Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                Text("${i + 1}", Modifier.width(30.dp), color = Forge.secondary)
                Text(name, Modifier.weight(1f), maxLines = 1, overflow = TextOverflow.Ellipsis, style = Forge.rowTitle, color = Forge.text)
                Text(count(plays, "play"), color = Forge.secondary, style = Forge.rowSub)
            }
        }
        if (s.topSongs.isNotEmpty()) item { Text("Top songs", Modifier.padding(20.dp, 16.dp, 20.dp, 8.dp), style = Forge.sectionTitle, color = Forge.text) }
        val songs = s.topSongs.map { it.first }
        itemsIndexed(songs) { i, _ -> EntryRow(songs, i, rank = i + 1) }
    }
}

private fun count(n: Int, word: String) = if (n == 1) "1 $word" else "$n ${word}s"
