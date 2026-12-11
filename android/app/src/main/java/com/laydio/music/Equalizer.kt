package com.laydio.music

import android.content.Context
import android.content.SharedPreferences
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.drag
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.BaseAudioProcessor
import java.nio.ByteBuffer
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt
import org.json.JSONArray
import org.json.JSONObject

class ToneSection(val kind: String, val hz: Double, val gainDB: Double, val q: Double)
/** What the audio thread applies. Replaced whole, never changed. */
class Tone(val sections: List<ToneSection>, val preampDB: Double)
class TonePreset(val id: String, val title: String, val gains: List<Double>)

/** The equalizer's settings. The curve, presets and preamp come from the shared engine. */
object ToneControl {
    @Volatile var tone = Tone(emptyList(), 0.0)
        private set
    var enabled by mutableStateOf(false)
        private set
    var bands by mutableStateOf(List(7) { 0.0 })
        private set
    var centres by mutableStateOf<List<Double>>(emptyList())
        private set
    var presets by mutableStateOf<List<TonePreset>>(emptyList())
        private set
    var preset by mutableStateOf<String?>(null)
        private set
    /** -1 (left only) to 1 (right only), and one mix for both ears. Both work with the equalizer off, as on iPhone. */
    @Volatile var balanceNow = 0f
        private set
    @Volatile var monoNow = false
        private set
    var balance by mutableStateOf(0f)
        private set
    var mono by mutableStateOf(false)
        private set
    /** Stereo width, 0 (as recorded) to 1: how much what differs between the ears is boosted. */
    @Volatile var widthNow = 0f
        private set
    var width by mutableStateOf(0f)
        private set
    /** The tone pad: bass and treble, each -1 to 1. */
    var pad by mutableStateOf(0.0 to 0.0)
        private set
    private var prefs: SharedPreferences? = null
    private var request = 0

    fun init(context: Context) {
        if (prefs != null) return
        val p = context.getSharedPreferences("equalizer", Context.MODE_PRIVATE)
        prefs = p
        enabled = p.getBoolean("enabled", false)
        balance(p.getFloat("balance", 0f))
        mono(p.getBoolean("mono", false))
        width(p.getFloat("width", 0f))
        pad = p.getFloat("padBass", 0f).toDouble() to p.getFloat("padTreble", 0f).toDouble()
        p.getString("bands", null)?.split(",")?.mapNotNull { it.toDoubleOrNull() }?.takeIf { it.size == 7 }?.let { bands = it }
        refresh()
    }

    fun balance(to: Float) {
        // Close to the middle is the middle.
        balance = if (kotlin.math.abs(to) < 0.04f) 0f else to.coerceIn(-1f, 1f)
        balanceNow = balance
        prefs?.edit()?.putFloat("balance", balance)?.apply()
    }
    fun mono(on: Boolean) { mono = on; monoNow = on; prefs?.edit()?.putBoolean("mono", on)?.apply() }

    fun width(to: Float) { width = to.coerceIn(0f, 1f); widthNow = width; prefs?.edit()?.putFloat("width", width)?.apply() }
    fun movePad(bass: Double, treble: Double) { pad = bass.coerceIn(-1.0, 1.0) to treble.coerceIn(-1.0, 1.0) }
    /** Using the pad switches the equalizer on, as on iPhone. */
    fun setPad(bass: Double, treble: Double) { movePad(bass, treble); enabled = true; refresh() }

    fun turn(on: Boolean) { enabled = on; refresh() }
    /** Moving a band or choosing a preset switches the equalizer on, as on iPhone. */
    fun set(gains: List<Double>) { bands = gains; pad = 0.0 to 0.0; enabled = true; refresh() }
    fun drag(band: Int, gain: Double) { bands = bands.toMutableList().also { it[band] = gain } }

    fun refresh() {
        prefs?.edit()?.putBoolean("enabled", enabled)?.putString("bands", bands.joinToString(","))
            ?.putFloat("padBass", pad.first.toFloat())?.putFloat("padTreble", pad.second.toFloat())?.apply()
        val mine = ++request
        Engine.equalizer(enabled, bands, listOf(pad.first, pad.second)) { o -> if (o != null && mine == request) read(o) }
    }

