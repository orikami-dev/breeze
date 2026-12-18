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

import android.annotation.SuppressLint
import android.app.KeyguardManager
import android.content.BroadcastReceiver
import android.content.ComponentCallbacks
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.res.Configuration
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.hardware.display.DisplayManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import android.text.TextUtils
import android.util.TypedValue
import android.view.Display
import android.view.GestureDetector
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.view.WindowInsets
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Breeze 2.4: « Paroles flottantes », a small glass pill over other apps
 * with the current lyric line and, smaller, the next one.
 *
 * No service of its own: the window belongs to the app's process, which
 * the player's foreground service (audio_service) keeps alive while music
 * plays. The app sends a line only when it changes ("show") and hides the
 * bubble when it comes back on screen, pauses for long, or stops; here the
 * bubble only follows the finger and hides itself on the lock screen.
 *
 * Never focusable, never modal: touches outside the pill reach the app
 * under it. Drag to move (kept per screen size and orientation), tap to
 * fold into a dot and back, double tap or the open button to open Breeze
 * on the player, drop on « Fermer » to hide it until the next song.
 */
@SuppressLint("StaticFieldLeak") // Application and window contexts only.
object LyricsBubble : MethodChannel.MethodCallHandler {
    private const val PREFS = "breeze_lyrics_bubble"

    private var app: Context? = null
    private var channel: MethodChannel? = null

    /** What the app asked to show, kept while hidden by the lock screen. */
    private var mediaId = ""
    private var line = ""
    private var next = ""
    private var size = "medium"
    private var closeLabel = "Close"
    private var openLabel = "Open"
    private var wanted = false

    private var windowContext: Context? = null
    private var windows: WindowManager? = null
    private var pill: FrameLayout? = null
    private var params: WindowManager.LayoutParams? = null
    private var lineView: TextView? = null
    private var nextView: TextView? = null
    private var openButton: ImageView? = null
    private var dotView: TextView? = null
    private var target: TextView? = null
    private var collapsed = false
    private var screenReceiver: BroadcastReceiver? = null
    private var configWatcher: ComponentCallbacks? = null

    fun attach(context: Context, methods: MethodChannel) {
        app = context.applicationContext
        channel = methods
        methods.setMethodCallHandler(this)
    }

