package com.laydio.music

import android.content.Context
import coil.Coil
import coil.ImageLoader
import okhttp3.OkHttpClient

/** Covers and portraits. Wikimedia refuses a request that does not say which app is asking, so every picture request does. */
object Pictures {
    fun init(context: Context) {
        val client = OkHttpClient.Builder().addInterceptor { chain ->
            val request = chain.request()
            // Plain http is refused by Android, so a picture listed that way is asked for over https.
            val url = if (request.url.isHttps) request.url else request.url.newBuilder().scheme("https").build()
            chain.proceed(request.newBuilder().url(url).header("User-Agent", "Laydio/1.0 (music player app)").build())
        }.build()
        Coil.setImageLoader(ImageLoader.Builder(context).okHttpClient(client).build())
    }
}