    private fun read(o: JSONObject) {
        fun JSONArray.numbers() = (0 until length()).map { getDouble(it) }
        centres = o.getJSONArray("centres").numbers()
        val list = o.getJSONArray("presets")
        presets = (0 until list.length()).map { list.getJSONObject(it) }.map { TonePreset(it.getString("id"), it.getString("title"), it.getJSONArray("gains").numbers()) }
        preset = o.optString("preset").ifEmpty { null }
        val s = o.getJSONArray("sections")
        tone = Tone((0 until s.length()).map { s.getJSONObject(it) }.map { ToneSection(it.getString("kind"), it.getDouble("hz"), it.getDouble("gainDB"), it.getDouble("q")) }, o.getDouble("preampDB"))
    }
}

/** Runs the curve over the decoded audio: one biquad per section (the standard audio-EQ shelf and peaking filters), then the preamp. */
class ToneProcessor : BaseAudioProcessor() {
    private var applied: Tone? = null
    private var filters = emptyList<DoubleArray>()
    private var state = DoubleArray(0)
    private var preamp = 1.0

    override fun onConfigure(inputAudioFormat: AudioProcessor.AudioFormat): AudioProcessor.AudioFormat =
        if (inputAudioFormat.encoding == C.ENCODING_PCM_16BIT) inputAudioFormat else AudioProcessor.AudioFormat.NOT_SET

    override fun queueInput(inputBuffer: ByteBuffer) {
        val size = inputBuffer.remaining()
        if (size == 0) return
        val output = replaceOutputBuffer(size)
        val tone = ToneControl.tone
        if (tone !== applied) prepare(tone)
        if (filters.isEmpty()) { output.put(inputBuffer); output.flip(); stereo(output); return }
        val channels = inputAudioFormat.channelCount
        var channel = 0
        while (inputBuffer.remaining() >= 2) {
            var x = inputBuffer.short.toDouble() * preamp
            filters.forEachIndexed { i, f ->
                // Transposed direct form II: two remembered values per filter and channel.
                val at = (i * channels + channel) * 2
                val y = f[0] * x + state[at]
                state[at] = f[1] * x - f[3] * y + state[at + 1]
                state[at + 1] = f[2] * x - f[4] * y
                x = y
            }
            output.putShort(x.coerceIn(-32768.0, 32767.0).toInt().toShort())
            channel = (channel + 1) % channels
        }
        output.flip()
        stereo(output)
    }

    /** Balance quietens the far side and leaves the near side at full level; mono folds the sides into the middle. */
    private fun stereo(output: ByteBuffer) {
        val balance = ToneControl.balanceNow
        val mono = ToneControl.monoNow
        val width = ToneControl.widthNow
        if (inputAudioFormat.channelCount != 2 || (balance == 0f && !mono && width == 0f)) return
        val side = if (mono) 0f else 1 + 1.5f * width
        val leftGain = if (balance > 0) 1 - balance else 1f
        val rightGain = if (balance < 0) 1 + balance else 1f
        var at = output.position()
        while (at + 3 < output.limit()) {
            var l = output.getShort(at).toFloat()
            var r = output.getShort(at + 2).toFloat()
            val mid = (l + r) * 0.5f
            val apart = (l - r) * 0.5f * side
            l = (mid + apart) * leftGain
            r = (mid - apart) * rightGain
            output.putShort(at, l.coerceIn(-32768f, 32767f).toInt().toShort())
            output.putShort(at + 2, r.coerceIn(-32768f, 32767f).toInt().toShort())
            at += 4
        }
    }

    private fun prepare(tone: Tone) {
        applied = tone
        val rate = inputAudioFormat.sampleRate.toDouble()
        val before = filters.size
        filters = tone.sections.map { coefficients(it, rate) }
        preamp = 10.0.pow(tone.preampDB / 20)
        if (filters.size != before || state.size != filters.size * inputAudioFormat.channelCount * 2) state = DoubleArray(filters.size * inputAudioFormat.channelCount * 2)
    }

