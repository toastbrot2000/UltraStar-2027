# Settings without a row on the settings page

These keys in `config.ini` are for special cases. Change them while the game is closed.

| Section | Key | Meaning |
|---|---|---|
| Game | `SecondScreen=0` | Turns the web page on F9 off |
| Phone | `Relay`, `Token` | Address of an own relay and the game's password there, see [relay/README.md](../relay/README.md). Empty = only the home network |
| Graphics | `MaxFramerate` | 10 to 240 |
| Graphics | `PreferredCodecs` | Names of FFmpeg decoders to try first |
| Sound | `AudioOutputBufferSize` | In samples, 0 = automatic |
| Record | `Threshold` | In percent, finer than "Sensitivity" |
| Lyrics | `Encoding` | For old song files without UTF-8 |

More song folders are added on the settings page under "Song folders". In `config.ini` they are `SongDir1`, `SongDir2` and so on in the section `Directories`.
