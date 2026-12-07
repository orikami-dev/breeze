<p align="center">
  <img src="docs/images/ondea-icon.png" width="128" alt="Ondéa">
</p>

<h1 align="center">Ondéa</h1>
<p align="center"><b>Listen. Breathe.</b><br>by ORIKAMI · formerly Ongaku</p>

<p align="center">
  <a href="https://github.com/orikami-dev/ondea/releases/latest">⬇️ <b>Download the latest version</b></a>
  ·
  <a href="https://github.com/orikami-dev/ondea/releases">📦 All versions</a>
  ·
  <a href="CHANGELOG.md">📝 Changelog</a>
</p>

---

## 🎵 The project

Ondéa is a free, ad-free Android music player in the style of Apple Music. It does everything [Musify](https://github.com/gokadzev/Musify) does (search, streaming, playlists, lyrics, radios, downloads) and gives it an interface made for phones, foldables and tablets.

| | |
|---|---|
| 🏠 **Home** | Mixes made for you, moods (Energy, Chill, Focus...), your recent listening and a "Your year" recap. |
| 🧭 **Explore** | Charts by country, new releases, genres and moods, and live radios from around the world. |
| 🎯 **Personal** | Recommendations that learn from what you finish, skip and like. Everything is computed on your phone, nothing leaves it. |
| 🎧 **Player** | Full screen in the colors of the artwork, synced lyrics, queue, speed and pitch, sleep timer, output switch. |
| 🔊 **Sound** | Calibrated sound per output, equalizer, even loudness, silence skipping, smart crossfade ("Seamless mix"). |
| 📁 **Library** | Folders of playlists, filters, multi-select, your phone's files (FLAC, ALAC, WAV played as they are). |
| 🔁 **Transfer** | Share a playlist from Spotify, Deezer, Apple Music, YouTube Music, SoundCloud, TIDAL, Amazon Music or Qobuz: Ondéa finds every song. |
| 💾 **Storage** | Space used by category, listening cache with a size limit, downloads on an SD card, full backup and restore. |
| 🚗 **Android Auto** | Your tabs, radios and voice search in the car. |
| 📱 **Every screen** | Phones, foldables (open, closed, half folded), tablets; widgets and a Quick Settings tile. |
| 🔄 **Automatic updates** | New versions download by themselves and are verified before installation. |

## 👋 Coming from Ongaku?

Ondéa is Ongaku's new name, from version 2.0. Nothing to do: Ongaku 1.3 offers the update like any other, and Ondéa installs over it as the same app, signed with the same key. Your library, playlists, likes, downloads, local files, statistics and settings are kept, and the theme and accent color you picked stay selected. The app simply gets its new name and its new icon, the wave.

## ⭐ Major updates

| Version | What it brought |
|---|---|
| [2.0 ⭐](https://github.com/orikami-dev/ondea/releases/tag/v2.0) | Ongaku becomes Ondéa: new name and icon, four tabs with Explore, radios, personal recommendations, playlist transfer, storage page, backups, a stronger Android Auto. |
| [1.3.0 ⭐](https://github.com/orikami-dev/Ongaku/releases/tag/v1.3.0) | Apple Music style library, gestures in the player, redesigned statistics, automatic updates. |
| [1.0 ⭐](https://github.com/orikami-dev/Ongaku/releases/tag/v1.0) | First public version: split player on foldables, Android Auto, built-in updates. |

## 🛠️ The repository

| Folder | Content |
|---|---|
| `lib/ongaku/` | All of Ondéa's own code (the folder keeps its old name) |
| `lib/` (the rest) | Musify's code, kept as is to follow its updates |
| `packages/` | Bundled packages (audio playback, extraction, sound) |
| `scripts/` | Sync with Musify, checks, icon (`make_ondea_icon.py`) |

Build: `flutter build apk --flavor github --release --target-platform android-arm64`. The points where Ondéa touches Musify are listed in [ONGAKU.md](ONGAKU.md).

## ⚖️ Licenses

Ondéa is a modified version of [Musify](https://github.com/gokadzev/Musify) by Valeri Gokadze and its contributors, distributed like it under the GNU GPL v3.0 license (see [LICENSE](LICENSE) and [NOTICE.md](NOTICE.md)). To support Musify: [ko-fi.com/gokadzev](https://ko-fi.com/gokadzev). Ondéa is not affiliated with Apple, YouTube, Google, Spotify or Deezer.
