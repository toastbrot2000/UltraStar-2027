# Phones, second screen and updates: how the parts fit

This covers the parts of UltraStar 2027 that talk to other devices: the phone
remote, the second screen, the relay and the update check. The rest of the game
is the UltraStar Deluxe code base, see `CHANGES.md` for what changed there.

## Keeping close to the original

Our own features go in our own units. Files shared with UltraStar Deluxe are not
tidied, reformatted or reordered without a real reason, above all `src/media` and
`URecord`, `UNote`, `UMusic`, `USong`, `UBeatTimer`, `UPath` and the renderer in
`src/base`. When a feature needs a hook there, keep it to a few lines that call
our own unit. That way fixes from USDX and UltraStar CE stay easy to bring in.

## Units

| Unit | What it does | Threads |
|---|---|---|
| `src/base/UWebServer.pas` | The small web server: tries a range of ports, limits connections and body sizes, sends files, ends all connections on `Stop`. | Its own thread, plus one thread per connection |
| `src/base/UWebClient.pas` | One question to the internet and its answer, with a size limit, progress and `Cancel`. WinHTTP on Windows, fphttpclient elsewhere. | The caller's thread; `Cancel` from any thread |
| `src/base/UPhoneAccess.pas` | Who may ask what: keys and roles, the limits per address, cleaning names, which `Host` headers count. | Any thread |
| `src/base/UPhoneRelay.pas` | The way through the internet for phones outside the home network. | Its own thread |
| `src/base/UPhone.pas` | The phone remote itself: what the phones see (`BuildState`, `BuildLibrary`), wishes and votes, the host's commands (`Run`). | Main thread, except `Answer` |
| `src/base/UCompanion.pas` | The second screen on this computer, and the queue of songs that the phones use too. | Main thread, except its page server |
| `src/base/UUpdate.pas` | Looks for a new release on GitHub after the player agrees, loads the setup and checks its digest. | Its own thread |
| `src/base/UAccessibility.pas` | Reads the screens aloud through NVDA or a voice of Windows. Every screen describes itself in `Describe` (or `Say`), the unit compares that with the last picture and speaks what is new. | Main thread |
| `src/base/UCountIn.pas` | The four clicks before the singing begins after a long gap. | Main thread |
| `relay/worker.js` | The relay: a Cloudflare Worker with one Durable Object per evening. | |
| `game/phone/index.html`, `game/companion/index.html` | The pages, one file each, no build step. | |

UPhone uses the queue only through TCompanion's public methods (`Queue`,
`Next`, `Run`, `Start`, `CanStart`, `SongAt`, `SongCount`, `CoverOf`,
`Version`, `Dirty`, `Refresh`). It never touches the second screen's server
or fields.

## Threads and locks

The rule everywhere: **the web threads never touch the game.**

- The main thread prepares what the phones may see as finished text
  (`fState`, `fHostState`, `fLibrary`) in `TPhone.Tick`, inside `TPhone.fLock`.
- `TPhone.Answer` runs in a connection thread or in the relay's thread. It reads
  those texts and leaves commands in `fCommands`, both inside `fLock`, and waits
  up to 1.5 seconds for the main thread to answer them.
- `TPhone.Tick` (main thread, every picture) takes the commands, runs them with
  `TPhone.Run` and puts the answers into `fResults`.
- `TPhoneLimits` has a lock of its own, so `Answer` never holds two locks at once.
- The relay calls back `Answer` and `SetRelayRoom` in its own thread; both lock
  what they share.
- `TPhone.TurnOff` stops the relay first (`Stop` cancels the question that
  waits), then the server (`TWebServer.Stop` shuts every open connection and
  waits up to 7 seconds for their threads). Only then are the keys cleared.
- TCompanion works the same way with its own lock: its page server reads
  prepared texts and leaves commands for `TCompanion.Tick`.
- TUpdate's thread writes only its own fields; the main thread reads them when
  it has finished. A thread that is still loading when the game quits may
  outlive the TUpdate object, so it must never reach back into it.

## The phone protocol

All under one origin: in the home network `http://<address>:8127/`, through the
relay `https://<relay>/r/<room>/`.

| Request | Key | Answer |
|---|---|---|
| `GET /` | none | the page, with a strict Content-Security-Policy |
| `GET /font` | none | the font |
| `GET /api/state` | header `X-Key` | `{"role","ck","state"}`, and `"host"` for the host |
| `GET /api/songs` | header `X-Key` | the library, `{"v","songs":[...]}` |
| `GET /api/cover/<n>?k=<cover key>` | `k` in the address | a cover picture; the cover key opens nothing else |
| `POST /api/do` | header `X-Key` | a command as JSON, the answer as `{"r":"ok"}` and the like |

- The guests' key is in the QR code, the host's only in the second code that
  the TV shows on request. Both change whenever the game starts or somebody
  asks for new ones. A wrong key costs a try; after 20 the address waits a minute.
- In the home network the `Host` header must be an address, never a name, so
  that a website elsewhere cannot point its own name at this computer.
- A website elsewhere cannot send the `X-Key` header without asking first, and
  nobody here says yes.
- Limits: 120 questions and 150 covers per address in 10 seconds, commands up
  to 2 KB, 40 new connections per address and 120 in all in 5 seconds.
- Guests may only wish. The host's keys (arrows, OK, back) reach the game
  where it waits for a choice, while somebody sings, and on every screen of a
  party (`InParty`); never out of the main menu. Pause and skipping the intro
  also work in a party, ending a party song does not.

The relay passes the phones' questions on without reading them: see
`relay/README.md`. The game asks it with `POST /game/<room>/next`, answers the
questions with the same `TPhone.Answer` and sends the answers back with its
next question. The game only connects outwards.

## Adding a command for the phones

1. In `TPhone.Run` (`src/base/UPhone.pas`) add a branch for the new `cmd`.
   Only `wish` is open to guests; everything after the role check is for the
   host. Read every value from the JSON with a default, check numbers against
   the library or the queue, and answer with one of the short words the page
   knows (`ok`, `gone`, `busy`, `denied`, `bad`, ...).
2. Changes to the queue go through `Companion.Run`, so that the second screen
   sees them too.
3. If the page must show something new, add it in `TPhone.BuildState` (or
   `BuildLibrary` for the songs). Keep it small: the page asks about every
   700 ms.
4. In `game/phone/index.html` send it with `act({cmd: ...})` and add the
   texts in both languages there.
5. Add a test to `test/unit/TestPhone.pas`: what the host may do, that a guest
   gets `denied`, and what broken values do.

## Tests

- `bash test/run.sh` builds and runs the unit tests (needs Free Pascal on the
  PATH). `TestPhone` covers the keys, roles, limits, commands and switching off;
  `TestWeb` runs the shared web server and client against each other, and
  the update check's rules (https or the stand-in only, only 200, limits,
  the digest) against a stand-in; `TestUpdate` reads releases and versions.
- `node --test relay/test` runs the relay in plain Node, without Cloudflare.
- For a whole game without a window: `USDX_HIDDEN=1 SDL_AUDIODRIVER=dummy` and
  `-testscript file`, always with copies of `config.ini` and `Ultrastar.db`.
  `USDX_PHONE_PORT`, `USDX_PHONE_BIND=127.0.0.1` and `USDX_PHONE_TESTKEYS=1`
  (logs the keys) help to test the phones; `USDX_UPDATE_TEST=http://127.0.0.1:<port>`
  points the update check at a stand-in.