    /** b0, b1, b2, a1, a2 (divided by a0). */
    private fun coefficients(s: ToneSection, rate: Double): DoubleArray {
        val a = 10.0.pow(s.gainDB / 40)
        val w = 2 * PI * minOf(s.hz, rate * 0.45) / rate
        val cw = cos(w)
        val alpha = sin(w) / (2 * s.q)
        val t = 2 * sqrt(a) * alpha
        val c = when (s.kind) {
            "bell" -> doubleArrayOf(1 + alpha * a, -2 * cw, 1 - alpha * a, 1 + alpha / a, -2 * cw, 1 - alpha / a)
            "lowShelf" -> doubleArrayOf(a * ((a + 1) - (a - 1) * cw + t), 2 * a * ((a - 1) - (a + 1) * cw), a * ((a + 1) - (a - 1) * cw - t),
                (a + 1) + (a - 1) * cw + t, -2 * ((a - 1) + (a + 1) * cw), (a + 1) + (a - 1) * cw - t)
            else -> doubleArrayOf(a * ((a + 1) + (a - 1) * cw + t), -2 * a * ((a - 1) + (a + 1) * cw), a * ((a + 1) + (a - 1) * cw - t),
                (a + 1) - (a - 1) * cw + t, 2 * ((a - 1) - (a + 1) * cw), (a + 1) - (a - 1) * cw - t)
        }
        return doubleArrayOf(c[0] / c[3], c[1] / c[3], c[2] / c[3], c[4] / c[3], c[5] / c[3])
    }

    override fun onFlush() { state.fill(0.0) }
    override fun onReset() { applied = null; filters = emptyList(); state = DoubleArray(0) }
}

/** Reads a preset file (AutoEQ and other parametric text files) and sets the seven bands to match it. */
@Composable
private fun ImportPreset() {
    val context = androidx.compose.ui.platform.LocalContext.current
    var said by remember { mutableStateOf<String?>(null) }
    val pick = androidx.activity.compose.rememberLauncherForActivityResult(androidx.activity.result.contract.ActivityResultContracts.OpenDocument()) { address ->
        if (address == null) return@rememberLauncherForActivityResult
        kotlin.concurrent.thread {
            // At most 1 MiB is read; a preset is a few lines.
            val text = runCatching {
                context.contentResolver.openInputStream(address)!!.use { input ->
                    val bytes = ByteArray(1_048_577)
                    var length = 0
                    while (length < bytes.size) { val n = input.read(bytes, length, bytes.size - length); if (n < 0) break; length += n }
                    check(length < bytes.size)
                    String(bytes, 0, length)
                }
            }.getOrNull()
            android.os.Handler(android.os.Looper.getMainLooper()).post {
                if (text == null) said = "That file could not be read, or is too large."
                else Engine.importEqualizer(text) { o ->
                    if (o == null) { said = "No equalizer filters were found in that file."; return@importEqualizer }
                    val bands = o.getJSONArray("bands")
                    ToneControl.set((0 until bands.length()).map { bands.getDouble(it) })
                    val n = o.getInt("filters")
                    said = "Imported $n ${if (n == 1) "filter" else "filters"}." + if (o.getBoolean("approximated")) " The seven bands only approximate this file." else ""
                }
            }
        }
    }
    Column(Modifier.padding(horizontal = 12.dp)) {
        TextButton({ pick.launch(arrayOf("text/*", "application/octet-stream")) }) { Text("Import a preset file…", color = Forge.accent) }
        said?.let { Text(it, Modifier.padding(horizontal = 12.dp), style = Forge.rowSub, color = Forge.secondary) }
    }
}

