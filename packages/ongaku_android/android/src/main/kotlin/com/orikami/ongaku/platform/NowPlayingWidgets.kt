/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

package com.orikami.ongaku.platform

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Shader
import android.view.View
import android.widget.RemoteViews
import java.io.File
import kotlin.math.max
import kotlin.math.min

/** Small widget: artwork, play/pause and next. */
class NowPlayingWidgetSmall : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        NowPlayingWidgets.updateAsync(this, context, WidgetKind.SMALL, ids)
    }
}

/** Large widget: artwork, title, artist, previous/play/next and like. */
class NowPlayingWidgetLarge : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        NowPlayingWidgets.updateAsync(this, context, WidgetKind.LARGE, ids)
    }
}

enum class WidgetKind(val layout: Int, val provider: Class<out AppWidgetProvider>) {
    SMALL(R.layout.ongaku_widget_small, NowPlayingWidgetSmall::class.java),
    LARGE(R.layout.ongaku_widget_large, NowPlayingWidgetLarge::class.java),
}

object NowPlayingWidgets {
    /** Artwork size in pixels: sharp on the large widget, well under the
     *  RemoteViews bitmap memory limit. */
    private const val ART_PX = 480
    private const val DIMMED_ALPHA = 90

    private var cachedKey: String? = null
    private var cachedArt: Bitmap? = null

    /** Redraws every widget of both sizes, off the main thread. */
    fun updateAll(context: Context) {
        val app = context.applicationContext
        NowPlayingStore.worker.execute {
            try {
                val manager = AppWidgetManager.getInstance(app) ?: return@execute
                for (kind in WidgetKind.entries) {
                    val ids = manager.getAppWidgetIds(ComponentName(app, kind.provider))
                    if (ids.isNotEmpty()) update(app, manager, kind, ids)
                }
            } catch (_: Exception) {
                // A launcher without widgets support, or a widget being removed.
            }
        }
    }

    /** From [AppWidgetProvider.onUpdate]: keeps the broadcast alive while drawing. */
    fun updateAsync(provider: AppWidgetProvider, context: Context, kind: WidgetKind, ids: IntArray) {
        val pending = provider.goAsync()
        val app = context.applicationContext
        NowPlayingStore.worker.execute {
            try {
                update(app, AppWidgetManager.getInstance(app), kind, ids)
            } catch (_: Exception) {
            } finally {
                pending.finish()
            }
        }
    }

    private fun update(context: Context, manager: AppWidgetManager, kind: WidgetKind, ids: IntArray) {
        val state = NowPlayingStore.load(context)
        val art = if (state.hasItem) artwork(state.artPath) else null
        for (id in ids) {
            manager.updateAppWidget(id, build(context, kind, state, art))
        }
    }

