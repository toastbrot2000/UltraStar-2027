# Changes in this fork

This is a modified version of [UltraStar Deluxe](https://github.com/UltraStar-Deluxe/USDX), based on commit `3e3f4c8e` (17 December 2026). All changes were made from 18 to 25 December 2026. They were written entirely by Claude, the AI of Anthropic, under the direction of the fork's owner. Every changed or added source file says so at its top.

## New
- Screens for the main menu, song selection, players, singing, results, high scores, statistics and options, see `DESIGN.md`.
- Player profiles with a color and a picture, with twelve animals to choose from (AI-generated, see `ASSETS.md`). They replace the name slots and the F1 to F4 name keys. An existing score database is extended when it is opened for the first time.
- One high score list per song for all difficulties. Duet scores are saved by default.
- Installer with a wizard, and updates from the releases on GitHub that are only installed when the player says so.
- "Sync": measures the delay of sound and microphones and remembers it for each combination of devices.
- A page for a second screen, opened with F9 in the main menu. It has the same views as the song selection, with playlists, genres, decades and languages. While nobody sings, the big screen plays the song below the mouse. While somebody sings, the others search the library, queue songs with singers and control the game. Between songs the new screen "Up next" shows the queue. A small web server answers only on this computer (`127.0.0.1`, port 8027 or the next free one). Nothing of it runs before F9 is pressed. `SecondScreen=0` under `[Game]` in `config.ini` turns it off.
- Phones as remote and for song wishes, off by default (settings: "Phone as remote", `Phone=1` under `[Game]`). The game then serves a small page in the home network (port 8127 or the next free one). "Up next" (H in the main menu) shows a QR code for guests: they search the library and wish songs. G shows a second code for the host, who accepts or rejects wishes, edits the queue and steers the game. C makes new codes, A switches to another network. Codes are random (128 bit) and end when the game closes. Windows asks once whether the game may use the network. With an own relay on the internet (`relay/`, a small Cloudflare Worker, set up as its README says, then `Relay=` and `Token=` under `[Phone]`), guests can also join from other networks; A switches between the relay and the home network. Guests who wish for a song that is wished already add their vote, the list is sorted by votes. The host picks who sings on each microphone and sees the queue in its own tab. Phones get the small cover copies the game keeps. The QR encoder follows Project Nayuki's QR Code generator (MIT license).
- With a relay, "Up next" also shows a short code of five signs next to the guests' QR code, for guests without a camera or too far from the TV. They open the relay's address and type it. Guests only, new with every new key, limits against guessing; details in `relay/README.md`. A relay set up before needs `npx wrangler deploy` once more for it, otherwise the TV shows only the QR code as before.
- A new party round, "Closest wins": whoever ends nearest to a number wins, so both have to stop singing in time. The idea of such a round comes from Vocaluxe; nothing of its code or texts is used.
- A new party round, "Hold the line": a line rises while the part is sung, whoever falls below it is out. How the line rises follows UltraStar CE (GPL-2.0-or-later); the rest is our own.
- New names for the eight ranks after a song, from "Brave soul" to "Legend" (warm ones, none to laugh at), each with a star that grows with the rank and a short soft sound that gets brighter. The limits are those of the original, so a score has the same rank as before. Names only in the language files (`SING_SCORE_1` to `SING_SCORE_8`). Idea of a picture and a sound per rank: UltraStar Play (MIT); names, star and sounds are our own.
- At the end of a party, up to three titles next to the winners, each for somebody who earned it: "Winning streak" (most rounds won in a row, at least two), "On a high" (most points above what this person usually gets) and "Song of the night" (most points in one song sung alone against another, not in rounds about a number, a line or guessing). Everybody gets one title at most.
- A microphone that is unplugged during a song goes quiet at once, so its last tone does not keep counting, and the singer's name says "Mic 1 unplugged, plug it back in". Plugged in again, it works on within about a second, also when Windows gives it another number ("Mikrofon (3- USB Microphone)" for "Mikrofon (2- …)"), as long as there is only one new device of its kind. A microphone of the same kind that was already plugged in but not used is never taken for it. If only one of two alike comes back, it gets that one after six seconds, with the same note. A microphone that is there but cannot be opened (another program holds it) is tried less often and does not say "unplugged". When two microphones of the same kind both come back with new numbers, they are given out in the order of their names and the singers' names say "Mic 1 is back: sing, does it move?" for a few seconds, with the microphone sign following the voice, so a swap is noticed. On Linux a microphone that only sends zeros for 1.5 s is opened again without a message, less often each time (idea from USDX pull request #1475 by its author, GPL-2.0-or-later; no code taken). Compared with UltraStar CE's reconnect (pull request #388), which also tells identical microphones apart by their serial numbers: not taken over, it is much larger and covers backends this version does not have.
- Covers of duets say so in the song selection.
- Review: after a song, R on the results shows the best and the shakiest lines of each singer again, with the video and the notes that were hit. Voices are not recorded.
- A new party mode. It draws the pairs, offers songs from the whole library or from one playlist, announces each round and crowns a winner. Eleven kinds of rounds and surprises in the middle of songs, see `SCOPE.md`. The points of every party round are kept in a table of their own (`us_party_scores`), never among the high scores; the score file is copied once before the table is made.
- Automatic tests for song files, scoring, high scores, settings, playlists, the queue, the party rules and the texts: `make test` or `test/run.sh`.
- A loading screen and an icon.
- Command line option `-testscript` for automatic tests. `-scorefile` is gone.

## Changed
- Settings are one page instead of eleven. Microphones show their level live. Old keys in `config.ini` still work, keys this version does not know stay as they are.
- Menu sounds are new, play at once and no longer cut each other off.
- Covers are loaded ahead, so they are there when the song selection jumps to another place.
- The song selection plays the song's video over the whole screen and takes its colors from the cover.
- Lyrics: font Archivo, soft shade behind them.
- Controllers: every screen can be used with one and shows its buttons. Names and searches are typed on a board of letters. Several at once, filter against drift and double presses.
- A renderer function for rounded shapes, variable fonts.

## Removed
- The old name, score and statistic detail screens, their content is in the new ones.
- The old party mode with its Lua plugins, the jukebox, webcam, visualizer, themes and skins, sending scores to websites, voice through the speakers, background music, the MIDI converter, the song editor, and about 60 settings. `SCOPE.md` gives the reason for each.
- Languages without the new texts. English and German are complete.

## Fixed
- A song whose audio file cannot be played says so instead of ending with no points.
- Playlist names may hold any character. A slash or a question mark in one could overwrite another list or stop the game. Names that Windows keeps for devices (CON, NUL, COM1 and so on, also with an extension) get a "_" in front of the file name, as UltraStar CE found (pull request #655).
- A damaged score file no longer stops the start. It is kept beside the new one.
- The frame limiter missed screen refreshes.
- Videos are read and decoded in a thread of their own, so a slow disk or a slow computer no longer makes the whole screen stutter (with a decoder slowed to 40 ms per frame: 60 frames per second instead of almost none). After skipping or seeking, picture and sound stay together; before, the sound ran ahead and the video caught up a moment later. From UltraStar CE: commit f812e536 by [3Ryuusei3](https://github.com/3Ryuusei3), 6f900edd and a87fea6b by [dgruss](https://github.com/dgruss); `Prepare` for the review film adapted here.
- Videos: a decoder error no longer freezes the game, the video stops instead (commit by [dgruss](https://github.com/dgruss) from UltraStar CE, d8f1526d). A packet is no longer lost at the end of every video (after basisbit, USDX pull request #1522).
- The last moment of a song counts: when the music ends right after the last note, the game listens on for the microphone delay, so the end of that note is scored (before, about 80 to 140 ms of it were lost). Found by [dgruss](https://github.com/dgruss) for UltraStar CE (commit e1978281); own, smaller code.
- Playlists keep songs that are missing at the moment instead of dropping them when they are saved. Two tests from UltraStar CE's pull request #654 cover it: the whole library missing, and a song that comes back landing in its old place.
- A microphone that is plugged in after the start is found.
- The sound comes back by itself when the output device was taken away (unplugged, or used alone by another program), the game tries again every two seconds. Taken over from UltraStar Deluxe: pull request #1533 by basisbit, commit `c3a953b8`, GPL-2.0-or-later. While Windows has no output device at all, the game no longer stalls for seconds on each try: taken over from UltraStar Community Edition, commit `48ca253e` by [dgruss](https://github.com/dgruss), GPL-2.0-or-later.

## Fixed after the first party evening (25 December 2026)
- Party, "On your own": the voice of the record was heard after all, the song was opened a second time just before it started. Rows of such rounds (`Kind` = `bare`) in `us_party_scores` saved by builds before commit `15d9cacb` (25 December 2026) say `Vocals` 0, but the voice was heard: leave them out when evaluating the table. Rows carry no version; on a PC that ran those builds, the time this version was installed separates them. Existing rows are not changed.
- Party: of the people who sing the round, whoever has chosen least often in the party chooses the song, then whoever chose longest ago. Before, whoever had the fewest stars always chose.
- Phones in a party: the host steers all party screens with the arrows and OK, and pauses or skips the intro of a party song. Ending a party song stays at the game. Guests' wishes wait on the wish list until the party is over, the phone says so.
- Party with few songs: once all songs were sung, the one sung last is not offered again in the next round. With the three free songs of the setup two are offered then, never the same song twice in a row.
- Builds on Linux. GitHub builds every change to main on Ubuntu 24.04, runs the unit tests and starts the game once without a window. Texts like license.txt in song folders are no longer read as songs.

- Party: a new round, "Guess the song". Everybody plays in two sides and nobody sings: a song that was sung often on this computer plays, first as a melody, then without the voice, then as the record. The side that presses its key first (A or L) chooses among four songs, the sooner the more points. Three songs, once per party. If neither side guesses a song, nobody gets a star.

## Fixed in 1.0.2 (27 December 2026)
- Phones: the page server stays up when broken or unusual requests reach it from the network. Before, such a request could end the game.
- Phones: covers are only sent from picture files.
- Phones: through the relay, every phone has its own wish limit, and a home network as a whole has a larger one. Before, all guests in one Wi-Fi shared five wishes.
- Scores: while another program is busy with the score file, the lists stay empty for a moment and saving waits up to two seconds, instead of ending the game. When the score file cannot be opened at all, the game says why instead of closing without a word.
- Songs with an impossible BPM are left out instead of freezing the game.
- Playlists keep songs whose artist has a colon or begins with #.