    fun detach(methods: MethodChannel) {
        if (channel === methods) {
            methods.setMethodCallHandler(null)
            channel = null
            wanted = false
            removeViews()
            watchScreen(false)
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val context = app ?: return result.error("bulle", "detached", null)
        try {
            when (call.method) {
                "canDrawOverlays" -> result.success(canDraw(context))
                "openOverlaySettings" -> result.success(openSettings(context))
                "show" -> {
                    val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                    val labels = args["labels"] as? Map<*, *>
                    mediaId = (args["mediaId"] as? String)?.take(512) ?: ""
                    line = BubbleLogic.trimLine(args["line"] as? String ?: "")
                    next = BubbleLogic.trimLine(args["next"] as? String ?: "")
                    size = (args["size"] as? String)?.takeIf { it in setOf("small", "medium", "large") } ?: "medium"
                    (labels?.get("close") as? String)?.take(40)?.let { closeLabel = it }
                    (labels?.get("open") as? String)?.take(40)?.let { openLabel = it }
                    wanted = true
                    watchScreen(true)
                    result.success(render(context))
                }
                "hide" -> {
                    wanted = false
                    removeViews()
                    watchScreen(false)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (error: Exception) {
            result.error("bulle", error.message, null)
        }
    }

    private fun canDraw(context: Context): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.M || Settings.canDrawOverlays(context)

    /** Android's « Afficher par-dessus les autres applis » page for the app. */
    private fun openSettings(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return false
        val intent = Intent(
            Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
            Uri.parse("package:" + context.packageName),
        ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        return try {
            context.startActivity(intent)
            true
        } catch (_: Exception) {
            // Some builds have no per-app page: the list of apps instead.
            try {
                context.startActivity(
                    Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                )
                true
            } catch (_: Exception) {
                false
            }
        }
    }

    private fun locked(context: Context): Boolean {
        val keyguard = context.getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
        val power = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
        return (power != null && !power.isInteractive) || keyguard?.isKeyguardLocked == true
    }

    /** Shows or updates the pill; false when Android refuses the window. */
    private fun render(context: Context): Boolean {
        if (!wanted || !canDraw(context)) {
            removeViews()
            return false
        }
        if (locked(context)) {
            removeViews()
            return true
        }
        if (pill == null && !addPill(context)) return false
        lineView?.text = line
        lineView?.setTextSize(TypedValue.COMPLEX_UNIT_SP, BubbleLogic.lineSp(size))
        nextView?.text = next
        nextView?.setTextSize(TypedValue.COMPLEX_UNIT_SP, BubbleLogic.nextSp(size))
        nextView?.visibility = if (next.isEmpty()) View.GONE else View.VISIBLE
        pill?.contentDescription = if (next.isEmpty()) line else "$line\n$next"
        place(restore = false)
        return true
    }

    // --- Windows --------------------------------------------------------

    private fun overlayType(): Int = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
        WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
    } else {
        @Suppress("DEPRECATION")
        WindowManager.LayoutParams.TYPE_PHONE
    }

    /** A context for overlay windows on the phone's screen (Android 11+:
     *  a window context, which follows rotation and the Fold's screens). */
    private fun overlayContext(context: Context): Context {
        windowContext?.let { return it }
        val made = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val display = context.getSystemService(DisplayManager::class.java)
                ?.getDisplay(Display.DEFAULT_DISPLAY)
            when {
                display == null -> context
                // Breeze 3.0.3: the (display, type, options) form is API 31;
                // on Android 11 it threw NoSuchMethodError (not caught).
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.S ->
                    context.createWindowContext(display, overlayType(), null)
                else -> context.createDisplayContext(display).createWindowContext(overlayType(), null)
            }
        } else {
            context
        }
        windowContext = made
        val watcher = object : ComponentCallbacks {
            override fun onConfigurationChanged(newConfig: Configuration) {
                NowPlayingStore.main.post {
                    if (pill != null) {
                        restyle()
                        place(restore = true)
                    }
                }
            }

            @Deprecated("Deprecated in Java")
            override fun onLowMemory() {}
        }
        made.registerComponentCallbacks(watcher)
        configWatcher = watcher
        return made
    }

    private fun baseParams(): WindowManager.LayoutParams {
        @Suppress("DEPRECATION")
        val flags = WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
            WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
            WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
            WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS
        return WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            overlayType(),
            flags,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                layoutInDisplayCutoutMode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
                } else {
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
                }
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) setFitInsetsTypes(0)
        }
    }

