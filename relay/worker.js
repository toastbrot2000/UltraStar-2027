// Part of an unofficial fork of UltraStar Deluxe, written in December 2026 by
// Claude (Anthropic's AI) under the direction of the fork's owner, see docs/CHANGES.md.
// GPL-2.0-or-later, WITHOUT ANY WARRANTY, see LICENSE.

// Relay for "phone as remote": lets phones outside the home network reach the
// game. The game connects out to this relay and fetches the phones' questions;
// nothing in the home network has to be opened. See README.md.
//
// /game/open             the game opens a room (needs the token)
// /game/<room>/next      the game hands in answers and waits for questions
// /game/<room>/close     the game is done
// /r/<room>/...          the phones; everything is passed to the game
// /  and  /<CODE>        a guest types the short code from the TV instead of scanning

const ROOM = /^[0-9a-f]{16}$/;
const WAIT_MS = 20000;        // a question of the game waits this long
const ANSWER_MS = 10000;      // a phone waits this long for the game
const GONE_MS = 40000;        // no question of the game for so long: offline
const IDLE_MS = 15 * 60000;   // the room closes when the game is quiet so long
const MAX_BODY = 2048;
const MAX_QUEUE = 200;
const MAX_QUEUE_COVERS = 80; // pictures of all phones together: the rest stays free for the state and the commands
const MAX_PATH = 300;
// questions from one address at the same time; guests in one Wi-Fi share it
const MAX_EACH = 16;          // the page's own questions
const MAX_EACH_COVERS = 40;   // pictures, a list asks for many at once
const MAX_CALLS = 20;         // questions the game gets in one round
const MAX_PICTURES = 4;       // of them pictures

// The short code next to the guests' QR code. No vowels and no Y, so no
// words by accident; of each pair that looks alike only one (0/O, 1/I/L, 2/Z,
// 5/S, 6/G, 8/B, Q/O). 22 signs, 5 places: about 5.2 million codes.
const CODE_SIGNS = 'CDFHJKMNPRTVWX23456789';
const CODE_LENGTH = 5;
const CODE_HOURS = 12;          // at most; a code ends with its room anyway
// guessing: wrong codes within this window, per phone and for everybody
const MISS_WINDOW_MS = 15 * 60000;
const MAX_MISSES_EACH = 6;
const MAX_MISSES_WIDE = 20;     // a whole IPv4 /24 or IPv6 /48 together
const MAX_MISSES_ALL = 60;      // then only networks without a miss still get a try
const MAX_MISSES_HARD = 300;    // then nobody, until the window ends: the QR code still works
const GUEST = /^[0-9a-f]{32}$/;

const PAGE_POLICY = "default-src 'none'; img-src 'self' data:; font-src 'self'; connect-src 'self'; " +
  "script-src 'unsafe-inline'; style-src 'unsafe-inline'; manifest-src 'none'; base-uri 'none'; " +
  "form-action 'none'; frame-ancestors 'none'";

function json(data, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' },
  });
}

function plain(status) {
  return new Response(null, { status });
}

function note(title, text, status) {
  const html = '<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">' +
    '<title>UltraStar 2027</title><body style="margin:0;min-height:100vh;display:grid;place-items:center;' +
    'background:#0b0b10;color:#fff;font:18px/1.5 system-ui,sans-serif;text-align:center;padding:24px">' +
    '<div><h1 style="font-size:26px;margin:0 0 8px">' + title + '</h1><p style="opacity:.75;margin:0">' + text + '</p></div>';
  return new Response(html, {
    status,
    headers: {
      'Content-Type': 'text/html; charset=utf-8',
      'Cache-Control': 'no-store',
      'Content-Security-Policy': "default-src 'none'; style-src 'unsafe-inline'",
      'X-Content-Type-Options': 'nosniff',
      'Referrer-Policy': 'no-referrer',
    },
  });
}

