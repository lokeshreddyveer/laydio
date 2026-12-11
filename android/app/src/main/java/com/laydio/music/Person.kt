package com.laydio.music

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp

class PersonEntry(val id: String, val name: String, val kind: String, val detail: String, val image: String?)
class PersonShelf(val title: String, val total: Int, val entries: List<PersonEntry>)
class Person(val id: String, val name: String, val otherName: String?, val about: String?, val image: String?, val roles: List<Pair<String, String>>, val role: String, val shelves: List<PersonShelf>)

private val songKinds = setOf("recording", "track", "work")
private val peopleKinds = setOf("person", "group")

private val altered = Regex("\\b(cover|remix|karaoke|instrumental|lofi|slowed|reverb|mashup)\\b", RegexOption.IGNORE_CASE)

/** A playable song for a title the graph knows. Sources miss on "(From …)" tails and on a name added to the words, so both are dropped in turn. */
private fun findSong(title: String, who: String, done: (Entry?) -> Unit) {
    val plain = title.replace(Regex("\\s*[(\\[].*"), "").trim().ifEmpty { title }
    fun ask(queries: List<String>) {
        Engine.search(queries.first()) { tracks ->
            // Never a cover or a remix when the original is there, then this person's own recording, then the cleanest title: long titles are mostly re-uploads.
            val match = tracks.filter { it.title.contains(plain, ignoreCase = true) }
                .minByOrNull { (if (altered.containsMatchIn(it.title) && !altered.containsMatchIn(title)) 10_000 else 0) + (if (it.subtitle.contains(who, ignoreCase = true)) 0 else 1000) + it.title.length }
            when {
                match != null -> done(match)
                queries.size > 1 -> ask(queries.drop(1))
                else -> done(null)
            }
        }
    }
    ask(listOf("$plain $who", plain))
}

/** The person page of the iPhone app: who they are, one view per role, and their songs, albums, films and collaborators. */
@Composable
fun PersonScreen(name: String, close: () -> Unit, searchFor: (String) -> Unit) {
    // The people visited from this page, so Back returns through them. Each is a name and, once known, the engine's id.
    val trail = remember(name) { mutableStateListOf<Pair<String, String?>>(name to null) }
    val (who, id) = trail.last()
    var role by remember(trail.size, who) { mutableStateOf<String?>(null) }
    var person by remember(trail.size, who) { mutableStateOf<Person?>(null) }
    var asking by remember(trail.size, who) { mutableStateOf(true) }
    var message by remember(trail.size, who) { mutableStateOf<String?>(null) }
    LaunchedEffect(trail.size, who, role) {
        // What is already known first, then the full page, kept on the role the first answer showed so it does not jump under the finger.
        Engine.person(who, id, role, false) { known ->
            if (known != null) person = known
            Engine.person(who, known?.id ?: id, role ?: known?.role?.ifEmpty { null }, true) { full -> asking = false; if (full != null) person = full }
        }
    }
    val back = { if (trail.size > 1) { trail.removeAt(trail.lastIndex); Unit } else close() }
    val play = { song: PersonEntry ->
        message = "Finding ${song.name}…"
        findSong(song.name, who) { track ->
            if (track == null) message = "Nothing to play for ${song.name}."
            else { message = null; Playback.play(listOf(track), 0) }
        }
    }
    val tap = { entry: PersonEntry ->
        when (entry.kind) {
            in songKinds -> play(entry)
            in peopleKinds -> { trail.add(entry.name to entry.id); Unit }
            "language" -> {}
            else -> searchFor(entry.name)
        }
    }
    BackHandler(onBack = back)
    Column(Modifier.fillMaxSize().background(Forge.background).statusBarsPadding()) {
        IconButton(back, Modifier.padding(start = 4.dp, top = 8.dp)) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back", tint = Forge.text) }
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 90.dp)) {
            item {
                Column(Modifier.fillMaxWidth().padding(horizontal = 20.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    Artwork(person?.image, 160.dp, round = true)
                    Text(person?.name ?: who, Modifier.padding(top = 12.dp), style = Forge.sectionTitle, color = Forge.text, textAlign = TextAlign.Center)
                    person?.otherName?.let { Text(it, color = Forge.secondary) }
                    person?.about?.let { Text(it, Modifier.padding(top = 8.dp), color = Forge.secondary, style = Forge.rowSub, textAlign = TextAlign.Center, maxLines = 5, overflow = TextOverflow.Ellipsis) }
                }
            }
            person?.takeIf { it.roles.size > 1 }?.let { p ->
                item {
                    Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        p.roles.forEach { (key, title) -> FilterChip(p.role == key, { role = key; asking = true }, { Text(title) }) }
                    }
                }
            }
            if (asking) item { LinearProgressIndicator(Modifier.fillMaxWidth().padding(top = 8.dp)) }
            message?.let { item { Text(it, Modifier.padding(horizontal = 20.dp, vertical = 8.dp), color = Forge.accent, style = Forge.rowSub) } }
            person?.shelves?.forEach { shelf ->
                item { Text(shelf.title, Modifier.padding(start = 20.dp, top = 20.dp, bottom = 8.dp), style = Forge.sectionTitle, color = Forge.text) }
                if (shelf.entries.all { it.kind in songKinds }) items(shelf.entries.take(10)) { song ->
                    Row(Modifier.fillMaxWidth().clickable { tap(song) }.padding(horizontal = 20.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                        Artwork(song.image)
                        Column(Modifier.weight(1f).padding(horizontal = 12.dp)) {
                            Text(song.name, style = Forge.rowTitle, color = Forge.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            if (song.detail.isNotEmpty()) Text(song.detail, style = Forge.rowSub, color = Forge.secondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        }
                        Icon(Icons.Default.PlayArrow, "Play", tint = Forge.secondary)
                    }
                } else item {
                    LazyRow(contentPadding = PaddingValues(horizontal = 20.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                        items(shelf.entries) { e ->
                            Column(Modifier.width(120.dp).clickable { tap(e) }) {
                                Artwork(e.image, 120.dp, round = e.kind in peopleKinds)
                                Text(e.name, Modifier.padding(top = 6.dp), style = Forge.rowSub, color = Forge.text, maxLines = 2, overflow = TextOverflow.Ellipsis)
                                if (e.detail.isNotEmpty()) Text(e.detail, style = Forge.rowSub, color = Forge.secondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            }
                        }
                    }
                }
            }
            if (!asking && person?.shelves.isNullOrEmpty()) item {
                Column(Modifier.fillMaxWidth().padding(20.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    Text("Nothing more to show yet", color = Forge.text)
                    TextButton({ searchFor(who) }) { Text("Search for $who") }
                }
            }
        }
    }
}
