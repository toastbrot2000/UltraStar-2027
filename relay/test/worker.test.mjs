// Tests of the relay without Cloudflare: node --test relay/test
// The Worker and its Room run in plain Node with a small stand-in for the
// Durable Object storage. Nothing goes over the network.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { timingSafeEqual } from 'node:crypto';
import worker, { Room, Codes } from '../worker.js';

// Cloudflare has this, Node's WebCrypto has not
if (!crypto.subtle.timingSafeEqual) crypto.subtle.timingSafeEqual = (a, b) => timingSafeEqual(a, b);

const TOKEN = 'a'.repeat(64);
const BASE = 'https://relay.example';

function world() {
  const rooms = new Map();
  const storage = () => {
    const data = new Map();
    return {
      get: async (k) => data.get(k),
      put: async (k, v) => {
        if (typeof k === 'object') for (const [a, b] of Object.entries(k)) data.set(a, b);
        else data.set(k, v);
      },
      delete: async (k) => { for (const a of [].concat(k)) data.delete(a); },
      deleteAll: async () => data.clear(),
      setAlarm: async () => {}, deleteAlarm: async () => {},
    };
  };
  const env = { GAME_TOKEN: TOKEN };
  const ROOMS = {
    idFromName: (name) => name,
    get: (id) => {
      if (!rooms.has(id)) rooms.set(id, new Room({ storage: storage() }, env));
      const room = rooms.get(id);
      return { fetch: (url, init) => room.fetch(new Request(url, { ...init, duplex: 'half' })) };
    },
  };
  let codes;
  const codeStore = storage();
  const CODES = {
    idFromName: (name) => name,
    get: () => {
      codes ??= new Codes({ storage: codeStore });
      return { fetch: (url, init) => codes.fetch(new Request(url, { ...init, duplex: 'half' })) };
    },
  };
  env.ROOMS = ROOMS;
  env.CODES = CODES;
  const call = (path, init = {}) => worker.fetch(new Request(BASE + path, { duplex: 'half', ...init }), env);
  const game = (path, body) => call('/game' + path, {
    method: 'POST', headers: { Authorization: 'Bearer ' + TOKEN }, body: body === undefined ? undefined : JSON.stringify(body),
  });
  const phone = (room, path, { key = 'k'.repeat(32), ip = '10.0.0.1', method = 'GET', body } = {}) => {
    const headers = { 'X-Key': key, 'CF-Connecting-IP': ip };
    if (body !== undefined) headers['Content-Length'] = String(new TextEncoder().encode(body).byteLength);
    return call('/r/' + room + path, { method, headers, body });
  };
  const open = async () => (await (await game('/open')).json()).room;
  const end = async (room) => game('/' + room + '/close');
  const forgetCodes = () => { codes = undefined; };
  return { call, game, phone, open, end, rooms, forgetCodes };
}

const b64 = (s) => Buffer.from(s).toString('base64');

test('the game needs its password', async () => {
  const w = world();
  assert.equal((await w.call('/game/open', { method: 'POST' })).status, 401);
  assert.equal((await w.call('/game/open', { method: 'POST', headers: { Authorization: 'Bearer ' + 'b'.repeat(64) } })).status, 401);
  assert.equal((await w.call('/game/open', { method: 'POST', headers: { Authorization: 'Bearer ' + TOKEN.slice(1) } })).status, 401);
  assert.equal((await w.call('/game/open')).status, 405);
  const room = await w.open();
  assert.match(room, /^[0-9a-f]{16}$/);
  assert.equal((await w.game('/' + room + '/nonsense')).status, 404);
  assert.equal((await w.game('/NOTAROOM/next')).status, 404);
  await w.end(room);
});

test('a short or missing password on the relay opens nothing', async () => {
  const w = world();
  const env = { GAME_TOKEN: 'short', ROOMS: null };
  const r = await worker.fetch(new Request(BASE + '/game/open', { method: 'POST', headers: { Authorization: 'Bearer short' } }), env);
  assert.equal(r.status, 401);
});

test('a room that does not exist says so', async () => {
  const w = world();
  const page = await w.phone('0123456789abcdef', '/');
  assert.equal(page.status, 410);
  assert.match(page.headers.get('Content-Type'), /text\/html/);
  assert.equal((await w.phone('0123456789abcdef', '/api/state')).status, 403, 'the page shows "expired"');
  assert.equal((await w.call('/r/0123456789abcdef')).status, 308);
  assert.equal((await w.call('/elsewhere')).status, 404);
});

