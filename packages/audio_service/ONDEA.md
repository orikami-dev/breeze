# audio_service 0.18.19, Ondéa copy

Copy of [audio_service](https://pub.dev/packages/audio_service) 0.18.19
(MIT, see LICENSE), kept here for one change marked `Ondéa:`:

- `OndeaCallerCheck.java`: only the app, the system, system apps (Android
  Auto, Android Automotive, system media controls) and apps signed like
  Google Play services may browse the library. Other apps get an empty
  root, and cannot use Musify's queue editing actions (`clearQueue`,
  `addToQueue`, `removeFromQueue`, `reorderQueue`). Play, pause and skip
  stay open to every controller, as in any music app.
- `AndroidManifest.xml`: makes Google Play services visible for that check.

The example and the tests of the original package are left out. To update:
copy the new version over this folder and re-apply the `Ondéa:` lines.
