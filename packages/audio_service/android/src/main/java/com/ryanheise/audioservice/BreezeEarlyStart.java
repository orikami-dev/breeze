/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

package com.ryanheise.audioservice;

import android.app.Notification;
import android.content.Context;
import android.content.Intent;

import androidx.core.app.NotificationCompat;

/**
 * Breeze 3.1: the service in the foreground BEFORE the first song, for a
 * play asked from outside the app (a widget, the Quick Settings tile, a
 * routine link, a Bluetooth connection; PlaybackStart.kt in
 * packages/ongaku_android sends the actions below).
 *
 * Why: since Android 15 (apps targeting API 35+), audio focus is refused
 * to an app that is neither on screen nor running a foreground service,
 * and the player silently stays paused. This service used to go to the
 * foreground only once a song played, which is too late.
 *
 * What AudioService does with it (its `// Breeze 3.1:` lines):
 *  - {@link #ACTION_FOREGROUND}: startForeground at once, with a plain
 *    line of text while no song is known. If nothing plays within
 *    {@link #KEEP_MS}, or on {@link #ACTION_RELEASE}, the service goes
 *    back to how it was;
 *  - Android refusing the foreground when a song starts (Android 12+,
 *    ForegroundServiceStartNotAllowedException) no longer crashes: the
 *    player is paused and {@link #ACTION_REFUSED} is sent to the app's own
 *    receiver, which tells the user.
 */
final class BreezeEarlyStart {
    private BreezeEarlyStart() {}

    // The same strings as in PlaybackStart.kt.
    static final String ACTION_FOREGROUND = "dev.orikami.breeze.playback.FOREGROUND";
    static final String ACTION_RELEASE = "dev.orikami.breeze.playback.RELEASE";
    static final String ACTION_REFUSED = "dev.orikami.breeze.playback.REFUSED";

    /**
     * The line shown while no song is known: a string of the app, found by
     * its name (packages/ongaku_android, kept by res/raw/keep.xml). Never
     * taken from the intent: the service is exported (media browsers), and
     * no other app may write in Breeze's notification.
     */
    private static final String TITLE_RESOURCE = "breeze_start_preparing";

    /** A cold start reads the queue and resolves a stream: half a minute. */
    static final long KEEP_MS = 30_000L;

    static boolean isForeground(Intent intent) {
        return intent != null && ACTION_FOREGROUND.equals(intent.getAction());
    }

    static boolean isRelease(Intent intent) {
        return intent != null && ACTION_RELEASE.equals(intent.getAction());
    }

    /** The line shown while no song is known; never null. */
    static String title(Context context) {
        try {
            int id = context.getResources().getIdentifier(TITLE_RESOURCE, "string", context.getPackageName());
            return id == 0 ? "" : context.getString(id);
        } catch (RuntimeException e) {
            return "";
        }
    }

    /**
     * The notification of the early foreground: plain (no media style), so
     * that Android may hold it back for its first seconds: it is gone
     * before anyone sees it when the service has nothing to play.
     */
    static Notification notification(Context context, NotificationCompat.Builder builder) {
        return builder
                .setContentTitle(title(context))
                .setOngoing(true)
                .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_DEFERRED)
                .build();
    }
}