function randomHex(bytes) {
  const b = crypto.getRandomValues(new Uint8Array(bytes));
  return Array.from(b, (x) => x.toString(16).padStart(2, '0')).join('');
}

async function sameText(a, b) {
  const enc = new TextEncoder();
  const x = enc.encode(a);
  const y = enc.encode(b);
  if (x.byteLength !== y.byteLength) return false;
  return crypto.subtle.timingSafeEqual(x, y);
}

function fromBase64(text) {
  const bin = atob(text || '');
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

// who asks, for the limits: an IPv4 address, or the /64 network of an IPv6
// address, as one phone can change the rest of it at will
function phoneOf(address) {
  if (!address.includes(':')) return address;
  let [head, tail = ''] = address.toLowerCase().split('::');
  const a = head ? head.split(':') : [];
  const b = tail ? tail.split(':') : [];
  const full = address.includes('::') ? [...a, ...Array(Math.max(0, 8 - a.length - b.length)).fill('0'), ...b] : a;
  return full.slice(0, 4).map((x) => x.padStart(4, '0')).join(':') + '::/64';
}

// what a guest typed, as a code: capitals, without spaces or dashes; '' when it cannot be one
function asCode(text) {
  const t = String(text || '').toUpperCase().replace(/[\s-]/g, '');
  if (t.length !== CODE_LENGTH) return '';
  for (const c of t) if (!CODE_SIGNS.includes(c)) return '';
  return t;
}

function newCode() {
  // the remainder of a byte would favour some signs: only bytes below a whole multiple count
  const top = 256 - (256 % CODE_SIGNS.length);
  let code = '';
  while (code.length < CODE_LENGTH) {
    for (const b of crypto.getRandomValues(new Uint8Array(16))) {
      if (b < top && code.length < CODE_LENGTH) code += CODE_SIGNS[b % CODE_SIGNS.length];
    }
  }
  return code;
}

// the page where a guest types the code; wrong = after a code that leads nowhere
function codePage(wrong) {
  const html = '<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">' +
    '<title>UltraStar 2027</title><body style="margin:0;min-height:100vh;display:grid;place-items:center;' +
    'background:#0b0b10;color:#fff;font:18px/1.5 system-ui,sans-serif;text-align:center;padding:24px">' +
    '<form method="get" action="/j" style="max-width:340px">' +
    '<h1 style="font-size:26px;margin:0 0 8px">Code vom Fernseher</h1>' +
    '<p style="opacity:.75;margin:0 0 20px">Type the code from the TV.</p>' +
    (wrong ? '<p style="color:#ffb4a8;margin:0 0 16px">Dieser Code führt nirgends hin. Tippfehler, oder gilt er nicht mehr? ' +
      'Der QR-Code am Fernseher geht immer. / This code leads nowhere: a typo, or it has ended. The QR code on the TV always works.</p>' : '') +
    '<input name="c" maxlength="9" autocomplete="off" autocorrect="off" autocapitalize="characters" spellcheck="false" ' +
    'aria-label="Code" autofocus style="box-sizing:border-box;width:100%;font:700 40px/1.2 ui-monospace,monospace;' +
    'letter-spacing:.2em;text-align:center;text-transform:uppercase;padding:12px;border-radius:12px;border:2px solid #555;' +
    'background:#16161d;color:#fff">' +
    '<button style="margin-top:16px;width:100%;font:700 20px system-ui,sans-serif;padding:14px;border:0;border-radius:12px;' +
    'background:#fff;color:#0b0b10">Los / Go</button></form>';
  return new Response(html, {
    status: wrong ? 404 : 200,
    headers: {
      'Content-Type': 'text/html; charset=utf-8',
      'Cache-Control': 'no-store',
      'Content-Security-Policy': "default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; frame-ancestors 'none'; base-uri 'none'",
      'X-Content-Type-Options': 'nosniff',
      'Referrer-Policy': 'no-referrer',
    },
  });
}

// the wider network around a phone, for the guessing limits: IPv4 /24, IPv6 /48
function wideOf(address) {
  const one = phoneOf(address);
  if (one.includes(':')) return one.split(':').slice(0, 3).join(':') + '::/48';
  return one.split('.').slice(0, 3).join('.') + '.0/24';
}

// the body of a phone's question, null when it is larger than allowed
async function readSmall(request) {
  if (!request.body) return '';
  const reader = request.body.getReader();
  const parts = [];
  let size = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    size += value.byteLength;
    if (size > MAX_BODY) {
      reader.cancel();
      return null;
    }
    parts.push(value);
  }
  const all = new Uint8Array(size);
  let at = 0;
  for (const p of parts) {
    all.set(p, at);
    at += p.byteLength;
  }
  return new TextDecoder().decode(all);
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const parts = url.pathname.split('/');

    if (parts[1] === 'game') {
      if (request.method !== 'POST') return plain(405);
      const given = request.headers.get('Authorization') || '';
      if (!env.GAME_TOKEN || env.GAME_TOKEN.length < 32 || !(await sameText(given, 'Bearer ' + env.GAME_TOKEN))) {
        return plain(401);
      }
      if (parts.length === 3 && parts[2] === 'open') {
        const room = randomHex(8);
        const answer = await env.ROOMS.get(env.ROOMS.idFromName(room)).fetch('https://room/open', { method: 'POST', headers: { 'X-Room': room } });
        if (!answer.ok) return plain(500);
        return json({ room });
      }
      if (parts.length !== 4 || !ROOM.test(parts[2]) || (parts[3] !== 'next' && parts[3] !== 'close')) return plain(404);
      return env.ROOMS.get(env.ROOMS.idFromName(parts[2])).fetch('https://room/' + parts[3], {
        method: 'POST',
        body: request.body,
      });
    }

    if (parts[1] === 'r' && ROOM.test(parts[2] || '')) {
      if (parts.length === 3) return Response.redirect(url.origin + '/r/' + parts[2] + '/', 308);
      if (request.method !== 'GET' && request.method !== 'POST') return plain(405);
      const inner = '/' + parts.slice(3).join('/') + url.search;
      if (inner.length > MAX_PATH) return plain(404);
      if (request.method === 'POST') {
        // a length is required: bodies without one could be of any size
        const length = Number(request.headers.get('Content-Length'));
        if (!Number.isInteger(length) || length < 0 || length > MAX_BODY) return plain(413);
      }
      const page = inner === '/' || inner === '/index.html';
      const answer = await env.ROOMS.get(env.ROOMS.idFromName(parts[2])).fetch('https://room/phone', {
        method: request.method,
        headers: {
          'X-Path': inner,
          'X-Key': (request.headers.get('X-Key') || '').slice(0, 64),
          'X-Who': phoneOf(request.headers.get('CF-Connecting-IP') || ''),
        },
        body: request.method === 'POST' ? request.body : undefined,
      });
      if (page && answer.status === 410) {
        return note('Dieser Code gilt nicht mehr', 'Scanne den Code am Fernseher noch einmal. / This code has ended, scan the one on the TV again.', 410);
      }
      if (page && answer.status === 503) {
        return note('Das Spiel ist gerade nicht da', 'Läuft es noch? Versuch es gleich noch einmal. / The game is not reachable right now.', 503);
      }
      return answer;
    }

    // a guest types the code: on the start page, or right behind the address
    if (request.method === 'GET' && env.CODES && (url.pathname === '/' || url.pathname === '/j' || parts.length === 2)) {
      if (url.pathname === '/') return codePage(false);
      const typed = url.pathname === '/j' ? url.searchParams.get('c') : decodeURIComponent(parts[1]);
      // everything else that is not a code stays as unknown as before
      if (url.pathname !== '/j' && !asCode(typed)) return plain(404);
      // what cannot be a code is not looked up and uses up nobody's tries; neither is
      // a picture or script of another site that points here
      if (!asCode(typed)) return codePage(true);
      const dest = request.headers.get('Sec-Fetch-Dest');
      if (dest && dest !== 'document') return plain(404);
      const ip = request.headers.get('CF-Connecting-IP') || '';
      const found = await env.CODES.get(env.CODES.idFromName('codes')).fetch('https://codes/find', {
        method: 'POST',
        headers: { 'X-Code': asCode(typed), 'X-Who': phoneOf(ip), 'X-Wide': wideOf(ip) },
      });
      if (found.status !== 200) return codePage(true);
      const { room, guest } = await found.json();
      return new Response(null, {
        status: 303,
        headers: {
          Location: url.origin + '/r/' + room + '/#g=' + guest,
          'Cache-Control': 'no-store',
          'Referrer-Policy': 'no-referrer',
        },
      });
    }

    return plain(404);
  },
};

