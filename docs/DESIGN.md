---
name: Karaoke
description: Full-screen music videos, tinted by each song's own color, readable from the sofa
colors:
  black: "#000000"
  white: "#ffffff"
  mic-1: "#6cb6ff"
  mic-2: "#ffa04d"
  golden-note: "#ffd44a"
  player-blue: "#1f5bff"
  player-coral: "#ff5f38"
  player-yellow: "#ffd21f"
  player-green: "#12b57c"
  player-violet: "#8238f0"
  player-sky: "#22bfe8"
  player-pink: "#ff7ab8"
  player-red: "#cf1f3a"
  player-lime: "#b7e334"
  guest-gray: "#474747"
typography:
  score: { fontFamily: "Archivo", fontSize: "300px", fontWeight: 850, lineHeight: 0.9, letterSpacing: "-0.04em" }
  display: { fontFamily: "Archivo", fontSize: "92px", fontWeight: 820, lineHeight: 1.02, letterSpacing: "-0.022em" }
  lyrics: { fontFamily: "Archivo", fontSize: "84px", fontWeight: 780, lineHeight: 1.1, letterSpacing: "-0.015em" }
  headline: { fontFamily: "Archivo", fontSize: "76px", fontWeight: 800, lineHeight: 1, letterSpacing: "-0.02em" }
  title: { fontFamily: "Archivo", fontSize: "44px", fontWeight: 750, lineHeight: 1.15 }
  body: { fontFamily: "Archivo", fontSize: "40px", fontWeight: 500, lineHeight: 1.25 }
  label: { fontFamily: "Archivo", fontSize: "28px", fontWeight: 600, lineHeight: 1.2 }
rounded: { cover: "14px", panel: "28px", portrait: "36px" }
spacing: { gap: "22px", section: "48px", edge: "96px" }
components:
  button-hint: { textColor: "{colors.white}", typography: "{typography.label}" }
  cover: { rounded: "{rounded.cover}", size: "152px" }
  cover-focus: { rounded: "{rounded.cover}", size: "173px" }
  portrait: { rounded: "{rounded.portrait}", size: "250px" }
  mic-panel: { rounded: "{rounded.panel}", height: "168px" }
---

# Design System: Karaoke

All sizes are for a 1920x1080 canvas. It scales evenly by height. A 16:10 screen is 1728 units wide: the cover grid gets 9 columns instead of 10, forms follow the width, and text keeps its size.

## Overview

**Creative North Star: "The song lights the room"**

The music video of the selected song fills the screen. Its color spills in from the lower left like stage light and marks whatever has focus. When the song changes, the whole room changes with it. The interface adds type, covers and a few buttons, nothing more.

Choosing is calm. Singing is clear. Only the score screen is loud: there the players' own colors take over the whole screen.

**Key Characteristics:**
- Video or picture on every screen
- One color per song, nine colors for people
- Wide, heavy type that reads across a room
- Button hints that match the device in your hands

## Colors

Black, white and whatever the song brings.

### Primary
- **Song color** (taken from the cover while loading): the most present saturated color of the cover. A gray cover gets mic-1 blue.
  - *Tint*: the song color at 78 % mixed with black, from the lower left, gone by the middle of the screen.
  - *Focus*: the song color mixed toward white until its relative luminance is at least 0.36. Used for focus rings, the active tab's underline, sung lyrics and the song's progress.

### Secondary
- **Player colors** (nine): one per profile, behind the initial when there is no photo, for sung notes, and as full halves on the score screen.
- **Mic 1 blue / Mic 2 orange**: only for the microphones, never for a person.

### Neutral
- **White** text on video, always above the dark shade. **Black** for panels at 55-78 %.

### Named Rules
**The One Song Rule.** Only one song color is on screen at a time.
**The Never Color Alone Rule.** A player is always shown with picture or name as well.
**The Contrast Rule.** Text on a player color uses that color's dark ink or white, whichever reaches 4.5:1.

## Typography

**Font:** Archivo (variable; width 112 % for headlines, 100 % otherwise). One family, so headings differ by width and weight. The same font has to cover ä ö ü ß and accents; other scripts fall back to the game's existing fonts.

