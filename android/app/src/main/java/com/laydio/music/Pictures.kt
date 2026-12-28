package com.laydio.music

import android.content.Context
import android.net.Uri
import coil.Coil
import coil.ImageLoader
import coil.decode.DataSource
import coil.decode.ImageSource
import coil.fetch.FetchResult
import coil.fetch.Fetcher
import coil.fetch.SourceResult
import coil.request.Options
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import okhttp3.Interceptor
import okhttp3.OkHttpClient
import okhttp3.Request
import org.json.JSONObject
import java.io.IOException
import kotlin.coroutines.resume

/** Covers and portraits. Wikimedia refuses a request that does not say which app is asking, so every picture request does. */
object Pictures {
    fun init(context: Context) {
        val builder = CleartextPolicy.client.newBuilder()
        // Runs before the policy's own tagging, so a picture that was upgraded to https counts as secure from its first hop.
        builder.interceptors().add(0, Interceptor { chain ->
            val request = chain.request()
            // Pictures are never fetched over plain http: one listed that way is asked for over https.
            val url = if (request.url.isHttps) request.url else request.url.newBuilder().scheme("https").build()
            chain.proceed(request.newBuilder().url(url).header("User-Agent", "Laydio/1.0 (music player app)").build())
        })
        val client = builder.build()
        val loader = ImageLoader.Builder(context).okHttpClient(client)
            .components { add(ServerCovers.Factory(CleartextPolicy.client)) }
            .build()
        Coil.setImageLoader(loader)
    }
}

/**
 * A cover on one of the listener's own servers is saved as `laydio-subsonic://server/getCoverArt?id=..&size=..`, with no login in it.
 * The engine signs it here, for this one request, and the picture is fetched from the address the listener approved (which may be on their own network).
 */
object ServerCovers {
    const val SCHEME = "laydio-subsonic"

    class Factory(private val client: OkHttpClient) : Fetcher.Factory<Uri> {
        override fun create(data: Uri, options: Options, imageLoader: ImageLoader): Fetcher? =
            if (data.scheme == SCHEME) Cover(data, options, client) else null
    }

    private class Cover(private val stored: Uri, private val options: Options, private val client: OkHttpClient) : Fetcher {
        override suspend fun fetch(): FetchResult? {
            val signed = sign(stored.toString()) ?: throw IOException("no signed address for this cover")
            return withContext(Dispatchers.IO) {
                val response = client.newCall(Request.Builder().url(signed).header("User-Agent", "Laydio/1.0 (music player app)").build()).execute()
                val body = response.body
                if (!response.isSuccessful || body == null) { response.close(); throw IOException("cover request failed: ${response.code}") }
                SourceResult(ImageSource(body.source(), options.context), response.header("Content-Type"), DataSource.NETWORK)
            }
        }

        private suspend fun sign(address: String): String? = suspendCancellableCoroutine { cont ->
            Engine.server("cover", JSONObject().put("query", address)) { json ->
                if (cont.isActive) cont.resume(json?.optString("url")?.takeIf { it.isNotEmpty() && it != "null" })
            }
        }
    }
}
