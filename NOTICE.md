# Notice

Breeze (named Ongaku up to version 1.3, then Ondéa, now Breeze) is a modified version
of **Musify** (https://github.com/gokadzev/Musify), Copyright (C) Valeri
Gokadze and the Musify contributors, licensed under the GNU General Public
License v3.0.

Breeze modifications: Copyright (C) 2026 Orikami.

The full git history of Musify is kept in this repository. Breeze's changes
start after upstream commit `9a60b1ee` and are listed in `ONGAKU.md`; most of
them live in `lib/ongaku/`, and the upstream files they touch carry an
`Ongaku:`, `Ondéa:` or `Breeze x.y:` comment at each change.

Breeze is distributed under the same license, the GNU General Public License
v3.0 (see `LICENSE`), WITHOUT ANY WARRANTY. Bundled packages under `packages/`
keep their own licenses.

Fonts bundled with Breeze, both under the SIL Open Font License 1.1:

- **Inter** (https://github.com/rsms/inter), Copyright 2016 The Inter Project
  Authors. License in `assets/fonts/inter/OFL.txt`.
- **Paytone One** (https://github.com/googlefonts/paytoneFont), Copyright 2011
  The Paytone Project Authors (Musify's title font). License in
  `assets/licenses/paytone.txt`.

Third-party data used by Breeze:

- **AutoEq** (https://github.com/jaakkopasanen/AutoEq), MIT License,
  Copyright (c) 2018-2022 Jaakko Pasanen. Breeze bundles a list of headphone
  model names from AutoEq's results (`assets/casque/autoeq_index.txt.gz`) and
  downloads one model's result file when you choose it. Full text in
  `assets/casque/AUTOEQ_LICENSE.txt`.
- **MusicBrainz** (https://musicbrainz.org): song credits are looked up there
  when you open « Crédits ». MusicBrainz core data is in the public domain
  (CC0).

Breeze is not affiliated with or endorsed by Apple, YouTube, Google, Spotify,
Deezer or any other service it works with. "Apple Music style" describes the
look of the interface only.
