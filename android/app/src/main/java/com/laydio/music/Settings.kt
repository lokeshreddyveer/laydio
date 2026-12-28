package com.laydio.music

import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import kotlin.concurrent.thread
import org.json.JSONObject

/** Settings as on iPhone: grouped rows, every one bound to what the shared engine really keeps. */
@Composable
fun SettingsScreen(equalizer: () -> Unit, sources: () -> Unit, downloads: () -> Unit) {
    val context = LocalContext.current
    var autoplay by remember { mutableStateOf(true) }
    var country by remember { mutableStateOf("") }
    var crossfade by remember { mutableIntStateOf(0) }
    var notice by remember { mutableStateOf<String?>(null) }
    var choosing by remember { mutableStateOf(false) }
    var clearing by remember { mutableStateOf(false) }
    var connecting by remember { mutableStateOf(false) }
    var lastFm by remember { mutableStateOf(false) }
    var addingServer by remember { mutableStateOf(false) }
    var about by remember { mutableStateOf(false) }
    val read = { o: JSONObject?, error: String? ->
        if (o == null) notice = error ?: "That did not work." else { autoplay = o.getBoolean("autoplay"); country = o.getString("country"); crossfade = o.optInt("crossfade") }
    }
    LaunchedEffect(Unit) { Engine.settings("get", done = read) }

    val export = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/json")) { address: Uri? ->
        if (address == null) return@rememberLauncherForActivityResult
        Engine.settings("export") { o, error ->
            if (o == null) { notice = error ?: "The backup could not be made."; return@settings }
            thread {
                val saved = runCatching { context.contentResolver.openOutputStream(address, "wt")!!.use { it.write(o.getString("text").toByteArray()) } }.isSuccess
                Handler(Looper.getMainLooper()).post { notice = if (saved) "Backup saved." else "The backup could not be saved." }
            }
        }
    }
    val restore = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { address: Uri? ->
        if (address == null) return@rememberLauncherForActivityResult
        thread {
            val text = runCatching {
                context.contentResolver.openInputStream(address)!!.use { input ->
                    val bytes = ByteArray(20 * 1024 * 1024 + 1)
                    var length = 0
                    while (length < bytes.size) { val n = input.read(bytes, length, bytes.size - length); if (n < 0) break; length += n }
                    check(length < bytes.size)
                    String(bytes, 0, length)
                }
            }.getOrNull()
            Handler(Looper.getMainLooper()).post {
                if (text == null) notice = "That file could not be read."
                else Engine.settings("import", JSONObject().put("query", text)) { o, _ ->
                    notice = o?.getString("text") ?: "That file is not a Laydio backup."
                    if (o != null) { Engine.library { Model.library = it }; Model.loadHome() }
                }
            }
        }
    }

    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 170.dp)) {
        item { Group("Listening") }
        item {
            SettingRow("Autoplay", "When the queue ends, keep going with similar songs", null) {
                Switch(autoplay, { autoplay = it; Engine.settings("autoplay", JSONObject().put("flag", it), read) }, colors = SwitchDefaults.colors(checkedTrackColor = Forge.accent))
            }
        }
        item {
            var open by remember { mutableStateOf(false) }
            Box {
                SettingLink("Crossfade", if (crossfade == 0) "Off" else if (crossfade == 1) "1 second" else "$crossfade seconds", { open = true })
                DropdownMenu(open, { open = false }, containerColor = Forge.elevated) {
                    (0..10).forEach { n ->
                        DropdownMenuItem({ Text((if (n == crossfade) "✓ " else "") + if (n == 0) "Off" else "$n s") }, {
                            open = false
                            Engine.settings("crossfade", JSONObject().put("to", n)) { o, error -> read(o, error); Playback.refresh() }
                        })
                    }
                }
            }
        }
        item { SettingLink("Equalizer", null, equalizer) }
        item { Group("Personalization") }
        item { SettingLink("Region", countries.firstOrNull { it.first == country }?.second ?: if (country.length == 2 && country.all { it.isLetter() }) country.uppercase() else "Not set", { choosing = true }) }
        item { Group("Content and Sources") }
        item { SettingLink("Music Sources", null, sources) }
        item { SettingLink("Set up again", "Languages, genres and artists you like", { Setup.open() }) }
        item { Group("Accounts and Scrobbling") }
        item { SettingLink("Your music server", Servers.list.joinToString { it.label }.ifEmpty { "Subsonic or Navidrome" }, { addingServer = true }) }
        item { SettingLink("Last.fm", LastFm.user?.let { "Connected as $it. Songs you listen to are sent there." } ?: "Send your listens to your account", { lastFm = true }) }
        item { SettingLink("ListenBrainz", ListenBrainz.user?.let { "Connected as $it. Songs you listen to are sent there." } ?: "Send your listens to your account", { connecting = true }) }
        item { Group("Storage and Data") }
        item { SettingLink("Downloads", if (Downloads.songs.size == 1) "1 song" else "${Downloads.songs.size} songs", downloads) }
        item { SettingLink("Back up library", "Likes, playlists, history, follows and saved albums, as a file", { export.launch("laydio-backup.json") }) }
        item { SettingLink("Restore a backup", "Adds to what is here; nothing is removed. Works with a backup from iPhone or Mac", { restore.launch(arrayOf("application/json", "text/*", "application/octet-stream")) }) }
        item { SettingLink("Clear listening history", null, { clearing = true }) }
        item { Group("Application") }
        item { SettingLink("About, help and legal", "Version " + AppInfo.version(context), { about = true }) }
    }

    if (choosing) AlertDialog(
        onDismissRequest = { choosing = false }, title = { Text("Region") }, confirmButton = { TextButton({ choosing = false }) { Text("Cancel") } },
        text = {
            LazyColumn(Modifier.heightIn(max = 420.dp)) {
                items(countries.size) { i ->
                    Text(countries[i].second, Modifier.fillMaxWidth().clickable {
                        choosing = false
                        Engine.settings("country", JSONObject().put("name", countries[i].first)) { o, error -> read(o, error); Model.loadHome() }
                    }.padding(vertical = 12.dp))
                }
            }
        },
    )
    if (clearing) AlertDialog(
        onDismissRequest = { clearing = false }, title = { Text("Clear listening history?") }, text = { Text("Recently played and recommendations start over. Likes and playlists stay.") },
        confirmButton = { TextButton({ clearing = false; Engine.settings("clearHistory") { o, error -> read(o, error); Engine.library { Model.library = it }; Model.loadHome() } }) { Text("Clear") } },
        dismissButton = { TextButton({ clearing = false }) { Text("Cancel") } },
    )
    if (connecting) ListenBrainzDialog { connecting = false }
    if (lastFm) LastFmDialog { lastFm = false }
    if (addingServer) ServerDialog { addingServer = false }
    if (about) AboutDialog { about = false }
    notice?.let { AlertDialog(onDismissRequest = { notice = null }, text = { Text(it) }, confirmButton = { TextButton({ notice = null }) { Text("OK") } }) }
}

