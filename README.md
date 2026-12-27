# UltraStar 2027

A karaoke game for the living room: [UltraStar Deluxe](https://github.com/UltraStar-Deluxe/USDX) with a redesigned interface, more party rounds and phones as an optional remote.

There is a [simple installer for Windows, with explanations](https://github.com/toastbrot2000/UltraStar-2027/releases/latest), in the releases. If you or your agents are more technical, feel free to [build your own](docs/building.md).

The installer needs no administrator rights. It is not signed, so Windows shows a warning at first: "More info", then "Run anyway". No songs are included.

![Two singers' notes, scores and lyrics during a song](docs/screenshots/singing.jpg)

**The changes were written by AI.** I went full on AI psychosis over the holidays: Claude, the AI of Anthropic, wrote all code on top of UltraStar Deluxe. I directed the work and play-tested it. The added artwork is AI-generated too. This is an unofficial fork, not affiliated with the UltraStar Deluxe team.

### What's different
- **Player profiles, a bit like in SingStar:** everyone has a name, a picture and a color, and picks a microphone in one step. Not having this was one of the things that bugged me most in the original.
- **Finding songs:** one screen with search, playlists, genres, decades and duets.
- **Singing:** big lyrics, time left, pause with Escape. With an instrumental track you can turn the original vocals off.
- **Replay:** press R after a song to see each singer's best and shakiest lines. Voices are never recorded.
- **Party:** eleven kinds of rounds and surprises in the middle of songs. The game says who sings next and explains each round on one card. The round without the original voice and three of the surprises (the original drops out, earn your backup, blackout) need songs with an [instrumental track](docs/songs.md). Without them they simply don't come up, the rest works as usual.
- **Next song:** others can queue songs on a second screen while somebody sings.
- **Phones, if you like:** guests scan a code and wish for songs, the host can steer the game. No app needed, and the game never needs a phone.
- **Controller:** works on every screen.
- **Sync:** measures the delay of sound and microphones and remembers it.
- **Your old files keep working:** songs, playlists, `config.ini` and scores. Keep a copy of your scores, the game adds tables to that file.

<p><img src="docs/screenshots/singers.jpg" alt="Choosing who sings: animal profile pictures in a row, two of them on microphones, with their voice levels below" width="49%"> <img src="docs/screenshots/song-selection.jpg" alt="Song selection: a grid of colorful covers under the title of the chosen song, the background tinted in its colors" width="49%"></p>

![A party round: two people have to reach a score together](docs/screenshots/party-round.jpg)

All changes: [CHANGES.md](docs/CHANGES.md).

### Why this version exists
I'm a product manager, studied business informatics, and I'm an UltraStar power user. The original does the core job well. I changed it where my friends' and my own experience called for it, so that it works for a group.

I wasn't afraid to remove features that my friends and I never used. I'm not a fan of bloat, which is also why I reworked the settings completely. I prefer opinionated software that just works over software that lets you change everything. I'm trying to make UltraStar more accessible and fun for non-technical people. What I left out and why is in [SCOPE.md](docs/SCOPE.md).

If that's not for you at all, have a look at [UltraStar Community Edition](https://github.com/UltraStar-CE/USCE). The great people there took a different approach. And if I removed a feature that matters to you and was just too dumb to see why, please open an issue.

![TV on a living room wall showing two singers' notes, scores and lyrics, Christmas tree on the left](docs/screenshots/living-room.jpg)

### Good to know
- Built and played on one Windows 11 PC. Builds on Linux (checked on Ubuntu 24.04 on every change), macOS is untested. Nobody has played it on Linux yet.
- Songs are not included. Separate programs by others can load them, for example [UltraStar CLI Plus](https://github.com/rubensflinco/UltraStar-CLI-Plus). Only load songs whose rights allow it, you are responsible for that yourself.
- More: [phones and relay](docs/phones.md), [settings in config.ini](docs/settings.md), [building it yourself](docs/building.md), [design](docs/DESIGN.md).

### Contributing
Issues and contributions are welcome, the project is actively maintained. Please report problems of this fork here, not to UltraStar Deluxe.

### License
GPL-2.0-or-later like the original, without any warranty, see [LICENSE](LICENSE) and [COPYRIGHT.txt](COPYRIGHT.txt). Pictures, fonts and sounds: [ASSETS.md](docs/ASSETS.md). Songs and photos in the screenshots: [credits](docs/screenshots/CREDITS.md).