/** Right adds bass, up adds treble; the corners are 9 dB. */
@Composable
private fun TonePad() {
    val (bass, treble) = ToneControl.pad
    Row(Modifier.padding(horizontal = 20.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        androidx.compose.foundation.Canvas(Modifier.size(150.dp).clip(RoundedCornerShape(10.dp)).background(Forge.elevated).pointerInput(Unit) {
            fun at(p: androidx.compose.ui.geometry.Offset) = ToneControl.movePad(Math.round((p.x / size.width * 2 - 1) * 10) / 10.0, Math.round((1 - p.y / size.height * 2) * 10) / 10.0)
            awaitEachGesture {
                val down = awaitFirstDown()
                down.consume(); at(down.position)
                drag(down.id) { it.consume(); at(it.position) }
                ToneControl.setPad(ToneControl.pad.first, ToneControl.pad.second)
            }
        }) {
            drawLine(Forge.tertiary, androidx.compose.ui.geometry.Offset(size.width / 2, 0f), androidx.compose.ui.geometry.Offset(size.width / 2, size.height))
            drawLine(Forge.tertiary, androidx.compose.ui.geometry.Offset(0f, size.height / 2), androidx.compose.ui.geometry.Offset(size.width, size.height / 2))
            drawCircle(Forge.accent, 11.dp.toPx(), androidx.compose.ui.geometry.Offset(((bass + 1) / 2 * size.width).toFloat(), ((1 - treble) / 2 * size.height).toFloat()))
        }
        Column(Modifier.padding(start = 16.dp)) {
            Text("Tone pad", style = Forge.rowTitle, color = Forge.text)
            Text("Bass  %+.1f dB".format(bass * 9), style = Forge.rowSub, color = Forge.secondary)
            Text("Treble  %+.1f dB".format(treble * 9), style = Forge.rowSub, color = Forge.secondary)
            Text("Right adds bass, up adds treble.", style = Forge.rowSub, color = Forge.tertiary)
            TextButton({ ToneControl.setPad(0.0, 0.0) }, enabled = bass != 0.0 || treble != 0.0) { Text("Centre") }
        }
    }
}

@Composable
fun EqualizerScreen() {
    LaunchedEffect(Unit) { ToneControl.refresh() }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 170.dp)) {
        item {
            Row(Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                Text("Equalizer", Modifier.weight(1f), style = Forge.rowTitle, color = Forge.text)
                Switch(ToneControl.enabled, { ToneControl.turn(it) }, colors = SwitchDefaults.colors(checkedTrackColor = Forge.accent))
            }
        }
        item {
            LazyRow(contentPadding = PaddingValues(horizontal = 20.dp, vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                items(ToneControl.presets) { p ->
                    val on = ToneControl.enabled && ToneControl.preset == p.id
                    Text(p.title, Modifier.clip(RoundedCornerShape(20.dp)).background(if (on) Forge.accent else Forge.elevated).clickable { ToneControl.set(p.gains) }.padding(horizontal = 14.dp, vertical = 8.dp),
                        color = if (on) Color.Black else Forge.text, fontWeight = FontWeight.SemiBold)
                }
            }
        }
        items(ToneControl.centres.size) { i ->
            val hz = ToneControl.centres[i]
            val gain = ToneControl.bands[i]
            Row(Modifier.fillMaxWidth().padding(horizontal = 20.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(if (hz >= 1000) "${(hz / 1000).toInt()} kHz" else "${hz.toInt()} Hz", Modifier.width(64.dp), style = Forge.rowSub, color = Forge.secondary)
                Slider(gain.toFloat(), { ToneControl.drag(i, Math.round(it * 2) / 2.0) }, Modifier.weight(1f).padding(horizontal = 8.dp), valueRange = -12f..12f,
                    onValueChangeFinished = { ToneControl.set(ToneControl.bands) },
                    colors = SliderDefaults.colors(thumbColor = Forge.accent, activeTrackColor = Forge.accent))
                Text("%+.1f".format(gain), Modifier.width(44.dp), style = Forge.rowSub, color = Forge.text)
            }
        }
        item { TextButton({ ToneControl.set(List(7) { 0.0 }) }, Modifier.padding(horizontal = 12.dp)) { Text("Reset", color = Forge.accent) } }
        item { ImportPreset() }
        item { TonePad() }
        item {
            Column(Modifier.padding(horizontal = 20.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("Stereo width", Modifier.weight(1f), style = Forge.rowTitle, color = Forge.text)
                    Text(if (ToneControl.width == 0f) "Off" else "${Math.round(ToneControl.width * 100)}%", style = Forge.rowSub, color = Forge.secondary)
                }
                Slider(ToneControl.width, { ToneControl.width(if (it < 0.04f) 0f else it) }, colors = SliderDefaults.colors(thumbColor = Forge.accent, activeTrackColor = Forge.accent))
                val b = ToneControl.balance
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("Balance", Modifier.weight(1f), style = Forge.rowTitle, color = Forge.text)
                    Text(if (b == 0f) "Centre" else "${Math.round(kotlin.math.abs(b) * 100)}% ${if (b < 0) "left" else "right"}", style = Forge.rowSub, color = Forge.secondary)
                    TextButton({ ToneControl.balance(0f) }, enabled = b != 0f) { Text("Centre") }
                }
                Slider(b, { ToneControl.balance(it) }, valueRange = -1f..1f, colors = SliderDefaults.colors(thumbColor = Forge.accent, activeTrackColor = Forge.accent))
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("Mono", Modifier.weight(1f), style = Forge.rowTitle, color = Forge.text)
                    Switch(ToneControl.mono, { ToneControl.mono(it) }, colors = SwitchDefaults.colors(checkedTrackColor = Forge.accent))
                }
                Text("Mono plays the same mix in both ears. Balance and mono work even when the equalizer is off.", style = Forge.rowSub, color = Forge.tertiary)
            }
        }
    }
}
