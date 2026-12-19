# audio_service 0.18.19, Ondéa copy

Copy of [audio_service](https://pub.dev/packages/audio_service) 0.18.19
(MIT, see LICENSE), kept here for one change marked `Ondéa:`:

- `OndeaCallerCheck.java`: only the app, the system, system apps (Android
  Auto, Android Automotive, system media controls) and apps signed like
  Google Play services may browse the library. Other apps get an empty
  root, and cannot use Musify's queue editing actions (`clearQueue`,
  `addToQueue`, `removeFromQueue`, `reorderQueue`). Play, pause and skip
  stay open to every controller, as in any music app.
  Breeze 3.1: also the known media clients signed with their maker's
  release key (`PINNED`, the same table as ongaku_android's
  `CarArtTrust.kt`; `test/breeze_caller_trust_test.dart` compares them).
- `AndroidManifest.xml`: makes Google Play services visible for that check.

The example and the tests of the original package are left out. To update:
copy the new version over this folder and re-apply the `Ondéa:` lines.
- Breeze 2.4, `BreezeLockLyrics.java` (+ marked lines in `AudioService.java`
  and `AudioServicePlugin.java`): « Paroles sur l'écran verrouillé ». The
  channel `breeze/lock_lyrics` receives the current lyric line; while the
  lock screen shows (screen on, locked) and not in car mode, the media
  session's ARTIST (and DISPLAY_SUBTITLE when set) becomes that line, for the
  song it belongs to only. The stored metadata is never changed, and the
  real artist comes back on unlock, on "clear" and on a new song.
- Breeze 2.5, `AudioService.java` (`onMediaButtonEvent`, lines marked
  `Breeze 2.5`): a real `KEYCODE_MEDIA_PLAY` / `KEYCODE_MEDIA_PAUSE`
  (Bluetooth headphones, the in-ear sensor of earbuds) calls play / pause
  instead of a toggling click, after a `breezeMediaKey` custom action that
  tells the app which key came (« Reprise au retour »,
  `lib/ongaku/casque/`). `PLAY_PAUSE` and the headset hook still toggle.
- Breeze 3.0.1, `BreezeCarArt.java` (+ one marked line in
  `AudioServicePlugin.createMediaMetadata`): the media session's art URI of
  a song is the `content://` cover the app puts in the extra `breezeCarArt`
  (`lib/ongaku/android/car_art.dart`), when there is one. Android Auto only
  loads `content://` and `android.resource://` addresses: with the https
  address alone, the queue in the car showed no covers. The bitmap (lock
  screen, notification) is still the downloaded file.
- Breeze 3.0.2, the cover of the song playing: `lib/breeze_now_playing_art.dart`
  (exported) replaces the body of `_observeMediaItem`: the cover is looked
  up in memory then in the disk cache (`getFileFromCache`); when it is not
  there the song is sent with the app's waiting picture, then again with
  the downloaded file; other pictures come from
  `AudioService.breezeArtFallbacks` when one fails; the app's extras
  (`AudioService.breezeArtExtras`, the car's `breezeCarArt`) are added to
  every send. A song replaced meanwhile sends nothing more.
  `BreezeCarArt.artUri` also takes an `android.resource://` extra.
- Breeze 3.0.2, `AudioServicePlugin`: `setMediaItem` and `setQueue` run on
  one thread each (`BreezeCarArt.METADATA`, `QUEUE`) instead of a new
  thread per call: `setMetadata` is `synchronized` but not fair, so an
  older song could be applied last. `rawToMediaItem` reads a missing
  `playable` as playable instead of throwing.
- Breeze 3.0.2, `BreezeRoots.java` (+ marked lines in `onGetRoot`):
  `EXTRA_RECENT` gives the root `recent`, `EXTRA_SUGGESTED` the root
  `suggested` (`AudioService.suggestedRootId`), except for Android Auto
  itself (it sends the hint while browsing; the library would be hidden);
  each root's extras carry its key.
