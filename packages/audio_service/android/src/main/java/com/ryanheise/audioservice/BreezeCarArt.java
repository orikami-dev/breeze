package com.ryanheise.audioservice;

import java.util.Map;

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
 */
final class BreezeCarArt {
    static final String KEY = "breezeCarArt";

    private BreezeCarArt() {}

    /** The provider's URI when the Dart side gave one, else [artUri]. */
    static String artUri(String artUri, Map<?, ?> extras) {
        if (extras == null) return artUri;
        Object car = extras.get(KEY);
        if (car instanceof String && ((String) car).startsWith("content://")) {
            return (String) car;
        }
        return artUri;
    }
}