### Hierarchy
- **Score** (850, 300px winner, 240px with five digits, 170px second, 210px each in a tie): score screen only.
- **Display** (820, 92px, at least 56px for long titles, one line): song title.
- **Lyrics** (780, 84px; next line 46px): singing. Long lines shrink, never wrap.
- **Headline** (800, 76px): the question a screen asks, such as "Who sings on mic 1?"
- **Title** (750, 44px): player names.
- **Body** (500, 40px): artist, year, record.
- **Label** (600, 28px): button hints, position in the list. Nothing is smaller than 26px, except letters inside keycaps and rows that would overflow (24px).

Numbers are tabular.

## Layout

A 96px edge on all sides keeps content inside TV overscan. Song selection is built for more than 500 songs. From the bottom: hints, a grid of 10 x 3 covers, the title, group chips, view tabs. The video shows through everything and stays free behind the title area.

**Moving around.** Left and right go song by song and wrap into the next row; up and down go row by row. Holding a direction speeds up. The selected row stays in the middle of the three, so the grid scrolls under the focus. L1/R1 (Page Up/Down) jump to the next first letter of the artist and show it large for 0.9 s. Going up from the first row reaches the group chips.

**Views** (L2/R2 or Tab): All songs, Playlists, Genres, Decades, Languages, Most sung, Never sung, Duets. Views with groups show them as chips with their number of songs. Genres are merged into about ten families, because the files use 57 different spellings. Random picks from the view and group on screen. Back returns to All songs.

**Playlists** are edited in place: one button opens a list with a mark at the playlists that hold the song, plus "New playlist".

Show at most five button hints per screen. Labels need room for German, which is about a third longer. In rows that would overflow, text shrinks to 24px.

## Elevation & Depth

No cards, no glass. Depth comes from the shade between video and text, from the size of the focused item, and from blur on the video only when a screen has to be read (players, search). Text directly on video gets a soft shadow (`0 2px 10px` black at 80 %).

## Shapes

Softly rounded squares for people and covers, full rounding for notes, circles for PlayStation symbols, keycaps with a thicker lower edge for keys. The slanted edge on the score screen is the only diagonal; it moves with the difference in points.

## Components

### Button hints
Symbol or keycap, then the action's name. Three sets: keyboard, PlayStation, Xbox. The set follows the last key or button pressed, at once and without animation. Moving the mouse does not change the set. Hints are also mouse buttons. The pointer hides after 2.5 s without movement.

| Action | Keyboard | PlayStation | Shown |
|---|---|---|---|
| Sing, choose | Enter | ✕ | always |
| Back | Esc | ○ | except in song selection |
| Random song | R | □ | song selection |
| Search | J | △ | song selection |
| Playlist | P | Share | song selection |
| More | M | Options | song selection |
| Skip to vocals | S | ✕ | singing, only while there is something to skip |
| All scores | H | Share | results |
| Sing again | A | △ | results |
| Type letters | any letter | △ | search and names, opens the letters |
| Edit player | E | △ | player selection, while choosing |
| Change singers | C | □ | player selection, when ready |
| Swap parts | D | △ | duets, when ready |
| Sing alone | S | □ | player selection, for mic 2 |
| Review | R | □ | results |
| Pause | P, Space | Options | singing, not shown |
| Next letter | Page Up / Down | L1 / R1 | not shown |
| Next view | Tab, Shift+Tab | L2 / R2 | beside the tabs |
| All keys | F1 | through More or Pause | in More and Pause |

### Covers
152px, 22px apart. The selected one grows to 110 % with a focus ring (4px black gap, 6px focus color), so it never touches the next cover. At least 24px stay free between the ring in the last row and the button hints. Rows outside the grid fade out.

### Portraits
250px with photo, avatar or initial. Profiles that share the first letter get the first one that tells them apart as well (Ka, Ke, Kü), everywhere, also on the web page; focused 110 % with a ring in the mic color and a "Mic 1" tag.

### Avatars
12 animals, in the style of an animated film (`design/avatars/sheets`). `design/avatars/build.mjs` cuts them out of the sheets as transparent pictures, head and shoulders, and the portrait puts them on the player's color. Order of pictures for a profile: own photo, chosen avatar, initial.

**The One Owner Rule.** An avatar belongs to one profile at a time. Taken avatars stay visible in the picker, darkened and in the owner's color, with the owner's name below, and cannot be chosen. Changing the picture or hiding the profile frees the avatar.

