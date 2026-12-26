<p align="center">
  <img src="docs/images/breeze-icon.png" width="128" alt="Breeze">
</p>

<h1 align="center">Breeze</h1>
<p align="center">A free, open-source music player for Android.<br>by ORIKAMI · formerly Ongaku</p>

<p align="center">
  <a href="https://github.com/orikami-dev/breeze/releases/latest">⬇️ <b>Download Breeze.apk</b></a>
  ·
  <a href="https://github.com/orikami-dev/breeze/releases">📦 All versions</a>
  ·
  <a href="CHANGELOG.md">📝 Changelog</a>
</p>

<p align="center">
  <img src="docs/screenshots/home.webp" width="200" alt="Home">
  <img src="docs/screenshots/player.webp" width="200" alt="Player">
  <img src="docs/screenshots/lyrics.webp" width="200" alt="Synced lyrics">
  <img src="docs/screenshots/library.webp" width="200" alt="Library">
  <img src="docs/screenshots/galaxy.webp" width="200" alt="Galaxy">
</p>

<p align="center">
  <img src="docs/screenshots/tv-home.webp" width="420" alt="Home on Android TV">
  <img src="docs/screenshots/tv-player.webp" width="420" alt="Player on Android TV">
  <br><sub>On Android TV</sub>
</p>

---

## 🎵 What it is

Breeze is a light, ad-free music player for Android with a glass design. It is a fork of [Musify](https://github.com/gokadzev/Musify) by Valeri Gokadze, under the GPL-3.0 license. No account, no subscription.

## ✨ Features

| | |
|---|---|
| 🎧 **Sources** | YouTube Music, your phone's files, your own Jellyfin or Navidrome/Subsonic server, podcasts, world radios, and free music from Audius and Jamendo (Jamendo asks for your own free client ID). |
| ▶️ **Player** | Music videos, animated artwork, crossfade ("Seamless mix"), sleep timer, speed and pitch, gestures (double tap to add to favourites, shake to skip). |
| 🎤 **Lyrics** | Word-by-word synced lyrics with translation, floating lyrics over other apps and on the lock screen, lyric cards to share, search by lyrics, song credits. |
| 🔊 **Sound** | Equalizer, automatic equalizer for your headphone model (AutoEq), even loudness, silence skipping. |
| ☀️ **Every day** | Music alarm that fades in, Pomodoro focus timer, pause when headphones are removed and chosen playback when a device connects, automatic backups, guest mode, tag editor for your files, shortcuts and links for routines. |
| 👥 **Together** | Listen together on several phones on the same Wi-Fi, party mode where friends add songs from their browser, shared playlists, casting to Chromecast and DLNA TVs or speakers, a DJ mix that blends songs on the beat, profiles for everyone at home, sync between your devices through a cloud folder. |
| 📁 **Library** | Smart playlists that update themselves, playlists from a phrase, folders, multi-select, M3U and CSV export, full backup and restore. |
| 🔁 **Playlist import** | Share a playlist from another music app (Spotify, Deezer, Apple Music, YouTube Music, SoundCloud, TIDAL, Amazon Music, Qobuz), copy or paste its link, or pick a text/CSV file: Breeze finds the songs. The songs of a SoundCloud playlist that YouTube does not have play from SoundCloud. |
| 🧭 **Discovery** | Galaxy: your library in 3D, a star per artist, constellations from your playlists. A taste profile learned on your phone, a Daily Mix, new releases from the artists you follow, a monthly recap and a yearly one. Hide songs or artists you don't want to hear. |
| 💾 **Storage** | Space used by category, a storage optimiser (duplicates, never played, lighter downloads), travel mode to download music for a trip, an offline radio made from your downloads. |
| 📈 **Scrobbling** | Optional: send your listens to ListenBrainz or Last.fm (with your own Last.fm API key), or import your Last.fm history into your statistics. |
| 🚗 **Everywhere** | Android Auto, Android TV and Google TV (built for the remote, with the same Home as in the car), Wear OS media controls, home screen widgets, a Quick Settings tile, phones, foldables (open, closed, half folded) and tablets. |
| 🔄 **Updates** | Offered in the app, checked before installation. |

### 🔒 Privacy

- No account, no ads, no analytics, no tracking.
- Your taste profile, statistics and recaps are computed and kept on your phone.
- Breeze only contacts the services you use (for example YouTube Music to play a song, SoundCloud for the songs imported from it, LRCLIB for lyrics, Radio Browser for radios, podcast feeds you follow, Last.fm or ListenBrainz if you turn scrobbling on, MusicBrainz when you open a song's credits, GitHub for an AutoEq headphone profile you choose, Google Translate when you ask for a translation, GitHub for updates, your own server).
- Listen together, party mode and casting stay on your local Wi-Fi: no server of ours is involved.

## 📲 Install

1. Download **Breeze.apk** from the [latest release](https://github.com/orikami-dev/breeze/releases/latest). Two files per release: `Breeze.apk` for almost every phone (64-bit ARM) and `Breeze-armeabi-v7a.apk` for older 32-bit phones and TV boxes. If unsure, take `Breeze.apk`; if it will not install, take the other one.
2. Open it and allow installation from your browser or file manager if Android asks.
3. Google Play Protect may offer to scan an app it has not seen before. This is normal for apps installed outside the Play Store.

Android 7.0 or newer.

### Updates

Breeze offers new versions itself (Settings > About and help). You can also download the new APK from Releases and install it over the old one.

### Coming from Ongaku or Breeze 2.2 or older?

Breeze 2.3 has a new app id (`dev.orikami.breeze`), so Android installs it **next to** the old app instead of updating it.

1. In the old app, export your library: Breeze 2.0–2.2: Settings > Backup and restore > Export library (a `.ondea` file). Ongaku: Settings > Backup user data (two `.hive` files).
2. Install Breeze 2.3 and open it: it offers to import from the old app at first launch (or later in Settings > Import from Old App). Pick the exported file(s).
3. Playlists, likes, statistics and settings come over. Downloads do not: download them again.
4. Once everything is there, you can uninstall the old app.

## 🛠️ Build from source

Requires Flutter (version in `pubspec.yaml`, currently 3.50 or newer) and the Android SDK.

```sh
flutter pub get
flutter build apk --flavor github --release --target-platform android-arm64
```

The result is in `build/app/outputs/flutter-apk/`. Release builds are signed with your own key (`android/key.properties` and `android/app/key.jks`, both ignored by git); without them, build with `--debug`.

| Folder | Content |
|---|---|
| `lib/ongaku/` | Breeze's own code (the folder keeps the app's first name) |
| `lib/` (the rest) | Musify's code, kept close to upstream to follow its updates |
| `packages/` | Bundled packages (audio playback, extraction, sound, Android widgets) |
| `scripts/` | Upstream sync, checks, icon |

The few places where Breeze changes Musify's files are listed in [ONGAKU.md](ONGAKU.md).

## 🤝 Contributing

Bug reports and ideas are welcome in [Issues](https://github.com/orikami-dev/breeze/issues). See [CONTRIBUTING.md](CONTRIBUTING.md) before opening a pull request.

## ⚖️ Credits and license

Breeze is a modified version of [Musify](https://github.com/gokadzev/Musify) by Valeri Gokadze and its contributors, distributed like it under the GNU GPL v3.0 (see [LICENSE](LICENSE) and [NOTICE.md](NOTICE.md)). Bundled packages keep their own licenses. To support Musify: [ko-fi.com/gokadzev](https://ko-fi.com/gokadzev).

Breeze is not affiliated with or endorsed by YouTube, Google, Apple, Spotify, Deezer or any other service it works with.
