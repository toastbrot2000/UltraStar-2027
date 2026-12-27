# Playing with a screen reader

An experiment on the branch `screen-reader`, not in a release yet. Nobody who uses a screen reader every day has tried it so far. Windows only.

## Turning it on

The game speaks when Windows reports a running screen reader, also when that starts later. Two switches decide it by hand:

- `ultrastardx.exe -screenreader` speaks always, with the voice of Windows if no screen reader answers.
- `ultrastardx.exe -noscreenreader` never speaks.

For speech and Braille through NVDA, put the 64-bit `nvdaControllerClient.dll` next to `ultrastardx.exe`. NV Access offers it for download as "NVDA Controller Client". It is not part of the game. Without it, and with other screen readers, the game speaks with a voice of Windows (SAPI) in the language of the game.

## Keys

- **F2** reads the whole screen again, with details and the keys that work there. While you sing it says the time left and the points.
- Arrows choose, Enter confirms, Esc goes back. While you sing, Esc or a controller's menu button opens the pause menu.

## What is read

Every screen: the main menu, the song list with search and playlists, who sings on which microphone, new players, the pause menu, the results, the high scores, the statistics, the party from choosing the people to the winner, "Up next", the settings, the list of keys and all questions and messages. In long lists, scrolling reads only the rows that are new.

In the review after a song the game says for each passage who sang it, what kind of moment it is and how much was hit. It does not read the words, they would talk over the singing.

Nothing is said while somebody sings, with one exception: a party makes short announcements, for example five seconds before the microphone goes to somebody else, when the original voice disappears or when a race is won. The words of the songs are never spoken.

## Count-in

After an intro or a break of at least six seconds, four clicks in the rhythm of the song lead to the next note. A round of a party and a song in a medley, which begin in the middle of a song, are always counted in. The fourth is higher, the singing starts one beat after it. They only sound while the game speaks.
