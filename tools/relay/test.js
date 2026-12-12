// Protocol test for server.js (Node >= 22 for the global WebSocket client): node tools/relay/test.js
'use strict';
const { start } = require('./server.js');

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
let fails = 0;
const ok = (c, m) => { console.log(`${c ? 'ok  ' : 'FAIL'} ${m}`); if (!c) fails++; };

class C {
  constructor(url) { this.msgs = []; this.bins = []; this.ws = new WebSocket(url); this.ws.binaryType = 'arraybuffer';
    this.ws.onmessage = (e) => { if (typeof e.data === 'string') this.msgs.push(JSON.parse(e.data)); else this.bins.push(Buffer.from(e.data)); }; }
  async open() { await new Promise((r, j) => { this.ws.onopen = r; this.ws.onerror = j; }); }
  send(o) { this.ws.send(JSON.stringify(o)); }
  bin(to, payload, mode = 2) { const b = Buffer.alloc(7 + payload.length); b[0] = 1; b.writeUInt32BE(to, 1); b[5] = 0; b[6] = mode; payload.copy(b, 7); this.ws.send(b); }
  async wait(t, ms = 2000) { const end = Date.now() + ms; while (Date.now() < end) { const i = this.msgs.findIndex((m) => m.t === t); if (i >= 0) return this.msgs.splice(i, 1)[0]; await sleep(10); } return null; }
  async waitBin(ms = 2000) { const end = Date.now() + ms; while (Date.now() < end) { if (this.bins.length) return this.bins.shift(); await sleep(10); } return null; }
}

