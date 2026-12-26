# Assets: sources and licenses

The UltraStar Deluxe code is licensed under GPL-2.0-or-later (see [LICENSE](../LICENSE)). The licenses of bundled third-party libraries are in `game/LICENSE.*.txt`.

This file lists the non-code assets in `game/` with their source and license, as far as they are known. Entries marked **unknown** have no recorded source. If you know where one of them comes from, please open an issue or pull request.

Commit hashes refer to this repository or, for the SourceForge SVN era (2007–2016), to the [legacy SVN mirror](https://github.com/UltraStar-Deluxe/legacy-sourceforge-svn-mirror).

## Fonts (`game/fonts/`)

| Files | Source | License |
|---|---|---|
| `NotoSans/` | [Go Noto Universal](https://github.com/satbyy/go-noto-universal), based on Google Noto fonts | SIL Open Font License 1.1 (see `NotoSans/LICENSE_OFL.txt`) |
| `Archivo/` (added by this fork) | [Archivo](https://github.com/Omnibus-Type/Archivo), Copyright 2020 The Archivo Project Authors, version 2.001, unpacked from WOFF2 | SIL Open Font License 1.1 (see `Archivo/LICENSE_OFL.txt`) |

## Added by this fork

Calculated by small scripts that Claude wrote once for this purpose (removed afterwards), no material of others, GPL-2.0-or-later like the rest of the fork:

| Files | What it is |
|---|---|
| `resources/icons/star.png`, `resources/icons/ultrastardx-icon.png`, `../icons/*`, `../debian/ultrastardx_32x32.xpm` | The app icon: a star on the two singers' colors |
| `resources/sync/tones.wav`, `resources/sync/click.wav` | The tones of the sync measurement |
| `ui/left.png`, `ui/tint.png` | Color fades |

AI-generated images made by the owner of this fork with Google Gemini (Nano Banana 3), GPL-2.0-or-later as far as rights in them exist:

| Files | Source |
|---|---|
| `avatars/set/*.png` | The 12 animals, cut out of the generated pictures as transparent 512x512 PNGs |

## Sounds (`game/sounds/`)

`start.wav`, `back.wav`, `option.wav` and `applause.wav` were calculated by a script that Claude wrote once (removed afterwards). No recordings or samples of others are used. License: GPL-2.0-or-later.

`rank1.wav` to `rank8.wav`, the sounds of the ranks after a song, are calculated by `tools/sounds/rank-sounds.py`; running it again gives the same files.

## About files without a recorded source

Many files were added by project members to the SourceForge SVN repository (2007–2016) or to this git repository without a note on where they came from. Adding a file to the project does not by itself settle its license:

- If the person who added a file made it themselves, they most likely meant it to be distributed as part of UltraStar Deluxe. Under which license exactly was not recorded.
- If the file came from somewhere else (e.g. a sample collection, another program or a website), adding it to the project cannot license it. Only the rights holder can do that. The same applies to contributions on GitHub: they fall under the repository's license (GitHub Terms of Service, section D.6), but only as far as the contributor holds the rights.

This is why this file only names a license where one is documented. If you added one of the files marked **unknown**, or know where it comes from, please tell us in an issue or pull request, ideally with a short statement whether you made it yourself and under which license it may be used.