test('a question goes to the game and the answer comes back', async () => {
  const w = world();
  const room = await w.open();
  const asked = w.phone(room, '/api/state', { key: 'g'.repeat(32), ip: '2001:db8:1:2:3:4:5:6' });
  const got = await (await w.game('/' + room + '/next', { replies: [] })).json();
  assert.equal(got.calls.length, 1);
  const c = got.calls[0];
  assert.equal(c.url, '/api/state');
  assert.equal(c.key, 'g'.repeat(32));
  assert.equal(c.who, '2001:0db8:0001:0002::/64', 'one phone, whatever the rest of its address');
  w.game('/' + room + '/next', { replies: [{ id: c.id, code: 200, kind: 'application/json', b64: b64('{"ok":1}') }] });
  const answer = await asked;
  assert.equal(answer.status, 200);
  assert.equal(await answer.text(), '{"ok":1}');
  assert.equal(answer.headers.get('Content-Type'), 'application/json');
  assert.equal(answer.headers.get('X-Content-Type-Options'), 'nosniff');
  assert.equal(answer.headers.get('Cache-Control'), 'no-store');
  await w.end(room);
});

test('the page gets the strict policy, odd answers are not passed on', async () => {
  const w = world();
  const room = await w.open();
  const page = w.phone(room, '/');
  const odd = w.phone(room, '/api/songs');
  const got = await (await w.game('/' + room + '/next', { replies: [] })).json();
  const [p, o] = got.calls;
  w.game('/' + room + '/next', { replies: [
    { id: p.id, code: 200, kind: 'text/html; charset=utf-8', page: true, b64: b64('<p>hi') },
    { id: o.id, code: 999, kind: 'text/html\r\nX-Evil: 1', b64: b64('x') },
  ] });
  const a = await page;
  assert.match(a.headers.get('Content-Security-Policy'), /default-src 'none'/);
  const b = await odd;
  assert.equal(b.status, 502);
  assert.equal(b.headers.get('Content-Type'), null);
  assert.equal(b.headers.get('X-Evil'), null);
  await w.end(room);
});

test('pictures wait behind the state and the commands, a few each round', async () => {
  const w = world();
  const room = await w.open();
  const waits = [];
  for (let i = 0; i < 10; i++) waits.push(w.phone(room, '/api/cover/' + i + '?k=x'));
  waits.push(w.phone(room, '/api/state'));
  waits.push(w.phone(room, '/api/do', { method: 'POST', body: '{"cmd":"pause"}' }));
  await new Promise((r) => setTimeout(r, 20));
  const got = await (await w.game('/' + room + '/next', { replies: [] })).json();
  const urls = got.calls.map((c) => c.url);
  assert.deepEqual(urls.slice(0, 2), ['/api/state', '/api/do']);
  assert.equal(urls.filter((u) => u.startsWith('/api/cover/')).length, 4);
  await w.end(room);
  await Promise.all(waits);
});

test('limits: per phone, pictures of all phones, sizes', async () => {
  const w = world();
  const room = await w.open();
  const waits = [];
  for (let i = 0; i < 16; i++) waits.push(w.phone(room, '/api/state', { ip: '10.0.0.9' }));
  await new Promise((r) => setTimeout(r, 20));
  assert.equal((await w.phone(room, '/api/state', { ip: '10.0.0.9' })).status, 429, 'one phone, too many at once');
  // pictures of all phones together leave room for the rest
  for (let p = 0; p < 2; p++) for (let i = 0; i < 40; i++) waits.push(w.phone(room, '/api/cover/' + i + '?k=x', { ip: '10.1.0.' + p }));
  await new Promise((r) => setTimeout(r, 20));
  assert.equal((await w.phone(room, '/api/cover/1?k=x', { ip: '10.2.0.1' })).status, 429, 'pictures of all phones');
  const fine = w.phone(room, '/api/state', { ip: '10.3.0.1' });
  // sizes
  // without a length the header reads as 0, the reading itself stops at the limit
  const big = new ReadableStream({ start(c) { c.enqueue(new TextEncoder().encode('x'.repeat(3000))); c.close(); } });
  assert.equal((await w.call('/r/' + room + '/api/do', { method: 'POST', headers: { 'X-Key': 'k' }, body: big })).status, 413, 'no length, too large');
  assert.equal((await w.phone(room, '/api/do', { method: 'POST', body: 'x'.repeat(2049) })).status, 413);
  assert.equal((await w.phone(room, '/' + 'a'.repeat(400))).status, 404);
  assert.equal((await w.call('/r/' + room + '/api/state', { method: 'PUT' })).status, 405);
  await w.end(room);
  await Promise.all([...waits, fine]);
});