    private fun build(
        context: Context,
        kind: WidgetKind,
        state: NowPlayingState,
        art: Bitmap?,
    ): RemoteViews {
        val views = RemoteViews(context.packageName, kind.layout)

        if (art != null) {
            views.setImageViewBitmap(R.id.ongaku_widget_art, art)
        } else {
            views.setImageViewResource(R.id.ongaku_widget_art, R.drawable.ongaku_w_placeholder)
        }

        val playLabel = context.getString(
            if (state.playing) R.string.ongaku_widget_pause else R.string.ongaku_widget_play,
        )
        views.setImageViewResource(
            R.id.ongaku_widget_play,
            if (state.playing) R.drawable.ongaku_w_pause else R.drawable.ongaku_w_play,
        )
        views.setContentDescription(R.id.ongaku_widget_play, playLabel)
        views.setOnClickPendingIntent(
            R.id.ongaku_widget_play,
            MediaCommands.pendingIntent(context, MediaCommand.PLAY_PAUSE),
        )
        views.setOnClickPendingIntent(
            R.id.ongaku_widget_next,
            MediaCommands.pendingIntent(context, MediaCommand.NEXT),
        )
        // Radio streams have no next or previous song.
        val skipAlpha = if (state.live) DIMMED_ALPHA else 255
        views.setInt(R.id.ongaku_widget_next, "setImageAlpha", skipAlpha)

        openApp(context)?.let { views.setOnClickPendingIntent(R.id.ongaku_widget_art, it) }

        if (kind == WidgetKind.LARGE) {
            val title = if (state.hasItem && state.title.isNotBlank()) {
                state.title
            } else {
                context.getString(R.string.ongaku_widget_name)
            }
            val subtitle = when {
                !state.hasItem -> context.getString(R.string.ongaku_widget_nothing)
                state.artist.isNotBlank() -> state.artist
                else -> context.getString(R.string.ongaku_widget_name)
            }
            views.setTextViewText(R.id.ongaku_widget_title, title)
            views.setTextViewText(R.id.ongaku_widget_artist, subtitle)
            openApp(context)?.let { views.setOnClickPendingIntent(R.id.ongaku_widget_texts, it) }

            views.setOnClickPendingIntent(
                R.id.ongaku_widget_previous,
                MediaCommands.pendingIntent(context, MediaCommand.PREVIOUS),
            )
            views.setInt(R.id.ongaku_widget_previous, "setImageAlpha", skipAlpha)

            views.setImageViewResource(
                R.id.ongaku_widget_like,
                if (state.liked) R.drawable.ongaku_w_star else R.drawable.ongaku_w_star_outline,
            )
            views.setContentDescription(
                R.id.ongaku_widget_like,
                context.getString(
                    if (state.liked) R.string.ongaku_widget_unlike else R.string.ongaku_widget_like,
                ),
            )
            views.setOnClickPendingIntent(
                R.id.ongaku_widget_like,
                MediaCommands.pendingIntent(context, MediaCommand.LIKE),
            )
            views.setViewVisibility(
                R.id.ongaku_widget_like,
                if (state.hasItem) View.VISIBLE else View.INVISIBLE,
            )
        }
        return views
    }

    private fun openApp(context: Context): PendingIntent? {
        val intent = context.packageManager.getLaunchIntentForPackage(context.packageName)
            ?: return null
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED)
        return PendingIntent.getActivity(
            context,
            0,
            intent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
    }

    /** The artwork file, square and rounded, or null. Cached by file and date. */
    @Synchronized
    private fun artwork(path: String): Bitmap? {
        if (path.isBlank()) return null
        val file = File(path)
        if (!file.isFile || !file.canRead()) return null
        val key = "$path:${file.lastModified()}:${file.length()}"
        if (key == cachedKey) return cachedArt
        val bitmap = decodeSquare(file, ART_PX)?.let { rounded(it) }
        cachedKey = key
        cachedArt = bitmap
        return bitmap
    }

    private fun decodeSquare(file: File, size: Int): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(file.path, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
        var sample = 1
        while (min(bounds.outWidth, bounds.outHeight) / (sample * 2) >= size) sample *= 2
        val options = BitmapFactory.Options().apply { inSampleSize = sample }
        val decoded = BitmapFactory.decodeFile(file.path, options) ?: return null
        // Centre square (YouTube artwork is 16:9 with the cover in the middle).
        val side = min(decoded.width, decoded.height)
        val x = (decoded.width - side) / 2
        val y = (decoded.height - side) / 2
        val square = Bitmap.createBitmap(decoded, x, y, side, side)
        if (side <= size) return square
        return Bitmap.createScaledBitmap(square, size, size, true)
    }

    private fun rounded(source: Bitmap): Bitmap {
        val side = source.width
        val output = Bitmap.createBitmap(side, side, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(output)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG).apply {
            shader = BitmapShader(source, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP).apply {
                setLocalMatrix(Matrix())
            }
        }
        val radius = max(4f, side * 0.1f)
        canvas.drawRoundRect(RectF(0f, 0f, side.toFloat(), side.toFloat()), radius, radius, paint)
        return output
    }
}