// All short codes of this relay, one object for everybody, so that a code is
// never given twice and guessing is counted in one place. A code leads to a
// room and the guests' key of that evening; it ends with the room, when the
// game makes new keys, and after CODE_HOURS at the latest. A wrong code, an
// ended one and too many tries all get the same answer.
export class Codes {
  constructor(state) {
    this.state = state;
  }

  async fetch(request) {
    const what = new URL(request.url).pathname;
    if (what === '/make') {
      const { room, guest } = await request.json();
      if (!ROOM.test(room || '') || !GUEST.test(guest || '')) return plain(400);
      await this.drop(room);
      let code;
      do code = newCode(); while (await this.state.storage.get('c:' + code));
      await this.state.storage.put({ ['c:' + code]: { room, guest, until: Date.now() + CODE_HOURS * 3600000 }, ['r:' + room]: code });
      return json({ code });
    }
    if (what === '/drop') {
      const { room } = await request.json();
      if (ROOM.test(room || '')) await this.drop(room);
      return json({ ok: true });
    }
    if (what === '/find') {
      const h = (name) => (request.headers.get(name) || '').slice(0, 64);
      return this.find(h('X-Code'), h('X-Who'), h('X-Wide'));
    }
    return plain(404);
  }

  async drop(room) {
    const old = await this.state.storage.get('r:' + room);
    if (old) await this.state.storage.delete(['c:' + old, 'r:' + room]);
  }

