package com.laydio.music

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Base64
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.security.KeyStore
import java.security.cert.X509Certificate

data class Track(val title: String, val artist: String, val artwork: String?, val source: String, val raw: String)
data class Source(val id: String, val name: String, val enabled: Boolean)
data class Stream(val url: String, val headers: Map<String, String>)

/** Main-thread wrapper around [Native]. The engine's main-thread work runs only while pumped, so it is pumped while answers are due. */
object Engine {
    private val main = Handler(Looper.getMainLooper())
    private var waiting = 0
    private var pumping = false
    private var started = false

    private val tick = object : Runnable {
        override fun run() {
            Native.pump()
            if (waiting > 0) main.postDelayed(this, 16) else pumping = false
        }
    }

    fun start(context: Context) {
        if (started) return
        started = true
        Native.start(context.filesDir.absolutePath.toByteArray(), certificates(context).toByteArray())
    }

    /** The system's trusted certificates as one PEM file, which the engine's networking needs. */
    private fun certificates(context: Context): String {
        val file = File(context.filesDir, "cacert.pem")
        val store = KeyStore.getInstance("AndroidCAStore").apply { load(null) }
        file.bufferedWriter().use { out ->
            for (alias in store.aliases()) {
                if (!alias.startsWith("system:")) continue
                val cert = store.getCertificate(alias) as? X509Certificate ?: continue
                out.write("-----BEGIN CERTIFICATE-----\n")
                out.write(Base64.encodeToString(cert.encoded, Base64.DEFAULT))
                out.write("-----END CERTIFICATE-----\n")
            }
        }
        return file.absolutePath
    }

    private fun ask(call: (Reply) -> Unit, done: (Boolean, String) -> Unit) {
        waiting++
        call(Reply { ok, bytes ->
            waiting--
            done(ok, String(bytes))
        })
        if (!pumping) {
            pumping = true
            main.post(tick)
        }
    }

    fun sources(done: (List<Source>) -> Unit) = ask({ Native.sources(it) }) { ok, json ->
        if (ok) done(JSONArray(json).objects().map { Source(it.getString("id"), it.getString("name"), it.getBoolean("enabled")) })
    }

    fun setSource(id: String, enabled: Boolean, done: (List<Source>) -> Unit) {
        Native.setSource(id.toByteArray(), enabled)
        sources(done)
    }

    fun search(query: String, done: (List<Track>) -> Unit) = ask({ Native.search(query.toByteArray(), it) }) { ok, json ->
        if (!ok) return@ask done(emptyList())
        done(JSONObject(json).getJSONArray("tracks").objects().map { t ->
            Track(
                title = t.getString("title"),
                artist = t.getJSONArray("artists").objects().joinToString(", ") { it.optString("name") },
                artwork = t.optJSONArray("thumbnails")?.objects()?.lastOrNull()?.optString("url"),
                source = t.getString("providerID"),
                raw = t.toString(),
            )
        })
    }

    fun stream(track: Track, done: (Stream?, String?) -> Unit) = ask({ Native.stream(track.raw.toByteArray(), it) }) { ok, json ->
        if (!ok) return@ask done(null, json)
        val o = JSONObject(json)
        val headers = o.optJSONObject("headers")
        done(Stream(o.getString("url"), headers?.keys()?.asSequence()?.associateWith { headers.getString(it) } ?: emptyMap()), null)
    }

    private fun JSONArray.objects(): List<JSONObject> = (0 until length()).map { getJSONObject(it) }
}
