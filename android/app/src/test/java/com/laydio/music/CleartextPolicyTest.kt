package com.laydio.music

import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.Request
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Before
import org.junit.Test
import java.io.IOException

class CleartextPolicyTest {
    private lateinit var server: MockWebServer
    private lateinit var other: MockWebServer
    private val client get() = CleartextPolicy.build()

    @Before fun start() {
        server = MockWebServer().apply { start() }
        other = MockWebServer().apply { start() }
        CleartextPolicy.setServers(emptyList())
    }

    @After fun stop() { server.shutdown(); other.shutdown(); CleartextPolicy.setServers(emptyList()) }

    private fun get(url: String, headers: Map<String, String> = emptyMap()): String {
        val b = Request.Builder().url(url)
        headers.forEach { (k, v) -> b.header(k, v) }
        client.newCall(b.build()).execute().use { return it.body!!.string() }
    }

    private fun blocked(url: String): Boolean = try { get(url); false } catch (e: IOException) { true }

    @Test fun plainHttpToAnUnapprovedAddressIsRefused() {
        server.enqueue(MockResponse().setBody("x"))
        assertTrue(blocked(server.url("/a").toString()))
        assertEquals("nothing may reach the server", 0, server.requestCount)
    }

    @Test fun aPersonalServerTheyAddedIsAllowed() {
        CleartextPolicy.setServers(listOf(server.url("/").toString()))
        server.enqueue(MockResponse().setBody("song"))
        assertEquals("song", get(server.url("/rest/stream").toString()))
    }

    @Test fun approvingOneStationDoesNotOpenTheOtherAddress() {
        CleartextPolicy.approveStation(server.url("/live").toString())
        server.enqueue(MockResponse().setBody("radio"))
        assertEquals("radio", get(server.url("/live").toString()))
        assertTrue(blocked(other.url("/live").toString()))
    }

    @Test fun aRedirectToAnUnapprovedAddressIsRefusedAndNeverReachesIt() {
        CleartextPolicy.setServers(listOf(server.url("/").toString()))
        server.enqueue(MockResponse().setResponseCode(302).setHeader("Location", other.url("/steal").toString()))
        other.enqueue(MockResponse().setBody("loot"))
        assertTrue(blocked(server.url("/start").toString()))
        assertEquals(0, other.requestCount)
    }

    @Test fun headersAreNotSentOnToAnotherApprovedAddress() {
        CleartextPolicy.setServers(listOf(server.url("/").toString(), other.url("/").toString()))
        server.enqueue(MockResponse().setResponseCode(302).setHeader("Location", other.url("/next").toString()))
        other.enqueue(MockResponse().setBody("ok"))
        get(server.url("/start").toString(), mapOf("Cookie" to "session=secret", "X-Token" to "t"))
        val first = server.takeRequest()
        assertEquals("session=secret", first.getHeader("Cookie"))
        val second = other.takeRequest()
        assertNull("the cookie stays with the address it was meant for", second.getHeader("Cookie"))
        assertNull(second.getHeader("X-Token"))
    }

    @Test fun anAddressThatIsNotHttpIsNotApprovedByAHttpsServerEntry() {
        CleartextPolicy.setServers(listOf("https://music.example.com/"))
        assertFalse(CleartextPolicy.allows(okhttp3.HttpUrl.Companion.run { "http://music.example.com/".toHttpUrl() }))
    }

    @Test fun httpsIsAlwaysAllowed() {
        assertTrue(CleartextPolicy.allows(okhttp3.HttpUrl.Companion.run { "https://anything.example/".toHttpUrl() }))
    }

    @Test fun aSecureStartNeverFallsBackToPlainHttpEvenWhenThatAddressIsApproved() {
        CleartextPolicy.setServers(listOf(server.url("/").toString()))
        val plain = server.url("/x")
        assertNull(CleartextPolicy.hopProblem(plain, startedSecure = false))
        assertTrue(CleartextPolicy.hopProblem(plain, startedSecure = true) != null)
    }

    @Test fun anHttpsHopInTheMiddleStillBlocksALaterPlainHop() {
        CleartextPolicy.setServers(listOf("http://a.local:8080", "http://c.local:8080"))
        val a = "http://a.local:8080/x".toHttpUrl()
        val walk = CleartextPolicy.Start(CleartextPolicy.origin(a), a.isHttps)
        assertNull(walk.next(a))
        assertNull(walk.next("https://b.example/y".toHttpUrl()))
        assertTrue("approved http after an https hop is still refused", walk.next("http://c.local:8080/z".toHttpUrl()) != null)
    }

    @Test fun aPlainWalkBetweenApprovedAddressesIsAllowed() {
        CleartextPolicy.setServers(listOf("http://a.local:8080", "http://c.local:8080"))
        val a = "http://a.local:8080/x".toHttpUrl()
        val walk = CleartextPolicy.Start(CleartextPolicy.origin(a), a.isHttps)
        assertNull(walk.next("http://c.local:8080/z".toHttpUrl()))
    }
}