  // the wrong tries of this window, kept in storage so that they outlive the object
  async tries() {
    let t = await this.state.storage.get('tries');
    if (!t || Date.now() - t.since >= MISS_WINDOW_MS) t = { since: Date.now(), all: 0, each: {}, wide: {} };
    return t;
  }

  async find(code, who, wide) {
    const t = await this.tries();
    const mine = t.each[who] || 0;
    const near = t.wide[wide] || 0;
    // too many wrong tries from here or its network: nothing is looked up, the answer stays the same.
    // Too many from everybody: only networks that have not missed yet still get a try,
    // so that guessers cannot lock out the guests who type their code right
    // Above a hard ceiling nothing is looked up for anybody; this also bounds what is stored.
    if (t.all >= MAX_MISSES_HARD || mine >= MAX_MISSES_EACH || near >= MAX_MISSES_WIDE ||
      (t.all >= MAX_MISSES_ALL && near > 0)) return plain(404);
    const entry = code ? await this.state.storage.get('c:' + code) : undefined;
    if (entry && entry.until > Date.now()) return json({ room: entry.room, guest: entry.guest });
    if (entry) await this.state.storage.delete(['c:' + code, 'r:' + entry.room]);
    t.all++;
    t.each[who] = mine + 1;
    t.wide[wide] = near + 1;
    await this.state.storage.put('tries', t);
    return plain(404);
  }
}

