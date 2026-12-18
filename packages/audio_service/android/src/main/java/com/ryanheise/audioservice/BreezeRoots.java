package com.ryanheise.audioservice;

import android.os.Bundle;
import android.service.media.MediaBrowserService.BrowserRoot;

/**
 * Breeze 3.0.2: the roots asked through root hints.
 *
 * <ul>
 * <li>{@code EXTRA_RECENT} (system media resumption, the car's "resume"):
 *   root {@code recent}, the last song played, resumable.</li>
 * <li>{@code EXTRA_SUGGESTED} (Android Auto's dashboard and media card,
 *   while nothing plays): root {@code suggested}, ordered by relevance:
 *   the queue first when there is one, then Mix du jour, favourites and
 *   playlists (lib/ongaku/services/ongaku_auto_browser.dart).</li>
 * </ul>
 *
 * Upstream only knew {@code EXTRA_RECENT} and answered every other hint
 * with the browsable root: Android Auto then took its suggestions from the
 * top of the tree, the first list of playable rows it found, which was the
 * Radios tab. Each root's extras carry its key, as the platform asks of a
 * service that can give it. Recent first: the system asks for it alone.
 * {@code EXTRA_OFFLINE} is not offered (the key is not returned, so the
 * client knows).
 *
 * Android Auto itself (the phone app {@code gearhead}) sends
 * {@code EXTRA_SUGGESTED} on the connection it browses with too (seen by
 * Pocket Casts): answering it with the suggestions would hide the library.
 * It gets the browsable root, and takes its dashboard suggestions from the
 * top of the tree: Accueil, whose first rows are À suivre or the mixes and
 * which no longer waits for the network.
 */
final class BreezeRoots {
    static final String RECENT = "recent";
    static final String SUGGESTED = "suggested";
    static final String ANDROID_AUTO = "com.google.android.projection.gearhead";

    private BreezeRoots() {}

    /** The root for [hints] of [client], or null for the browsable root. */
    static String rootFor(Bundle hints, String client) {
        if (hints == null) return null;
        if (hints.getBoolean(BrowserRoot.EXTRA_RECENT, false)) return RECENT;
        if (hints.getBoolean(BrowserRoot.EXTRA_SUGGESTED, false)
                && !ANDROID_AUTO.equals(client)) {
            return SUGGESTED;
        }
        return null;
    }

    static Bundle extrasFor(String root) {
        Bundle extras = new Bundle();
        if (RECENT.equals(root)) extras.putBoolean(BrowserRoot.EXTRA_RECENT, true);
        if (SUGGESTED.equals(root)) extras.putBoolean(BrowserRoot.EXTRA_SUGGESTED, true);
        return extras;
    }
}
