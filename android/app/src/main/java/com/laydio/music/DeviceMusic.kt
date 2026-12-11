package com.laydio.music

import android.Manifest
import android.content.ContentUris
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.provider.MediaStore
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import org.json.JSONArray
import org.json.JSONObject

/** The music files already on the phone, read from Android's media library. Nothing is copied or uploaded. */
object DeviceMusic {
    const val PROVIDER = "device"
    var songs by mutableStateOf<List<Entry>?>(null)
        private set

    val permission = if (Build.VERSION.SDK_INT >= 33) Manifest.permission.READ_MEDIA_AUDIO else Manifest.permission.READ_EXTERNAL_STORAGE

    fun allowed(context: Context) = context.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    /** A song of this kind plays from its own address on the phone. */
    fun address(track: Entry): String? = if (track.key.startsWith("$PROVIDER:")) track.key.removePrefix("$PROVIDER:") else null

    fun load(context: Context) {
        val resolver = context.applicationContext.contentResolver
        val main = android.os.Handler(android.os.Looper.getMainLooper())
        Thread {
            val found = mutableListOf<Entry>()
            val columns = arrayOf(MediaStore.Audio.Media._ID, MediaStore.Audio.Media.TITLE, MediaStore.Audio.Media.ARTIST, MediaStore.Audio.Media.DURATION)
            runCatching {
                resolver.query(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, columns, "${MediaStore.Audio.Media.IS_MUSIC} != 0", null, "${MediaStore.Audio.Media.TITLE} COLLATE NOCASE")?.use { c ->
                    while (c.moveToNext()) {
                        val address = ContentUris.withAppendedId(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, c.getLong(0)).toString()
                        val title = c.getString(1) ?: continue
                        val artist = c.getString(2)?.takeIf { it != MediaStore.UNKNOWN_STRING } ?: ""
                        // The engine's own track shape, so liking, playlists, the queue and history work as for any song.
                        val raw = JSONObject().put("id", address).put("providerID", PROVIDER).put("title", title).put("durationMs", c.getLong(3))
                            .put("artists", JSONArray().apply { if (artist.isNotEmpty()) put(JSONObject().put("id", "").put("name", artist)) })
                            .put("thumbnails", JSONArray()).put("explicit", false)
                        found.add(Entry("track", title, artist, null, raw.toString(), "$PROVIDER:$address"))
                    }
                }
            }
            main.post { songs = found }
        }.start()
    }
}

/** The "On this phone" tab: asks for permission first, then lists the files. */
@Composable
fun DeviceMusicHeader() {
    val context = LocalContext.current
    var allowed by remember { mutableStateOf(DeviceMusic.allowed(context)) }
    var refused by remember { mutableStateOf(false) }
    val ask = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { allowed = it; refused = !it }
    LaunchedEffect(allowed) { if (allowed) DeviceMusic.load(context) }
    val songs = DeviceMusic.songs
    when {
        !allowed -> Column(Modifier.padding(24.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text("Play the music files on this phone. Nothing is copied or uploaded.", color = Forge.secondary)
            Button({ ask.launch(DeviceMusic.permission) }, colors = ButtonDefaults.buttonColors(containerColor = Forge.accent, contentColor = Color.Black)) { Text("Show my music") }
            if (refused) Text("Permission was not given. You can allow it in Android's settings for Laydio.", color = Forge.secondary)
        }
        songs == null -> LinearProgressIndicator(Modifier.fillMaxWidth())
        songs.isEmpty() -> Text("No music files were found on this phone.", Modifier.padding(24.dp), color = Forge.secondary)
    }
}
