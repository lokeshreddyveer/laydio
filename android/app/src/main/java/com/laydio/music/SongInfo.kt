package com.laydio.music

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import org.json.JSONObject

class CreditList(val title: String, val people: List<Pair<String, String>>)
class SongCredits(val lists: List<CreditList>, val film: String?, val album: String?, val sources: List<String>)

/** The song page: its cover and who made it, as the shared engine reads it. What is already known shows at once; the outside sources add to it. */
@Composable
fun SongInfoScreen(track: Entry, close: () -> Unit, open: (Visit) -> Unit) {
    var credits by remember(track.key) { mutableStateOf<SongCredits?>(null) }
    var asking by remember(track.key) { mutableStateOf(true) }
    LaunchedEffect(track.key) {
        Engine.credits(track, false) { first -> if (first != null && credits == null) credits = first }
        Engine.credits(track, true) { full -> asking = false; if (full != null) credits = full }
    }
    BackHandler(onBack = close)
    Column(Modifier.fillMaxSize().background(Forge.background).statusBarsPadding()) {
        IconButton(close, Modifier.padding(start = 4.dp, top = 8.dp)) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back", tint = Forge.text) }
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 80.dp)) {
            item {
                Column(Modifier.fillMaxWidth().padding(20.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    Artwork(track.artwork, 200.dp)
                    Text(track.title, Modifier.padding(top = 14.dp), style = Forge.sectionTitle, color = Forge.text)
                    Text(track.subtitle, color = Forge.secondary)
                    credits?.film?.let { Text("From the film $it", Modifier.clickable { open(Visit(it, film = true)) }.padding(top = 8.dp), color = Forge.accent, style = Forge.rowSub) }
                    credits?.album?.let { Text("On $it", Modifier.padding(top = 4.dp), color = Forge.secondary, style = Forge.rowSub) }
                }
            }
            if (asking) item { LinearProgressIndicator(Modifier.fillMaxWidth()) }
            credits?.lists?.forEach { list ->
                item { Text(list.title, Modifier.padding(start = 20.dp, top = 18.dp, bottom = 6.dp), style = Forge.rowSub, color = Forge.accent) }
                items(list.people) { (name, role) ->
                    Column(Modifier.fillMaxWidth().clickable { open(Visit(name)) }.padding(horizontal = 20.dp, vertical = 8.dp)) {
                        Text(name, style = Forge.rowTitle, color = Forge.text)
                        Text(role.replaceFirstChar { it.uppercase() }, style = Forge.rowSub, color = Forge.secondary)
                    }
                }
            }
            if (!asking && credits?.lists.isNullOrEmpty()) item { Text("Not credited in the sources we checked.", Modifier.padding(20.dp), color = Forge.secondary) }
        }
    }
}
