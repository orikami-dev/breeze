package com.ryanheise.audioservice;

import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * Breeze 3.0.1: the cover of the media session as a {@code content://} URI.
 *
 * Android Auto only loads {@code content://} and {@code android.resource://}
 * pictures. The app hands the session an https or file address (the
 * notification and the lock screen get the downloaded bitmap from it), so
 * the car's queue showed no covers at all and its player depended on the
 * bitmap alone. The Dart side adds the same cover through the app's
 * artwork provider as the extra {@code breezeCarArt}
 * (lib/ongaku/android/car_art.dart); it becomes the session's icon URI. The
 * bitmap is still loaded from the original address as before.
 *
 * Breeze 3.0.2: for the song playing, the Dart side
 * (breeze_now_playing_art.dart) only names a picture already on the phone:
 * the app's waiting picture ({@code android.resource://}) until the cover
 * is downloaded, then the downloaded file with its own address. So
 * {@link AudioService#setMetadata} never waits for the network any more.
 *
 * Breeze 3.0.2: {@link #METADATA} and {@link #QUEUE}. Upstream started a
 * new thread for every {@code setMediaItem} (and {@code setQueue}) call.
 * The app sends several per song change (the song, its duration, its
 * cover), and {@code setMetadata} is {@code synchronized} but not fair:
 * when two threads waited, the older call could run last, and the session
 * (car, lock screen) kept the previous song's cover or title. One thread
 * each runs the calls in the order the app made them.
 */
final class BreezeCarArt {
    static final String KEY = "breezeCarArt";

    /** Song changes, one after the other. */
    static final ExecutorService METADATA = Executors.newSingleThreadExecutor();

    /** Queue changes, one after the other. */
    static final ExecutorService QUEUE = Executors.newSingleThreadExecutor();

    private BreezeCarArt() {}

    /** The provider's URI when the Dart side gave one, else [artUri]. */
    static String artUri(String artUri, Map<?, ?> extras) {
        if (extras == null) return artUri;
        Object car = extras.get(KEY);
        if (car instanceof String) {
            String value = (String) car;
            // Breeze 3.0.2: the app's waiting picture is a resource.
            if (value.startsWith("content://") || value.startsWith("android.resource://")) {
                return value;
            }
        }
        return artUri;
    }
}
