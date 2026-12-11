package com.laydio.music

import android.content.Context
import android.content.SharedPreferences
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import org.json.JSONArray
import org.json.JSONObject

/** The first-run setup, as on iPhone: a welcome page, then languages, genres and artists, every step skippable. */
object Setup {
    private var prefs: SharedPreferences? = null
    var showing by mutableStateOf(false)
    var welcome by mutableStateOf(false)

    fun init(context: Context) {
        if (prefs != null) return
        val p = context.getSharedPreferences("setup", Context.MODE_PRIVATE)
        prefs = p
        if (!p.getBoolean("done", false)) Engine.taste("get", JSONObject()) { if (it?.optBoolean("offer") == true) { welcome = true; showing = true } }
    }

    /** "Set up again" from Settings opens the steps without the welcome. */
    fun open() { welcome = false; showing = true }

    fun close() {
        showing = false
        prefs?.edit()?.putBoolean("done", true)?.apply()
    }
}

private val shuffleModes = listOf(
    Triple("smart", "Smart shuffle order", "Spreads songs of the same artist, album and language evenly, plays songs you have not heard lately first and leans a little towards your favourites."),
    Triple("random", "True random", "Every order is equally likely, so an artist can come up several times in a row."),
    Triple("smartSuggest", "Smart Shuffle with suggestions", "Your own songs in a smart order, with a recommended song after every few of them. Suggestions are marked and you can remove each one."),
)

private fun JSONArray?.strings() = if (this == null) emptyList() else (0 until length()).map { getString(it) }
private fun JSONArray?.objects() = if (this == null) emptyList() else (0 until length()).map { getJSONObject(it) }

private val steps = listOf(
    "Your languages" to "Which languages do you listen to? Pick any number, or none.",
    "Your sound" to "Which kinds of music do you like?",
    "Your artists" to "Pick artists you like. You can add one that is not listed.",
    "How it plays" to "How songs join, and how Shuffle orders them.",
    "Almost there" to "You can change all of this later in Settings.",
)

@Composable
fun SetupScreen() {
    var started by remember { mutableStateOf(!Setup.welcome) }
    BackHandler { Setup.close() }
    Box(Modifier.fillMaxSize().background(Color.Black).clickable(enabled = false) {}.statusBarsPadding().navigationBarsPadding()) {
        if (!started) Welcome { started = true } else Steps()
    }
}

@Composable
private fun Welcome(start: () -> Unit) {
    Column(Modifier.fillMaxSize().padding(horizontal = 32.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Spacer(Modifier.weight(1f))
        Text("laydio", fontSize = 58.sp, fontWeight = FontWeight.Bold, fontFamily = FontFamily.Serif, color = Forge.text)
        Text("Music, podcasts and radio in every language you love.", Modifier.padding(top = 6.dp), color = Forge.secondary, fontSize = 20.sp, textAlign = TextAlign.Center)
        Column(Modifier.padding(top = 28.dp), verticalArrangement = Arrangement.spacedBy(18.dp)) {
            Promise(Icons.Default.Public, "Every language", "Tell it what you listen to; suggestions follow.")
            Promise(Icons.Default.GraphicEq, "Radio that follows you", "Stations built from the songs and artists you like.")
            Promise(Icons.Default.Lock, "Private by design", "Your taste stays on this device.")
        }
        Spacer(Modifier.weight(1f))
        Button(start, Modifier.fillMaxWidth().height(54.dp), colors = ButtonDefaults.buttonColors(containerColor = Forge.text, contentColor = Color.Black), shape = CircleShape) {
            Text("Get Started", fontWeight = FontWeight.SemiBold, fontSize = 17.sp)
        }
        TextButton({ Setup.close() }) { Text("Not Now", color = Forge.secondary) }
        Text("You can change everything later in Settings. Nothing is required to start listening.", Modifier.padding(bottom = 20.dp), color = Forge.tertiary, fontSize = 13.sp, textAlign = TextAlign.Center)
    }
}

@Composable
private fun Promise(icon: androidx.compose.ui.graphics.vector.ImageVector, title: String, detail: String) {
    Row(Modifier.fillMaxWidth()) {
        Icon(icon, null, Modifier.padding(end = 14.dp), tint = Color(0xFFCFEAFF))
        Column {
            Text(title, fontWeight = FontWeight.SemiBold, color = Forge.text)
            Text(detail, style = Forge.rowSub, color = Forge.secondary)
        }
    }
}

@Composable
private fun Choice(title: String, detail: String, on: Boolean, change: (Boolean) -> Unit) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f).padding(end = 10.dp)) {
            Text(title, color = Forge.text, style = Forge.rowTitle)
            Text(detail, style = Forge.rowSub, color = Forge.secondary)
        }
        Switch(on, change, colors = SwitchDefaults.colors(checkedTrackColor = Forge.accent))
    }
}

