package com.ryanheise.audioservice;

import android.app.KeyguardManager;
import android.app.UiModeManager;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.res.Configuration;
import android.os.PowerManager;
import android.support.v4.media.MediaMetadataCompat;

import androidx.core.content.ContextCompat;

import java.util.Map;

import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodChannel;

/**
 * Breeze 2.4: « Paroles sur l'écran verrouillé ».
 *
 * The lock screen's media player shows the session's title and ARTIST
 * (Android 13+ System UI reads METADATA_KEY_ARTIST, not DISPLAY_SUBTITLE;
 * older versions read the notification's text). So the current lyric line
 * replaces the artist, but only on the media session and only while the
 * lock screen shows (screen on and locked), never in car mode, and only for the
 * song the line belongs to. The metadata the app keeps (and sends back to
 * Dart, the widgets, scrobbling and stats) is never changed: the real
 * artist comes back as soon as the phone is unlocked, the option is off,
 * the song changes or playback pauses (the app then sends "clear").
 *
 * The app sends a line only when it changes ("setLine"); unlocked, nothing
 * reaches the session at all.
 */
final class BreezeLockLyrics {
    private static final int MAX_LINE = 200;

    private static volatile String mediaId;
    private static volatile String line;
    private static BroadcastReceiver receiver;
    private static Context appContext;

    private BreezeLockLyrics() {}

    /** One channel per engine, like the plugin's own. */
    static void attach(BinaryMessenger messenger, Context context) {
        if (appContext == null && context != null) appContext = context.getApplicationContext();
        new MethodChannel(messenger, "breeze/lock_lyrics").setMethodCallHandler((call, result) -> {
            try {
                switch (call.method) {
                    case "setLine": {
                        Object args = call.arguments;
                        String id = null;
                        String text = null;
                        if (args instanceof Map) {
                            Object rawId = ((Map<?, ?>) args).get("mediaId");
                            Object rawLine = ((Map<?, ?>) args).get("line");
                            if (rawId instanceof String) id = (String) rawId;
                            if (rawLine instanceof String) text = ((String) rawLine).trim();
                        }
                        if (id == null || id.isEmpty() || text == null || text.isEmpty()) {
                            clear();
                        } else {
                            if (text.length() > MAX_LINE) text = text.substring(0, MAX_LINE);
                            mediaId = id;
                            line = text;
                            watchScreen(true);
                            refresh();
                        }
                        result.success(null);
                        break;
                    }
                    case "clear":
                        clear();
                        result.success(null);
                        break;
                    default:
                        result.notImplemented();
                }
            } catch (Exception e) {
                result.error("breeze_lock_lyrics", e.getMessage(), null);
            }
        });
    }

    private static void clear() {
        mediaId = null;
        line = null;
        watchScreen(false);
        refresh();
    }

    private static void refresh() {
        AudioService service = AudioService.instance;
        if (service != null) service.breezeRefreshLockLine();
    }

    /** Screen off, screen on, unlocked: the line comes and goes. */
    private static void watchScreen(boolean on) {
        Context context = appContext;
        if (context == null) return;
        if (on && receiver == null) {
            receiver = new BroadcastReceiver() {
                @Override
                public void onReceive(Context c, Intent intent) {
                    refresh();
                }
            };
            IntentFilter filter = new IntentFilter();
            filter.addAction(Intent.ACTION_SCREEN_OFF);
            filter.addAction(Intent.ACTION_SCREEN_ON);
            filter.addAction(Intent.ACTION_USER_PRESENT);
            ContextCompat.registerReceiver(context, receiver, filter, ContextCompat.RECEIVER_NOT_EXPORTED);
        } else if (!on && receiver != null) {
            try {
                context.unregisterReceiver(receiver);
            } catch (IllegalArgumentException ignored) {
            }
            receiver = null;
        }
    }

    /** The line to show instead of the artist now, or null for the artist. */
    static String lineFor(Context context, MediaMetadataCompat metadata) {
        String text = line;
        String id = mediaId;
        if (metadata == null || text == null || id == null) return null;
        if (!id.equals(metadata.getString(MediaMetadataCompat.METADATA_KEY_MEDIA_ID))) return null;
        if (!isLocked(context) || inCar(context)) return null;
        return text;
    }

    /** [metadata] with [text] as its artist (and subtitle, when it has one). */
    static MediaMetadataCompat apply(MediaMetadataCompat metadata, String text) {
        if (metadata == null || text == null) return metadata;
        MediaMetadataCompat.Builder builder = new MediaMetadataCompat.Builder(metadata)
                .putString(MediaMetadataCompat.METADATA_KEY_ARTIST, text);
        if (metadata.containsKey(MediaMetadataCompat.METADATA_KEY_DISPLAY_SUBTITLE)) {
            builder.putString(MediaMetadataCompat.METADATA_KEY_DISPLAY_SUBTITLE, text);
        }
        return builder.build();
    }

    /** The lock screen is on show: screen on and locked. Screen off (the
     *  phone in a pocket, most of the listening time), the session keeps
     *  the real artist, so Bluetooth displays and other apps reading the
     *  session see it then. */
    private static boolean isLocked(Context context) {
        KeyguardManager keyguard = (KeyguardManager) context.getSystemService(Context.KEYGUARD_SERVICE);
        PowerManager power = (PowerManager) context.getSystemService(Context.POWER_SERVICE);
        boolean screenOn = power == null || power.isInteractive();
        return screenOn && keyguard != null && keyguard.isKeyguardLocked();
    }

    private static boolean inCar(Context context) {
        UiModeManager uiMode = (UiModeManager) context.getSystemService(Context.UI_MODE_SERVICE);
        return uiMode != null && uiMode.getCurrentModeType() == Configuration.UI_MODE_TYPE_CAR;
    }
}