@Composable
private fun ListenBrainzDialog(close: () -> Unit) {
    var token by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var problem by remember { mutableStateOf<String?>(null) }
    val user = ListenBrainz.user
    AlertDialog(
        onDismissRequest = close, title = { Text("ListenBrainz") },
        text = {
            if (user != null) Text("Connected as $user.")
            else Column {
                Text("Paste your user token from listenbrainz.org/settings.")
                OutlinedTextField(token, { token = it; problem = null }, Modifier.padding(top = 12.dp), singleLine = true, placeholder = { Text("User token") },
                    visualTransformation = androidx.compose.ui.text.input.PasswordVisualTransformation(),
                    // A password field, so the keyboard neither suggests nor learns the token.
                    keyboardOptions = androidx.compose.foundation.text.KeyboardOptions(keyboardType = androidx.compose.ui.text.input.KeyboardType.Password, autoCorrectEnabled = false))
                problem?.let { Text(it, Modifier.padding(top = 8.dp), color = Forge.accent) }
            }
        },
        confirmButton = {
            if (user != null) TextButton({ ListenBrainz.disconnect(); close() }) { Text("Disconnect") }
            else TextButton({ busy = true; ListenBrainz.connect(token) { error -> busy = false; problem = error; if (error == null) close() } }, enabled = token.isNotBlank() && !busy) { Text(if (busy) "Checking…" else "Connect") }
        },
        dismissButton = { TextButton(close) { Text(if (user != null) "Done" else "Cancel") } },
    )
}

@Composable
private fun Group(title: String) = Text(title, Modifier.padding(start = 20.dp, top = 22.dp, bottom = 6.dp), style = Forge.rowSub, color = Forge.accent)

@Composable
private fun SettingLink(title: String, detail: String?, open: () -> Unit) = SettingRow(title, detail, open) { Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = Forge.tertiary) }

@Composable
private fun SettingRow(title: String, detail: String?, open: (() -> Unit)?, end: @Composable () -> Unit) {
    Row(Modifier.fillMaxWidth().then(if (open != null) Modifier.clickable(onClick = open) else Modifier).padding(horizontal = 20.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f).padding(end = 12.dp)) {
            Text(title, style = Forge.rowTitle, color = Forge.text)
            if (detail != null) Text(detail, style = Forge.rowSub, color = Forge.secondary, maxLines = 2, overflow = TextOverflow.Ellipsis)
        }
        end()
    }
}

@Composable
private fun LastFmDialog(close: () -> Unit) {
    var key by remember { mutableStateOf("") }
    var secret by remember { mutableStateOf("") }
    val links = androidx.compose.ui.platform.LocalUriHandler.current
    val user = LastFm.user
    AlertDialog(
        onDismissRequest = { LastFm.cancel(); close() }, title = { Text("Last.fm") },
        text = {
            Column(verticalArrangement = androidx.compose.foundation.layout.Arrangement.spacedBy(10.dp)) {
                when {
                    user != null -> Text("Signed in as $user.")
                    LastFm.waiting -> Text("Waiting for you to approve in the browser…")
                    else -> {
                        Text("Uses your own Last.fm API account (last.fm/api/account/create). Your key and secret stay on this phone.")
                        OutlinedTextField(key, { key = it }, label = { Text("API key") }, singleLine = true)
                        OutlinedTextField(secret, { secret = it }, label = { Text("Shared secret") }, singleLine = true,
                            visualTransformation = androidx.compose.ui.text.input.PasswordVisualTransformation())
                    }
                }
                LastFm.problem?.let { Text(it, color = MaterialTheme.colorScheme.error) }
            }
        },
        confirmButton = {
            when {
                user != null -> TextButton({ LastFm.disconnect(); close() }) { Text("Disconnect") }
                LastFm.waiting -> TextButton({ LastFm.cancel() }) { Text("Cancel sign-in") }
                else -> TextButton({ LastFm.connect(key, secret) { runCatching { links.openUri(it) } } }, enabled = key.isNotBlank() && secret.isNotBlank()) { Text("Connect") }
            }
        },
        dismissButton = { TextButton(close) { Text("Close") } },
    )
}
