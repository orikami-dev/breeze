/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

package dev.orikami.breeze.platform

import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.database.Cursor
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Binder
import android.os.Build
import android.os.ParcelFileDescriptor
import android.os.Process
import android.os.SystemClock
import android.util.Base64
import android.util.Log
import java.io.File
import java.io.FileNotFoundException
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.Locale

/**
 * Artwork for Android Auto and other media clients, which only load
 * `content://` URIs: the Dart side turns each song's artwork into
 *
 * - `content://<package>.ongaku.art/f/<base64url path>`: a file of the app
 *   (downloaded songs, local files' covers) or a folder cover;
 * - `content://<package>.ongaku.art/w/<base64url https url>`: an online
 *   cover, downloaded once into the cache, full resolution (Breeze 3.0.1:
 *   or a server cover of the app's loopback server, in http).
 *
 * Breeze 3.1: `?s=<pixels>` asks for a small copy (the rows of the car's
 * lists, see [CarArtSize]): made once from the file or the download, kept
 * in a bounded cache, the original served when it cannot be made.
 *
 * Read only. Image files only. Anything outside the app's own storage, and
 * any download, is served to known media clients only (car, system media
 * controls, assistant), so other apps cannot use this provider to read
 * shared storage or reach the network. Breeze 3.0.3: known by name AND
 * checked to be the real one ([CarArtTrust]).
 */
class CarArtProvider : ContentProvider() {
    companion object {
        fun authority(context: Context) = "${context.packageName}.ongaku.art"

        private val IMAGE_EXTENSIONS = setOf("jpg", "jpeg", "png", "webp", "gif", "bmp")
        private const val CACHE_DIR = "ongaku_car_art"
        private const val MAX_BYTES = 8 * 1024 * 1024
        private const val MAX_CACHED_FILES = 400
        private const val CONNECT_TIMEOUT_MS = 8_000
        private const val READ_TIMEOUT_MS = 12_000

        // Breeze 3.1: the small copies of the car's rows.
        private const val THUMB_DIR = "ongaku_car_thumbs"
        private const val MAX_THUMB_FILES = 600
        private const val JPEG_QUALITY = 85
        private const val TAG = "BreezeCarArt"

        /** When the last slow request was noted (see [CarArtSize.mayNote]). */
        @Volatile private var lastNote = 0L
    }

    override fun onCreate(): Boolean = true