### Microphones
Mic 1 is always blue, mic 2 always orange, whoever sings. A "Mic 1" tag in that color is shown when choosing players and beside the name while singing (there as a colored mic icon on a dark tag, so it does not compete with the player color). The level is live from the start, so you can speak into a mic to see which one it is. Player colors belong to profiles and never stand for a mic. If both singers have the same color, the second one gets the next free color for that song.

### Player selection
One row of portraits, last played first, then Guest and New player. The singers of the last song are already chosen: Enter starts at once, C or left/right chooses again. When choosing, Enter takes the player for mic 1, then mic 2; S starts alone; E edits the focused player. Esc returns to where you came from, including the search with its results. Duets show the part beside each mic; D swaps them. The main menu's Players page shows everyone at once, six per row.

### Edit player
Portrait, songs sung and best songs on the left. On the right: name, color and difficulty, first letter / photo / file, then the avatars, eight per row. A tick marks the chosen one; the focus ring only ever means focus. Choices apply at once; Esc leaves. A new player needs only a name, and no two players may have the same one (upper and lower case count as equal). **Merge players** joins two profiles of one person, with the most similar name first. **Hide player** keeps the scores and frees the avatar. Both ask first.

### Results
Mic 1 is on the left, mic 2 on the right, each on the player's color. The winner gets the larger side and number, whichever mic it was. Singing alone shows the song on the right instead. One quiet panel below (black at 56 %, points at 38px) holds the hints and always shows the song's top 3: place, portrait, name, date, points, one entry per player. Scores from this round sit on a soft lighter field (white at 16 %, also in the full list) and say "Today" instead of a date. The panel never competes with the round's score. Equal scores share a place. Places without a score say "Still free". Guests and zero points are not stored. Ratings are the game's own (Tone Deaf to Ultrastar), with notes, golden notes and whole lines listed below. Three to six singers get one stripe each, in the order of the microphones, with their place beside the face; the best score is the large one. **H** (Share) opens the full list, with Easy, Medium and Hard as tabs.

### Menu and pause
Large text entries on the left over the song's video, the focused one 130 % in the focus color. Pause: continue, start again, move lyrics ("Lyrics 40 ms earlier"), finish and see scores, other song, all keys.

### Questions
A black box on the darkened screen, only for quitting, hiding and merging. The title names the action, one sentence names the consequence, the button repeats the verb. Cancel has the focus.

### When something is missing
Say what happened, then what to do. Never block the way back.

| Situation | Screen |
|---|---|
| Mic 2 missing | Its panel says "Not connected"; the game goes on with one singer |
| Mic silent | "No sound. Is it switched on?", also in the tag while singing |
| No mic | "No microphone found"; the song can be played without singing, without results |
| No songs | "No songs found", choose a folder or try again |
| Empty playlist | How to add a song |
| No players yet | "Create a player to keep your scores, or sing as a guest." |
| Nobody scored | "Nothing heard. Check the microphones." |

### Video preview
After about 0.8 s on a song its video fades in full-screen behind the whole song selection, together with the sound. Until then, and for songs without video, the blurred cover is shown.

### Search
Results update with every letter; arrows move through them, and title, artist and year of the focused one are always shown. Enter sings it. With a controller △ opens a board of letters: ✕ types, □ deletes, △ is a space, Options closes it and leads to the results. No match: "No song matches. Try fewer letters."

### Singing
Three things are prominent: the lyrics, the notes, the points. Everything else is small, or shows only for its moment.

- **Shade:** one even shade (black at 46 %) over the whole video, darker behind the lyrics (80 to 90 %). With one singer the middle stays open. No boxes, bands or outlines on top of it.
- **Notes:** flat 34px pills, white at 46 %, filled in the player's color as far as sung. Singing too high or too low shows a thin bar above or below the note. Rap notes are square and striped. There are no lines behind them.
- **Golden notes:** dimmed gold with one small star while ahead, bright gold once sung.
- **Sparkle:** only where something just happened: three stars on the note just hit, gone after 0.9 s. After a perfect line a light runs once through its notes. Never more than one burst per singer.
- **Rating:** after each line the game's own word (Awful to Perfect!) stands beside the points, white, without a box, weaker below "Good!". It stays 1.7 s, then moves into the points, which count up.
- **Microphone:** "Mic 1" before the first line, afterwards only the colored icon and the number. A missing or silent mic is named in words again.
- **Time bar:** 10px at the lower edge. Sung sections are blocks, gaps of three seconds or more stay empty. What has been sung takes the song color, the white mark is now. Duets have two rows in the order of the singers above, each in the color of its singer; where both sing, both rows show the mix of their colors, calculated in OKLab. Sections still to come are the same color at 62 %. The rows alone say who sings, so nobody has to tell the colors apart. The time left is on the right.
- **Before the first line:** song and artist, "Skip to vocals", a pill that reaches the first word when it starts, and 3, 2, 1 after skipping.
- **More singers:** three below each other, four and six in two columns with smaller type. Duets show one lyrics line per part with the portraits of its singers in front.

