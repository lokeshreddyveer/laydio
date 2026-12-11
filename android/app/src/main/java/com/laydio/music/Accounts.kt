package com.laydio.music

import android.content.Context
import android.content.SharedPreferences
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import org.json.JSONObject

/** Text kept encrypted with a key that never leaves Android's Keystore. */
internal object Secrets {
    private const val ALIAS = "laydio.accounts"

    private fun key(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(ALIAS, null) as? SecretKey)?.let { return it }
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build())
        return generator.generateKey()
    }

    fun seal(text: String): String {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding").apply { init(Cipher.ENCRYPT_MODE, key()) }
        return Base64.encodeToString(cipher.iv + cipher.doFinal(text.toByteArray()), Base64.NO_WRAP)
    }

    /** Null when the value cannot be read, for example after a restore onto another phone. */
    fun open(sealed: String): String? = runCatching {
        val bytes = Base64.decode(sealed, Base64.NO_WRAP)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding").apply { init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, bytes, 0, 12)) }
        String(cipher.doFinal(bytes, 12, bytes.size - 12))
    }.getOrNull()
}

/** The person's ListenBrainz account: songs they listen to are sent to it, under the same rule as on iPhone. */
object ListenBrainz {
    private var prefs: SharedPreferences? = null
    private var token: String? = null
    var user by mutableStateOf<String?>(null)
        private set

    fun init(context: Context) {
        if (prefs != null) return
        val p = context.getSharedPreferences("accounts", Context.MODE_PRIVATE)
        prefs = p
        token = p.getString("listenbrainz.token", null)?.let(Secrets::open)
        user = if (token != null) p.getString("listenbrainz.user", null) else null
    }

    /** Checks the token with ListenBrainz and keeps it only if it is accepted. */
    fun connect(text: String, done: (String?) -> Unit) {
        val given = text.trim()
        Engine.listenBrainz("connect", JSONObject().put("query", given)) { o, error ->
            val name = o?.optString("user")?.ifEmpty { null }
            // The engine's error reads like refused("Token invalid."); the person is shown the words inside.
            if (name == null) return@listenBrainz done(error?.let { Regex("\"(.*)\"").find(it)?.groupValues?.get(1) } ?: "ListenBrainz could not check that token.")
            token = given
            user = name
            prefs?.edit()?.putString("listenbrainz.token", Secrets.seal(given))?.putString("listenbrainz.user", name)?.apply()
            done(null)
        }
    }

    fun disconnect() {
        token = null
        user = null
        prefs?.edit()?.clear()?.apply()
    }

    fun listened(track: Entry, ms: Long) {
        val t = token ?: return
        Engine.listenBrainz("listen", JSONObject().put("query", t).put("ms", ms).put("track", JSONObject(track.raw))) { _, _ -> }
    }
}
