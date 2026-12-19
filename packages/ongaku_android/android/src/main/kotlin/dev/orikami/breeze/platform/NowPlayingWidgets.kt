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

import android.app.Activity
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.res.ColorStateList
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Shader
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import android.text.format.DateUtils
import android.util.SizeF
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import java.io.File
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min

/*
 * Breeze 2.3: the home screen widgets, in the app's glass.
 *
 *  - Breeze · Lecteur compact (NowPlayingWidgetSmall): the mini player pill.
 *  - Breeze · Lecteur (NowPlayingWidgetLarge): the card, 2 x 2 to 5 x 3.
 *  - Breeze · Raccourcis (ShortcutsWidget): chips that start something.
 *
 * The two player classes keep the names of the 2.0 widgets, so a widget
 * already on a home screen is redrawn in the new look after the update.
 *
 * Nothing here runs on a timer: the player sends each change (a new song,
 * play or pause, a seek, a like, the theme) and the widgets are drawn once.
 * The colours come from the app (WidgetStyle); the sizes from the layouts
 * and WidgetLogic.
 */

/** A widget of the family: its provider, and the layouts it can take. */
enum class WidgetKind(val variants: List<WidgetVariant>, private val fallback: WidgetLayout) {
    COMPACT(WidgetLogic.compact, WidgetLayout.PILL),
    PLAYER(WidgetLogic.player, WidgetLayout.WIDE),
    SHORTCUTS(WidgetLogic.shortcuts, WidgetLayout.SHORTCUTS_ROW),
    ;

    val provider: Class<out AppWidgetProvider>
        get() = when (this) {
            COMPACT -> NowPlayingWidgetSmall::class.java
            PLAYER -> NowPlayingWidgetLarge::class.java
            SHORTCUTS -> ShortcutsWidget::class.java
        }

    /** The variant of a widget whose size the launcher did not say: the
     *  one it is added with (4 x 1 or 4 x 2). */
    val initial: WidgetVariant
        get() = variants.last { it.layout == fallback && it.minWidth <= 250 }
}

/** Common to the three widgets: redraw on request, and on a new size. */
abstract class BreezeWidgetProvider(private val kind: WidgetKind) : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        NowPlayingWidgets.updateAsync(this, context, kind, ids)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        manager: AppWidgetManager,
        id: Int,
        options: Bundle?,
    ) {
        // From Android 12 on the launcher holds every size and picks one
        // by itself; before, the widget is drawn again for its new size.
        if (Build.VERSION.SDK_INT < 31) {
            NowPlayingWidgets.updateAsync(this, context, kind, intArrayOf(id))
        }
    }
}

/** Breeze · Lecteur compact (the small widget of 2.0). */
class NowPlayingWidgetSmall : BreezeWidgetProvider(WidgetKind.COMPACT)

/** Breeze · Lecteur (the large widget of 2.0). */
class NowPlayingWidgetLarge : BreezeWidgetProvider(WidgetKind.PLAYER)

/** Breeze · Raccourcis: Mix du jour, Favoris, Radio hors ligne, Reprendre. */
class ShortcutsWidget : BreezeWidgetProvider(WidgetKind.SHORTCUTS)

/**
 * Opens the app for a chip of the Raccourcis widget: leaves what was asked
 * for the player (NowPlayingStore.setLaunchAction, as the Quick Settings
 * tile does), then shows the app. An activity, since only an activity may
 * open another one from the home screen. Not exported: only the widget's
 * own PendingIntents reach it.
 */
