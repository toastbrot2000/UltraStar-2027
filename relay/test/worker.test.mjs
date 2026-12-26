// Tests of the relay without Cloudflare: node --test relay/test
// The Worker and its Room run in plain Node with a small stand-in for the
// Durable Object storage. Nothing goes over the network.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { timingSafeEqual } from 'node:crypto';
import worker, { Room } from '../worker.js';

// Cloudflare has this, Node's WebCrypto has not
if (!crypto.subtle.timingSafeEqual) crypto.subtle.timingSafeEqual = (a, b) => timingSafeEqual(a, b);

const TOKEN = 'a'.repeat(64);
const BASE = 'https://relay.example';

function world() {
  const rooms = new Map();
  const storage = () => {
    const data = new Map();
    return {
      get: async (k) => data.get(k), put: async (k, v) => data.set(k, v), deleteAll: async () => data.clear(),
      setAlarm: async () => {}, deleteAlarm: async () => {},
    };
  };
  const ROOMS = {
    idFromName: (name) => name,
    get: (id) => {
      if (!rooms.has(id)) rooms.set(id, new Room({ storage: storage() }));
      const room = rooms.get(id);
      return { fetch: (url, init) => room.fetch(new Request(url, { ...init, duplex: 'half' })) };
    },
  };
  const env = { GAME_TOKEN: TOKEN, ROOMS };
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
  return { call, game, phone, open, end, rooms };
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
