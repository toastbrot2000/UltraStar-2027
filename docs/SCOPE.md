# What this game is for, and what it leaves out

One sentence: friends in a living room, two or more microphones, a TV, a keyboard or a controller. Choose a song within seconds, sing, laugh about the result, go on.

A feature stays if somebody would miss it on such an evening, or if it is needed to get songs, players or sound right. Everything else costs attention: one more row in the settings, one more key that does something unexpected, one more thing that can break. Where the old game asked, this one decides.

## Stays

| Feature | Why |
|---|---|
| Singing alone, together, duets, up to six | The game |
| Review after the song: a film of 30 to 60 seconds of the best and the shakiest moments with the video and the notes that were hit, never with the voice | The laugh after the song |
| Song selection with views, search, random, playlists | Finding a song fast |
| Medleys (five random choruses, or an own one) | Quick fun without a decision |
| Players with picture, color, difficulty; high scores; statistics | Who was better, over years |
| Sync | Without it nobody gets the points they deserve |
| Second screen (F9) | Others choose while somebody sings |
| Phones as remote, off by default | Guests wish for songs without walking to the keyboard. Optional: the game never needs a phone, and there is no voting on phones |
| Original vocals off | Only offered for songs that bring an instrumental track |
| Move lyrics (pause menu) | Repairs one badly timed song on the spot |
| Controller | The sofa has no desk |

## Simpler, with one good default

| Was | Now |
|---|---|
| Eleven option pages, about 70 rows | One page: microphones, timing, sound, screen, game |
| Party: teams, rounds, 19 plugins, jokers, tournament | One screen: who is here, how long, which songs, go. See below |
| Lyrics: 8 fonts, 3 styles, 5 effects, lines behind the notes | Archivo, bold, filled from left to right, no lines |
| Display panel with 14 switches while singing | Gone. What the screen shows is decided by design |
| Time: passed, left or total | Time left |
| Escape ends the song at once | Escape pauses, the menu offers the rest |
| Window size, real full screen, color depth, texture size, split screen | Full screen or window. The window can be pulled to any size |
| Mouse pointer modes, controller on or off | Works whenever it is used |
| Loudness adjustment, preview fade, buffer size, analysis details | Automatic |
| Effects, screen fade, loading animation | One switch: less motion |
| What happens after choosing a song, questions before deleting, line bonus, duet scores, top scores | Fixed to what nearly everybody has |
| 34 languages, most of them without the new texts | Only languages that are complete |

## Goes

| Feature | Why |
|---|---|
| Jukebox with its own options, colors and playlists | A music player. Nobody opens a karaoke game to not sing |
| Webcam as background, webcam effects, photo by webcam | A setup effort for a joke. Player pictures can still be chosen from a file |
| Themes and skins | There is one look |
| Song editor | Nobody corrects notes at a party. There are separate programs for it, and "Move lyrics" in the pause menu helps with a song that is out of time |
| Visualizer | Off everywhere, needs an extra library. Songs without a video show their picture or cover |
| Sending scores to websites | The websites are not part of the game, passwords would be |
| Voice through the speakers | Comes back late, sounds wrong |
| Click and beat sounds, recording to WAV files, voice curve | Tools for developers |
| Background music in the menu | The menu has the videos |
| The old song selection | It was only still there for the party mode |
| MIDI to song converter | Songs come from elsewhere |
| Plugins in Lua | Only the party modes used them |

## Party

Who is here? Choose the faces, the length and the songs (all of them or one playlist), start. Then the game runs the evening: it says who sings next and what is special about the round, and offers a few songs. They pick one or throw the dice. Only the first part of a song is sung, so nobody waits long.

| Round | What happens |
|---|---|
| Duel | Two people, the same part of the song. Never the first round, otherwise as often as the others |
| No notes | Only the lyrics are shown |
| Missing lines | Every second line of the lyrics is missing |
| Team up | Both together have to reach a number of points: a little more than the two usually get (their last songs and this evening), 12,500 to 18,500, never with double points |
| Race | Who is first at a number of points. Ends in the chorus |
| Closest wins | Whoever ends nearest to a number of points wins, so both have to stop singing in time. The number stands at the top while singing. Never with double points |
| Hold the line | A line rises while the part is sung; whoever falls below it is out and the song ends, the last one in wins. Each one's form follows their lines, so one bad line is not the end. Never with double points or twists |
| Pass the mic | Four people, two microphones, the screen says when to hand over |
| Mystery box | A duel, but the three songs are only numbers until the song begins |
| On your own | A duel without the voice of the record, only songs that have a track without it |
| Guess the song | Everybody in two sides, nobody sings. Three songs that were sung often on this computer, first only as a melody, then without the voice, then the record. Whoever presses their key first (A or L, or a controller: with one its two shoulder buttons, with two one each) chooses among four covers; the sooner, the more points. A wrong answer sits that side out for the song. Once per party, somewhere in the first two thirds, from two people on |
| All against one | Whoever leads sings alone, all others share the second microphone (three to eight people). Only as the last round |
| Hot potato | One microphone goes around, everybody sings a few lines (three to eight people). Only as the last round, taking turns with all against one from party to party |
| Final | Only if several people have the most stars. Whoever wins it wins the party |

A party begins with a surprise: the kinds of rounds run through like a lot and one of them stays, never a plain duel, never the one the last party began with. Every kind comes once before one repeats, never the same twice in a row. Before about every second round something happens: double stars, a lucky star for anybody, or the last one steals a star from the first one. In the middle of some songs something changes without warning, and the screen says it in a few words: the points count double for 20 seconds, the voice of the record goes away ("The original is gone"), lyrics and voice vanish for three lines ("Blackout"), or the record sings along less with every good line and more with every bad one. The last three need a song with a track without the voice; one never comes twice in a row. The last round counts double, and with up to eight people everybody sings in it, so anybody can still win.

The points of every party round are kept in a table of their own in the score file, one row per singer and round, with the rating of every line. They never go into the high scores, the statistics or what somebody usually gets, and nothing shows them yet: they are there to tune the goals with real evenings later. They stay on the computer.

Whoever has the most stars wins, nothing else counts. If several people have the most stars, exactly these sing the final: two as a duel, more as a hot potato. A draw in the final is sung again. Nothing is ever decided by something that is not on the screen. If the party ends early, equal stars win together.

A card explains each kind with a headline, one short sentence and a small moving picture. It has to work after three seconds and a few drinks. Everybody sings equally often (with more than five people the rounds for everybody come on top). People can join and leave between rounds, their stars stay.

Left out after thinking it through: teams that stay for the whole evening, jokers, anything with a choice between more than one button.

## Not touched

`config.ini` keeps its old keys. Keys this version does not know are left alone, so the old program still works with the same file.