class WidgetLaunchActivity : Activity() {
    companion object {
        const val MIX = "mix"
        const val FAVORITES = "favorites"
        const val OFFLINE_RADIO = "offlineRadio"
        private val ACTIONS = setOf(
            MIX,
            FAVORITES,
            OFFLINE_RADIO,
            NowPlayingTileService.LAUNCH_PLAY,
            // Breeze 3.1: « Touchez pour lancer la lecture » after a
            // Bluetooth connection (PlaybackStart).
            PlaybackStart.LAUNCH_CONNECT,
        )
        private const val ACTION_PREFIX = "dev.orikami.breeze.platform.SHORTCUT."

        fun pendingIntent(context: Context, action: String): PendingIntent {
            val intent = Intent(context, WidgetLaunchActivity::class.java)
                .setAction(ACTION_PREFIX + action)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_NO_ANIMATION)
            return PendingIntent.getActivity(
                context,
                7200 + ACTIONS.indexOf(action),
                intent,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        try {
            val action = intent?.action?.removePrefix(ACTION_PREFIX)
            val launch = packageManager.getLaunchIntentForPackage(packageName)
            if (action != null && action in ACTIONS && launch != null) {
                launch.addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED,
                )
                NowPlayingStore.setLaunchAction(this, action)
                PlaybackStart.cancelTapToPlay(this)
                startActivity(launch)
                // A player already running takes the request once the app
                // is in front; a new one reads it when it starts.
                NowPlayingStore.main.postDelayed({ OngakuAndroidPlugin.notifyLaunchAction() }, 700)
            }
        } catch (_: Exception) {
            NowPlayingStore.takeLaunchAction(this)
        }
        finish()
    }
}

object NowPlayingWidgets {
    /** Largest artwork sent to a widget, in pixels (360 kB as a bitmap). */
    private const val ART_MAX_PX = 300

    /** Buttons that do nothing now (no next on a radio): dimmed. */
    private const val DIMMED_ALPHA = 0x5A

    /** Chips, and the bar's track: the text colour, faint. */
    private const val GHOST_ALPHA = 0x1F
    private const val TRACK_ALPHA = 0x99

    /** Corner of the artwork as a part of its side, where the bitmap is
     *  rounded here instead of clipped by its view. */
    private const val ROUND_SMALL = 0.25f
    private const val ROUND_CARD = 0.16f
    private const val ROUND_LARGE = 0.085f

    private val artCache = LinkedHashMap<String, Bitmap?>()

    /** Redraws every widget of the family, off the main thread. */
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