(async () => {
  const relay = start({ port: 0, host: '127.0.0.1', quiet: true, hostGraceMs: 1500 });
  await new Promise((r) => relay.http.once('listening', r));
  const url = `ws://127.0.0.1:${relay.http.address().port}/`;
  const h = new C(url); await h.open();
  ok((await h.wait('welcome')) !== null, 'welcome');
  h.send({ t: 'host', code: 'ABCDE', pass: 'pw', hk: 'k1' });
  const hosted = await h.wait('hosted');
  ok(hosted && hosted.code === 'ABCDE', 'host chooses code');
  const c = new C(url); await c.open();
  c.send({ t: 'join', code: 'ABCDE', pass: 'nope' });
  ok((await c.wait('err')).e === 'bad_pass', 'wrong password refused');
  c.send({ t: 'join', code: 'ZZZZZ' });
  ok((await c.wait('err')).e === 'no_room', 'unknown room refused');
  c.send({ t: 'sig', code: 'ABCDE', d: { k: 'offer', x: 1 } });
  const sig = await h.wait('sig');
  ok(sig && sig.d.k === 'offer' && sig.from > 0, 'sig reaches host');
  h.send({ t: 'sig', to: sig.from, d: { k: 'answer' } });
  ok((await c.wait('sig')).d.k === 'answer', 'sig answer reaches client');
  c.send({ t: 'join', code: 'ABCDE', pass: 'pw' });
  const j = await c.wait('joined');
  const p = await h.wait('peer');
  ok(j && p && p.id === j.id && p.on, 'join announced to host');
  c.bin(0, Buffer.from('hello host'));
  const b1 = await h.waitBin();
  ok(b1 && b1.readUInt32BE(1) === j.id && b1.subarray(7).toString() === 'hello host', 'client->host frame, id rewritten');
  h.bin(j.id, Buffer.from('hi client'));
  const b2 = await c.waitBin();
  ok(b2 && b2.readUInt32BE(1) === 1 && b2.subarray(7).toString() === 'hi client', 'host->client frame');
  h.bin(0, Buffer.from('all'));
  ok((await c.waitBin()) !== null, 'host broadcast');
  // host socket drop -> grace -> reclaim with key
  h.ws.close();
  ok((await c.wait('host_lost')) !== null, 'clients told host_lost');
  const h2 = new C(url); await h2.open();
  h2.send({ t: 'host', code: 'ABCDE', hk: 'wrong' });
  ok((await h2.wait('err')).e === 'code_taken', 'reclaim needs key');
  h2.send({ t: 'host', code: 'ABCDE', hk: 'k1' });
  const re = await h2.wait('hosted');
  ok(re && re.reclaimed && re.peers.includes(j.id), 'host reclaimed room with peers');
  ok((await c.wait('host_back')) !== null, 'clients told host_back');
  h2.send({ t: 'kick', id: j.id });
  ok((await c.wait('kicked')) !== null, 'kick');
  // presence
  const a = new C(url), b = new C(url); await a.open(); await b.open();
  a.send({ t: 'p_hello', fc: 'AAAAAA', tok: 'tokenAAAAAAAAAAAAAAAA', name: 'Alice', st: 'menu', friends: [] });
  b.send({ t: 'p_hello', fc: 'BBBBBB', tok: 'tokenBBBBBBBBBBBBBBBB', name: 'Bob', st: 'menu', friends: [] });
  ok((await a.wait('p_ok')) && (await b.wait('p_ok')), 'presence hello');
  const thief = new C(url); await thief.open();
  thief.send({ t: 'p_hello', fc: 'AAAAAA', tok: 'stolenstolenstolen', name: 'x' });
  ok((await thief.wait('err')).e === 'fc_taken', 'friend code bound to token');
  a.send({ t: 'p_inv', to: 'BBBBBB', code: 'ABCDE' });
  ok((await a.wait('err')).e === 'not_friends', 'invite needs mutual friendship');
  a.send({ t: 'p_req', to: 'BBBBBB' });
  const rq = await b.wait('p_req');
  ok(rq && rq.from === 'AAAAAA' && rq.name === 'Alice', 'friend request delivered');
  b.send({ t: 'p_friends', friends: ['AAAAAA'] });
  b.send({ t: 'p_acc', to: 'AAAAAA' });
  ok((await a.wait('p_acc')) !== null, 'accept delivered');
  a.send({ t: 'p_friends', friends: ['BBBBBB'] });
  let st = null;
  for (let i = 0; i < 5 && !(st && st.on); i++) st = await b.wait('p_st');
  ok(st && st.fc === 'AAAAAA' && st.on, 'mutual friends see online status');
  a.send({ t: 'p_set', st: 'party', room: 'QWERT' });
  st = await b.wait('p_st');
  ok(st && st.st === 'party' && st.room === 'QWERT', 'status push');
  a.send({ t: 'p_inv', to: 'BBBBBB', code: 'QWERT' });
  const inv = await b.wait('p_inv');
  ok(inv && inv.code === 'QWERT' && inv.name === 'Alice', 'invite delivered');
  a.ws.close();
  st = await b.wait('p_st');
  ok(st && !st.on, 'offline pushed on disconnect');
  // queued request for offline user
  b.msgs.length = 0;
  b.send({ t: 'p_req', to: 'CCCCCC' });
  ok((await b.wait('p_sent')).queued === true, 'request to offline user queued');
  const cc = new C(url); await cc.open();
  cc.send({ t: 'p_hello', fc: 'CCCCCC', tok: 'tokenCCCCCCCCCCCCCCCC', name: 'Cy' });
  ok((await cc.wait('p_req')) !== null, 'queued request delivered on hello');
  // rate limit: flood text messages
  const f = new C(url); await f.open();
  for (let i = 0; i < 400; i++) f.send({ t: 'ping', ts: i });
  await sleep(300);
  const pongs = f.msgs.filter((m) => m.t === 'pong').length;
  ok(pongs < 150, `rate limit (${pongs} of 400 pings answered)`);
  const hr = await fetch(url.replace('ws', 'http') + 'health').then((r) => r.json());
  ok(hr.ok && hr.rooms >= 1, 'health endpoint');
  for (const x of [c, h2, b, thief, cc, f]) x.ws.close();
  relay.close(); relay.http.close();
  console.log(`relay test: ${fails} failures`);
  process.exit(fails ? 1 : 0);
})().catch((e) => { console.error(e); process.exit(1); });
