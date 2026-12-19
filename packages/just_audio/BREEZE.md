# just_audio 0.10.6, Breeze copy

Copy of [just_audio](https://pub.dev/packages/just_audio) 0.10.6
(MIT, see LICENSE), used through `dependency_overrides` in the app's
`pubspec.yaml`, for one change (Breeze 3.1.1, lot « lecture »):

- Android, `AudioPlayer.java` (lines marked `Breeze 3.1.1`): the audio
  effects (Equalizer, LoudnessEnhancer) may be missing. An effect the
  device cannot create is left out instead of failing the call that
  created the player, and every effect call copes with a missing effect:
  `setBandLevel`, `setEnabled` and `setTargetGain` do nothing, the
  equalizer's parameters have no bands. On a 2021 Philips Android TV the
  Equalizer was never created and `Equalizer.setBandLevel` on null threw a
  NullPointerException each time just_audio restored the bands at a
  player restart, which failed that restart. The app asks
  `ongaku_sound`'s `equalizerAvailable` to hide the equalizer there.

Dart, iOS and macOS code are unchanged. The example and the tests of the
original package are left out. To update: copy the new version over this
folder and re-apply the `Breeze 3.1.1` lines of `AudioPlayer.java`.