    /** From a provider: keeps the broadcast alive while drawing. */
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
        val scene = Scene(context, state, state.style ?: defaultStyle(context))
        for (id in ids) {
            manager.updateAppWidget(id, build(scene, manager, kind, id))
        }
    }

    /** The glass of the default theme (res/values/breeze_widget_colors.xml),
     *  until the app sends its own. */
    private fun defaultStyle(context: Context): WidgetStyle {
        fun glass(surface: Int, text: Int, secondary: Int, accent: Int, onAccent: Int): GlassColors {
            val color = context.getColor(surface)
            return GlassColors(
                surface = WidgetLogic.withAlpha(color, 255),
                surfaceAlpha = color ushr 24,
                text = context.getColor(text),
                textSecondary = context.getColor(secondary),
                accent = context.getColor(accent),
                onAccent = context.getColor(onAccent),
            )
        }
        return WidgetStyle(
            mode = "system",
            day = glass(
                R.color.breeze_w_surface_day,
                R.color.breeze_w_text_day,
                R.color.breeze_w_text_secondary_day,
                R.color.breeze_w_accent_day,
                R.color.breeze_w_on_accent_day,
            ),
            night = glass(
                R.color.breeze_w_surface_night,
                R.color.breeze_w_text_night,
                R.color.breeze_w_text_secondary_night,
                R.color.breeze_w_accent_night,
                R.color.breeze_w_on_accent_night,
            ),
        )
    }

    private fun build(scene: Scene, manager: AppWidgetManager, kind: WidgetKind, id: Int): RemoteViews {
        if (Build.VERSION.SDK_INT >= 31) {
            // Every size at once: the launcher shows the one that fits, and
            // changes by itself when the widget is resized or the phone is
            // unfolded or turned.
            val sizes = LinkedHashMap<SizeF, RemoteViews>()
            for (variant in kind.variants) {
                sizes[SizeF(variant.minWidth.toFloat(), variant.minHeight.toFloat())] =
                    scene.draw(variant, clipsArtwork = true)
            }
            return RemoteViews(sizes)
        }
        return scene.draw(variantFor(scene.context, manager, kind, id), clipsArtwork = false)
    }

    /** Before Android 12: the variant for the size the launcher reports. */
    private fun variantFor(context: Context, manager: AppWidgetManager, kind: WidgetKind, id: Int): WidgetVariant {
        val options = try {
            manager.getAppWidgetOptions(id)
        } catch (_: Exception) {
            null
        } ?: return kind.initial
        val landscape = context.resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE
        val width = options.getInt(
            if (landscape) AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH else AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH,
        )
        val height = options.getInt(
            if (landscape) AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT else AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT,
        )
        if (width <= 0 || height <= 0) return kind.initial
        return WidgetLogic.pick(kind.variants, width.toFloat(), height.toFloat())
    }

    private fun layoutOf(layout: WidgetLayout): Int = when (layout) {
        WidgetLayout.PILL -> R.layout.breeze_widget_pill
        WidgetLayout.SQUARE -> R.layout.breeze_widget_square
        WidgetLayout.LOW -> R.layout.breeze_widget_low
        WidgetLayout.WIDE -> R.layout.breeze_widget_wide
        WidgetLayout.TALL -> R.layout.breeze_widget_tall
        WidgetLayout.SHORTCUTS_ROW -> R.layout.breeze_widget_shortcuts_row
        WidgetLayout.SHORTCUTS_GRID -> R.layout.breeze_widget_shortcuts_grid
    }

    /** Everything one redraw needs: the song, the colours, the artwork. */
    private class Scene(val context: Context, val state: NowPlayingState, val style: WidgetStyle) {
        private val resources = context.resources
        private val systemNight =
            (resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) ==
                Configuration.UI_MODE_NIGHT_YES
        private val night = WidgetLogic.isNight(style.mode, systemNight)

        /** « Système » on Android 12+: both colours go to the launcher,
         *  which shows the day's or the night's as the phone changes. */
        private val dual = style.mode == "system"
        private val fontScale = resources.configuration.fontScale
        private val appName = context.getString(R.string.ongaku_widget_name)
        private val openApp: PendingIntent? = openAppIntent(context)

        /** Whether a play would start something. */
        private val canPlay = state.hasItem || state.resumable

        // Artwork: one bitmap object for all sizes, so it is sent once.
        private val artPlain: Bitmap? by lazy { artwork(0f) }
        private val artLarge: Bitmap? by lazy { artwork(ROUND_LARGE) }

        private fun artwork(rounding: Float): Bitmap? =
            if (state.hasItem) NowPlayingWidgets.artwork(state.artPath, ART_MAX_PX, rounding) else null

        fun draw(variant: WidgetVariant, clipsArtwork: Boolean): RemoteViews {
            val views = RemoteViews(context.packageName, layoutOf(variant.layout))
            glass(views)
            when (variant.layout) {
                WidgetLayout.SHORTCUTS_ROW, WidgetLayout.SHORTCUTS_GRID -> shortcuts(views, variant)
                else -> player(views, variant, clipsArtwork)
            }
            return views
        }

        // ------------------------------------------------------- colours

        /** Tints an image (a white drawable) with a colour of the style,
         *  its alpha included. */
        private fun image(views: RemoteViews, id: Int, color: (GlassColors, Boolean) -> Int) {
            if (Build.VERSION.SDK_INT >= 31 && dual) {
                val day = color(style.day, false)
                val dark = color(style.night, true)
                views.setColorInt(id, "setColorFilter", day or OPAQUE, dark or OPAQUE)
                views.setColorInt(id, "setImageAlpha", day ushr 24, dark ushr 24)
            } else {
                fixedImage(views, id, color(if (night) style.night else style.day, night))
            }
        }

        private fun fixedImage(views: RemoteViews, id: Int, color: Int) {
            views.setInt(id, "setColorFilter", color or OPAQUE)
            views.setInt(id, "setImageAlpha", color ushr 24)
        }

        private fun text(views: RemoteViews, id: Int, color: (GlassColors) -> Int) {
            if (Build.VERSION.SDK_INT >= 31 && dual) {
                views.setColorInt(id, "setTextColor", color(style.day), color(style.night))
            } else {
                views.setTextColor(id, color(if (night) style.night else style.day))
            }
        }

        private fun textSize(views: RemoteViews, id: Int, dimen: Int) {
            val value = TypedValue()
            resources.getValue(dimen, value, true)
            val sp = TypedValue.complexToFloat(value.data)
            views.setTextViewTextSize(
                id,
                TypedValue.COMPLEX_UNIT_DIP,
                WidgetLogic.cappedTextDp(sp, fontScale),
            )
        }

        private fun glass(views: RemoteViews) {
            image(views, R.id.breeze_w_fill) { glass, _ ->
                WidgetLogic.withAlpha(glass.surface, glass.surfaceAlpha)
            }
            image(views, R.id.breeze_w_sheen) { _, dark ->
                context.getColor(if (dark) R.color.breeze_w_sheen_night else R.color.breeze_w_sheen_day)
            }
            image(views, R.id.breeze_w_rim) { _, dark ->
                context.getColor(if (dark) R.color.breeze_w_rim_night else R.color.breeze_w_rim_day)
            }
        }

        // -------------------------------------------------------- player

        private fun player(views: RemoteViews, variant: WidgetVariant, clipsArtwork: Boolean) {
            val layout = variant.layout
            val square = layout == WidgetLayout.SQUARE

            // Artwork, or the « b » on a tile of the accent colour.
            val art = when {
                !state.hasItem -> null
                // Sized by the bitmap itself: rounded here.
                layout == WidgetLayout.TALL || layout == WidgetLayout.WIDE -> artLarge
                clipsArtwork || square -> artPlain
                layout == WidgetLayout.PILL -> artwork(ROUND_SMALL)
                else -> artwork(ROUND_CARD)
            }
            if (art != null) {
                views.setImageViewBitmap(R.id.breeze_w_art, art)
                views.setViewVisibility(R.id.breeze_w_art, View.VISIBLE)
                views.setViewVisibility(R.id.breeze_w_logo, View.GONE)
            } else {
                // Gone, not invisible: a bitmap left in a reused view must
                // not keep its room.
                views.setViewVisibility(R.id.breeze_w_art, View.GONE)
                views.setViewVisibility(R.id.breeze_w_logo, View.VISIBLE)
                image(views, R.id.breeze_w_logo_tile) { glass, _ -> glass.accent }
                image(views, R.id.breeze_w_logo_glyph) { glass, _ -> glass.onAccent }
            }
            openApp?.let { views.setOnClickPendingIntent(R.id.breeze_w_art_box, it) }

            // Over the artwork of the square widget, white on a dark scrim;
            // elsewhere the colours of the glass.
            val overArt = square && art != null
            if (square) {
                views.setViewVisibility(R.id.breeze_w_scrim, if (overArt) View.VISIBLE else View.INVISIBLE)
            }

            // Title and artist; without a song, the app's name and what a
            // tap does.
            val title: String
            val subtitle: String
            if (state.hasItem) {
                title = state.title.ifBlank { appName }
                subtitle = state.artist.ifBlank { appName }
            } else {
                title = appName
                subtitle = context.getString(
                    if (state.resumable) R.string.breeze_w_resume else R.string.breeze_w_open,
                )
            }
            views.setTextViewText(R.id.breeze_w_title, title)
            views.setTextViewText(R.id.breeze_w_artist, subtitle)
            textSize(
                views,
                R.id.breeze_w_title,
                if (layout == WidgetLayout.WIDE || layout == WidgetLayout.TALL) {
                    R.dimen.breeze_w_text_title_large
                } else {
                    R.dimen.breeze_w_text_title
                },
            )
            textSize(views, R.id.breeze_w_artist, R.dimen.breeze_w_text_body)
            if (overArt) {
                val white = context.getColor(R.color.breeze_w_on_art)
                views.setTextColor(R.id.breeze_w_title, white)
                views.setTextColor(R.id.breeze_w_artist, white)
            } else {
                text(views, R.id.breeze_w_title) { it.text }
                text(views, R.id.breeze_w_artist) { it.textSecondary }
            }
            views.setViewVisibility(
                R.id.breeze_w_texts,
                // Hidden, it still pushes the buttons to the end of the pill.
                if (variant.texts) View.VISIBLE else View.INVISIBLE,
            )
            openApp?.let { views.setOnClickPendingIntent(R.id.breeze_w_texts, it) }

            // Play / pause; « Reprendre » when a play would start the last
            // session; else the button opens the app.
            val playIcon: Int
            val playLabel: Int
            val playIntent: PendingIntent?
            when {
                !canPlay -> {
                    playIcon = R.drawable.breeze_w_ic_open
                    playLabel = R.string.breeze_w_open
                    playIntent = openApp
                }
                state.playing -> {
                    playIcon = R.drawable.breeze_w_ic_pause
                    playLabel = R.string.breeze_w_pause
                    playIntent = MediaCommands.pendingIntent(context, MediaCommand.PLAY_PAUSE)
                }
                else -> {
                    playIcon = R.drawable.breeze_w_ic_play
                    playLabel = if (state.hasItem) R.string.breeze_w_play else R.string.breeze_w_resume
                    playIntent = MediaCommands.pendingIntent(context, MediaCommand.PLAY_PAUSE)
                }
            }
            views.setImageViewResource(R.id.breeze_w_play_icon, playIcon)
            views.setContentDescription(R.id.breeze_w_play, context.getString(playLabel))
            playIntent?.let { views.setOnClickPendingIntent(R.id.breeze_w_play, it) }
            if (overArt) {
                fixedImage(views, R.id.breeze_w_play_bg, context.getColor(R.color.breeze_w_on_art))
                fixedImage(views, R.id.breeze_w_play_icon, context.getColor(R.color.breeze_w_on_art_glyph))
            } else {
                image(views, R.id.breeze_w_play_bg) { glass, _ -> glass.accent }
                image(views, R.id.breeze_w_play_icon) { glass, _ -> glass.onAccent }
            }
            if (square) return

            // Previous and next: hidden where there is no room, dimmed
            // where they do nothing (a radio, nothing loaded).
            val skips = state.hasItem && !state.live
            val skipAlpha = if (skips) 0xFF else DIMMED_ALPHA
            views.setViewVisibility(R.id.breeze_w_next, if (variant.next) View.VISIBLE else View.GONE)
            views.setViewVisibility(R.id.breeze_w_previous, if (variant.previous) View.VISIBLE else View.GONE)
            image(views, R.id.breeze_w_next) { glass, _ -> WidgetLogic.withAlpha(glass.text, skipAlpha) }
            image(views, R.id.breeze_w_previous) { glass, _ -> WidgetLogic.withAlpha(glass.text, skipAlpha) }
            views.setOnClickPendingIntent(
                R.id.breeze_w_next,
                MediaCommands.pendingIntent(context, MediaCommand.NEXT),
            )
            views.setOnClickPendingIntent(
                R.id.breeze_w_previous,
                MediaCommands.pendingIntent(context, MediaCommand.PREVIOUS),
            )
            if (layout == WidgetLayout.PILL) return

            // The favourite star (the notification's own action).
            views.setViewVisibility(
                R.id.breeze_w_like,
                when {
                    !variant.like -> View.GONE
                    state.hasItem -> View.VISIBLE
                    else -> View.INVISIBLE
                },
            )
            views.setImageViewResource(
                R.id.breeze_w_like,
                if (state.liked) R.drawable.breeze_w_ic_star else R.drawable.breeze_w_ic_star_outline,
            )
            views.setContentDescription(
                R.id.breeze_w_like,
                context.getString(if (state.liked) R.string.breeze_w_unlike else R.string.breeze_w_like),
            )
            image(views, R.id.breeze_w_like) { glass, _ -> glass.text }
            views.setOnClickPendingIntent(
                R.id.breeze_w_like,
                MediaCommands.pendingIntent(context, MediaCommand.LIKE),
            )

            if (layout == WidgetLayout.WIDE || layout == WidgetLayout.TALL) {
                views.setViewVisibility(
                    R.id.breeze_w_brand,
                    if (WidgetLogic.showsBrand(variant, art != null)) View.VISIBLE else View.GONE,
                )
                image(views, R.id.breeze_w_brand) { glass, _ -> glass.textSecondary }
                times(views, variant)
            }
        }

        /** The row under the artist: see TimesMode. */
        private fun times(views: RemoteViews, variant: WidgetVariant) {
            val mode = if (!variant.times) {
                TimesMode.HIDDEN
            } else {
                WidgetLogic.timesMode(
                    hasItem = state.hasItem,
                    live = state.live,
                    playing = state.playing,
                    speed = state.speed,
                    durationMs = state.durationMs,
                    positionKnown = state.positionKnown,
                )
            }
            if (mode == TimesMode.HIDDEN) {
                views.setViewVisibility(R.id.breeze_w_times, View.GONE)
                return
            }
            views.setViewVisibility(R.id.breeze_w_times, View.VISIBLE)
            val position = WidgetLogic.positionNow(
                positionMs = state.positionMs,
                sentAtMs = state.sentAtMs,
                nowMs = System.currentTimeMillis(),
                playing = state.playing,
                speed = state.speed,
                durationMs = state.durationMs,
            )
            fun show(id: Int, shown: Boolean) =
                views.setViewVisibility(id, if (shown) View.VISIBLE else View.GONE)

            show(R.id.breeze_w_live, mode == TimesMode.LIVE)
            show(R.id.breeze_w_elapsed, mode == TimesMode.TICKING)
            show(R.id.breeze_w_elapsed_still, mode == TimesMode.STILL)
            // Counts by itself in the launcher: no update per second.
            views.setChronometer(
                R.id.breeze_w_elapsed,
                SystemClock.elapsedRealtime() - position,
                null,
                mode == TimesMode.TICKING,
            )
            views.setTextViewText(R.id.breeze_w_elapsed_still, DateUtils.formatElapsedTime(position / 1000))

            val hasLength = state.durationMs > 0L && mode != TimesMode.LIVE
            show(R.id.breeze_w_duration, hasLength)
            views.setTextViewText(
                R.id.breeze_w_duration,
                if (hasLength) DateUtils.formatElapsedTime(state.durationMs / 1000) else "",
            )

            // The bar only while paused: its position is exact then.
            val bar = mode == TimesMode.STILL && state.durationMs > 0L
            views.setViewVisibility(R.id.breeze_w_progress, if (bar) View.VISIBLE else View.INVISIBLE)
            views.setProgressBar(
                R.id.breeze_w_progress,
                WidgetLogic.PROGRESS_MAX,
                WidgetLogic.progress(position, state.durationMs),
                false,
            )
            if (Build.VERSION.SDK_INT >= 31) progressColors(views)

            for (id in intArrayOf(
                R.id.breeze_w_elapsed,
                R.id.breeze_w_elapsed_still,
                R.id.breeze_w_live,
                R.id.breeze_w_duration,
            )) {
                text(views, id) { it.textSecondary }
                textSize(views, id, R.dimen.breeze_w_text_small)
            }
        }

        private fun progressColors(views: RemoteViews) {
            if (Build.VERSION.SDK_INT < 31) return
            fun fill(glass: GlassColors) = ColorStateList.valueOf(glass.text)
            fun track(glass: GlassColors) =
                ColorStateList.valueOf(WidgetLogic.withAlpha(glass.text, TRACK_ALPHA))
            if (dual) {
                views.setColorStateList(
                    R.id.breeze_w_progress,
                    "setProgressTintList",
                    fill(style.day),
                    fill(style.night),
                )
                views.setColorStateList(
                    R.id.breeze_w_progress,
                    "setProgressBackgroundTintList",
                    track(style.day),
                    track(style.night),
                )
            } else {
                val glass = if (night) style.night else style.day
                views.setColorStateList(R.id.breeze_w_progress, "setProgressTintList", fill(glass))
                views.setColorStateList(R.id.breeze_w_progress, "setProgressBackgroundTintList", track(glass))
            }
        }

        // ----------------------------------------------------- shortcuts

        private class Chip(val box: Int, val background: Int, val icon: Int, val label: Int)

        private fun shortcuts(views: RemoteViews, variant: WidgetVariant) {
            val mix = Chip(
                R.id.breeze_w_chip_mix,
                R.id.breeze_w_chip_mix_bg,
                R.id.breeze_w_chip_mix_icon,
                R.id.breeze_w_chip_mix_label,
            )
            val favorites = Chip(
                R.id.breeze_w_chip_favorites,
                R.id.breeze_w_chip_favorites_bg,
                R.id.breeze_w_chip_favorites_icon,
                R.id.breeze_w_chip_favorites_label,
            )
            val offline = Chip(
                R.id.breeze_w_chip_offline,
                R.id.breeze_w_chip_offline_bg,
                R.id.breeze_w_chip_offline_icon,
                R.id.breeze_w_chip_offline_label,
            )
            val resume = Chip(
                R.id.breeze_w_chip_resume,
                R.id.breeze_w_chip_resume_bg,
                R.id.breeze_w_chip_resume_icon,
                R.id.breeze_w_chip_resume_label,
            )
            for (chip in listOf(mix, favorites, offline, resume)) {
                image(views, chip.background) { glass, _ -> WidgetLogic.withAlpha(glass.text, GHOST_ALPHA) }
                image(views, chip.icon) { glass, _ -> glass.text }
                text(views, chip.label) { it.text }
                textSize(views, chip.label, R.dimen.breeze_w_text_small)
                views.setViewVisibility(chip.label, if (variant.labels) View.VISIBLE else View.GONE)
            }
            // Narrow: « Mix du jour » and « Reprendre » only.
            val all = if (variant.chips >= 4) View.VISIBLE else View.GONE
            views.setViewVisibility(favorites.box, all)
            views.setViewVisibility(offline.box, all)

            views.setOnClickPendingIntent(
                mix.box,
                WidgetLaunchActivity.pendingIntent(context, WidgetLaunchActivity.MIX),
            )
            views.setOnClickPendingIntent(
                favorites.box,
                WidgetLaunchActivity.pendingIntent(context, WidgetLaunchActivity.FAVORITES),
            )
            views.setOnClickPendingIntent(
                offline.box,
                WidgetLaunchActivity.pendingIntent(context, WidgetLaunchActivity.OFFLINE_RADIO),
            )

            // « Reprendre »: play, without opening the app; « Pause » while
            // it plays. With nothing to resume, it opens the app.
            val label = context.getString(
                if (state.playing) R.string.breeze_w_pause else R.string.breeze_w_resume,
            )
            // Short labels where four words do not fit: « Mix », « Lecture ».
            views.setTextViewText(
                mix.label,
                context.getString(if (variant.brief) R.string.breeze_w_sc_mix_short else R.string.breeze_w_sc_mix),
            )
            views.setTextViewText(
                resume.label,
                if (variant.brief && !state.playing) context.getString(R.string.breeze_w_play) else label,
            )
            views.setContentDescription(resume.box, label)
            views.setImageViewResource(
                resume.icon,
                if (state.playing) R.drawable.breeze_w_ic_pause else R.drawable.breeze_w_ic_play,
            )
            val play = if (canPlay) MediaCommands.pendingIntent(context, MediaCommand.PLAY_PAUSE) else openApp
            play?.let { views.setOnClickPendingIntent(resume.box, it) }
        }
    }

    private const val OPAQUE = 0xFF000000.toInt()

    private fun openAppIntent(context: Context): PendingIntent? {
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

    /**
     * The artwork file as a square of at most [size] pixels, its corners
     * rounded by [rounding] of its side (0: left square, the view clips
     * it). Null without a readable file. The last ones are kept: the same
     * bitmap object goes to every size of a widget, and is sent once.
     */
    @Synchronized
    private fun artwork(path: String, size: Int, rounding: Float): Bitmap? {
        if (path.isBlank()) return null
        val file = File(path)
        if (!file.isFile || !file.canRead()) return null
        val key = "$path:${file.lastModified()}:${file.length()}:$size:$rounding"
        if (artCache.containsKey(key)) return artCache[key]
        val square = decodeSquare(file, size)
        val bitmap = if (square != null && rounding > 0f) rounded(square, rounding) else square
        // The artworks of one song (plain, rounded), not of the last ones.
        val song = "$path:${file.lastModified()}:${file.length()}:"
        artCache.keys.retainAll { it.startsWith(song) }
        artCache[key] = bitmap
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

    private fun rounded(source: Bitmap, rounding: Float): Bitmap {
        val side = source.width
        val output = Bitmap.createBitmap(side, side, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(output)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG).apply {
            shader = BitmapShader(source, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP)
        }
        val radius = max(4f, ceil(side * rounding))
        canvas.drawRoundRect(RectF(0f, 0f, side.toFloat(), side.toFloat()), radius, radius, paint)
        return output
    }
}