test('pictures that got their answer free their place', async () => {
  const w = world();
  const room = await w.open();
  const roomObj = [...w.rooms.values()][0];
  const one = w.phone(room, '/api/cover/1?k=x');
  const got = await (await w.game('/' + room + '/next', { replies: [] })).json();
  assert.equal(roomObj.pictures, 1);
  w.game('/' + room + '/next', { replies: [{ id: got.calls[0].id, code: 404, b64: '' }] });
  assert.equal((await one).status, 404);
  assert.equal(roomObj.pictures, 0);
  await w.end(room);
});

test('closing ends the room, waiting phones get an answer', async () => {
  const w = world();
  const room = await w.open();
  const waiting = w.phone(room, '/api/state');
  await new Promise((r) => setTimeout(r, 20));
  await w.end(room);
  assert.equal((await waiting).status, 504);
  assert.equal((await w.phone(room, '/')).status, 410);
  assert.equal((await w.game('/' + room + '/next', { replies: [] })).status, 410);
});

test('only one question of the game waits, a newer one takes over', async () => {
  const w = world();
  const room = await w.open();
  const first = w.game('/' + room + '/next', { replies: [] });
  await new Promise((r) => setTimeout(r, 20));
  const second = w.game('/' + room + '/next', { replies: [] });
  assert.deepEqual(await (await first).json(), { calls: [] }, 'the older one returns at once');
  const asked = w.phone(room, '/api/state');
  const got = await (await second).json();
  assert.equal(got.calls.length, 1);
  await w.end(room);
  await asked;
});

test('a new evening gets a new room, the old one stays closed', async () => {
  const w = world();
  const a = await w.open();
  await w.end(a);
  const b = await w.open();
  assert.notEqual(a, b);
  assert.equal((await w.phone(a, '/')).status, 410);
  await w.end(b);
});

// ---------------------------------------------------------------- short codes

const GUEST = 'ab'.repeat(16);
const typed = (w, path, ip = '10.0.0.9') => w.call(path, { headers: { 'CF-Connecting-IP': ip } });
async function codeOf(w, room, guest = GUEST) {
  return (await (await w.game('/' + room + '/next', { replies: [], guest })).json()).code;
}

test('the game gets a short code for its guests, and it leads to them', async () => {
  const w = world();
  const room = await w.open();
  const code = await codeOf(w, room);
  assert.match(code, /^[CDFHJKMNPRTVWX2-9]{5}$/);
  const r = await typed(w, '/' + code);
  assert.equal(r.status, 303);
  assert.equal(r.headers.get('Location'), BASE + '/r/' + room + '/#g=' + GUEST);
  assert.equal(r.headers.get('Cache-Control'), 'no-store');
  assert.equal(r.headers.get('Referrer-Policy'), 'no-referrer');
  // as typed on the start page: small letters, a space, a dash
  const spaced = code.toLowerCase().slice(0, 2) + ' ' + code.toLowerCase().slice(2, 4) + '-' + code.toLowerCase().slice(4);
  assert.equal((await typed(w, '/j?c=' + encodeURIComponent(spaced))).status, 303);
  // the same key keeps its code; a phone's question wakes the game's waiting round
  const asked = w.phone(room, '/api/state');
  assert.equal(await codeOf(w, room), code, 'the same key keeps its code');
  await asked;
  await w.end(room);
});

test('the start page asks for the code, strictly', async () => {
  const w = world();
  const r = await w.call('/');
  assert.equal(r.status, 200);
  const html = await r.text();
  assert.match(html, /action="\/j"/);
  assert.match(r.headers.get('Content-Security-Policy'), /default-src 'none'/);
  assert.equal(r.headers.get('Cache-Control'), 'no-store');
  assert.equal((await w.call('/favicon.ico')).status, 404, 'what is no code stays unknown');
});

test('no guest key or a strange one: no code', async () => {
  const w = world();
  const room = await w.open();
  const a = await (await w.game('/' + room + '/next', { replies: [] })).json();
  assert.equal(a.code, undefined);
  const b = await (await w.game('/' + room + '/next', { replies: [], guest: 'not hex' })).json();
  assert.equal(b.code, undefined);
  await w.end(room);
});

test('new keys get a new code, the old one ends at once; so does a closed room', async () => {
  const w = world();
  const room = await w.open();
  const first = await codeOf(w, room);
  const second = await codeOf(w, room, 'cd'.repeat(16));
  assert.notEqual(first, second);
  assert.equal((await typed(w, '/' + first)).status, 404);
  const r = await typed(w, '/' + second);
  assert.equal(r.headers.get('Location'), BASE + '/r/' + room + '/#g=' + 'cd'.repeat(16));
  await w.end(room);
  assert.equal((await typed(w, '/' + second, '10.0.0.10')).status, 404);
});

test('two rooms never share a code', async () => {
  const w = world();
  const seen = new Set();
  for (let i = 0; i < 40; i++) {
    const room = await w.open();
    const code = await codeOf(w, room);
    assert.ok(!seen.has(code));
    seen.add(code);
  }
});