// One room per evening: the game's open question, the phones' questions and
// the answers on their way back. Everything lives in memory only.
export class Room {
  constructor(state, env) {
    this.state = state;
    this.env = env || {};
    this.room = '';             // its own name, for the short code
    this.guest = '';            // the guests' key the code leads to
    this.code = '';
    this.open = undefined;
    this.queue = [];
    this.waiting = new Map();   // id of a phone's question -> resolve
    this.pictures = 0;          // of them pictures
    this.next = 1;
    this.game = null;           // resolve of the game's waiting question
    this.lastGame = 0;
    this.open_ = new Map();     // phone address -> questions not answered yet
  }

  async isOpen() {
    if (this.open === undefined) {
      this.open = (await this.state.storage.get('open')) || 0;
      this.room = (await this.state.storage.get('room')) || '';
      this.guest = (await this.state.storage.get('guest')) || '';
      this.code = (await this.state.storage.get('code')) || '';
    }
    return this.open > 0;
  }

  async fetch(request) {
    const what = new URL(request.url).pathname;
    if (what === '/open') {
      this.open = Date.now();
      this.lastGame = this.open;
      this.room = ROOM.test(request.headers.get('X-Room') || '') ? request.headers.get('X-Room') : '';
      await this.state.storage.put({ open: this.open, room: this.room });
      await this.state.storage.setAlarm(Date.now() + IDLE_MS);
      return json({ ok: true });
    }
    if (!(await this.isOpen())) {
      // the page shows "expired" for a missing key
      if (what === '/phone' && (request.headers.get('X-Path') || '').startsWith('/api/')) return json({ error: 'key' }, 403);
      return plain(410);
    }
    if (what === '/next') return this.fromGame(request);
    if (what === '/close') {
      await this.shut();
      return json({ ok: true });
    }
    if (what === '/phone') return this.fromPhone(request);
    return plain(404);
  }

  async alarm() {
    if (Date.now() - this.lastGame >= IDLE_MS) await this.shut();
    else await this.state.storage.setAlarm(Date.now() + IDLE_MS);
  }

  // the short code for the guests' key the game sends; a new key gets a new code, the old one ends
  async codeFor(guest) {
    if (!this.env.CODES || !this.room || typeof guest !== 'string' || !GUEST.test(guest)) return '';
    if (guest === this.guest && this.code) return this.code;
    const made = await this.env.CODES.get(this.env.CODES.idFromName('codes')).fetch('https://codes/make', {
      method: 'POST',
      body: JSON.stringify({ room: this.room, guest }),
    });
    if (!made.ok) return '';
    this.guest = guest;
    this.code = (await made.json()).code;
    await this.state.storage.put({ guest: this.guest, code: this.code });
    return this.code;
  }

  async shut() {
    this.open = 0;
    if (this.code && this.env.CODES) {
      await this.env.CODES.get(this.env.CODES.idFromName('codes')).fetch('https://codes/drop', {
        method: 'POST',
        body: JSON.stringify({ room: this.room }),
      });
    }
    this.code = '';
    this.guest = '';
    await this.state.storage.deleteAlarm();
    await this.state.storage.deleteAll();
    for (const done of this.waiting.values()) done(null);
    this.waiting.clear();
    this.queue = [];
    if (this.game) this.game();
    this.game = null;
  }

  async fromGame(request) {
    let data;
    try {
      data = await request.json();
    } catch {
      return plain(400);
    }
    this.lastGame = Date.now();
    const before = this.code;
    const code = await this.codeFor(data.guest);
    for (const reply of Array.isArray(data.replies) ? data.replies : []) {
      const done = this.waiting.get(reply.id);
      if (done) {
        this.waiting.delete(reply.id);
        done(reply);
      }
    }
    // a new code goes to the TV at once, it does not wait for questions
    if (this.queue.length === 0 && code === before) {
      // only one question of the game waits at a time
      if (this.game) this.game();
      let mine;
      await new Promise((resolve) => {
        const timer = setTimeout(resolve, WAIT_MS);
        mine = () => {
          clearTimeout(timer);
          resolve();
        };
        this.game = mine;
      });
      // a newer question of the game may wait by now
      if (this.game === mine) this.game = null;
      this.lastGame = Date.now();
    }
    if (!this.open) return plain(410);
    // pictures are big: a few each round, so that a round is quick and the page never waits long
    let n = 0;
    while (n < this.queue.length && n < MAX_CALLS && !this.queue[n].url.startsWith('/api/cover/')) n++;
    const calls = this.queue.splice(0, Math.min(this.queue.length, MAX_CALLS, n + MAX_PICTURES));
    // the code as it is now: a newer round may have brought a new key meanwhile
    return json(this.code ? { calls, code: this.code } : { calls });
  }

