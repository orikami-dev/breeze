/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

package dev.orikami.breeze.platform

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import java.io.File

/**
 * Breeze 2.5 « Réveil »: the alarm's own player, for when the app cannot
 * play (killed, no network, before the first unlock). It needs nothing
 * but the phone:
 *
 *  1. the downloaded songs the app listed for this alarm, in turn;
 *  2. else Android's alarm sound (RingtoneManager), in a loop;
 *  3. else notes made here (AudioTrack), in a loop.
 *
 * It plays on the alarm volume (USAGE_ALARM): heard on the speaker even
 * with headphones left plugged in, allowed by « Ne pas déranger » when
 * alarms are, and the media volume is never touched. The rise is the
 * player's own gain, from near silence to full.
 */
class ReveilRinger(
    private val context: Context,
    private val alarm: ReveilAlarm,
    private val onTrack: (title: String, artist: String) -> Unit,
) {
    private val handler = Handler(Looper.getMainLooper())
    private val audio = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
    private val attributes = AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_ALARM)
        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
        .build()

    private var player: MediaPlayer? = null
    private var track: AudioTrack? = null
    private var index = 0
    private var failures = 0
    private var startedAt = 0L
    private var stopped = false
    private var pausedByFocus = false
    private var focusRequest: AudioFocusRequest? = null

    private val files: List<ReveilTrack> = alarm.tracks.filter {
        try {
            val file = File(it.path)
            file.isFile && file.canRead() && file.length() > 0
        } catch (_: Exception) {
            false
        }
    }

    private val focusListener = AudioManager.OnAudioFocusChangeListener { change ->
        when (change) {
            AudioManager.AUDIOFOCUS_LOSS, AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
                // A phone call: quiet until it ends.
                pausedByFocus = true
                try {
                    player?.takeIf { it.isPlaying }?.pause()
                    track?.pause()
                } catch (_: Exception) {
                }
            }
            AudioManager.AUDIOFOCUS_GAIN -> if (pausedByFocus && !stopped) {
                pausedByFocus = false
                try {
                    player?.start()
                    track?.play()
                } catch (_: Exception) {
                }
            }
        }
    }

    private val ramp = object : Runnable {
        override fun run() {
            if (stopped) return
            applyGain()
            handler.postDelayed(this, 200)
        }
    }

    private fun gain(): Float = ReveilLogic.rampGain(
        System.currentTimeMillis() - startedAt,
        alarm.rampSeconds * 1000L,
    )

    private fun applyGain() {
        val g = gain()
        try {
            player?.setVolume(g, g)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) track?.setVolume(g)
        } catch (_: Exception) {
        }
    }

    fun start() {
        startedAt = System.currentTimeMillis()
        requestFocus()
        index = ReveilLogic.startIndex(startedAt, files.size)
        if (files.isEmpty()) playSystemSound() else playFile()
        handler.post(ramp)
    }

    fun stop() {
        stopped = true
        handler.removeCallbacksAndMessages(null)
        releasePlayer()
        try {
            track?.stop()
            track?.release()
        } catch (_: Exception) {
        }
        track = null
        abandonFocus()
    }

    private fun requestFocus() {
        val audio = audio ?: return
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
                    .setAudioAttributes(attributes)
                    .setOnAudioFocusChangeListener(focusListener, handler)
                    .build()
                focusRequest = request
                audio.requestAudioFocus(request)
            } else {
                @Suppress("DEPRECATION")
                audio.requestAudioFocus(
                    focusListener,
                    AudioManager.STREAM_ALARM,
                    AudioManager.AUDIOFOCUS_GAIN_TRANSIENT,
                )
            }
        } catch (_: Exception) {
        }
    }

    private fun abandonFocus() {
        val audio = audio ?: return
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                focusRequest?.let { audio.abandonAudioFocusRequest(it) }
            } else {
                @Suppress("DEPRECATION")
                audio.abandonAudioFocus(focusListener)
            }
        } catch (_: Exception) {
        }
    }

    private fun releasePlayer() {
        try {
            player?.setOnCompletionListener(null)
            player?.setOnErrorListener(null)
            player?.release()
        } catch (_: Exception) {
        }
        player = null
    }

    private fun newPlayer(): MediaPlayer {
        releasePlayer()
        val created = MediaPlayer()
        created.setAudioAttributes(attributes)
        created.setWakeMode(context.applicationContext, PowerManager.PARTIAL_WAKE_LOCK)
        val g = gain()
        created.setVolume(g, g)
        player = created
        return created
    }

    private fun playFile() {
        if (stopped) return
        if (files.isEmpty() || failures >= files.size) {
            playSystemSound()
            return
        }
        val song = files[index % files.size]
        try {
            val created = newPlayer()
            created.setDataSource(song.path)
            created.setOnPreparedListener {
                if (stopped) return@setOnPreparedListener
                failures = 0
                applyGain()
                if (!pausedByFocus) it.start()
                onTrack(song.title, song.artist)
            }
            created.setOnCompletionListener {
                index++
                playFile()
            }
            created.setOnErrorListener { _, _, _ ->
                failures++
                index++
                handler.post { playFile() }
                true
            }
            created.prepareAsync()
        } catch (_: Exception) {
            failures++
            index++
            handler.post { playFile() }
        }
    }

    private fun systemSounds(): List<Uri> {
        val list = ArrayList<Uri>()
        fun add(get: () -> Uri?) {
            try {
                get()?.let { if (it !in list) list.add(it) }
            } catch (_: Exception) {
            }
        }
        add { RingtoneManager.getActualDefaultRingtoneUri(context, RingtoneManager.TYPE_ALARM) }
        add { Settings.System.DEFAULT_ALARM_ALERT_URI }
        add { RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM) }
        add { RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE) }
        add { RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION) }
        return list
    }

    private fun playSystemSound(from: Int = 0) {
        if (stopped) return
        val sounds = systemSounds()
        if (from >= sounds.size) {
            playNotes()
            return
        }
        try {
            val created = newPlayer()
            created.setDataSource(context, sounds[from])
            created.isLooping = true
            created.setOnPreparedListener {
                if (stopped) return@setOnPreparedListener
                applyGain()
                if (!pausedByFocus) it.start()
                onTrack("", "")
            }
            created.setOnErrorListener { _, _, _ ->
                handler.post { playSystemSound(from + 1) }
                true
            }
            created.prepareAsync()
        } catch (_: Exception) {
            handler.post { playSystemSound(from + 1) }
        }
    }

    /** The last resort: nothing to read, nothing to open. */
    private fun playNotes() {
        if (stopped || Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        releasePlayer()
        try {
            val rate = 44_100
            val notes = ReveilLogic.chime("done", rate)
            // The notes, then as long a silence.
            val samples = ShortArray(notes.size * 2)
            System.arraycopy(notes, 0, samples, 0, notes.size)
            val created = AudioTrack.Builder()
                .setAudioAttributes(attributes)
                .setAudioFormat(
                    AudioFormat.Builder()
                        .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                        .setSampleRate(rate)
                        .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                        .build(),
                )
                .setBufferSizeInBytes(samples.size * 2)
                .setTransferMode(AudioTrack.MODE_STATIC)
                .build()
            created.write(samples, 0, samples.size)
            created.setLoopPoints(0, samples.size, -1)
            created.setVolume(gain())
            track = created
            if (!pausedByFocus) created.play()
            onTrack("", "")
        } catch (_: Exception) {
        }
    }

    companion object {
        /**
         * The alarm volume goes to [percent] for the ring (what it was
         * is kept, also across a crash) and comes back in [restoreStream].
         */
        fun raiseStream(context: Context, percent: Int) {
            val audio = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return
            try {
                if (ReveilStore.streamBefore(context) < 0) {
                    ReveilStore.setStreamBefore(context, audio.getStreamVolume(AudioManager.STREAM_ALARM))
                }
                val max = audio.getStreamMaxVolume(AudioManager.STREAM_ALARM)
                audio.setStreamVolume(
                    AudioManager.STREAM_ALARM,
                    ReveilLogic.streamIndex(percent, max),
                    0,
                )
            } catch (_: Exception) {
            }
        }

        fun restoreStream(context: Context) {
            val before = ReveilStore.streamBefore(context)
            if (before < 0) return
            val audio = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
            try {
                audio?.setStreamVolume(AudioManager.STREAM_ALARM, before, 0)
            } catch (_: Exception) {
            }
            ReveilStore.setStreamBefore(context, -1)
        }

        /** A phone call is on, or the phone rings. */
        fun inCall(context: Context): Boolean {
            val audio = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return false
            return try {
                when (audio.mode) {
                    AudioManager.MODE_IN_CALL,
                    AudioManager.MODE_IN_COMMUNICATION,
                    AudioManager.MODE_RINGTONE,
                    -> true
                    else -> false
                }
            } catch (_: Exception) {
                false
            }
        }
    }
}

/** Breeze 2.5 « Concentration »: the chime at each change of period. */
object FocusChime {
    private val handler = Handler(Looper.getMainLooper())

    /** Plays the notes of [kind] once, mixed with the music (no audio
     *  focus is taken: the music does not stop for it). */
    fun play(kind: String) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        try {
            val rate = 44_100
            val samples = ReveilLogic.chime(kind, rate)
            val track = AudioTrack.Builder()
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                        .build(),
                )
                .setAudioFormat(
                    AudioFormat.Builder()
                        .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                        .setSampleRate(rate)
                        .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                        .build(),
                )
                .setBufferSizeInBytes(samples.size * 2)
                .setTransferMode(AudioTrack.MODE_STATIC)
                .build()
            track.write(samples, 0, samples.size)
            track.play()
            handler.postDelayed({
                try {
                    track.stop()
                    track.release()
                } catch (_: Exception) {
                }
            }, samples.size * 1000L / rate + 300)
        } catch (_: Exception) {
        }
    }
}
