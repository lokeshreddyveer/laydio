package com.laydio.music

import android.content.Context
import android.content.SharedPreferences
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import org.json.JSONObject

class Server(val id: String, val label: String, val address: String = "")

/** The person's own Subsonic or Navidrome servers. Passwords are kept encrypted on the phone and handed to the engine when it starts. */
object Servers {
    private var prefs: SharedPreferences? = null
    var list by mutableStateOf(emptyList<Server>())
        private set

    fun init(context: Context) {
        if (prefs != null) return
        val p = context.getSharedPreferences("servers", Context.MODE_PRIVATE)
        prefs = p
        ask("list") { _, _ ->
            list.forEach { s -> p.getString(s.id, null)?.let(Secrets::open)?.let { ask("password", JSONObject().put("id", s.id).put("password", it)) } }
        }
    }

    /** [done] gets null when the server answered and was added, else what is wrong in words. */
    fun add(address: String, user: String, password: String, ownNetwork: Boolean, done: (String?) -> Unit) {
        ask("add", JSONObject().put("query", address).put("name", user).put("password", password).put("flag", ownNetwork)) { added, problem ->
            if (added != null) prefs?.edit()?.putString(added, Secrets.seal(password))?.apply()
            done(if (added != null) null else problem ?: "The server could not be added.")
        }
    }

    fun remove(id: String) {
        prefs?.edit()?.remove(id)?.apply()
        ask("remove", JSONObject().put("id", id))
    }

    private fun ask(method: String, arguments: JSONObject = JSONObject(), done: (String?, String?) -> Unit = { _, _ -> }) {
        Engine.server(method, arguments) { o ->
            if (o == null) return@server done(null, null)
            val rows = o.getJSONArray("servers")
            list = (0 until rows.length()).map { rows.getJSONObject(it).let { r -> Server(r.getString("id"), r.getString("label"), r.optString("address")) } }
            CleartextPolicy.setServers(list.map { it.address })
            done(o.optString("added").ifEmpty { null }, o.optString("problem").ifEmpty { null })
        }
    }
}

@Composable
fun ServerDialog(close: () -> Unit) {
    var address by remember { mutableStateOf("") }
    var user by remember { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var ownNetwork by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var problem by remember { mutableStateOf<String?>(null) }
    AlertDialog(
        onDismissRequest = close, title = { Text("Your music server") },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Servers.list.forEach { s ->
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(s.label, Modifier.weight(1f))
                        IconButton({ Servers.remove(s.id) }) { Icon(Icons.Default.Close, "Remove ${s.label}") }
                    }
                }
                Text("Add your own Subsonic or Navidrome server to play your own library here.", style = Forge.rowSub, color = Forge.secondary)
                OutlinedTextField(address, { address = it; problem = null }, label = { Text("Server address") }, singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri, autoCorrectEnabled = false))
                OutlinedTextField(user, { user = it; problem = null }, label = { Text("User name") }, singleLine = true,
                    keyboardOptions = KeyboardOptions(autoCorrectEnabled = false))
                OutlinedTextField(password, { password = it; problem = null }, label = { Text("Password") }, singleLine = true,
                    visualTransformation = PasswordVisualTransformation(), keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password, autoCorrectEnabled = false))
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Checkbox(ownNetwork, { ownNetwork = it; problem = null })
                    Text("This is my own server on my network", style = Forge.rowSub)
                }
                problem?.let { Text(it, color = MaterialTheme.colorScheme.error, style = Forge.rowSub) }
            }
        },
        confirmButton = {
            TextButton({ busy = true; Servers.add(address, user, password, ownNetwork) { p -> busy = false; problem = p; if (p == null) close() } },
                enabled = address.isNotBlank() && user.isNotBlank() && password.isNotEmpty() && !busy) { Text(if (busy) "Checking…" else "Add server") }
        },
        dismissButton = { TextButton(close) { Text("Close") } },
    )
}