@OptIn(ExperimentalLayoutApi::class, ExperimentalFoundationApi::class)
@Composable
private fun Steps() {
    var options by remember { mutableStateOf<JSONObject?>(null) }
    var step by remember { mutableIntStateOf(0) }
    val languages = remember { mutableStateListOf<String>() }
    val liked = remember { mutableStateListOf<String>() }
    val loved = remember { mutableStateListOf<String>() }
    val disliked = remember { mutableStateListOf<String>() }
    val artists = remember { mutableStateListOf<JSONObject>() }
    var languageQuery by remember { mutableStateOf("") }
    var allLanguages by remember { mutableStateOf(false) }
    var artistQuery by remember { mutableStateOf("") }
    var offered by remember { mutableStateOf<List<JSONObject>?>(null) }
    var shuffle by remember { mutableStateOf("smart") }
    var autoplay by remember { mutableStateOf(true) }
    var crossfade by remember { mutableIntStateOf(0) }
    // Only what was changed here is written back.
    var before by remember { mutableStateOf<JSONObject?>(null) }

    LaunchedEffect(Unit) {
        Engine.settings("get") { s, _ ->
            if (s == null) return@settings
            before = s; shuffle = s.optString("shuffleMode", "smart"); autoplay = s.optBoolean("autoplay", true); crossfade = s.optInt("crossfade")
        }
        Engine.taste("get", JSONObject()) { o ->
            val p = o?.optJSONObject("prefs") ?: return@taste
            languages.addAll(p.optJSONArray("languages").strings())
            liked.addAll(p.optJSONArray("genres").strings())
            loved.addAll(p.optJSONArray("lovedGenres").strings())
            disliked.addAll(p.optJSONArray("dislikedGenres").strings())
            artists.addAll(p.optJSONArray("artists").objects())
            options = o
        }
    }
    fun chosen() = JSONObject().put("languages", JSONArray(languages.toList())).put("genres", JSONArray(liked.toList())).put("lovedGenres", JSONArray(loved.toList()))
        .put("dislikedGenres", JSONArray(disliked.toList())).put("artists", JSONArray(artists.toList()))

    LaunchedEffect(step, artistQuery) {
        if (step != 2) return@LaunchedEffect
        offered = null
        if (artistQuery.isNotEmpty()) kotlinx.coroutines.delay(300)
        val asked = artistQuery
        Engine.tasteArtists(JSONObject().put("query", asked).put("taste", chosen())) { if (asked == artistQuery) offered = it }
    }

    val o = options ?: return LinearProgressIndicator(Modifier.fillMaxWidth())
    Column(Modifier.fillMaxSize().padding(horizontal = 20.dp)) {
        Row(Modifier.fillMaxWidth().padding(top = 6.dp), horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
            steps.indices.forEach { i -> Box(Modifier.weight(1f).height(3.dp).clip(CircleShape).background(if (i <= step) Forge.text else Forge.text.copy(alpha = 0.16f))) }
            TextButton({ Setup.close() }) { Text("Skip", color = Forge.secondary) }
        }
        Text(steps[step].first, Modifier.padding(top = 16.dp), style = Forge.pageTitle, color = Forge.text)
        Text(steps[step].second, Modifier.padding(top = 6.dp), color = Forge.secondary)
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(vertical = 16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            when (step) {
                0 -> {
                    OutlinedTextField(languageQuery, { languageQuery = it }, Modifier.fillMaxWidth(), label = { Text("Find a language") }, singleLine = true)
                    val all = o.getJSONArray("languages").objects().map { it.getString("id") to it.getString("name") }
                    val q = languageQuery.trim()
                    // The picked ones first, then the common ones, or every match for what was typed.
                    val shown = when {
                        q.isNotEmpty() -> all.filter { it.second.contains(q, true) }
                        else -> (all.filter { it.first in languages } + if (allLanguages) all else all.take(14)).distinct()
                    }
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        shown.forEach { (id, name) ->
                            val on = id in languages
                            Text(if (on) "✓ $name" else name, Modifier.clip(CircleShape).background(if (on) Forge.text else Forge.elevated).clickable { if (on) languages.remove(id) else languages.add(id) }.padding(horizontal = 16.dp, vertical = 11.dp),
                                color = if (on) Color.Black else Forge.text)
                        }
                    }
                    if (q.isEmpty() && all.size > 14) TextButton({ allLanguages = !allLanguages }) { Text(if (allLanguages) "Show fewer languages" else "Show all ${all.size} languages", color = Forge.accent) }
                    else if (shown.isEmpty()) Text("No language matches that.", color = Forge.secondary)
                }
                1 -> {
                    Text("Tap to like, double-tap to love, press and hold for not for me.", style = Forge.rowSub, color = Forge.tertiary)
                    // Each action replaces the genre's earlier state; doing the same one again clears it.
                    fun set(g: String, state: Int) {
                        val now = if (g in loved) 2 else if (g in liked) 1 else if (g in disliked) 3 else 0
                        liked.remove(g); loved.remove(g); disliked.remove(g)
                        when {
                            state == 1 && (now == 0 || now == 3) -> liked.add(g)
                            state == 2 && now != 2 -> { liked.add(g); loved.add(g) }
                            state == 3 && now != 3 -> disliked.add(g)
                        }
                    }
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        o.getJSONArray("genres").strings().forEach { g ->
                            val fill = when (g) { in loved -> Forge.accent.copy(alpha = 0.55f); in liked -> Forge.accent.copy(alpha = 0.28f); in disliked -> Color(0x33FF453A); else -> Forge.elevated }
                            Text(when (g) { in loved -> "♥ $g"; in disliked -> "⊘ $g"; else -> g },
                                Modifier.clip(CircleShape).background(fill).combinedClickable(onClick = { set(g, 1) }, onDoubleClick = { set(g, 2) }, onLongClick = { set(g, 3) }).padding(horizontal = 16.dp, vertical = 11.dp),
                                color = Forge.text, textDecoration = if (g in disliked) TextDecoration.LineThrough else null)
                        }
                    }
                }
                2 -> {
                    OutlinedTextField(artistQuery, { artistQuery = it }, Modifier.fillMaxWidth(), label = { Text("Add an artist") }, singleLine = true)
                    fun key(a: JSONObject) = a.optString("providerID") + ":" + a.optString("id")
                    val found = offered.orEmpty()
                    val list = if (artistQuery.trim().length >= 2) found else (artists + found).distinctBy(::key)
                    if (offered == null) LinearProgressIndicator(Modifier.fillMaxWidth())
                    else if (list.isEmpty()) Text("No suggestions yet. Search for an artist above, or continue.", color = Forge.secondary)
                    list.forEach { a ->
                        val on = artists.any { key(it) == key(a) }
                        Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(if (on) Forge.accent.copy(alpha = 0.18f) else Forge.elevated)
                            .clickable { if (on) artists.removeAll { key(it) == key(a) } else artists.add(a) }.padding(10.dp), verticalAlignment = Alignment.CenterVertically) {
                            Artwork(a.optJSONArray("thumbnails")?.optJSONObject(0)?.optString("url"), 40.dp, true)
                            Text(a.optString("name"), Modifier.weight(1f).padding(horizontal = 12.dp), color = Forge.text, style = Forge.rowTitle)
                            if (on) Icon(Icons.Default.CheckCircle, "Picked", tint = Forge.accent)
                        }
                    }
                }
                3 -> {
                    Text("Shuffle", style = Forge.sectionTitle, color = Forge.text)
                    shuffleModes.forEach { (id, name, detail) ->
                        val on = shuffle == id
                        Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(if (on) Forge.accent.copy(alpha = 0.16f) else Forge.elevated).clickable { shuffle = id }.padding(12.dp), verticalAlignment = Alignment.CenterVertically) {
                            Column(Modifier.weight(1f).padding(end = 10.dp)) {
                                Text(name, color = Forge.text, style = Forge.rowTitle)
                                Text(detail, style = Forge.rowSub, color = Forge.secondary)
                            }
                            if (on) Icon(Icons.Default.CheckCircle, "Chosen", tint = Forge.accent)
                        }
                    }
                    Text("Playback", Modifier.padding(top = 12.dp), style = Forge.sectionTitle, color = Forge.text)
                    Choice("Autoplay", "Keeps similar music coming when the queue runs low.", autoplay) { autoplay = it }
                    Choice("Crossfade", "Songs flow into each other without a gap.", crossfade > 0) { crossfade = if (it) 5 else 0 }
                    if (crossfade > 0) Row(verticalAlignment = Alignment.CenterVertically) {
                        Slider(crossfade.toFloat(), { crossfade = Math.round(it) }, Modifier.weight(1f), valueRange = 1f..10f, steps = 8)
                        Text("$crossfade s", Modifier.padding(start = 12.dp), color = Forge.secondary)
                    }
                }
                else -> {
                    val parts = listOfNotNull(
                        languages.size.takeIf { it > 0 }?.let { if (it == 1) "1 language" else "$it languages" },
                        liked.size.takeIf { it > 0 }?.let { if (it == 1) "1 genre" else "$it genres" },
                        artists.size.takeIf { it > 0 }?.let { if (it == 1) "1 artist" else "$it artists" },
                        disliked.size.takeIf { it > 0 }?.let { if (it == 1) "1 genre not for me" else "$it genres not for me" })
                    Text(if (parts.isEmpty()) "You have not picked anything. Music will learn from what you play."
                         else "Done saves: ${parts.joinToString(", ")}. They shape Radio, and you can change them any time in Settings.", color = Forge.secondary)
                    Text("Last.fm and ListenBrainz can be connected in Settings, under Accounts and Scrobbling.", color = Forge.secondary)
                }
            }
        }
        Row(Modifier.fillMaxWidth().padding(bottom = 12.dp), horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
            if (step > 0) IconButton({ step-- }, Modifier.size(52.dp).clip(CircleShape).background(Forge.elevated)) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back", tint = Forge.text) }
            Button({
                if (step < steps.lastIndex) step++
                else {
                    before?.let { was ->
                        val written = { _: JSONObject?, _: String? -> Playback.refresh() }
                        if (shuffle != was.optString("shuffleMode")) Engine.settings("shuffleMode", JSONObject().put("mode", shuffle), written)
                        if (autoplay != was.optBoolean("autoplay")) Engine.settings("autoplay", JSONObject().put("flag", autoplay), written)
                        if (crossfade != was.optInt("crossfade")) Engine.settings("crossfade", JSONObject().put("to", crossfade), written)
                    }
                    Engine.taste("save", JSONObject().put("taste", chosen())) { Setup.close(); Model.home = null; Model.loadHome() }
                }
            }, Modifier.weight(1f).height(52.dp), colors = ButtonDefaults.buttonColors(containerColor = Forge.text, contentColor = Color.Black), shape = CircleShape) {
                Text(if (step == steps.lastIndex) "Start listening" else "Continue", fontWeight = FontWeight.SemiBold)
            }
        }
    }
}
