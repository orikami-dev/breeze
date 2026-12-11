/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

package dev.orikami.breeze.sound

import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaRouter2
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.exp
import kotlin.math.log10
import kotlin.math.max

/**
 * Ondéa's player bridge, on its own channel ("ondea_player"):
 *  - the system output switcher (where the music plays: phone, earbuds,
 *    speaker), with the Bluetooth settings as the last resort;
 *  - the loudness envelope of the start or the end of a song, so the
 *    smooth transitions fade on the music, not on silence.
 */
class OndeaPlayerBridge(
    private val context: Context,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {
    private val channel = MethodChannel(messenger, "ondea_player")
    private val main = Handler(Looper.getMainLooper())

    init {
        channel.setMethodCallHandler(this)
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "showOutputSwitcher" -> result.success(showOutputSwitcher())
                "audioEnvelope" -> {
                    val source = call.argument<String>("source")
                    if (source.isNullOrEmpty()) {
                        result.success(null)
                        return
                    }
                    val headers = call.argument<Map<String, String>>("headers") ?: emptyMap()
                    val tail = call.argument<Boolean>("tail") ?: false
                    val spanMs = (call.argument<Number>("spanMs") ?: 30000).toLong()
                    val windowMs = (call.argument<Number>("windowMs") ?: 50).toInt().coerceIn(10, 1000)
                    // Breeze 3.0 (Mix DJ): the bass level too, under lowHz.
                    val lowHz = (call.argument<Number>("lowHz") ?: 0).toDouble().coerceIn(0.0, 1000.0)
                    Thread {
                        val value = try {
                            envelope(source, headers, tail, spanMs, windowMs, lowHz)
                        } catch (e: Exception) {
                            null
                        }
                        main.post { result.success(value) }
                    }.start()
                }
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error("ondea_player", e.message, null)
        }
    }

    // --- Output switcher ---------------------------------------------------

    /** Opens the system's media output panel; returns what was opened. */
    private fun showOutputSwitcher(): String {
        val pkg = context.packageName
        if (Build.VERSION.SDK_INT >= 34) {
            try {
                if (MediaRouter2.getInstance(context).showSystemOutputSwitcher()) return "system"
            } catch (_: Exception) {
            }
        }
        if (Build.VERSION.SDK_INT >= 31) {
            val intent = Intent("com.android.systemui.action.LAUNCH_MEDIA_OUTPUT_DIALOG")
                .setPackage("com.android.systemui")
                .putExtra("package_name", pkg)
            try {
                val receivers = context.packageManager.queryBroadcastReceivers(intent, 0)
                if (receivers.any { isSystem(it.activityInfo?.applicationInfo) }) {
                    context.sendBroadcast(intent)
                    return "system"
                }
            } catch (_: Exception) {
            }
        }
        if (Build.VERSION.SDK_INT >= 30) {
            val intent = Intent("com.android.settings.panel.action.MEDIA_OUTPUT")
                .putExtra("com.android.settings.panel.extra.PACKAGE_NAME", pkg)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            try {
                val activities = context.packageManager.queryIntentActivities(intent, 0)
                if (activities.any { isSystem(it.activityInfo?.applicationInfo) }) {
                    context.startActivity(intent)
                    return "panel"
                }
            } catch (_: Exception) {
            }
        }
        return try {
            context.startActivity(
                Intent(Settings.ACTION_BLUETOOTH_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
            "bluetooth"
        } catch (_: Exception) {
            "none"
        }
    }

    private fun isSystem(info: ApplicationInfo?): Boolean =
        info != null &&
            (info.flags and (ApplicationInfo.FLAG_SYSTEM or ApplicationInfo.FLAG_UPDATED_SYSTEM_APP)) != 0

    // --- Loudness envelope -------------------------------------------------

    /**
     * Decodes the first [spanMs] of the song ([tail] false) or its last
     * [spanMs] ([tail] true) and returns the level (dBFS, RMS) of every
     * window of [windowMs]. Only that part is read, also from a stream.
     */
    private fun envelope(
        source: String,
        headers: Map<String, String>,
        tail: Boolean,
        spanMs: Long,
        windowMs: Int,
        lowHz: Double = 0.0,
    ): Map<String, Any>? {
        val extractor = MediaExtractor()
        var codec: MediaCodec? = null
        try {
            if (source.startsWith("http://") || source.startsWith("https://")) {
                extractor.setDataSource(source, headers)
            } else {
                val path = if (source.startsWith("file:")) Uri.parse(source).path else source
                if (path.isNullOrEmpty()) return null
                extractor.setDataSource(path)
            }
            var track = -1
            var format: MediaFormat? = null
            for (i in 0 until extractor.trackCount) {
                val candidate = extractor.getTrackFormat(i)
                if (candidate.getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true) {
                    track = i
                    format = candidate
                    break
                }
            }
            if (track < 0 || format == null) return null
            extractor.selectTrack(track)
            val durationUs = if (format.containsKey(MediaFormat.KEY_DURATION)) {
                format.getLong(MediaFormat.KEY_DURATION)
            } else {
                -1L
            }
            val fromUs: Long
            val toUs: Long
            if (tail) {
                if (durationUs <= 0) return null
                fromUs = max(0L, durationUs - spanMs * 1000)
                toUs = durationUs
                extractor.seekTo(fromUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
            } else {
                fromUs = 0L
                toUs = spanMs * 1000
            }

            val mime = format.getString(MediaFormat.KEY_MIME) ?: return null
            val decoder = MediaCodec.createDecoderByType(mime)
            codec = decoder
            decoder.configure(format, null, null, 0)
            decoder.start()

            var channels = if (format.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            } else {
                2
            }
            var rate = if (format.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            } else {
                48000
            }
            var floatPcm = false
            val windowUs = windowMs * 1000L
            val count = ((toUs - fromUs) / windowUs + 1).toInt().coerceIn(1, 20000)
            val energy = DoubleArray(count)
            val samples = IntArray(count)
            // Breeze 3.0: bass energy, mono through two one-pole low-pass
            // filters (lib/ongaku/dj/beat_analysis.dart envelopeFromPcm).
            val lowEnergy = if (lowHz > 0) DoubleArray(count) else null
            var low1 = 0.0
            var low2 = 0.0
            var lowA = 0.0
            var lowRate = 0
            val info = MediaCodec.BufferInfo()
            var inputDone = false
            var outputDone = false
            val deadline = System.currentTimeMillis() + 20000

            while (!outputDone && System.currentTimeMillis() < deadline) {
                if (!inputDone) {
                    val inIndex = decoder.dequeueInputBuffer(10000)
                    if (inIndex >= 0) {
                        val buffer = decoder.getInputBuffer(inIndex)
                        val size = if (buffer == null) -1 else extractor.readSampleData(buffer, 0)
                        val time = extractor.sampleTime
                        if (size < 0 || time > toUs) {
                            decoder.queueInputBuffer(inIndex, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            inputDone = true
                        } else {
                            decoder.queueInputBuffer(inIndex, 0, size, time, 0)
                            extractor.advance()
                        }
                    }
                }
                val outIndex = decoder.dequeueOutputBuffer(info, 10000)
                if (outIndex == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    val out = decoder.outputFormat
                    if (out.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                        channels = out.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                    }
                    if (out.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                        rate = out.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                    }
                    floatPcm = Build.VERSION.SDK_INT >= 24 &&
                        out.containsKey(MediaFormat.KEY_PCM_ENCODING) &&
                        out.getInteger(MediaFormat.KEY_PCM_ENCODING) == AudioFormat.ENCODING_PCM_FLOAT
                } else if (outIndex >= 0) {
                    val out = decoder.getOutputBuffer(outIndex)
                    if (out != null && info.size > 0 && channels > 0 && rate > 0) {
                        out.position(info.offset)
                        out.limit(info.offset + info.size)
                        out.order(ByteOrder.nativeOrder())
                        val bytes = if (floatPcm) 4 else 2
                        val frames = info.size / (bytes * channels)
                        for (frame in 0 until frames) {
                            val t = info.presentationTimeUs + frame * 1_000_000L / rate
                            var power = 0.0
                            var mono = 0.0
                            for (c in 0 until channels) {
                                val s = if (floatPcm) {
                                    out.getFloat().toDouble()
                                } else {
                                    out.getShort() / 32768.0
                                }
                                power += s * s
                                mono += s
                            }
                            if (lowEnergy != null) {
                                if (lowRate != rate) {
                                    lowRate = rate
                                    lowA = 1 - exp(-2 * PI * lowHz / rate)
                                }
                                low1 += lowA * (mono / channels - low1)
                                low2 += lowA * (low1 - low2)
                            }
                            if (t < fromUs) continue
                            val window = ((t - fromUs) / windowUs).toInt()
                            if (window >= count) continue
                            energy[window] += power / channels
                            if (lowEnergy != null) lowEnergy[window] += low2 * low2
                            samples[window]++
                        }
                    }
                    decoder.releaseOutputBuffer(outIndex, false)
                    if ((info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) outputDone = true
                }
            }

            val last = samples.indexOfLast { it > 0 }
            if (last < 0) return null
            val levels = ArrayList<Double>(last + 1)
            for (i in 0..last) {
                levels.add(
                    if (samples[i] == 0) -120.0 else 10 * log10(energy[i] / samples[i] + 1e-12),
                )
            }
            val result = mutableMapOf<String, Any>(
                "startMs" to fromUs / 1000,
                "windowMs" to windowMs,
                "durationMs" to (if (durationUs > 0) durationUs / 1000 else -1L),
                "levels" to levels,
            )
            if (lowEnergy != null) {
                val low = ArrayList<Double>(last + 1)
                for (i in 0..last) {
                    low.add(
                        if (samples[i] == 0) -120.0 else 10 * log10(lowEnergy[i] / samples[i] + 1e-12),
                    )
                }
                result["low"] = low
            }
            return result
        } finally {
            try {
                codec?.stop()
            } catch (_: Exception) {
            }
            try {
                codec?.release()
            } catch (_: Exception) {
            }
            extractor.release()
        }
    }
}
