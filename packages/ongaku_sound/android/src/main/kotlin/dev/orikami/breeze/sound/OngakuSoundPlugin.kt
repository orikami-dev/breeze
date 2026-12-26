/*
 *     Ongaku — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

package dev.orikami.breeze.sound

import android.app.ActivityManager
import android.app.UiModeManager
import android.content.BroadcastReceiver
import android.content.ClipData
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.database.ContentObserver
import android.media.AudioAttributes
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.AudioTrack
import android.media.MediaRecorder
import android.media.audiofx.AudioEffect
import android.media.audiofx.DynamicsProcessing
import android.media.audiofx.Equalizer
import android.media.audiofx.Virtualizer
import android.media.audiofx.Visualizer
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.net.Uri
import android.provider.Settings
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.PrintWriter
import java.io.StringWriter
import java.security.MessageDigest
import kotlin.math.PI
import kotlin.math.exp
import kotlin.math.ln
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Calibrated sound for Ongaku, on the player's audio session:
 * a 10-band equalizer with a limiter (DynamicsProcessing, Android 9+),
 * stereo widening, the current output (speaker, Bluetooth, wired, car),
 * a microphone measurement of a sine sweep, test tones and a live spectrum.
 */
private const val CRASH_FILE = "ongaku-crash.txt"
private var crashHandlerInstalled = false

/** Keeps the trace of a crash that closes the app, for the next start. */
private fun installCrashHandler(context: Context) {
    if (crashHandlerInstalled) return
    crashHandlerInstalled = true
    val previous = Thread.getDefaultUncaughtExceptionHandler()
    val dir = context.filesDir
    Thread.setDefaultUncaughtExceptionHandler { thread, error ->
        try {
            val trace = StringWriter().also { error.printStackTrace(PrintWriter(it)) }
            File(dir, CRASH_FILE).writeText(
                "${java.util.Date()} (${thread.name})\n$trace",
            )
        } catch (_: Exception) {
        }
        previous?.uncaughtException(thread, error)
    }
}

class OngakuSoundPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    companion object {
        /** Band centres in Hz, shared with the Dart side. */
        val CENTRES = floatArrayOf(31f, 62f, 125f, 250f, 500f, 1000f, 2000f, 4000f, 8000f, 16000f)
        const val RATE = 48000

        /** Rate of a voice microphone (a TV's remote). */
        const val VOICE_RATE = 16000

