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
class Person(val id: String, val name: String, val otherName: String?, val about: String?, val image: String?, val roles: List<Pair<String, String>>, val role: String, val shelves: List<PersonShelf>, val artist: Entry? = null)

private val songKinds = setOf("recording", "track", "work")
private val peopleKinds = setOf("person", "group")
private val filmKinds = setOf("film", "series")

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

class Visit(val name: String, val id: String? = null, val film: Boolean = false)

/**
 * The person and film pages of the iPhone app. A person: who they are, one view per role, their songs, albums, films and collaborators.
 * A film: its songs, soundtracks, cast and crew.
 */
@Composable
fun PersonScreen(start: Visit, close: () -> Unit, searchFor: (String) -> Unit) {
    // The pages visited from this one, so Back returns through them.
    val trail = remember(start) { mutableStateListOf(start) }
    val visit = trail.last()
    val who = visit.name
    val id = visit.id
    var role by remember(trail.size, who) { mutableStateOf<String?>(null) }
    var person by remember(trail.size, who) { mutableStateOf<Person?>(null) }
    var asking by remember(trail.size, who) { mutableStateOf(true) }
    var message by remember(trail.size, who) { mutableStateOf<String?>(null) }
    LaunchedEffect(trail.size, who, role) {
        // What is already known first, then the full page, kept on the role the first answer showed so it does not jump under the finger.
        Engine.page(visit.film, who, id, role, false) { known ->
            if (known != null) person = known
            Engine.page(visit.film, who, known?.id ?: id, role ?: known?.role?.ifEmpty { null }, true) { full -> asking = false; if (full != null) person = full }
        }
    }
    val back = { if (trail.size > 1) { trail.removeAt(trail.lastIndex); Unit } else close() }
    val play = { song: PersonEntry ->
        message = "Finding ${song.name}…"
        // On a film page the singer finds the song better than the film's name does.
        findSong(song.name, if (visit.film) song.detail.substringBefore(",").ifEmpty { who } else who) { track ->
            if (track == null) message = "Nothing to play for ${song.name}."
            else { message = null; Playback.play(listOf(track), 0) }
        }
    }
    val tap = { entry: PersonEntry ->
        when (entry.kind) {
            in songKinds -> play(entry)
            in peopleKinds -> { trail.add(Visit(entry.name, entry.id)); Unit }
            in filmKinds -> { trail.add(Visit(entry.name, entry.id, film = true)); Unit }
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
                    Artwork(person?.image, 160.dp, round = !visit.film)
                    Text(person?.name ?: who, Modifier.padding(top = 12.dp), style = Forge.sectionTitle, color = Forge.text, textAlign = TextAlign.Center)
                    person?.otherName?.let { Text(it, color = Forge.secondary) }
                    person?.about?.let { Text(it, Modifier.padding(top = 8.dp), color = Forge.secondary, style = Forge.rowSub, textAlign = TextAlign.Center, maxLines = 5, overflow = TextOverflow.Ellipsis) }
                    person?.artist?.let { artist ->
                        val following = Model.library.artists.any { it.key == artist.key }
                        Row(Modifier.padding(top = 12.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            Button({ close(); Model.open(artist) }, colors = ButtonDefaults.buttonColors(containerColor = Forge.accent, contentColor = androidx.compose.ui.graphics.Color.Black)) { Text("Songs and albums") }
                            OutlinedButton({ Model.keep(artist) }) { Text(if (following) "Following" else "Follow", color = Forge.text) }
                        }
                    }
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
                                // Cards the graph has no picture for are looked up as they come on screen.
                                var found by remember(e.id) { mutableStateOf<String?>(null) }
                                if (e.image == null) LaunchedEffect(e.id) { Engine.picture(e.id, e.name) { found = it } }
                                Artwork(e.image ?: found, 120.dp, round = e.kind in peopleKinds)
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
