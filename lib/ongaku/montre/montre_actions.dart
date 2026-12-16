/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0 « Écrans »: the watch.
///
/// A Wear OS watch paired with the phone shows Breeze in its own « Media
/// controls » (Wear OS 3+, the Wear Media app), from the phone's media
/// session, with nothing installed on the watch: title, artist, the
/// cover as the background, play/pause, previous/next, the volume of the
/// phone with the crown or bezel, the session's custom actions behind the
/// « ⋯ » button, and the « À suivre » queue (Wear Media 1.6+, the
/// session's queue, a tap plays from there). That is the media session
/// every surface already reads (notification, lock screen, Android Auto),
/// so improving it improves the watch:
///
/// * J'aime comes first among the custom actions (the one worth a wrist);
///   then Aléatoire, Répéter and Enchaînement;
/// * a live radio has no shuffle, repeat nor transition: those three are
///   left out of its session instead of showing buttons that do nothing
///   ([breezeSessionQueueActions]).
///
/// A Wear app of our own (a Gradle module talking to the phone through
/// Google Play services' Data Layer) would add Play services to the phone
/// APK and a second APK to publish, for what the system's media controls
/// already show; see ONGAKU.md « Breeze 3.0: écrans ».
library;

/// Whether the media session offers Aléatoire, Répéter and Enchaînement for
/// [song]: not for a live radio station, which has no queue to shuffle or
/// repeat and no song change to fade.
bool breezeSessionQueueActions(Map? song) => song?['isLive'] != true;