        /** Launcher aliases in the app manifest, one per theme. */
        const val PALETTE_ALIAS = "dev.orikami.breeze.palette."
    }

    private lateinit var context: Context
    private lateinit var methods: MethodChannel
    private lateinit var routes: EventChannel
    private lateinit var spectrum: EventChannel
    private lateinit var volume: EventChannel
    private var volumeObserver: ContentObserver? = null
    private var volumeReceiver: BroadcastReceiver? = null

    // Ondéa: output switcher and loudness envelopes (own channel).
    private var ondeaPlayer: OndeaPlayerBridge? = null
    private val main = Handler(Looper.getMainLooper())

    private var sessionId = 0

    /** Effects per audio session: the player's, plus the crossfade's. */
    private class Effects(val session: Int) {
        var eq: DynamicsProcessing? = null
        var virtualizer: Virtualizer? = null
    }

    private val effects = mutableMapOf<Int, Effects>()
    private var visualizer: Visualizer? = null
    private var gains = FloatArray(CENTRES.size)
    private var enabled = false
    private var widening = 0

    private var routeSink: EventChannel.EventSink? = null
    private var spectrumSink: EventChannel.EventSink? = null
    private var tone: AudioTrack? = null

    private val audioManager get() = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        installCrashHandler(context)
        methods = MethodChannel(binding.binaryMessenger, "ongaku_sound")
        methods.setMethodCallHandler(this)
        ondeaPlayer = OndeaPlayerBridge(context, binding.binaryMessenger) // Ondéa
        routes = EventChannel(binding.binaryMessenger, "ongaku_sound/route")
        routes.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                routeSink = events
                audioManager.registerAudioDeviceCallback(deviceCallback, main)
                val filter = IntentFilter().apply {
                    addAction(UiModeManager.ACTION_ENTER_CAR_MODE)
                    addAction(UiModeManager.ACTION_EXIT_CAR_MODE)
                }
                if (Build.VERSION.SDK_INT >= 33) {
                    context.registerReceiver(carReceiver, filter, Context.RECEIVER_EXPORTED)
                } else {
                    context.registerReceiver(carReceiver, filter)
                }
                events.success(currentRoute())
            }

            override fun onCancel(arguments: Any?) {
                routeSink = null
                audioManager.unregisterAudioDeviceCallback(deviceCallback)
                try {
                    context.unregisterReceiver(carReceiver)
                } catch (_: Exception) {
                }
            }
        })
        spectrum = EventChannel(binding.binaryMessenger, "ongaku_sound/spectrum")
        spectrum.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                spectrumSink = events
                startVisualizer()
            }

            override fun onCancel(arguments: Any?) {
                spectrumSink = null
                stopVisualizer()
            }
        })

        // The phone's media volume (not the player's, which the smooth
        // transitions move), for the player's volume bar.
        volume = EventChannel(binding.binaryMessenger, "ongaku_sound/volume")
        volume.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                var last = -1.0
                fun send() {
                    val now = mediaVolume()
                    if (now != last) {
                        last = now
                        events.success(now)
                    }
                }
                // Ondéa: the system's own "volume changed" signal comes at
                // once, with every key press; the settings observer (kept
                // as a fallback) can lag behind or miss steps on recent
                // Android versions, so the bar was out of step.
                val receiver = object : BroadcastReceiver() {
                    override fun onReceive(c: Context?, intent: Intent?) {
                        val stream = intent?.getIntExtra(
                            "android.media.EXTRA_VOLUME_STREAM_TYPE", -1,
                        ) ?: -1
                        if (stream == -1 || stream == AudioManager.STREAM_MUSIC) send()
                    }
                }
                val filter = IntentFilter("android.media.VOLUME_CHANGED_ACTION").apply {
                    addAction("android.media.STREAM_MUTE_CHANGED_ACTION")
                }
                try {
                    if (Build.VERSION.SDK_INT >= 33) {
                        context.registerReceiver(receiver, filter, Context.RECEIVER_EXPORTED)
                    } else {
                        @Suppress("UnspecifiedRegisterReceiverFlag")
                        context.registerReceiver(receiver, filter)
                    }
                    volumeReceiver = receiver
                } catch (_: Exception) {
                }
                val observer = object : ContentObserver(main) {
                    override fun onChange(selfChange: Boolean) = send()
                }
                volumeObserver = observer
                context.contentResolver.registerContentObserver(
                    Settings.System.CONTENT_URI, true, observer,
                )
                send()
            }

            override fun onCancel(arguments: Any?) {
                stopVolumeWatch()
            }
        })
    }

    private fun stopVolumeWatch() {
        volumeObserver?.let { context.contentResolver.unregisterContentObserver(it) }
        volumeObserver = null
        volumeReceiver?.let { try { context.unregisterReceiver(it) } catch (_: Exception) {} }
        volumeReceiver = null
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        methods.setMethodCallHandler(null)
        ondeaPlayer?.dispose() // Ondéa
        ondeaPlayer = null
        for (id in effects.keys.toList()) release(id)
        stopVisualizer()
        tone?.release()
        stopVolumeWatch()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "isSupported" -> result.success(Build.VERSION.SDK_INT >= 28)
                // Breeze 3.1.1: whether the player's equalizer (just_audio's
                // android.media.audiofx.Equalizer) can exist on this device.
                "equalizerAvailable" -> background(result) { equalizerAvailable() }
                "isLowRamDevice" -> result.success(isLowRamDevice())
                "attach" -> {
                    val id = call.argument<Int>("sessionId") ?: 0
                    if (id != sessionId) {
                        release(sessionId)
                        sessionId = id
                        if (spectrumSink != null) startVisualizer()
                    }
                    result.success(applyAll())
                }
                "attachExtra" -> {
                    val id = call.argument<Int>("sessionId") ?: 0
                    if (id != 0) effects.getOrPut(id) { Effects(id) }
                    result.success(applyAll())
                }
                "detachExtra" -> {
                    val id = call.argument<Int>("sessionId") ?: 0
                    if (id != sessionId) release(id)
                    result.success(true)
                }
                "setGains" -> {
                    val list = call.argument<List<Double>>("gains") ?: emptyList()
                    gains = FloatArray(CENTRES.size) { list.getOrElse(it) { 0.0 }.toFloat() }
                    enabled = call.argument<Boolean>("enabled") ?: true
                    result.success(applyAll())
                }
                "setWidening" -> {
                    widening = (call.argument<Int>("strength") ?: 0).coerceIn(0, 1000)
                    result.success(applyAll())
                }
                "route" -> result.success(currentRoute())
                "noiseLevel" -> background(result) { noiseLevel(call.argument<Int>("ms") ?: 1500) }
                "measure" -> background(result) {
                    measure(
                        (call.argument<Double>("f1") ?: 20.0),
                        (call.argument<Double>("f2") ?: 20000.0),
                        call.argument<Int>("sweepMs") ?: 6000,
                        call.argument<Double>("level") ?: -6.0,
                    )
                }
                "playTone" -> {
                    playTone(
                        call.argument<Double>("frequency") ?: 1000.0,
                        call.argument<Double>("level") ?: -30.0,
                        call.argument<Int>("ms") ?: 800,
                        call.argument<Double>("pan") ?: 0.0,
                    )
                    result.success(true)
                }
                "stopTone" -> {
                    tone?.let {
                        try {
                            it.stop()
                        } catch (_: Exception) {
                        }
                        it.release()
                    }
                    tone = null
                    result.success(true)
                }
                // Not sound, but the same small native bridge: the app icon
                // of the chosen theme (one launcher alias per palette).
                "setLauncherIcon" -> result.success(
                    setLauncherIcon(call.argument<String>("palette") ?: "ongaku"),
                )
                // Also not sound: what "Exporter les journaux" needs.
                "deviceInfo" -> result.success(deviceInfo())
                "lastCrash" -> result.success(takeLastCrash())
                "sendLogs" -> result.success(
                    sendLogs(
                        call.argument<String>("to") ?: "",
                        call.argument<String>("subject") ?: "",
                        call.argument<String>("text") ?: "",
                        call.argument<String>("fileName") ?: "journaux.txt",
                        call.argument<String>("content") ?: "",
                    ),
                )
                "mediaVolume" -> result.success(mediaVolume())
                "setMediaVolume" -> {
                    setMediaVolume(call.argument<Double>("value") ?: 0.0)
                    result.success(null)
                }
                // In-app updates: what the downloaded APK is, and its install.
                "apkInfo" -> background(result) { apkInfo(call.argument<String>("path") ?: "") }
                "canInstallApks" -> result.success(
                    Build.VERSION.SDK_INT < 26 || context.packageManager.canRequestPackageInstalls(),
                )
                "allowInstallApks" -> {
                    val intent = Intent(
                        Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                        Uri.parse("package:${context.packageName}"),
                    ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    context.startActivity(intent)
                    result.success(null)
                }
                "installApk" -> result.success(installApk(call.argument<String>("fileName") ?: ""))
                "setOpeningMode" -> result.success(
                    setOpeningMode(call.argument<String>("mode") ?: "system"),
                )
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error("ongaku_sound", e.message, null)
        }
    }

    private fun background(result: MethodChannel.Result, work: () -> Any?) {
        Thread {
            try {
                val value = work()
                main.post { result.success(value) }
            } catch (e: NoMicrophone) {
                main.post { result.error("no_microphone", e.message, null) }
            } catch (e: Exception) {
                main.post { result.error("ongaku_sound", e.message, null) }
            }
        }.start()
    }

    // --- Breeze 3.1.1: what the device can do ------------------------------

    /**
     * True when an Equalizer can be created and has bands: the effect is
     * listed by the system and one made on a fresh audio session works.
     * Some Android TVs list none or fail to create it (the player then had
     * no equalizer and threw on every band change).
     */
    private fun equalizerAvailable(): Boolean {
        val listed = try {
            AudioEffect.queryEffects()?.any { it.type == AudioEffect.EFFECT_TYPE_EQUALIZER } ?: false
        } catch (_: Throwable) {
            false
        }
        if (!listed) return false
        val session = try {
            audioManager.generateAudioSessionId()
        } catch (_: Throwable) {
            return false
        }
        if (session <= 0) return false
        var probe: Equalizer? = null
        return try {
            probe = Equalizer(0, session)
            probe.numberOfBands > 0
        } catch (_: Throwable) {
            false
        } finally {
            try {
                probe?.release()
            } catch (_: Throwable) {
            }
        }
    }

    private fun isLowRamDevice(): Boolean {
        val am = context.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
        return am?.isLowRamDevice ?: false
    }

    // --- Equalizer and widening on the player's session -------------------

    private fun applyAll(): Boolean {
        if (Build.VERSION.SDK_INT < 28) return false
        if (sessionId != 0) effects.getOrPut(sessionId) { Effects(sessionId) }
        var ok = effects.isNotEmpty()
        for (fx in effects.values) ok = applyEq(fx) and applyWidening(fx) and ok
        return ok
    }

    private fun applyEq(fx: Effects): Boolean {
        if (Build.VERSION.SDK_INT < 28) return false
        try {
            var dp = fx.eq
            if (dp == null) {
                val builder = DynamicsProcessing.Config.Builder(
                    DynamicsProcessing.VARIANT_FAVOR_FREQUENCY_RESOLUTION,
                    2,
                    false, 0,
                    false, 0,
                    true, CENTRES.size,
                    true,
                )
                val config = builder.build()
                config.setPostEqAllChannelsTo(buildEq())
                config.setLimiterAllChannelsTo(
                    DynamicsProcessing.Limiter(true, true, 0, 1f, 60f, 10f, -1f, 0f),
                )
                dp = DynamicsProcessing(0, fx.session, config)
                fx.eq = dp
            } else {
                dp.setPostEqAllChannelsTo(buildEq())
            }
            // Headroom for boosts; the limiter catches what is left.
            val boost = gains.maxOrNull() ?: 0f
            dp.setInputGainAllChannelsTo(if (enabled) -max(0f, boost) * 0.6f else 0f)
            dp.enabled = enabled
            return true
        } catch (e: Exception) {
            fx.eq = null
            return false
        }
    }

    private fun buildEq(): DynamicsProcessing.Eq {
        val eqConfig = DynamicsProcessing.Eq(true, true, CENTRES.size)
        for (i in CENTRES.indices) {
            val cutoff = if (i == CENTRES.size - 1) 20000f else sqrt(CENTRES[i] * CENTRES[i + 1])
            eqConfig.setBand(i, DynamicsProcessing.EqBand(true, cutoff, if (enabled) gains[i] else 0f))
        }
        return eqConfig
    }

    private fun applyWidening(fx: Effects): Boolean {
        try {
            if (widening == 0) {
                fx.virtualizer?.enabled = false
                return true
            }
            val v = fx.virtualizer ?: Virtualizer(0, fx.session).also { fx.virtualizer = it }
            if (v.strengthSupported) v.setStrength(widening.toShort())
            v.enabled = true
            return true
        } catch (e: Exception) {
            fx.virtualizer = null
            return widening == 0
        }
    }

    private fun release(session: Int) {
        val fx = effects.remove(session) ?: return
        try {
            fx.eq?.release()
        } catch (_: Exception) {
        }
        try {
            fx.virtualizer?.release()
        } catch (_: Exception) {
        }
    }

    // --- Output route -----------------------------------------------------

    private val deviceCallback = object : AudioDeviceCallback() {
        override fun onAudioDevicesAdded(added: Array<out AudioDeviceInfo>?) = emitRoute()
        override fun onAudioDevicesRemoved(removed: Array<out AudioDeviceInfo>?) = emitRoute()
    }

    private val carReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) = emitRoute()
    }

    private fun emitRoute() {
        main.postDelayed({ routeSink?.success(currentRoute()) }, 300)
    }

    private fun currentRoute(): Map<String, Any> {
        val uiMode = context.getSystemService(Context.UI_MODE_SERVICE) as UiModeManager
        if (uiMode.currentModeType == Configuration.UI_MODE_TYPE_CAR) {
            return mapOf("type" to "car", "name" to "", "id" to "car")
        }
        val devices: List<AudioDeviceInfo> = if (Build.VERSION.SDK_INT >= 33) {
            val attributes = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                .build()
            audioManager.getAudioDevicesForAttributes(attributes)
        } else {
            audioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS).toList()
        }
        fun pick(vararg types: Int) = devices.firstOrNull { it.type in types }
        val bluetooth = pick(
            AudioDeviceInfo.TYPE_BLUETOOTH_A2DP,
            AudioDeviceInfo.TYPE_BLE_HEADSET,
            AudioDeviceInfo.TYPE_BLE_SPEAKER,
            AudioDeviceInfo.TYPE_BLE_BROADCAST,
        )
        if (bluetooth != null) {
            val name = bluetooth.productName?.toString() ?: ""
            return mapOf("type" to "bluetooth", "name" to name, "id" to "bt:$name")
        }
        val wired = pick(
            AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
            AudioDeviceInfo.TYPE_WIRED_HEADSET,
            AudioDeviceInfo.TYPE_USB_HEADSET,
            AudioDeviceInfo.TYPE_USB_DEVICE,
        )
        if (wired != null) {
            val name = wired.productName?.toString() ?: ""
            return mapOf("type" to "wired", "name" to name, "id" to "wired:$name")
        }
        return mapOf("type" to "speaker", "name" to "", "id" to "speaker")
    }

    // --- Microphone measurement -------------------------------------------

    /** One way to open the microphone. */
    private data class MicSetup(val source: Int, val rate: Int, val encoding: Int)

    /** No microphone gives any sound (none, muted, or kept by the system). */
    private class NoMicrophone : Exception("no microphone gives any sound")

    /** The setup that last gave sound, tried first. */
    private var micSetup: MicSetup? = null

    private fun isTelevision(): Boolean {
        val uiMode = context.getSystemService(Context.UI_MODE_SERVICE) as UiModeManager
        return uiMode.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION
    }

    /**
     * Breeze 3.3: a TV's microphone is the one of its remote, a voice
     * microphone that Android opens for speech, in 16 kHz: it is asked that
     * way first, then as an ordinary microphone.
     */
    private fun micSetups(): List<MicSetup> {
        val voice = MediaRecorder.AudioSource.VOICE_RECOGNITION
        val mic = MediaRecorder.AudioSource.MIC
        val pcm16 = AudioFormat.ENCODING_PCM_16BIT
        if (isTelevision()) {
            return listOf(
                MicSetup(voice, VOICE_RATE, pcm16),
                MicSetup(voice, RATE, pcm16),
                MicSetup(mic, RATE, pcm16),
                MicSetup(mic, VOICE_RATE, pcm16),
            )
        }
        val unprocessed = audioManager.getProperty(AudioManager.PROPERTY_SUPPORT_AUDIO_SOURCE_UNPROCESSED) == "true"
        val source = if (unprocessed) MediaRecorder.AudioSource.UNPROCESSED else voice
        return listOf(MicSetup(source, RATE, AudioFormat.ENCODING_PCM_FLOAT), MicSetup(mic, RATE, pcm16))
    }

    /** A recording that never waits for ever, and says when it was cut. */
    private class Microphone(val setup: MicSetup) {
        private var recorder: AudioRecord? = null

        /** Times the system took the input away while it was read. */
        var cuts = 0
            private set

        fun open(): Boolean {
            close()
            val channel = AudioFormat.CHANNEL_IN_MONO
            val bytes = if (setup.encoding == AudioFormat.ENCODING_PCM_FLOAT) 4 else 2
            val least = AudioRecord.getMinBufferSize(setup.rate, channel, setup.encoding)
            if (least <= 0) return false
            val r = try {
                AudioRecord(setup.source, setup.rate, channel, setup.encoding, max(least, setup.rate * bytes))
            } catch (_: IllegalArgumentException) {
                return false
            }
            recorder = r
            if (r.state != AudioRecord.STATE_INITIALIZED) return false
            try {
                r.startRecording()
            } catch (_: IllegalStateException) {
                return false
            }
            return r.recordingState == AudioRecord.RECORDSTATE_RECORDING
        }

        fun close() {
            val r = recorder ?: return
            recorder = null
            try {
                r.stop()
            } catch (_: IllegalStateException) {
            }
            r.release()
        }

        private val shorts = ShortArray(4096)

        /** Up to [length] samples ready now; negative: the input is gone. */
        private fun readNow(out: FloatArray, offset: Int, length: Int): Int {
            val r = recorder ?: return AudioRecord.ERROR_INVALID_OPERATION
            val count = min(shorts.size, length)
            if (setup.encoding == AudioFormat.ENCODING_PCM_FLOAT) {
                return r.read(out, offset, count, AudioRecord.READ_NON_BLOCKING)
            }
            val n = r.read(shorts, 0, count, AudioRecord.READ_NON_BLOCKING)
            for (i in 0 until n) out[offset + i] = shorts[i] / 32768f
            return n
        }

        /** [samples] samples, zeros after the end when the input stops. */
        fun read(samples: Int): FloatArray {
            val out = FloatArray(samples)
            var read = 0
            var reopened = 0
            val end = System.nanoTime() + (samples * 1000L / setup.rate + 2000) * 1_000_000
            while (read < samples && System.nanoTime() < end) {
                val n = readNow(out, read, samples - read)
                when {
                    n > 0 -> read += n
                    n == 0 -> Thread.sleep(5)
                    else -> {
                        cuts++
                        if (reopened++ >= 3) break
                        Thread.sleep(100)
                        open()
                    }
                }
            }
            if (read < samples) cuts++
            return out
        }

        /** Forgets what was heard so far. */
        fun drain() {
            val chunk = FloatArray(shorts.size)
            while (readNow(chunk, 0, chunk.size) > 0) Unit
        }

        /** Waits up to [ms] for something else than digital silence. */
        fun hears(ms: Int): Boolean {
            val end = System.nanoTime() + ms * 1_000_000L
            val chunk = FloatArray(setup.rate / 20)
            while (System.nanoTime() < end) {
                val n = readNow(chunk, 0, chunk.size)
                if (n < 0) return false
                if ((0 until n).any { chunk[it] != 0f }) return true
                Thread.sleep(5)
            }
            return false
        }
    }

    /** The first microphone that gives sound, settled; none of [refused]. */
    private fun openMicrophone(refused: Set<MicSetup> = emptySet()): Microphone {
        val setups = (listOfNotNull(micSetup) + micSetups()).distinct() - refused
        for (setup in setups) {
            val mic = Microphone(setup)
            if (mic.open() && mic.hears(if (isTelevision()) 2500 else 1200)) {
                micSetup = setup
                mic.read(setup.rate / 5) // let the input settle
                return mic
            }
            mic.close()
        }
        throw NoMicrophone()
    }

    /** Ambient noise in dBFS, to check the room is quiet enough. */
    private fun noiseLevel(ms: Int): Double {
        val mic = openMicrophone()
        try {
            val data = mic.read(mic.setup.rate / 1000 * ms)
            var sum = 0.0
            for (v in data) sum += v * v
            return 10 * log10(max(sum / max(1, data.size), 1e-12))
        } finally {
            mic.close()
        }
    }

    /**
     * Plays an exponential sine sweep from [f1] to [f2] on the current
     * media output while the microphone records. Returns the recording and
     * the sample where the sweep was queued.
     */
    private fun measure(f1: Double, f2: Double, sweepMs: Int, level: Double): Map<String, Any> {
        // Breeze 3.3: a recording cut on the way is no measurement: once
        // more the same way, then another way.
        val refused = mutableSetOf<MicSetup>()
        repeat(3) { turn ->
            val mic = openMicrophone(refused)
            val result = try {
                sweep(mic, f1, f2, sweepMs, level)
            } finally {
                mic.close()
            }
            if (mic.cuts == 0) return result
            if (turn > 0) refused.add(mic.setup)
        }
        throw NoMicrophone()
    }

    private fun sweep(mic: Microphone, f1: Double, f2: Double, sweepMs: Int, level: Double): Map<String, Any> {
        val sweepSamples = RATE * sweepMs / 1000
        val lead = RATE / 2
        val tail = RATE
        val amplitude = 10.0.pow(level / 20.0)
        val signal = FloatArray(lead + sweepSamples + tail)
        val k = ln(f2 / f1)
        val duration = sweepSamples.toDouble() / RATE
        val fade = RATE / 50
        for (i in 0 until sweepSamples) {
            val t = i.toDouble() / RATE
            val phase = 2 * PI * f1 * duration / k * (exp(t / duration * k) - 1)
            var gain = amplitude
            if (i < fade) gain *= i.toDouble() / fade
            if (i > sweepSamples - fade) gain *= (sweepSamples - i).toDouble() / fade
            signal[lead + i] = (sin(phase) * gain).toFloat()
        }

        val track = AudioTrack.Builder()
            .setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                    .build(),
            )
            .setAudioFormat(
                AudioFormat.Builder()
                    .setEncoding(AudioFormat.ENCODING_PCM_FLOAT)
                    .setSampleRate(RATE)
                    .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                    .build(),
            )
            .setTransferMode(AudioTrack.MODE_STATIC)
            .setBufferSizeInBytes(signal.size * 4)
            .build()
        track.write(signal, 0, signal.size, AudioTrack.WRITE_BLOCKING)

        val rate = mic.setup.rate
        try {
            mic.drain()
            track.play()
            val data = mic.read(rate * (sweepMs + 2500) / 1000)
            return mapOf(
                "sampleRate" to rate,
                "samples" to data,
                "sweepStart" to rate / 2,
                "sweepSamples" to rate * sweepMs / 1000,
                "f1" to f1,
                "f2" to f2,
            )
        } finally {
            try {
                track.stop()
            } catch (_: Exception) {
            }
            track.release()
        }
    }

    // --- Hearing test tones -----------------------------------------------

    private fun playTone(frequency: Double, level: Double, ms: Int, pan: Double) {
        tone?.release()
        val samples = RATE * ms / 1000
        val amplitude = 10.0.pow(level / 20.0)
        val fade = RATE / 25
        val data = FloatArray(samples * 2)
        val left = if (pan > 0) 1 - pan else 1.0
        val right = if (pan < 0) 1 + pan else 1.0
        for (i in 0 until samples) {
            var gain = amplitude
            if (i < fade) gain *= i.toDouble() / fade
            if (i > samples - fade) gain *= (samples - i).toDouble() / fade
            val v = sin(2 * PI * frequency * i / RATE) * gain
            data[2 * i] = (v * left).toFloat()
            data[2 * i + 1] = (v * right).toFloat()
        }
        val track = AudioTrack.Builder()
            .setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                    .build(),
            )
            .setAudioFormat(
                AudioFormat.Builder()
                    .setEncoding(AudioFormat.ENCODING_PCM_FLOAT)
                    .setSampleRate(RATE)
                    .setChannelMask(AudioFormat.CHANNEL_OUT_STEREO)
                    .build(),
            )
            .setTransferMode(AudioTrack.MODE_STATIC)
            .setBufferSizeInBytes(data.size * 4)
            .build()
        track.write(data, 0, data.size, AudioTrack.WRITE_BLOCKING)
        track.play()
        tone = track
    }

    // --- Live spectrum for the automatic layer ----------------------------

    private fun startVisualizer() {
        stopVisualizer()
        if (sessionId == 0) return
        try {
            val v = Visualizer(sessionId)
            v.captureSize = Visualizer.getCaptureSizeRange()[1].coerceAtMost(1024)
            v.scalingMode = Visualizer.SCALING_MODE_AS_PLAYED
            val rate = min(Visualizer.getMaxCaptureRate(), 4000) // 4 per second
            v.setDataCaptureListener(object : Visualizer.OnDataCaptureListener {
                override fun onWaveFormDataCapture(v: Visualizer?, data: ByteArray?, rate: Int) {}

                override fun onFftDataCapture(v: Visualizer?, fft: ByteArray?, samplingRate: Int) {
                    if (fft == null) return
                    spectrumSink?.success(bandLevels(fft, samplingRate / 1000.0))
                }
            }, rate, false, true)
            v.enabled = true
            visualizer = v
        } catch (e: Exception) {
            spectrumSink?.error("ongaku_sound", e.message, null)
        }
    }

    private fun stopVisualizer() {
        try {
            visualizer?.enabled = false
            visualizer?.release()
        } catch (_: Exception) {
        }
        visualizer = null
    }

    /** Energy per band in dB from Visualizer FFT bytes (real, imag pairs). */
    private fun bandLevels(fft: ByteArray, sampleRate: Double): DoubleArray {
        val bins = fft.size / 2
        val binHz = sampleRate / 2 / bins
        val energy = DoubleArray(CENTRES.size)
        for (b in 1 until bins) {
            val re = fft[2 * b].toDouble()
            val im = fft[2 * b + 1].toDouble()
            val f = b * binHz
            var band = 0
            while (band < CENTRES.size - 1 && f > sqrt(CENTRES[band].toDouble() * CENTRES[band + 1])) band++
            energy[band] += re * re + im * im
        }
        return DoubleArray(CENTRES.size) { 10 * log10(max(energy[it], 1e-9)) }
    }

    // --- Logs export --------------------------------------------------------

    /** Android version and generic model, for the report header. The names
     * the user gave the phone and its accessories are returned only so the
     * report can remove them. */
    private fun deviceInfo(): Map<String, Any> {
        val names = mutableListOf<String>()
        try {
            Settings.Global.getString(context.contentResolver, Settings.Global.DEVICE_NAME)
                ?.let { names.add(it) }
        } catch (_: Exception) {
        }
        try {
            for (d in audioManager.getDevices(AudioManager.GET_DEVICES_ALL)) {
                val n = d.productName?.toString()
                if (!n.isNullOrBlank()) names.add(n)
            }
        } catch (_: Exception) {
        }
        return mapOf(
            "android" to Build.VERSION.RELEASE,
            "sdk" to Build.VERSION.SDK_INT,
            "model" to Build.MODEL,
            "maker" to Build.MANUFACTURER,
            "names" to names.distinct(),
        )
    }

    /** The trace of the last crash, once (the file is removed). */
    private fun takeLastCrash(): String? {
        val file = File(context.filesDir, CRASH_FILE)
        if (!file.exists()) return null
        return try {
            file.readText()
        } catch (_: Exception) {
            null
        } finally {
            file.delete()
        }
    }

    /**
     * Opens the phone's mail app with the report attached; the user sends it
     * there. The file goes in share_plus's shared cache folder, whose
     * provider is already declared.
     */
    private fun mediaVolume(): Double {
        val max = audioManager.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
        if (max <= 0) return 0.0
        return audioManager.getStreamVolume(AudioManager.STREAM_MUSIC).toDouble() / max
    }

    private fun setMediaVolume(value: Double) {
        val max = audioManager.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
        val step = Math.round(value.coerceIn(0.0, 1.0) * max).toInt()
        if (step != audioManager.getStreamVolume(AudioManager.STREAM_MUSIC)) {
            audioManager.setStreamVolume(AudioManager.STREAM_MUSIC, step, 0)
        }
    }

    private fun sha256(bytes: ByteArray): String =
        MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }

    @Suppress("DEPRECATION")
    private fun signers(info: android.content.pm.PackageInfo?): List<String> {
        if (info == null) return emptyList()
        val signatures = if (Build.VERSION.SDK_INT >= 28) {
            val signing = info.signingInfo ?: return emptyList()
            if (signing.hasMultipleSigners()) signing.apkContentsSigners else signing.signingCertificateHistory
        } else {
            info.signatures
        }
        return signatures?.map { sha256(it.toByteArray()) } ?: emptyList()
    }

    /**
     * The downloaded APK: its package, version, file hash and signing
     * certificates, next to the installed app's own certificates.
     */
    @Suppress("DEPRECATION")
    private fun apkInfo(path: String): Map<String, Any?> {
        val pm = context.packageManager
        val flags = if (Build.VERSION.SDK_INT >= 28) PackageManager.GET_SIGNING_CERTIFICATES else PackageManager.GET_SIGNATURES
        val file = File(path)
        val archive = pm.getPackageArchiveInfo(path, flags)
        val installed = pm.getPackageInfo(context.packageName, flags)
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buffer = ByteArray(1 shl 16)
            while (true) {
                val n = input.read(buffer)
                if (n < 0) break
                digest.update(buffer, 0, n)
            }
        }
        val versionCode = if (archive == null) null else if (Build.VERSION.SDK_INT >= 28) archive.longVersionCode else archive.versionCode.toLong()
        return mapOf(
            "package" to archive?.packageName,
            "versionCode" to versionCode,
            "sha256" to digest.digest().joinToString("") { "%02x".format(it) },
            "signers" to signers(archive),
            "installedSigners" to signers(installed),
            "installedPackage" to context.packageName,
        )
    }

    /** Hands the APK (in cache/share_plus) to Android's installer, which asks. */
    private fun installApk(fileName: String): Boolean {
        val uri = Uri.parse("content://${context.packageName}.flutter.share_provider/cache/$fileName")
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        return try {
            context.startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun sendLogs(to: String, subject: String, text: String, fileName: String, content: String): Boolean {
        val dir = File(context.cacheDir, "share_plus").apply { mkdirs() }
        File(dir, fileName).writeText(content)
        val uri = Uri.parse("content://${context.packageName}.flutter.share_provider/cache/$fileName")
        val send = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_EMAIL, arrayOf(to))
            putExtra(Intent.EXTRA_SUBJECT, subject)
            putExtra(Intent.EXTRA_TEXT, text)
            putExtra(Intent.EXTRA_STREAM, uri)
            clipData = ClipData.newRawUri(fileName, uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            // Only mail apps.
            selector = Intent(Intent.ACTION_SENDTO, Uri.parse("mailto:"))
        }
        return try {
            val chooser = Intent.createChooser(send, subject).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            context.startActivity(chooser)
            true
        } catch (_: Exception) {
            false
        }
    }

    /**
     * Android 12+: the app's own day or night mode, so the opening screen is
     * dark when the app is set to dark (and light when set to light) even if
     * the phone is not.
     */
    private fun setOpeningMode(mode: String): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return false
        val manager = context.getSystemService(Context.UI_MODE_SERVICE) as UiModeManager
        manager.setApplicationNightMode(
            when (mode) {
                "dark" -> UiModeManager.MODE_NIGHT_YES
                "light" -> UiModeManager.MODE_NIGHT_NO
                else -> UiModeManager.MODE_NIGHT_AUTO
            },
        )
        return true
    }

    /** Enables the launcher alias of [palette] and disables the others. */
    private fun setLauncherIcon(palette: String): Boolean {
        val pm = context.packageManager
        // Breeze 3.1.1: never on a TV (its launcher shows the banner; the
        // switch closed the app on its first launch there).
        if (pm.hasSystemFeature(PackageManager.FEATURE_LEANBACK)) return false
        val wanted = "$PALETTE_ALIAS$palette"
        @Suppress("DEPRECATION")
        val activities = pm.getPackageInfo(
            context.packageName,
            PackageManager.GET_ACTIVITIES or PackageManager.MATCH_DISABLED_COMPONENTS,
        ).activities ?: return false
        val aliases = activities.map { it.name }.filter { it.startsWith(PALETTE_ALIAS) }
        if (wanted !in aliases) return false
        // Enable the new icon first, so the app always keeps one.
        for (name in listOf(wanted) + aliases.filter { it != wanted }) {
            val state = if (name == wanted) {
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED
            } else {
                PackageManager.COMPONENT_ENABLED_STATE_DISABLED
            }
            val component = ComponentName(context.packageName, name)
            if (pm.getComponentEnabledSetting(component) != state) {
                pm.setComponentEnabledSetting(component, state, PackageManager.DONT_KILL_APP)
            }
        }
        return true
    }

}