Titles lose the "[DUET]" of the file name.

### Review
Opens from the results with R, never by itself. A film of 30 to 60 seconds: whole passages of about eight seconds that begin and end where the singer breathes, with the video, the original sound and the notes that were hit. One passage turns into the next in 0.8 s, sound and picture together, without a gap; the words of both are never on top of each other. The singers take turns and the best moment of all is the last one, then the results come back by themselves. The voice is never recorded or played. On the screen are only the name, what there is to see, the notes and the words: no map, no counter. One small golden star marks the best line of each singer, that is all the decoration there is. The weakest passage is called "Shaky moment", so it can be laughed about. Left and right jump, Enter pauses.

### Party
One question per screen: who is here, then length and songs. A card announces each round: the kind as a headline, one sentence of a few words, the faces with their microphones, and between them what is special as a small moving picture (bars that fade, a line of question marks, two bars in a race). Somebody who looks for three seconds has to know what to do. The first round is drawn in front of everybody: names run through a black band and slow down, the one that stays gets its sentence. Events have the screen for themselves: a headline, one movement (a frame runs along the faces, a star flies from one to the other), one sentence. The first Enter finishes the movement, the second goes on, so Enter is enough for the whole evening. Gold belongs to stars and double points. `SCOPE.md` lists the kinds.

### Settings
One page with five groups: microphones, timing, sound, screen, game. The name is on the left, the value on the right, left and right change it at once, there is no save button. One sentence at the bottom explains the selected row. Every microphone shows its level live with a mark where singing starts to count, so nobody has to guess which device is which. A new row has to replace another one, or somebody has to miss it on an evening with guests.

### Menu sounds
Three short sounds from one family (`tools/make-sounds.py`): forward, back, value changed. Moving the selection is silent. A sound starts at once, may overlap with the next one and is never cut off; holding a key repeats it at a calm pace.

### High scores
One list per song for all difficulties, most points first, one entry per player. Three small bars beside the score show the difficulty (one lit: easy, two: medium, three: hard), in the full list with the word.

### Up next
Only while songs are queued from the second screen, or after F9. The next song is as large as a result: cover 440 px, title up to 92 px, singers as portraits with their names. The three songs after it are small song lines with portraits only. The video of the next song plays behind it, with the same shade as in the main menu. Nothing starts by itself, Start needs a key or a click.

### Second screen (web page)
Same font, black ground and song color as the game, but made for a mouse at arm's length: text from 15 px, targets from 38 px. The library takes the width, the game and the queue stay on the right. One white button per area: Pause while somebody sings, otherwise Start. Stop asks once before it stops.

### Sync
One question when a new combination of sound, screen and microphones appears, then eight tones and a ball. Known setups load their delays silently.

### Motion
Changes take 160-320 ms and ease out (`cubic-bezier(.16, 1, .3, 1)`). Input is accepted during every transition. The score counts up once in 0.9 s and any button finishes it. With reduced motion, positions change at once and pictures crossfade.

## Do's and Don'ts

### Do:
- **Do** keep every action reachable with only a keyboard and with only a controller.
- **Do** let the video show: no panel covers the area beside the song title.
- **Do** keep text at 26px or larger.

### Don't:
- **Don't** show hints for a device nobody is using.
- **Don't** require the mouse anywhere.
- **Don't** make anyone wait for an animation.
- **Don't** let stars, flags or light cover lyrics or notes still to be sung.
- **Don't** add a second accent color beside the song's.
- **Don't** give anyone an avatar they did not choose; start with the initial on the player's color.