    override fun getType(uri: Uri): String {
        val segment = uri.pathSegments.getOrNull(1) ?: return "image/jpeg"
        val name = try {
            decode(segment)
        } catch (_: Exception) {
            return "image/jpeg"
        }
        return when (name.substringAfterLast('.', "").substringBefore('?').lowercase(Locale.ROOT)) {
            "png" -> "image/png"
            "webp" -> "image/webp"
            "gif" -> "image/gif"
            else -> "image/jpeg"
        }
    }

    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
        if (mode != "r") throw SecurityException("Read only")
        val appContext = context ?: throw FileNotFoundException()
        val segments = uri.pathSegments
        if (segments.size != 2) throw FileNotFoundException()
        val value = try {
            decode(segments[1])
        } catch (_: Exception) {
            throw FileNotFoundException()
        }
        val started = SystemClock.elapsedRealtime()
        val size = CarArtSize.parse(uri.getQueryParameter("s"))
        val file = when (segments[0]) {
            "f" -> localFile(appContext, value).let { source ->
                if (size == null) {
                    source
                } else {
                    small(appContext, source, "f\n${source.path}\n${source.lastModified()}\n${source.length()}", size)
                }
            }
            "w" -> downloaded(appContext, value).let { source ->
                if (size == null) source else small(appContext, source, "w\n$value", size)
            }
            else -> throw FileNotFoundException()
        }
        note(segments[0], size, SystemClock.elapsedRealtime() - started)
        return ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
    }

    /**
     * Breeze 3.1: a slow cover in the log (its kind, small or not, the
     * time; never the address), one note per few seconds at most.
     */
    private fun note(kind: String, size: Int?, ms: Long) {
        if (ms < CarArtSize.SLOW_MS) return
        val now = SystemClock.elapsedRealtime()
        if (!CarArtSize.mayNote(now, lastNote)) return
        lastNote = now
        Log.i(TAG, "Car cover kind=$kind small=${size != null} ms=$ms slow")
    }

    /**
     * Breeze 3.1: the copy of [source] at about [size] pixels, made once;
     * [source] itself when it is small already or cannot be read as a
     * picture (a row keeps the cover it had).
     */
    private fun small(context: Context, source: File, what: String, size: Int): File {
        val dir = File(context.cacheDir, THUMB_DIR)
        val target = File(dir, CarArtSize.thumbName(sha256(what), size))
        val lock = synchronized(downloads) { downloads.getOrPut(target.path) { Any() } }
        try {
            synchronized(lock) {
                if (target.isFile && target.length() > 0) {
                    target.setLastModified(System.currentTimeMillis())
                    return target
                }
                return try {
                    shrink(source, dir, target, size) ?: source
                } catch (_: Throwable) {
                    // Out of memory, a broken file: the picture as it is.
                    source
                }
            }
        } finally {
            synchronized(downloads) { downloads.remove(target.path) }
        }
    }

    private fun shrink(source: File, dir: File, target: File, size: Int): File? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(source.path, bounds)
        val width = bounds.outWidth
        val height = bounds.outHeight
        if (!CarArtSize.needsShrink(width, height, size)) return null
        val options = BitmapFactory.Options().apply {
            inSampleSize = CarArtSize.sampleSize(width, height, size)
        }
        val decoded = BitmapFactory.decodeFile(source.path, options) ?: return null
        val (w, h) = CarArtSize.scaled(decoded.width, decoded.height, size)
        val bitmap = if (w != decoded.width || h != decoded.height) {
            Bitmap.createScaledBitmap(decoded, w, h, true).also {
                if (it !== decoded) decoded.recycle()
            }
        } else {
            decoded
        }
        try {
            dir.mkdirs()
            val partial = File.createTempFile("thumb", ".part", dir)
            try {
                FileOutputStream(partial).use { output ->
                    // A picture with transparency (a radio's logo) stays a
                    // PNG; a photo becomes a JPEG.
                    val written = if (bitmap.hasAlpha()) {
                        bitmap.compress(Bitmap.CompressFormat.PNG, 100, output)
                    } else {
                        bitmap.compress(Bitmap.CompressFormat.JPEG, JPEG_QUALITY, output)
                    }
                    if (!written) return null
                }
                if (partial.length() == 0L || !partial.renameTo(target)) return null
            } finally {
                partial.delete()
            }
        } finally {
            bitmap.recycle()
        }
        prune(dir, MAX_THUMB_FILES)
        return target
    }

    private fun decode(segment: String): String = String(
        Base64.decode(segment, Base64.URL_SAFE or Base64.NO_WRAP or Base64.NO_PADDING),
        Charsets.UTF_8,
    )

    /**
     * Breeze 3.0.3: a known media client that is the real one (part of the
     * system or signed by its maker, see [CarArtTrust]); a trusted name was
     * enough before, and any app can take a name that is free on the phone.
     */
    private fun trustedCaller(): Boolean {
        val uid = Binder.getCallingUid()
        if (uid == Process.myUid()) return true
        val caller = try {
            callingPackage
        } catch (_: SecurityException) {
            null
        }
        if (!CarArtTrust.isKnownClient(caller)) return false
        val key = "$caller:$uid"
        synchronized(verified) { verified[key] }?.let { return it }
        val trusted = try {
            verify(caller!!)
        } catch (_: Exception) {
            false
        }
        synchronized(verified) { verified[key] = trusted }
        return trusted
    }

    /** Verdicts by package and uid (a reinstalled app gets another uid). */
    private val verified = HashMap<String, Boolean>()

    private fun verify(caller: String): Boolean {
        val manager = context?.packageManager ?: return false
        val flags = manager.getApplicationInfo(caller, 0).flags
        val systemFlags = ApplicationInfo.FLAG_SYSTEM or ApplicationInfo.FLAG_UPDATED_SYSTEM_APP
        val system = (flags and systemFlags) != 0
        if (system) return CarArtTrust.trusted(caller, true, emptyList())
        return CarArtTrust.trusted(caller, false, certificates(manager, caller))
    }

    /** SHA-256 of the certificates [packageName] is signed with. */
    @Suppress("DEPRECATION")
    private fun certificates(manager: PackageManager, packageName: String): List<String> {
        val signatures = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val info = manager.getPackageInfo(packageName, PackageManager.GET_SIGNING_CERTIFICATES)
                .signingInfo ?: return emptyList()
            // Several signers: all of them. One: it and the keys it had
            // before (a rotated key carries its history).
            if (info.hasMultipleSigners()) info.apkContentsSigners else info.signingCertificateHistory
        } else {
            manager.getPackageInfo(packageName, PackageManager.GET_SIGNATURES).signatures
        } ?: return emptyList()
        val digest = MessageDigest.getInstance("SHA-256")
        return signatures.map { CarArtTrust.hex(digest.digest(it.toByteArray())) }
    }

    private fun isImage(file: File) =
        file.extension.lowercase(Locale.ROOT) in IMAGE_EXTENSIONS

    private fun inside(file: File, dir: File?): Boolean {
        if (dir == null) return false
        val root = dir.canonicalPath.trimEnd('/') + "/"
        return file.path.startsWith(root)
    }

    private fun localFile(context: Context, path: String): File {
        if (!path.startsWith("/")) throw FileNotFoundException()
        val file = File(path).canonicalFile
        val own = inside(file, context.dataDir) || inside(file, context.cacheDir) ||
            inside(file, context.filesDir)
        // Before looking at the file: another app must not learn whether a
        // path outside the app's storage exists.
        if (!own && !trustedCaller()) throw SecurityException("Not allowed")
        if (!isImage(file) || !file.isFile || !file.canRead()) throw FileNotFoundException()
        return file
    }

    private fun downloaded(context: Context, address: String): File {
        if (!trustedCaller()) throw SecurityException("Not allowed")
        val url = try {
            URL(address)
        } catch (_: Exception) {
            throw FileNotFoundException()
        }
        if (url.host.isNullOrEmpty()) throw FileNotFoundException()
        if (url.protocol != "https" && !isLoopbackCover(url)) throw FileNotFoundException()

        val dir = File(context.cacheDir, CACHE_DIR).apply { mkdirs() }
        val target = File(dir, sha256(address) + ".img")
        // Breeze 3.0.2: one download per cover; the car, the lock screen and
        // the watch asking together wait for it instead of starting theirs.
        val lock = synchronized(downloads) { downloads.getOrPut(target.name) { Any() } }
        try {
            synchronized(lock) {
                if (target.isFile && target.length() > 0) {
                    target.setLastModified(System.currentTimeMillis())
                    return target
                }
                for (candidate in listOf(url) + youtubeFallbacks(url)) {
                    try {
                        download(candidate, dir, target)
                        prune(dir, MAX_CACHED_FILES)
                        return target
                    } catch (_: FileNotFoundException) {
                        // The server answered without this picture: the
                        // next address.
                    } catch (_: Exception) {
                        // Breeze 3.0.3: no answer (no network, a timeout):
                        // the other addresses are on the same server, and
                        // each would hold this binder thread for its whole
                        // timeout while the car waits for the app.
                        break
                    }
                }
                throw FileNotFoundException()
            }
        } finally {
            synchronized(downloads) { downloads.remove(target.name) }
        }
    }

    private val downloads = HashMap<String, Any>()

    /**
     * Breeze 3.0.2: YouTube makes its 1280 px frame (`maxresdefault`) for
     * recent videos only; the 640 then the 480 px frames always come. The
     * car showed no cover for older clips.
     */
    private fun youtubeFallbacks(url: URL): List<URL> {
        val host = url.host.lowercase(Locale.ROOT)
        if (host != "i.ytimg.com" && host != "img.youtube.com") return emptyList()
        val match = Regex("^/(vi|vi_webp)/([A-Za-z0-9_-]{11})/(maxresdefault|sddefault)\\.(jpg|webp)$")
            .find(url.path) ?: return emptyList()
        val id = match.groupValues[2]
        val names = if (match.groupValues[3] == "maxresdefault") {
            listOf("sddefault", "hqdefault")
        } else {
            listOf("hqdefault")
        }
        return names.map { URL("https://i.ytimg.com/vi/$id/$it.jpg") }
    }

    private fun download(url: URL, dir: File, target: File) {
        val connection = url.openConnection() as HttpURLConnection
        connection.connectTimeout = CONNECT_TIMEOUT_MS
        connection.readTimeout = READ_TIMEOUT_MS
        connection.instanceFollowRedirects = true
        connection.setRequestProperty("Accept", "image/*")
        try {
            if (connection.responseCode != HttpURLConnection.HTTP_OK) throw FileNotFoundException()
            // Redirects must stay on https (or on the loopback cover server).
            if (connection.url.protocol != "https" && !isLoopbackCover(connection.url)) {
                throw FileNotFoundException()
            }
            val type = connection.contentType?.lowercase(Locale.ROOT) ?: ""
            if (!type.startsWith("image/") && !type.startsWith("application/octet-stream")) {
                throw FileNotFoundException()
            }
            if (connection.contentLengthLong > MAX_BYTES) throw FileNotFoundException()
            val partial = File.createTempFile("art", ".part", dir)
            try {
                var total = 0L
                connection.inputStream.use { input ->
                    FileOutputStream(partial).use { output ->
                        val buffer = ByteArray(16 * 1024)
                        while (true) {
                            val read = input.read(buffer)
                            if (read < 0) break
                            total += read
                            if (total > MAX_BYTES) throw FileNotFoundException()
                            output.write(buffer, 0, read)
                        }
                    }
                }
                if (total == 0L || !partial.renameTo(target)) throw FileNotFoundException()
            } finally {
                partial.delete()
            }
        } finally {
            connection.disconnect()
        }
    }

    /**
     * Breeze 3.0.1: covers of Subsonic servers come from the app's own
     * server on the loopback interface (lib/ongaku/serveurs/
     * server_art_proxy.dart), in plain http: allowed there only, for its
     * `/art/` paths (the network security config allows cleartext to
     * 127.0.0.1 only).
     */
    private fun isLoopbackCover(url: URL): Boolean =
        url.protocol == "http" &&
            (url.host == "127.0.0.1" || url.host == "localhost") &&
            url.path.startsWith("/art/")

    /** Keeps the most recently used covers only. */
    private fun prune(dir: File, max: Int) {
        val files = dir.listFiles { file -> file.name.endsWith(".img") } ?: return
        if (files.size <= max) return
        files.sortedBy { it.lastModified() }
            .take(files.size - max)
            .forEach { it.delete() }
    }

    private fun sha256(text: String): String =
        MessageDigest.getInstance("SHA-256")
            .digest(text.toByteArray(Charsets.UTF_8))
            .joinToString("") { "%02x".format(it) }

    override fun query(
        uri: Uri,
        projection: Array<out String>?,
        selection: String?,
        selectionArgs: Array<out String>?,
        sortOrder: String?,
    ): Cursor? = null

    override fun insert(uri: Uri, values: ContentValues?): Uri? = null

    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?): Int = 0

    override fun update(
        uri: Uri,
        values: ContentValues?,
        selection: String?,
        selectionArgs: Array<out String>?,
    ): Int = 0
}
