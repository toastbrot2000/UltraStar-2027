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

The main menu, the song list with search and playlists, who sings on which microphone, new players, the pause menu, the results, the high scores, the settings, the list of keys and all questions and messages. Nothing is said while somebody sings.

Party, statistics, the review after a song, "Up next" and the page about the game only say their name and their keys.

## Count-in

After an intro or a break of at least six seconds, four clicks in the rhythm of the song lead to the next note. The fourth is higher, the singing starts one beat after it. They only sound while the game speaks.
