# Features of the old game and where they live now

> **History.** This was the plan for the first version, when nothing was to get lost. Since 20 December 2026 the game does less on purpose. [SCOPE.md](../docs/SCOPE.md) is what counts now.

Taken from the source code, not from memory. Nothing in this list may get lost. "Default" is the value for a new setup; the defaults follow the current `config.ini`. Old keys keep working unless a row says otherwise.

## Singing

| Feature | Old game | New design | Default |
|---|---|---|---|
| Time bar with all sung lines | `DrawInfoLyricBar` | Bottom edge, a block for every stretch with singing (pauses from 3 seconds stay empty), what is sung in the song color, two rows in a duet in the colors of the singers, mixed where both sing | on |
| Time | T: passed, left, total | Right of the bar, T switches | left |
| Rating of every line (awful to perfect) | `SpawnPopUp`, `LineBonusText` | Word beside the points, then it moves into the points | on |
| Points count up after each line | `DoRaiseScore` | same | on |
| Level bar (red to green) | `DrawRatingBar` | Bar below the points, Display panel; "Hold the line" switches it on with a mark for the limit | off |
| Golden notes | gold with stars | Dimmed gold with a star, bright gold once sung | on |
| Spark while a golden note is sung | `GoldenNoteTwinkle` | Star at the point being sung | on |
| Star on a perfectly hit note | `SavePerfectNotePos` | Short burst of stars when the note is done | on |
| Shimmer after a perfect line | `SpawnPerfectLineTwinkle` | A light runs once through the notes | on |
| Rap notes | own pictures | Square, striped; only the rhythm counts | on |
| Freestyle parts | no notes, italic lyrics | same | on |
| Rap as freestyle | T in song selection | T, More menu "Rap counts" (only songs with rap) | counts |
| Wrong pitch shown on its own height | half-size note | Thin bar above or below | on |
| Note lines | option | Display panel | off (wanted by the user) |
| Mark that announces the first line after a pause | `SingDrawLyricHelper` | Pill in the song color that reaches the first word | on |
| Count-in 3, 2, 1 | `DrawCountIn` | Number above the lyrics, after skipping and between medley songs | on |
| Lyrics style, font and effect (Simple, Zoom, Slide, Ball, Shift) | options | Options, Lyrics | Slide |
| Skip to the vocals | S | S, button on screen while there is something to skip | |
| Pause | P, Space | same | |
| Start again | R | R, Pause menu | |
| 5 seconds back (resets points), forward | Ctrl + arrows | same | |
| Video, picture, visuals | V | V, Display panel | video |
| Change the visual | Ctrl + Tab | same | |
| Webcam as background, effects | W, Ctrl + Tab | same, Display panel | off |
| Picture fit | A | A, Display panel: fill, in between, whole picture | fill |
| Original vocals off (songs with a karaoke track) | K | K, Display panel; hidden if the song has no karaoke track | on |
| Hide notes, sung notes, lyrics, names, points, time bar, voice curve | Shift + N, I, L, A, S, T, O | same keys, Display panel | shown, curve off |
| Hide everything | Shift + H | same | |
| Help | Tab | F1 (Tab still works while singing) | |
| 1, 2, 3, 4 or 6 singers | option Players | Follows the connected mics; 4 and 6 in two columns | 2 |
| Duet: lyrics per part | two lyric lines | Two lines with the portraits of that part | |
| Medley: song name, progress | `DrawMedleyCountdown` | "Medley, song 2 of 5" with cover; the bar covers only the medley part | |
| Second screen, split | option | Options, Graphics | off |
| Scores, effects, line bonus, scores in duets | options | Display panel or Options | on |
| Record the voices, microphone playback, click and beat sounds | options | Options, Sound | off |
| Scores only count if sung to the end | `SungToEnd` | same | |

## Song selection

| Feature | Old game | New design |
|---|---|---|
| Sorting: artist, title, year up and down, edition, folder | option | More, "Sort"; O switches. In a playlist the order can stay fixed |
| Sorting by genre, language, decade, playlist | option | Views in the tabs |
| Categories | option Tabs | Views; "Editions" and "Folders" can be added as views in Options |
| Roulette, chessboard, list | option | One grid. The other two layouts are not carried over: they solve the same task with fewer songs on screen |
| Search in all, title, artist, language, edition, genre, year | J with a type | J searches all of them at once |
| Random song, in all lists | R, Ctrl + R | same |
| Letter jump | Alt + letter, Page Up / Down | same |
| Song menu | M | More |
| Playlists: open, add, remove, new, delete, fixed order | P, M, O | Playlists view, P; More inside a playlist renames, deletes and fixes the order |
| Medley: from this song, five random ones, own choice | S, D, F | More and the same keys; Shift + F removes the last one |
| Duet: swap parts | Space | D in player selection |
| Edit a song | E | E, More |
| Reload songs | F5 | F5, More |
| Video and sound preview, volume, fade | options | same options; the preview fills the screen |
| Update scores from a website, check a song | M, W | Options, Network; W still works. Only with a website set up |
| What happens after choosing a song | option | Player selection; "Sing at once" stays an option |

## Players, results, high scores

| Feature | Old game | New design |
|---|---|---|
| Name slots F1 to F12 | `UScreenName` | Profiles with picture, color and difficulty. F1 becomes "All keys" |
| Difficulty per singer | name screen | In the profile |
| Points split in notes, golden notes, line bonus | bars | One line below the rating |
| Rating Tone Deaf to Ultrastar | text | same |
| Medley results per song | left, right | same |
| Three and more singers | own layouts | One stripe per singer |
| Send or save scores online | button | "Send online" hint, only with a website set up |
| High scores per difficulty | three lists | One list, most points first; a three-bar sign shows the difficulty. One entry per player with the best score |
| Number of entries, all or per player | options | Scrolls through all; option stays |
| Statistics: best scores, best singers, most sung songs, most popular bands | four pages | Same four lists in the new look, from the main menu |

## Everything else

| Feature | New design |
|---|---|
| Party: all 19 game modes, teams, rounds, jokers (1, 2, 3), tournament, free mode | Rules unchanged. Screens get the new look; teams are put together from profiles. Jokers stay on 1, 2, 3 and get a button on screen |
| Jukebox with list, search, repeat, shuffle, own lyrics style | Functions unchanged, new look; the time bar is the same as while singing |
| Song editor, song converter | Unchanged look |
| Options: Game, Graphics, Sound, Lyrics, Themes, Record, Input, Network, Webcam, Jukebox, Advanced | Every option stays. New look and short explanations. Themes keeps the old themes for the editor |
| About | Last entry in Options |
| Screenshots, full screen, volume | Print, Alt + Enter or F11, and the volume keys stay as they are |