  async fromPhone(request) {
    if (Date.now() - this.lastGame > GONE_MS && !this.game) return json({ error: 'offline' }, 503);
    const who = (request.headers.get('X-Who') || '').slice(0, 64);
    const picture = (request.headers.get('X-Path') || '').startsWith('/api/cover/');
    if (this.queue.length >= MAX_QUEUE || this.waiting.size >= 2 * MAX_QUEUE) return plain(429);
    if (picture && this.pictures >= MAX_QUEUE_COVERS) return plain(429);
    const slot = who + (picture ? '#c' : '#a');
    if ((this.open_.get(slot) || 0) >= (picture ? MAX_EACH_COVERS : MAX_EACH)) return plain(429);
    // the slot is taken before anything waits, so the limits hold
    this.open_.set(slot, (this.open_.get(slot) || 0) + 1);
    try {
      let body = '';
      if (request.method === 'POST') {
        body = await readSmall(request);
        if (body === null) return plain(413);
        if (this.queue.length >= MAX_QUEUE) return plain(429);
      }
      if (picture) this.pictures++;
      try {
        return await this.pass(request, who, body, picture);
      } finally {
        if (picture) this.pictures--;
      }
    } finally {
      const left = (this.open_.get(slot) || 1) - 1;
      if (left > 0) this.open_.set(slot, left);
      else this.open_.delete(slot);
    }
  }

  async pass(request, who, body, picture) {
    const id = this.next++;
    const call = {
      id,
      method: request.method,
      url: request.headers.get('X-Path') || '/',
      key: request.headers.get('X-Key') || '',
      who,
      body,
    };
    // pictures wait behind everything else: the state and the commands go first
    if (picture) this.queue.push(call);
    else {
      const at = this.queue.findIndex((c) => c.url.startsWith('/api/cover/'));
      if (at < 0) this.queue.push(call);
      else this.queue.splice(at, 0, call);
    }
    const reply = await new Promise((resolve) => {
      const timer = setTimeout(() => {
        this.waiting.delete(id);
        resolve(null);
      }, ANSWER_MS);
      this.waiting.set(id, (r) => {
        clearTimeout(timer);
        resolve(r);
      });
      if (this.game) this.game();
    });
    if (!reply) {
      // not fetched yet: take it back, the game must not answer it later
      this.queue = this.queue.filter((c) => c.id !== id);
      return json({ error: 'offline' }, 504);
    }
    const status = Number.isInteger(reply.code) && reply.code >= 200 && reply.code <= 599 ? reply.code : 502;
    const headers = new Headers({
      'X-Content-Type-Options': 'nosniff',
      'Referrer-Policy': 'no-referrer',
      'Cache-Control': reply.cache > 0 ? 'private, max-age=' + Math.min(reply.cache, 86400) : 'no-store',
    });
    if (typeof reply.kind === 'string' && /^[a-z]+\/[a-z0-9.+-]+(; charset=utf-8)?$/.test(reply.kind)) headers.set('Content-Type', reply.kind);
    if (reply.page) headers.set('Content-Security-Policy', PAGE_POLICY);
    let data;
    try {
      data = fromBase64(reply.b64);
    } catch {
      return plain(502);
    }
    return new Response(status === 204 || status === 304 ? null : data, { status, headers });
  }
}
