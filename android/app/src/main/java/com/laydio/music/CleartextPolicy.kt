package com.laydio.music

import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.Interceptor
import okhttp3.OkHttpClient
import java.io.IOException
import java.util.Collections
import java.util.concurrent.TimeUnit

/**
 * Plain http is allowed only for addresses the person approved: the servers they added themselves, and the radio station they chose to play.
 * Everything else must be https. All of the app's own requests (playback, downloads, pictures) go through [client], so the rules apply on
 * every hop of a redirect: no move from https to http, no cleartext to an address that was not approved, and no request headers (which can
 * carry a source's cookies or tokens) sent on to a different address than the one they were meant for.
 */
object CleartextPolicy {
    private val servers: MutableSet<String> = Collections.synchronizedSet(HashSet())
    private val stations: MutableSet<String> = Collections.synchronizedSet(object : LinkedHashSet<String>() {
        override fun add(element: String): Boolean {
            val added = super.add(element)
            while (size > 32) remove(first())
            return added
        }
    })

    /** Host and port, lower case: the unit of approval. */
    fun origin(url: HttpUrl) = url.host.lowercase() + ":" + url.port

    /** The saved addresses of the person's own servers. Only the http ones matter; https ones need no approval. */
    fun setServers(addresses: List<String>) {
        val now = addresses.mapNotNull { it.toHttpUrlOrNull() }.filter { !it.isHttps }.map(::origin)
        synchronized(servers) { servers.clear(); servers.addAll(now) }
    }

    /** The person chose to play this station; the host is approved while this station stays among the last few played (any request to that host, not only the stream). */
    fun approveStation(address: String) {
        val url = address.toHttpUrlOrNull() ?: return
        if (!url.isHttps) stations.add(origin(url))
    }

    fun allows(url: HttpUrl): Boolean = url.isHttps || origin(url) in servers || synchronized(stations) { origin(url) in stations }

    /** Why a request (or a redirect hop) may not be made, or null when it may. */
    fun hopProblem(url: HttpUrl, startedSecure: Boolean): String? = when {
        url.isHttps -> null
        startedSecure -> "A secure address may not send you to plain http."
        !allows(url) -> "Plain http is not allowed for this address."
        else -> null
    }

    /** What may be said to an address other than the one the request began with. */
    private val kept = setOf("user-agent", "accept", "accept-encoding", "range", "if-range", "icy-metadata", "connection", "host")

    /** Shared by every hop of one call: `secure` turns true at the first https hop and stays, so https -> http is refused wherever it comes in the chain. */
    internal class Start(val origin: String, var secure: Boolean) {
        /** The check for the next hop of this call; an https hop makes everything after it secure. */
        fun next(url: HttpUrl): String? = hopProblem(url, startedSecure = secure).also { if (url.isHttps) secure = true }
    }

    private val first = Interceptor { chain ->
        val r = chain.request()
        chain.proceed(r.newBuilder().tag(Start::class.java, Start(origin(r.url), r.url.isHttps)).build())
    }

    private val everyHop = Interceptor { chain ->
        var r = chain.request()
        val url = r.url
        val start = r.tag(Start::class.java)
        (start?.next(url) ?: hopProblem(url, startedSecure = false))?.let { throw IOException(it) }
        if (start != null && start.origin != origin(url)) {
            val b = r.newBuilder()
            r.headers.names().filter { it.lowercase() !in kept }.forEach { b.removeHeader(it) }
            r = b.build()
        }
        chain.proceed(r)
    }

    val client: OkHttpClient by lazy { build() }

    internal fun build(): OkHttpClient = OkHttpClient.Builder()
        .addInterceptor(first)
        .addNetworkInterceptor(everyHop)
        .connectTimeout(15, TimeUnit.SECONDS)
        .readTimeout(30, TimeUnit.SECONDS)
        .followRedirects(true)
        .followSslRedirects(true)
        .build()
}