    private fun dp(value: Float): Int {
        val context = windowContext ?: app ?: return value.roundToInt()
        return TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, value, context.resources.displayMetrics)
            .roundToInt()
    }

    @SuppressLint("ClickableViewAccessibility")
    private fun addPill(context: Context): Boolean {
        val ctx = overlayContext(context)
        val wm = ctx.getSystemService(Context.WINDOW_SERVICE) as? WindowManager ?: return false
        windows = wm
        collapsed = prefs(context).getBoolean("collapsed", false)

        val lineText = TextView(ctx).apply {
            maxLines = 2
            ellipsize = TextUtils.TruncateAt.END
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
            includeFontPadding = false
        }
        val nextText = TextView(ctx).apply {
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
            includeFontPadding = false
            setPadding(0, dp(3f), 0, 0)
        }
        val column = LinearLayout(ctx).apply {
            orientation = LinearLayout.VERTICAL
            addView(lineText)
            addView(nextText)
        }
        val open = ImageView(ctx).apply {
            setImageResource(R.drawable.breeze_w_ic_open)
            contentDescription = openLabel
            setPadding(dp(8f), dp(8f), dp(8f), dp(8f))
            setOnClickListener { openPlayer() }
        }
        val row = LinearLayout(ctx).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(16f), dp(10f), dp(6f), dp(10f))
            addView(column, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
            addView(open, LinearLayout.LayoutParams(dp(36f), dp(36f)))
        }
        val dot = TextView(ctx).apply {
            text = "♪"
            gravity = Gravity.CENTER
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 18f)
        }
        val root = FrameLayout(ctx).apply {
            addView(row, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.WRAP_CONTENT))
            addView(dot, FrameLayout.LayoutParams(dp(BubbleLogic.DOT_DP), dp(BubbleLogic.DOT_DP)))
            elevation = dp(6f).toFloat()
            clipToOutline = true
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_YES
        }
        lineView = lineText
        nextView = nextText
        openButton = open
        dotView = dot
        pill = root
        restyle()
        installTouches(root)

        val lp = baseParams()
        params = lp
        applyCollapsed()
        val (w, h) = measure()
        lp.width = w
        lp.height = h
        val area = area()
        val p = BubbleLogic.fromFractions(storedPlace(context, area), w, h, area, dp(BubbleLogic.MARGIN_DP))
        lp.x = p.x
        lp.y = p.y
        return try {
            wm.addView(root, lp)
            true
        } catch (_: Exception) {
            // No permission any more, or the window was refused.
            pill = null
            params = null
            false
        }
    }

    private fun removeViews() {
        hideTarget()
        val view = pill ?: return
        try {
            windows?.removeViewImmediate(view)
        } catch (_: Exception) {
        }
        pill = null
        params = null
        lineView = null
        nextView = null
        openButton = null
        dotView = null
        configWatcher?.let { watcher -> windowContext?.unregisterComponentCallbacks(watcher) }
        configWatcher = null
        windowContext = null
    }

    // --- Look -----------------------------------------------------------

    /** The widgets' glass (their colours and contrast rule, computed by the
     *  app), a little more opaque: an app is busier than a wallpaper. */
    private fun restyle() {
        val ctx = windowContext ?: app ?: return
        val night = (ctx.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) ==
            Configuration.UI_MODE_NIGHT_YES
        val style = NowPlayingStore.load(ctx).style
        val glass = style?.let { if (WidgetLogic.isNight(it.mode, night)) it.night else it.day }
        val surface = glass?.surface ?: 0xFF1C1C1E.toInt()
        val alpha = max(glass?.surfaceAlpha ?: 235, 228)
        val text = glass?.text ?: 0xFFFFFFFF.toInt()
        val secondary = glass?.textSecondary ?: 0xB3FFFFFF.toInt()
        val radius = dp(if (collapsed) BubbleLogic.DOT_DP / 2f else 22f).toFloat()
        pill?.background = GradientDrawable().apply {
            setColor(WidgetLogic.withAlpha(surface, alpha))
            cornerRadius = radius
            setStroke(max(1, dp(0.75f)), WidgetLogic.withAlpha(text, 0x2E))
        }
        lineView?.setTextColor(text)
        nextView?.setTextColor(secondary)
        dotView?.setTextColor(text)
        openButton?.setColorFilter(secondary)
        openButton?.contentDescription = openLabel
    }

    private fun applyCollapsed() {
        val row = pill?.getChildAt(0) ?: return
        row.visibility = if (collapsed) View.GONE else View.VISIBLE
        dotView?.visibility = if (collapsed) View.VISIBLE else View.GONE
        restyle()
    }

    /** The pill's size for the screen now. */
    private fun measure(): Pair<Int, Int> {
        val view = pill ?: return 0 to 0
        if (collapsed) return dp(BubbleLogic.DOT_DP) to dp(BubbleLogic.DOT_DP)
        val width = BubbleLogic.pillWidth(area().width, dp(BubbleLogic.MAX_WIDTH_DP), dp(BubbleLogic.MARGIN_DP))
        view.measure(
            View.MeasureSpec.makeMeasureSpec(width, View.MeasureSpec.EXACTLY),
            View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED),
        )
        return width to view.measuredHeight
    }

    /** The screen minus its bars and cutout, in pixels. */
    private fun area(): BubbleArea {
        val ctx = windowContext ?: app ?: return BubbleArea(0, 0, 1, 1)
        val wm = windows
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && wm != null) {
            val metrics = wm.currentWindowMetrics
            val bounds = metrics.bounds
            val insets = metrics.windowInsets.getInsetsIgnoringVisibility(
                WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout(),
            )
            return BubbleArea(
                bounds.left + insets.left,
                bounds.top + insets.top,
                bounds.right - insets.right,
                bounds.bottom - insets.bottom,
            )
        }
        val dm = ctx.resources.displayMetrics
        val res = ctx.resources
        fun dimen(name: String): Int {
            val id = res.getIdentifier(name, "dimen", "android")
            return if (id > 0) res.getDimensionPixelSize(id) else 0
        }
        return BubbleArea(0, dimen("status_bar_height"), dm.widthPixels, dm.heightPixels - dimen("navigation_bar_height"))
    }

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    private fun placeKey(): String {
        val ctx = windowContext ?: app ?: return "place"
        val config = ctx.resources.configuration
        return BubbleLogic.placeKey(
            config.smallestScreenWidthDp,
            config.orientation == Configuration.ORIENTATION_LANDSCAPE,
        )
    }

    private fun storedPlace(context: Context, area: BubbleArea): BubbleFractions {
        val prefs = prefs(context)
        val key = placeKey()
        if (!prefs.contains("$key.x")) return BubbleLogic.DEFAULT_PLACE
        return BubbleFractions(prefs.getFloat("$key.x", 0.5f), prefs.getFloat("$key.y", BubbleLogic.DEFAULT_PLACE.y))
    }

    /** Sizes the window for its text, and puts it back at its place
     *  ([restore]: after a rotation or a fold) or keeps it inside. */
    private fun place(restore: Boolean) {
        val view = pill ?: return
        val lp = params ?: return
        val context = app ?: return
        val (w, h) = measure()
        val area = area()
        val margin = dp(BubbleLogic.MARGIN_DP)
        val p = if (restore) {
            BubbleLogic.fromFractions(storedPlace(context, area), w, h, area, margin)
        } else {
            BubbleLogic.snap(lp.x, lp.y, w, h, area, margin, collapsed)
        }
        if (lp.width == w && lp.height == h && lp.x == p.x && lp.y == p.y) return
        lp.width = w
        lp.height = h
        lp.x = p.x
        lp.y = p.y
        try {
            windows?.updateViewLayout(view, lp)
        } catch (_: Exception) {
        }
    }

    private fun savePlace() {
        val lp = params ?: return
        val context = app ?: return
        val area = area()
        val f = BubbleLogic.toFractions(lp.x, lp.y, lp.width, lp.height, area, dp(BubbleLogic.MARGIN_DP))
        val key = placeKey()
        prefs(context).edit().putFloat("$key.x", f.x).putFloat("$key.y", f.y).apply()
    }

    // --- Touches --------------------------------------------------------

    @SuppressLint("ClickableViewAccessibility")
    private fun installTouches(root: View) {
        val ctx = root.context
        val slop = ViewConfiguration.get(ctx).scaledTouchSlop.toFloat()
        val taps = GestureDetector(ctx, object : GestureDetector.SimpleOnGestureListener() {
            override fun onDown(e: MotionEvent): Boolean = true

            override fun onSingleTapConfirmed(e: MotionEvent): Boolean {
                toggleCollapsed()
                return true
            }

            override fun onDoubleTap(e: MotionEvent): Boolean {
                openPlayer()
                return true
            }
        })
        var downX = 0f
        var downY = 0f
        var startX = 0
        var startY = 0
        var dragging = false
        root.setOnTouchListener { _, event ->
            val lp = params ?: return@setOnTouchListener false
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    downX = event.rawX
                    downY = event.rawY
                    startX = lp.x
                    startY = lp.y
                    dragging = false
                    taps.onTouchEvent(event)
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = event.rawX - downX
                    val dy = event.rawY - downY
                    if (!dragging && BubbleLogic.isDrag(dx, dy, slop)) {
                        dragging = true
                        val cancel = MotionEvent.obtain(event).apply { action = MotionEvent.ACTION_CANCEL }
                        taps.onTouchEvent(cancel)
                        cancel.recycle()
                        showTarget()
                    }
                    if (dragging) {
                        lp.x = startX + dx.roundToInt()
                        lp.y = startY + dy.roundToInt()
                        try {
                            windows?.updateViewLayout(root, lp)
                        } catch (_: Exception) {
                        }
                        highlightTarget(overTarget())
                    } else {
                        taps.onTouchEvent(event)
                    }
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    if (dragging) {
                        val close = event.actionMasked == MotionEvent.ACTION_UP && overTarget()
                        hideTarget()
                        dragging = false
                        if (close) {
                            closeBubble()
                        } else {
                            place(restore = false)
                            savePlace()
                        }
                    } else {
                        taps.onTouchEvent(event)
                    }
                }
            }
            true
        }
    }

    private fun toggleCollapsed() {
        collapsed = !collapsed
        app?.let { prefs(it).edit().putBoolean("collapsed", collapsed).apply() }
        applyCollapsed()
        place(restore = false)
        savePlace()
    }

    /** « Fermer »: hidden until the next song (the app decides). */
    private fun closeBubble() {
        val id = mediaId
        wanted = false
        removeViews()
        watchScreen(false)
        try {
            channel?.invokeMethod("closed", mapOf("mediaId" to id))
        } catch (_: Exception) {
        }
    }

    /** Brings Breeze to the front; the app then opens the player. Allowed
     *  from the background: the user touched the app's own overlay. */
    private fun openPlayer() {
        val context = app ?: return
        val intent = context.packageManager.getLaunchIntentForPackage(context.packageName) ?: return
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED)
        try {
            context.startActivity(intent)
        } catch (_: Exception) {
        }
        try {
            channel?.invokeMethod("openPlayer", null)
        } catch (_: Exception) {
        }
    }

    // --- « Fermer » target ----------------------------------------------

    private fun showTarget() {
        if (target != null) return
        val ctx = windowContext ?: return
        val view = TextView(ctx).apply {
            text = "✕\n$closeLabel"
            gravity = Gravity.CENTER
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
            setTextColor(0xFFFFFFFF.toInt())
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(0xCC000000.toInt())
                setStroke(max(1, dp(1f)), 0x66FFFFFF)
            }
        }
        val size = dp(72f)
        @Suppress("DEPRECATION")
        val lp = baseParams().apply {
            width = size
            height = size
            flags = flags or WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE
            // Android 12+: a see-through window lets touches pass under it.
            alpha = 0.8f
            val area = area()
            x = area.left + (area.width - size) / 2
            y = area.bottom - size - dp(24f)
        }
        try {
            windows?.addView(view, lp)
            target = view
        } catch (_: Exception) {
        }
    }

    private fun targetCentre(): Pair<Float, Float>? {
        val view = target ?: return null
        val lp = view.layoutParams as? WindowManager.LayoutParams ?: return null
        return (lp.x + lp.width / 2f) to (lp.y + lp.height / 2f)
    }

    private fun overTarget(): Boolean {
        val lp = params ?: return false
        val (tx, ty) = targetCentre() ?: return false
        return BubbleLogic.overClose(
            lp.x + lp.width / 2f,
            lp.y + lp.height / 2f,
            tx,
            ty,
            dp(BubbleLogic.CLOSE_RADIUS_DP).toFloat(),
        )
    }

    private fun highlightTarget(over: Boolean) {
        val view = target ?: return
        val scale = if (over) 1.2f else 1f
        if (view.scaleX != scale) view.animate().scaleX(scale).scaleY(scale).setDuration(120).start()
    }

    private fun hideTarget() {
        val view = target ?: return
        try {
            windows?.removeViewImmediate(view)
        } catch (_: Exception) {
        }
        target = null
    }

    // --- Lock screen ----------------------------------------------------

    /** Off with the screen and on the lock screen; back once unlocked. */
    private fun watchScreen(on: Boolean) {
        val context = app ?: return
        if (on && screenReceiver == null) {
            val receiver = object : BroadcastReceiver() {
                override fun onReceive(c: Context, intent: Intent) {
                    if (intent.action == Intent.ACTION_SCREEN_OFF) {
                        NowPlayingStore.main.removeCallbacks(rerender)
                        render(context)
                    } else {
                        // Unlocked into Breeze itself: the app hides the
                        // bubble as it resumes; wait for it, no flash.
                        NowPlayingStore.main.removeCallbacks(rerender)
                        NowPlayingStore.main.postDelayed(rerender, UNLOCK_DELAY_MS)
                    }
                }
            }
            val filter = IntentFilter().apply {
                addAction(Intent.ACTION_SCREEN_OFF)
                addAction(Intent.ACTION_SCREEN_ON)
                addAction(Intent.ACTION_USER_PRESENT)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                context.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                context.registerReceiver(receiver, filter)
            }
            screenReceiver = receiver
        } else if (!on) {
            screenReceiver?.let {
                try {
                    context.unregisterReceiver(it)
                } catch (_: Exception) {
                }
            }
            screenReceiver = null
            NowPlayingStore.main.removeCallbacks(rerender)
        }
    }

    private const val UNLOCK_DELAY_MS = 600L

    private val rerender = Runnable { app?.let { render(it) } }
}
