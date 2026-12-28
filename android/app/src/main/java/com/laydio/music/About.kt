package com.laydio.music

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.unit.dp
import java.util.Locale

/** The one place for the app's name, owner, contact addresses and web pages. */
object AppInfo {
    const val PRODUCT = "Laydio Music Beta"
    /** The studio name shown to people, as on the website. The licence file names the copyright holder. */
    const val DEVELOPER = "Reddy Apps"
    const val COPYRIGHT = "© 2026 Reddy Apps"
    const val CONTACT = "contact@reddyapps.app"
    const val SUPPORT = "support@reddyapps.app"
    private const val SITE = "https://reddyapps.app/apps/laydio"
    const val WEBSITE = SITE
    const val SUPPORT_PAGE = "$SITE/support"
    const val PRIVACY_PAGE = "$SITE/privacy"
    const val GUIDE_PAGE = "$SITE/guide"
    const val RELEASE_NOTES_PAGE = "$SITE/release-notes"

    fun version(context: Context): String {
        val info = context.packageManager.getPackageInfo(context.packageName, 0)
        return "${info.versionName ?: ""} (${info.longVersionCode})"
    }

    /** Versions and a few facts only: no library, no song or artist names, no logins, no addresses. */
    fun systemReport(context: Context): String = listOf(
        "$PRODUCT ${version(context)}",
        "System: Android ${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT})",
        "Device: ${Build.MANUFACTURER} ${Build.MODEL}",
        "Language: ${Locale.getDefault().toLanguageTag()}",
        "Time zone: ${java.util.TimeZone.getDefault().id}",
    ).joinToString("\n")

    /** A draft the person's own mail app opens. Nothing is sent until they press Send there. */
    fun mailDraft(address: String, subject: String, body: String = ""): Intent =
        Intent(Intent.ACTION_SENDTO, Uri.parse("mailto:")).putExtra(Intent.EXTRA_EMAIL, arrayOf(address)).putExtra(Intent.EXTRA_SUBJECT, subject)
            .also { if (body.isNotEmpty()) it.putExtra(Intent.EXTRA_TEXT, body) }
}

/** About, help, legal and system information in one place, opened from Settings. */
@Composable
fun AboutDialog(close: () -> Unit) {
    val context = LocalContext.current
    val links = LocalUriHandler.current
    var document by remember { mutableStateOf<Pair<String, String>?>(null) }
    var message by remember { mutableStateOf<String?>(null) }
    val report = remember { AppInfo.systemReport(context) }
    fun write(address: String, subject: String, withReport: Boolean = false) {
        val body = if (withReport) "\n\n---\n$report" else ""
        try { context.startActivity(AppInfo.mailDraft(address, subject, body).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) } catch (_: Exception) { message = "No mail app is available. Write to $address." }
    }
    fun read(title: String, asset: String) {
        document = title to (try { context.assets.open(asset).bufferedReader().use { it.readText() } } catch (_: Exception) { "This document is not included in this build." })
    }
    AlertDialog(
        onDismissRequest = close, title = { Text("About Laydio") },
        confirmButton = { TextButton(close) { Text("Done") } },
        text = {
            LazyColumn(Modifier.heightIn(max = 460.dp)) {
                item { Heading("About") }
                item { Line("Version", AppInfo.version(context)) }
                item { Line("Developer", AppInfo.DEVELOPER) }
                item { Line("Copyright", AppInfo.COPYRIGHT) }
                item { Action("Website", AppInfo.WEBSITE.removePrefix("https://")) { links.openUri(AppInfo.WEBSITE) } }
                item { Action("What's new", "Release notes for every version") { links.openUri(AppInfo.RELEASE_NOTES_PAGE) } }
                item { Heading("Help and support") }
                item { Action("User guide", "Getting started, questions and answers, and fixes") { links.openUri(AppInfo.GUIDE_PAGE) } }
                item { Action("Support page", null) { links.openUri(AppInfo.SUPPORT_PAGE) } }
                item { Action("Report a bug", "Opens a draft in your mail app with your version and system") { write(AppInfo.SUPPORT, "Laydio bug report", true) } }
                item { Action("Request a feature", null) { write(AppInfo.SUPPORT, "Laydio feature request") } }
                item { Action("Send feedback", null) { write(AppInfo.CONTACT, "Laydio feedback") } }
                item { Action("Report a security problem", "Please describe it without logins or personal files") { write(AppInfo.CONTACT, "Laydio security report", true) } }
                item { Heading("Legal and licences") }
                item { Action("Privacy policy", null) { links.openUri(AppInfo.PRIVACY_PAGE) } }
                item { Action("Laydio licence", null) { read("Laydio licence", "LICENSE.txt") } }
                item { Action("Third-party notices", "Includes the Chromaprint source offer") { read("Third-party notices", "THIRD_PARTY_NOTICES.txt") } }
                item { Heading("System information") }
                item { SelectionContainer { Text(report, style = MaterialTheme.typography.bodySmall) } }
                item {
                    Action("Copy system information", "Goes nowhere unless you paste it into a message yourself") {
                        (context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager).setPrimaryClip(ClipData.newPlainText("Laydio system information", report))
                        message = "Copied."
                    }
                }
            }
        },
    )
    document?.let { (title, text) ->
        AlertDialog(
            onDismissRequest = { document = null }, title = { Text(title) },
            confirmButton = { TextButton({ document = null }) { Text("Done") } },
            text = { Column(Modifier.heightIn(max = 460.dp).verticalScroll(rememberScrollState())) { SelectionContainer { Text(text, style = MaterialTheme.typography.bodySmall) } } },
        )
    }
    message?.let { AlertDialog(onDismissRequest = { message = null }, text = { Text(it) }, confirmButton = { TextButton({ message = null }) { Text("OK") } }) }
}

@Composable private fun Heading(text: String) { Text(text, style = MaterialTheme.typography.titleSmall, modifier = Modifier.padding(top = 14.dp, bottom = 4.dp)) }

@Composable private fun Line(title: String, value: String) {
    Column(Modifier.fillMaxWidth().padding(vertical = 4.dp)) { Text(title, style = MaterialTheme.typography.labelMedium); Text(value, style = MaterialTheme.typography.bodyMedium) }
}

@Composable private fun Action(title: String, detail: String?, open: () -> Unit) {
    Column(Modifier.fillMaxWidth().heightIn(min = 48.dp).clickable(onClick = open).padding(vertical = 6.dp)) {
        Text(title, style = MaterialTheme.typography.bodyLarge)
        if (detail != null) Text(detail, style = MaterialTheme.typography.bodySmall)
    }
}
