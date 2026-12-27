# Relay for phones outside the home network

Without a relay, phones have to be in the same Wi-Fi as the game. With one,
guests can join from any network, mobile data included. The game connects out
to the relay and fetches the phones' questions; nothing in the home network has
to be opened. The relay keeps nothing but the questions on their way, in
memory, and forgets a room when the game has been quiet for 15 minutes.

It is a small [Cloudflare Worker](https://developers.cloudflare.com/workers/)
with one Durable Object. The free plan is enough for a party.

## Set it up

1. Install [wrangler](https://developers.cloudflare.com/workers/wrangler/) and log in: `npx wrangler login`.
2. In this folder: `npx wrangler deploy`. Wrangler prints the address, for example
   `https://ultrastar-relay.<your-name>.workers.dev`. The relay has to be at the
   root of its address, not below a path.
3. Make a password for the game, at least 32 characters, for example
   `openssl rand -hex 32`, and give it to the relay:
   `npx wrangler secret put GAME_TOKEN`.
4. Add both to the game's `config.ini`:

   ```ini
   [Phone]
   Relay=https://ultrastar-relay.<your-name>.workers.dev
   Token=<the password>
   ```

5. Turn on "Phone as remote" in the settings. "Up next" (H in the main menu)
   then shows a code that goes through the relay; A switches to the home
   network and back.

## How it works

- `POST /game/open` with `Authorization: Bearer <token>` opens a room and
  answers `{"room":"<16 hex>"}`. The game opens a new room every time it starts.
- `POST /game/<room>/next` hands in the answers to the last questions,
  `{"replies":[{"id","code","kind","cache","page","b64"}]}`, and waits up to
  20 seconds for new ones: `{"calls":[{"id","method","url","key","who","body"}]}`.
- Phones open `/r/<room>/`. Everything below it is passed to the game, which
  checks the keys exactly as in the home network. The QR code carries the room
  and the guests' key, both new every evening; the token never leaves the game.
- Short codes: with every round the game sends the guests' key (`"guest"`), and
  the relay answers with a code of five signs (`"code"`), which the TV shows next
  to the guests' QR code. A guest without a camera opens the relay's address and
  types it, on the start page or right behind the address (`/K7PMX`), and lands
  on the guests' page. Only guests, never the host. The signs are
  `CDFHJKMNPRTVWX23456789`: no vowels, so no words, and of the signs that look
  alike only one. A code ends with its room, when the game makes new keys (C on
  the TV) and after 12 hours at the latest. Guessing is limited per 15 minutes:
  6 wrong codes per phone, 20 per network (IPv4 /24, IPv6 /48), 60 for everybody;
  after that only networks without a wrong try still get one, so a few guessers
  cannot lock out guests who type their code right; after 300 nobody, until the
  quarter of an hour is over (the QR code still works). Wrong, ended and blocked
  codes get the same answer. With one code open for 12 hours, a guesser from a few
  networks finds it in about 1 of 1800 evenings; one with hundreds of networks,
  always at the ceiling, in about 1 of 180.
  A hit gives what the QR code gives: wishing songs for that evening.
  A relay from before the codes simply sends none, and the TV shows only the QR code.

Limits: bodies up to 2 KB, 200 waiting questions per room, a phone waits at
most 10 seconds. The game itself limits each phone by its address, as the
relay saw it.

## Tests

    node --test relay/test

Node 20 or newer, nothing to install. The tests run the Worker and its room in
plain Node, without Cloudflare and without network: the game's password, the
order of the questions (state and commands before pictures), the limits per
phone and for all pictures, sizes, closing a room and a game that asks again,
and the short codes: where they lead, when they end, the limits for guessing.
