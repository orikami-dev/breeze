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

import android.annotation.TargetApi
import android.app.Activity
import android.content.ContentUris
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.provider.MediaStore
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/**
 * Breeze 2.5 « Modifier les infos »: lets the tag editor (lib/ongaku/tags/)
 * write the phone's music files.
 *
 * A file of the phone's music library belongs to MediaStore. On Android 11
 * and later the app asks the user once for the whole batch
 * (MediaStore.createWriteRequest: one system dialog listing the files),
 * then replaces each file's content through the media provider with a
 * copy the Dart side built and checked. No « all files » access. Before
 * Android 11 only files the app may already write are written.
 *
 * Its own plugin (channel "breeze/tags"), added to the engine by
 * OngakuAndroidPlugin, so it can open the system dialog from the activity
 * and get its answer.
 */
class BreezeTagsPlugin :
    FlutterPlugin,
    ActivityAware,
    MethodChannel.MethodCallHandler,
    PluginRegistry.ActivityResultListener {

    companion object {
        private const val REQUEST_WRITE = 7310
        private const val MAX_PATHS = 1000
        private const val MAX_IMAGE_BYTES = 40L * 1024 * 1024

        /** Adds the plugin to the engine of [binding] once. */
        fun register(binding: FlutterPlugin.FlutterPluginBinding) {
            try {
                val plugins = binding.flutterEngine.plugins
                if (!plugins.has(BreezeTagsPlugin::class.java)) plugins.add(BreezeTagsPlugin())
            } catch (_: Exception) {
            }
        }
    }

    private lateinit var context: Context
    private var channel: MethodChannel? = null
    private var activity: Activity? = null
    private var activityBinding: ActivityPluginBinding? = null
    private val main = Handler(Looper.getMainLooper())
    private val io = Executors.newSingleThreadExecutor()

    /** The media item of each path asked for. */
    private val uris = HashMap<String, Uri>()

    /** The batch waiting for the user's answer. */
    private var pending: Pair<MethodChannel.Result, Map<String, Boolean>>? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "breeze/tags").also {
            it.setMethodCallHandler(this)
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        io.shutdown()
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding.activity
        activityBinding = binding
        binding.addActivityResultListener(this)
    }

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
        onAttachedToActivity(binding)

    override fun onDetachedFromActivity() {
        activityBinding?.removeActivityResultListener(this)
        activityBinding = null
        activity = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "requestWrite" -> requestWrite(paths(call.argument<List<Any?>>("paths")), result)
            "replace" -> {
                val target = call.argument<String>("target")
                val source = call.argument<String>("source")
                if (!safePath(target) || source == null || !ownFile(source)) {
                    result.error("breeze_tags", "bad path", null)
                    return
                }
                background(result) { replace(target!!, source); null }
            }
            "scan" -> {
                val list = paths(call.argument<List<Any?>>("paths"))
                if (list.isNotEmpty()) {
                    MediaScannerConnection.scanFile(context, list.toTypedArray(), null, null)
                }
                result.success(null)
            }
            "coverJpeg" -> {
                val path = call.argument<String>("path")
                val maxSide = (call.argument<Int>("maxSide") ?: 1000).coerceIn(200, 2000)
                val maxBytes = (call.argument<Int>("maxBytes") ?: 500_000).coerceIn(50_000, 2_000_000)
                if (path == null || !ownFile(path)) {
                    result.error("breeze_tags", "bad path", null)
                    return
                }
                background(result) { coverJpeg(path, maxSide, maxBytes) }
            }
            else -> result.notImplemented()
        }
    }

    private fun paths(raw: List<Any?>?): List<String> =
        raw.orEmpty().filterIsInstance<String>().filter(::safePath).distinct().take(MAX_PATHS)

    /** A music file of shared storage, as the library lists them. */
    private fun safePath(path: String?): Boolean =
        path != null && path.startsWith("/") && !path.contains("/../") &&
            !path.endsWith("/..") && path.length < 4096

    /** A file of the app's own folders (the copies the Dart side built). */
    private fun ownFile(path: String): Boolean {
        if (!safePath(path)) return false
        val canonical = try { File(path).canonicalPath } catch (_: Exception) { return false }
        val roots = listOfNotNull(context.filesDir, context.cacheDir, context.dataDir, context.noBackupFilesDir)
            .map { it.canonicalPath }
        return roots.any { canonical.startsWith("$it/") }
    }

    private fun background(result: MethodChannel.Result, task: () -> Any?) {
        io.execute {
            try {
                val value = task()
                main.post { result.success(value) }
            } catch (error: Exception) {
                main.post { result.error("breeze_tags", error.javaClass.simpleName, null) }
            }
        }
    }

    // ------------------------------------------------------------ consent

    private fun requestWrite(paths: List<String>, result: MethodChannel.Result) {
        io.execute {
            val answer = LinkedHashMap<String, Boolean>()
            val needed = ArrayList<Uri>()
            for (path in paths) {
                if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
                    answer[path] = File(path).canWrite()
                    continue
                }
                val uri = mediaUri(path)
                if (uri == null) {
                    answer[path] = false
                    continue
                }
                uris[path] = uri
                val granted = context.checkUriPermission(
                    uri,
                    Process.myPid(),
                    Process.myUid(),
                    Intent.FLAG_GRANT_WRITE_URI_PERMISSION,
                ) == PackageManager.PERMISSION_GRANTED
                answer[path] = granted
                if (!granted) needed.add(uri)
            }
            main.post { askUser(needed, answer, result) }
        }
    }

    private fun askUser(
        needed: List<Uri>,
        answer: Map<String, Boolean>,
        result: MethodChannel.Result,
    ) {
        if (needed.isEmpty() || Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            result.success(answer)
            return
        }
        val host = activity
        if (host == null || pending != null) {
            result.success(answer)
            return
        }
        try {
            val request = MediaStore.createWriteRequest(context.contentResolver, needed)
            pending = result to answer
            host.startIntentSenderForResult(request.intentSender, REQUEST_WRITE, null, 0, 0, 0)
        } catch (_: Exception) {
            pending = null
            result.success(answer)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_WRITE) return false
        val (result, answer) = pending ?: return true
        pending = null
        val allowed = resultCode == Activity.RESULT_OK
        result.success(
            answer.mapValues { (path, granted) -> granted || (allowed && uris.containsKey(path)) },
        )
        return true
    }

    /** The MediaStore item of [path]; scanned first when the index lacks it. */
    @TargetApi(Build.VERSION_CODES.R)
    private fun mediaUri(path: String): Uri? {
        uris[path]?.let { return it }
        val collection = MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL)
        val projection = arrayOf(MediaStore.MediaColumns._ID, MediaStore.MediaColumns.VOLUME_NAME)
        try {
            context.contentResolver.query(
                collection,
                projection,
                "${MediaStore.MediaColumns.DATA}=?",
                arrayOf(path),
                null,
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val id = cursor.getLong(0)
                    val volume = cursor.getString(1) ?: MediaStore.VOLUME_EXTERNAL
                    return ContentUris.withAppendedId(MediaStore.Audio.Media.getContentUri(volume), id)
                }
            }
        } catch (_: Exception) {
        }
        // Not indexed yet (a file just copied): the scanner gives its item.
        val latch = CountDownLatch(1)
        var scanned: Uri? = null
        MediaScannerConnection.scanFile(context, arrayOf(path), null) { _, uri ->
            scanned = uri
            latch.countDown()
        }
        latch.await(8, TimeUnit.SECONDS)
        return scanned?.takeIf { it.authority == MediaStore.AUTHORITY }
    }

    // ------------------------------------------------------------- writes

    /** Replaces [target]'s content with [source]'s bytes, then checks the length. */
    private fun replace(target: String, source: String) {
        val length = File(source).length()
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            FileInputStream(source).use { input ->
                FileOutputStream(target, false).use { output ->
                    input.copyTo(output, 1 shl 20)
                    output.fd.sync()
                }
            }
        } else {
            val uri = mediaUri(target) ?: throw IllegalStateException("not in MediaStore")
            val descriptor = context.contentResolver.openFileDescriptor(uri, "rwt")
                ?: throw IllegalStateException("no descriptor")
            descriptor.use { pfd ->
                FileInputStream(source).use { input ->
                    FileOutputStream(pfd.fileDescriptor).use { output ->
                        input.copyTo(output, 1 shl 20)
                        output.flush()
                        pfd.fileDescriptor.sync()
                    }
                }
            }
        }
        if (File(target).length() != length) throw IllegalStateException("length")
    }

    // ------------------------------------------------------------- covers

    /** [path] as a JPEG of at most [maxSide] px and about [maxBytes]. */
    private fun coverJpeg(path: String, maxSide: Int, maxBytes: Int): ByteArray? {
        val file = File(path)
        if (!file.isFile || file.length() > MAX_IMAGE_BYTES) return null
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
        var sample = 1
        while (bounds.outWidth / (sample * 2) >= maxSide && bounds.outHeight / (sample * 2) >= maxSide) {
            sample *= 2
        }
        val decoded = BitmapFactory.decodeFile(
            path,
            BitmapFactory.Options().apply { inSampleSize = sample },
        ) ?: return null
        val scale = maxSide.toFloat() / maxOf(decoded.width, decoded.height)
        val bitmap = if (scale < 1f) {
            Bitmap.createScaledBitmap(
                decoded,
                (decoded.width * scale).toInt().coerceAtLeast(1),
                (decoded.height * scale).toInt().coerceAtLeast(1),
                true,
            ).also { if (it !== decoded) decoded.recycle() }
        } else {
            decoded
        }
        try {
            for (quality in intArrayOf(88, 80, 70, 60, 50)) {
                val out = ByteArrayOutputStream()
                bitmap.compress(Bitmap.CompressFormat.JPEG, quality, out)
                if (out.size() <= maxBytes || quality == 50) return out.toByteArray()
            }
            return null
        } finally {
            bitmap.recycle()
        }
    }
}
