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
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.OutputStream
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger

/**
 * Breeze 2.5 « Sauvegarde automatique »: writes backups into the folder the
 * user picked with the system folder picker (a Storage Access Framework
 * tree, kept with a persisted permission by the picker). Works the same
 * for a folder of the phone, of the memory card or of a cloud app.
 *
 * Every call runs on one background thread, in order; the result comes
 * back on the main thread. Files are found by display name, directly in
 * the folder.
 */
class BackupFolderChannel private constructor(
    private val context: Context,
    private val channel: MethodChannel,
) : MethodChannel.MethodCallHandler {
    companion object {
        private var current: BackupFolderChannel? = null

        fun attach(context: Context, messenger: BinaryMessenger) {
            val channel = MethodChannel(messenger, "ongaku_android/sauvegarde")
            current = BackupFolderChannel(context, channel).also {
                channel.setMethodCallHandler(it)
            }
        }

        fun detach() {
            current?.let {
                it.channel.setMethodCallHandler(null)
                it.worker.shutdown()
            }
            current = null
        }
    }

    private val worker: ExecutorService = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val open = ConcurrentHashMap<Int, Pair<Uri, OutputStream>>()
    private val nextHandle = AtomicInteger(1)

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        worker.execute {
            val answer: Any? = try {
                handle(call)
            } catch (error: Exception) {
                main.post { result.error("sauvegarde", error.javaClass.simpleName, null) }
                return@execute
            }
            main.post {
                if (answer === Unit) result.notImplemented() else result.success(answer)
            }
        }
    }

    private fun handle(call: MethodCall): Any? {
        val resolver = context.contentResolver
        return when (call.method) {
            "state" -> state(tree(call))
            "label" -> {
                val tree = tree(call)
                query(rootDocument(tree), arrayOf(Document.COLUMN_DISPLAY_NAME)) {
                    if (it.moveToFirst()) it.getString(0) else null
                }
            }
            "list" -> {
                val tree = tree(call)
                val items = mutableListOf<Map<String, Any?>>()
                query(
                    children(tree),
                    arrayOf(
                        Document.COLUMN_DISPLAY_NAME,
                        Document.COLUMN_SIZE,
                        Document.COLUMN_LAST_MODIFIED,
                        Document.COLUMN_MIME_TYPE,
                    ),
                ) { cursor ->
                    while (cursor.moveToNext()) {
                        if (cursor.getString(3) == Document.MIME_TYPE_DIR) continue
                        items.add(
                            mapOf(
                                "name" to cursor.getString(0),
                                "size" to if (cursor.isNull(1)) 0L else cursor.getLong(1),
                                "modified" to if (cursor.isNull(2)) 0L else cursor.getLong(2),
                            ),
                        )
                    }
                }
                items
            }
            "create" -> {
                val tree = tree(call)
                val name = name(call, "name")
                find(tree, name)?.let { DocumentsContract.deleteDocument(resolver, it) }
                val uri = DocumentsContract.createDocument(
                    resolver,
                    rootDocument(tree),
                    "application/octet-stream",
                    name,
                ) ?: throw IllegalStateException("not created")
                val stream = resolver.openOutputStream(uri, "w")
                    ?: throw IllegalStateException("not opened")
                val handle = nextHandle.getAndIncrement()
                open[handle] = uri to stream
                handle
            }
            "append" -> {
                val (_, stream) = open[call.argument<Int>("handle")]
                    ?: throw IllegalStateException("closed")
                stream.write(call.argument<ByteArray>("bytes") ?: ByteArray(0))
                null
            }
            "close" -> {
                val (_, stream) = open.remove(call.argument<Int>("handle"))
                    ?: throw IllegalStateException("closed")
                stream.flush()
                stream.close()
                null
            }
            "abort" -> {
                open.remove(call.argument<Int>("handle"))?.let { (uri, stream) ->
                    try {
                        stream.close()
                    } catch (_: Exception) {
                    }
                    try {
                        DocumentsContract.deleteDocument(resolver, uri)
                    } catch (_: Exception) {
                    }
                }
                null
            }
            "rename" -> {
                val tree = tree(call)
                val from = find(tree, name(call, "name")) ?: return false
                val to = name(call, "to")
                find(tree, to)?.let { DocumentsContract.deleteDocument(resolver, it) }
                try {
                    DocumentsContract.renameDocument(resolver, from, to) != null
                } catch (_: UnsupportedOperationException) {
                    false
                } catch (_: IllegalArgumentException) {
                    false
                }
            }
            "copy" -> {
                val tree = tree(call)
                val from = find(tree, name(call, "name"))
                    ?: throw IllegalStateException("missing")
                val to = name(call, "to")
                find(tree, to)?.let { DocumentsContract.deleteDocument(resolver, it) }
                val target = DocumentsContract.createDocument(
                    resolver,
                    rootDocument(tree),
                    "application/octet-stream",
                    to,
                ) ?: throw IllegalStateException("not created")
                resolver.openInputStream(from).use { input ->
                    resolver.openOutputStream(target, "w").use { output ->
                        if (input == null || output == null) {
                            throw IllegalStateException("not opened")
                        }
                        input.copyTo(output, 256 * 1024)
                    }
                }
                null
            }
            "read" -> {
                val tree = tree(call)
                val uri = find(tree, name(call, "name"))
                    ?: throw IllegalStateException("missing")
                val max = call.argument<Int>("max") ?: -1
                resolver.openInputStream(uri).use { input ->
                    if (input == null) throw IllegalStateException("not opened")
                    if (max < 0) {
                        input.readBytes()
                    } else {
                        val buffer = ByteArray(max)
                        var read = 0
                        while (read < max) {
                            val n = input.read(buffer, read, max - read)
                            if (n < 0) break
                            read += n
                        }
                        buffer.copyOf(read)
                    }
                }
            }
            "delete" -> {
                val tree = tree(call)
                find(tree, name(call, "name"))?.let {
                    DocumentsContract.deleteDocument(resolver, it)
                }
                null
            }
            "release" -> {
                val tree = tree(call)
                try {
                    resolver.releasePersistableUriPermission(
                        tree,
                        Intent.FLAG_GRANT_READ_URI_PERMISSION or
                            Intent.FLAG_GRANT_WRITE_URI_PERMISSION,
                    )
                } catch (_: SecurityException) {
                }
                null
            }
            else -> Unit
        }
    }

    private fun tree(call: MethodCall): Uri {
        val raw = call.argument<String>("tree") ?: throw IllegalArgumentException("tree")
        val uri = Uri.parse(raw)
        if (uri.scheme != "content") throw IllegalArgumentException("tree")
        return uri
    }

    /** A plain file name: no folder part, not empty, not too long. */
    private fun name(call: MethodCall, key: String): String {
        val name = call.argument<String>(key) ?: throw IllegalArgumentException(key)
        if (name.isEmpty() || name.length > 120 || name.contains('/') ||
            name == "." || name == ".."
        ) {
            throw IllegalArgumentException(key)
        }
        return name
    }

    private fun state(tree: Uri): String {
        val granted = context.contentResolver.persistedUriPermissions.any {
            it.uri == tree && it.isWritePermission
        }
        if (!granted) return "denied"
        return try {
            val exists = query(rootDocument(tree), arrayOf(Document.COLUMN_DOCUMENT_ID)) {
                it.moveToFirst()
            } ?: false
            if (exists) "ok" else "missing"
        } catch (_: SecurityException) {
            "denied"
        } catch (_: Exception) {
            "missing"
        }
    }

    private fun rootDocument(tree: Uri): Uri =
        DocumentsContract.buildDocumentUriUsingTree(
            tree,
            DocumentsContract.getTreeDocumentId(tree),
        )

    private fun children(tree: Uri): Uri =
        DocumentsContract.buildChildDocumentsUriUsingTree(
            tree,
            DocumentsContract.getTreeDocumentId(tree),
        )

    /** The document named [name] directly in the folder, if any. */
    private fun find(tree: Uri, name: String): Uri? =
        query(
            children(tree),
            arrayOf(Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME),
        ) { cursor ->
            var found: Uri? = null
            while (cursor.moveToNext()) {
                if (cursor.getString(1) == name) {
                    found = DocumentsContract.buildDocumentUriUsingTree(
                        tree,
                        cursor.getString(0),
                    )
                    break
                }
            }
            found
        }

    private fun <T> query(
        uri: Uri,
        columns: Array<String>,
        read: (android.database.Cursor) -> T,
    ): T? = context.contentResolver.query(uri, columns, null, null, null)?.use(read)
}