test('guessing: wrong, ended and blocked look the same, and stop early', async () => {
  const w = world();
  const room = await w.open();
  const code = await codeOf(w, room);
  const wrong = code === 'CCCCC' ? 'DDDDD' : 'CCCCC';
  const miss = await typed(w, '/' + wrong, '10.0.0.1');
  const missText = await miss.text();
  assert.equal(miss.status, 404);
  for (let i = 0; i < 5; i++) await typed(w, '/' + wrong, '10.0.0.1');
  // six wrong tries: even the right code gives the same page now
  const blocked = await typed(w, '/' + code, '10.0.0.1');
  assert.equal(blocked.status, 404);
  assert.equal(await blocked.text(), missText);
  assert.equal((await typed(w, '/' + code, '10.0.0.2')).status, 303, 'others in the same Wi-Fi go on');
  // a whole network: 20 wrong tries
  for (let i = 0; i < 14; i++) await typed(w, '/' + wrong, '10.0.0.' + (20 + i));
  assert.equal((await typed(w, '/' + code, '10.0.0.3')).status, 404, 'the /24 has used up its tries');
  assert.equal((await typed(w, '/' + code, '10.0.1.3')).status, 303);
  // everybody together: 60 wrong tries; then only networks without a miss get a try
  for (let i = 0; i < 40; i++) await typed(w, '/' + wrong, '10.2.' + i + '.1');
  assert.equal((await typed(w, '/' + wrong, '10.3.0.1')).status, 404);
  assert.equal((await typed(w, '/' + code, '10.3.0.2')).status, 404, 'a network that missed, after everybody used up theirs');
  assert.equal((await typed(w, '/' + code, '10.4.0.1')).status, 303, 'a guest who types it right still gets in');
  // IPv6: one /48 counts as one network
  for (let i = 0; i < 20; i++) await typed(w, '/' + wrong, '2001:db8:5:' + i.toString(16) + '::1');
  assert.equal((await typed(w, '/' + code, '2001:db8:5:ff::1')).status, 404);
  // a picture on another site that points here is not a try
  assert.equal((await w.call('/' + code, { headers: { 'CF-Connecting-IP': '10.8.1.1', 'Sec-Fetch-Dest': 'image' } })).status, 404);
  assert.equal((await w.call('/' + code, { headers: { 'CF-Connecting-IP': '10.8.1.1', 'Sec-Fetch-Dest': 'document' } })).status, 303);
  // a hard ceiling for everybody
  for (let i = 0; i < 300; i++) await typed(w, '/' + wrong, '10.6.' + i + '.1');
  assert.equal((await typed(w, '/' + code, '10.7.0.1')).status, 404, 'nobody after 300');
  // what cannot be a code is not looked up and costs nothing
  assert.equal((await typed(w, '/j?c=hello', '10.5.0.1')).status, 404);
  // a quarter of an hour later it counts anew
  const now = Date.now;
  Date.now = () => now() + 15 * 60000 + 1;
  try {
    assert.equal((await typed(w, '/' + code, '10.0.0.1')).status, 303);
  } finally {
    Date.now = now;
  }
  await w.end(room);
});

test('a code ends after twelve hours, even if the room is still open', async () => {
  const w = world();
  const room = await w.open();
  const code = await codeOf(w, room);
  const now = Date.now;
  Date.now = () => now() + 12 * 3600000 + 1;
  try {
    assert.equal((await typed(w, '/' + code)).status, 404);
  } finally {
    Date.now = now;
  }
  await w.end(room);
});

test('the counts outlive the object that keeps the codes', async () => {
  const w = world();
  const room = await w.open();
  const code = await codeOf(w, room);
  const wrong = code === 'CCCCC' ? 'DDDDD' : 'CCCCC';
  for (let i = 0; i < 6; i++) await typed(w, '/' + wrong, '10.9.0.1');
  // Cloudflare may drop the object between two questions: a new one reads the same storage
  w.forgetCodes();
  assert.equal((await typed(w, '/' + code, '10.9.0.1')).status, 404);
  assert.equal((await typed(w, '/' + code, '10.8.0.1')).status, 303);
  await w.end(room);
});

test('the signs: no vowels, no look-alikes, all of them used', async () => {
  const w = world();
  const room = await w.open();
  const used = new Set();
  for (let i = 0; i < 300; i++) for (const c of await codeOf(w, room, i.toString(16).padStart(32, '0'))) used.add(c);
  assert.equal([...used].sort().join(''), [...'CDFHJKMNPRTVWX23456789'].sort().join(''));
  await w.end(room);
});
