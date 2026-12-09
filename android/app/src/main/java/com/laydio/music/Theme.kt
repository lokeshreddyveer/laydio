package com.laydio.music

import android.graphics.Typeface
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp

/** The Forge theme, the one the iPhone app ships with: carbon and gunmetal, molten orange. */
object Forge {
    val background = Color(0xFF0A0A0B)
    val panel = Color(0xFF121315)
    val card = Color(0xFF16171A)
    val elevated = Color(0xFF1E2024)
    val glass = Color(0xFF18191C)
    val accent = Color(0xFFFF6A1A)
    val text = Color(0xFFF2EFEA)
    val secondary = Color(0xFFA39F98)
    val tertiary = Color(0xFF6F6B65)
    val line = Color.White.copy(alpha = 0.07f)
    val lineStrong = Color.White.copy(alpha = 0.16f)

    /** Heavy, condensed headlines, as on iPhone. */
    val headline = FontFamily(Typeface.create("sans-serif-condensed", Typeface.BOLD))
    val pageTitle = TextStyle(fontFamily = headline, fontWeight = FontWeight.Black, fontSize = 34.sp, letterSpacing = (-0.5).sp)
    val sectionTitle = TextStyle(fontFamily = headline, fontWeight = FontWeight.Black, fontSize = 24.sp)
    val rowTitle = TextStyle(fontWeight = FontWeight.SemiBold, fontSize = 16.sp)
    val rowSub = TextStyle(fontSize = 14.sp)
}

private val scheme = darkColorScheme(
    primary = Forge.accent, onPrimary = Color.Black,
    background = Forge.background, onBackground = Forge.text,
    surface = Forge.background, onSurface = Forge.text,
    surfaceVariant = Forge.elevated, onSurfaceVariant = Forge.secondary,
    surfaceContainer = Forge.panel, surfaceContainerHigh = Forge.card,
    outline = Forge.lineStrong, outlineVariant = Forge.line,
)

@Composable
fun LaydioTheme(content: @Composable () -> Unit) = MaterialTheme(colorScheme = scheme, content = content)
