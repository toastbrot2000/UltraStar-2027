# Songs with an instrumental track

A song can bring a second audio file without the vocals. Then the original vocals can be turned off while singing (K, or in the pause menu), and in party mode the round "On your own" and three surprises become possible: the original drops out, earn your backup (the original gets quieter for good lines), and blackout. Without such songs these never come up, all other rounds and the double points work as usual.

## Adding one

1. Put the file in the song's folder, next to the song's txt file.
2. Add a line to the txt file, in the header with the other `#` lines:

   ```
   #INSTRUMENTAL:Artist - Title [Instrumental].mp3
   ```

   The name is the file name only, without a folder.
3. Restart the game or reload the songs (F5 in the song list).

The file has to be the same recording as the song's `#AUDIO` (or `#MP3`) file without the vocals: same start, same length, same speed. Both play at the same time and the game fades between them, so an instrumental from another recording or with a different start sounds wrong. Any format the game plays works (mp3, ogg, opus, m4a, wav).

If the file is missing, the game ignores the line and treats the song as one without an instrumental track.

The game does not make instrumental tracks itself. Only use files whose rights allow it.
