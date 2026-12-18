// 魔王城 Demon Castle — relay + signaling + presence on Cloudflare Workers (Durable Object).
// Same protocol as tools/relay/server.js (docs/netplay.md "Relay protocol"): the game client needs no change,
// only room.relay_url = "wss://<worker>.workers.dev/".
// All rooms and presence live in ONE Durable Object ("main"), exactly like the single Node process.
// Prototype: no STUN (Workers have no UDP); the public STUN servers in net_config.json still work.

const CFG = {
  maxConnsPerIp: 40, maxConns: 4000, maxRooms: 2000, maxPeers: 10, maxFrame: 256 * 1024,
  hostBytesPerSec: 4 * 1024 * 1024, clientBytesPerSec: 512 * 1024, msgsPerSec: 40,
  hostGraceMs: 20000, idleMs: 45000,
};

const CODE_RE = /^[A-HJ-NP-Z2-9]{4,8}$/;
const FC_RE = /^[A-HJ-NP-Z2-9]{6}$/;
const ALPHA = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
const randBytes = (n) => crypto.getRandomValues(new Uint8Array(n));
const randCode = (n) => Array.from(randBytes(n), (b) => ALPHA[b % 32]).join('');
const randU32 = () => new DataView(randBytes(4).buffer).getUint32(0);
const clampStr = (s, n) => String(s == null ? '' : s).replace(/[\u0000-\u001f\u007f]/g, '').slice(0, n);

// Small synchronous SHA-256 (hex) — WebCrypto's digest is async and the protocol code is synchronous.
const K = new Uint32Array([0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5,0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174,0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da,0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967,0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85,0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,0x106aa070,0x19a4c116,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3,0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2]);
function sha(str) {
  const msg = new TextEncoder().encode(String(str));
  const len = msg.length, total = ((len + 9 + 63) >> 6) << 6;
  const b = new Uint8Array(total); b.set(msg); b[len] = 0x80;
  const dv = new DataView(b.buffer);
  dv.setUint32(total - 4, (len * 8) >>> 0); dv.setUint32(total - 8, Math.floor(len / 0x20000000));
  const H = new Uint32Array([0x6a09e667,0xbb67ae85,0x3c6ef372,0xa54ff53a,0x510e527f,0x9b05688c,0x1f83d9ab,0x5be0cd19]);
  const W = new Uint32Array(64);
  const rr = (x, n) => (x >>> n) | (x << (32 - n));
  for (let o = 0; o < total; o += 64) {
    for (let i = 0; i < 16; i++) W[i] = dv.getUint32(o + i * 4);
    for (let i = 16; i < 64; i++) {
      const s0 = rr(W[i - 15], 7) ^ rr(W[i - 15], 18) ^ (W[i - 15] >>> 3);
      const s1 = rr(W[i - 2], 17) ^ rr(W[i - 2], 19) ^ (W[i - 2] >>> 10);
      W[i] = (W[i - 16] + s0 + W[i - 7] + s1) >>> 0;
    }
    let [a, bb, c, d, e, f, g, h] = H;
    for (let i = 0; i < 64; i++) {
      const t1 = (h + (rr(e, 6) ^ rr(e, 11) ^ rr(e, 25)) + ((e & f) ^ (~e & g)) + K[i] + W[i]) >>> 0;
      const t2 = ((rr(a, 2) ^ rr(a, 13) ^ rr(a, 22)) + ((a & bb) ^ (a & c) ^ (bb & c))) >>> 0;
      h = g; g = f; f = e; e = (d + t1) >>> 0; d = c; c = bb; bb = a; a = (t1 + t2) >>> 0;
    }
    H[0] += a; H[1] += bb; H[2] += c; H[3] += d; H[4] += e; H[5] += f; H[6] += g; H[7] += h;
  }
  return Array.from(H, (x) => x.toString(16).padStart(8, '0')).join('');
}

class Bucket {
  constructor(rate, burst) { this.rate = rate; this.burst = burst; this.tokens = burst; this.t = Date.now(); }
  take(n) {
    const now = Date.now();
    this.tokens = Math.min(this.burst, this.tokens + (now - this.t) * this.rate / 1000);
    this.t = now;
    if (this.tokens < n) return false;
    this.tokens -= n;
    return true;
  }
}

// Wraps a Workers WebSocket with the interface the relay logic expects.
class Conn {
  constructor(ws, ip, onClose) {
    this.ws = ws; this.ip = ip; this.open = true; this.lastRecv = Date.now(); this._onClose = onClose;
  }
  sendJson(o) { if (!this.open) return false; try { this.ws.send(JSON.stringify(o)); return true; } catch (e) { this.close(); return false; } }
  sendBin(u8) { if (!this.open) return false; try { this.ws.send(u8); return true; } catch (e) { this.close(); return false; } }
  ping() { /* the runtime answers protocol pings; clients also send JSON pings every 5 s */ }
  get backlog() { return 0; }   // Workers does not expose the server-side send buffer
  close(code) {
    if (!this.open) return;
    this.open = false;
    try { this.ws.close(code || 1000, ''); } catch (e) { /* ignore */ }
    const f = this._onClose; this._onClose = null; if (f) f();
  }
}

export class Relay {
  constructor(state, env) {
    this.state = state; this.env = env;
    this.rooms = new Map(); this.conns = new Set(); this.byIp = new Map();
    this.users = new Map(); this.claims = new Map(); this.queued = new Map();
    this.nextCid = 1; this.started = Date.now();
    this.stats = { relayedFrames: 0, relayedBytes: 0, dropped: 0, sig: 0 };
    this._timer = null;
    state.blockConcurrencyWhile(async () => {
      const c = await state.storage.get('claims');
      if (c) for (const [k, v] of Object.entries(c)) this.claims.set(k, v);
    });
  }
  log(...a) { /* console.log(...a) */ }
  _save() {
    if (this._saveT) return;
    this._saveT = setTimeout(() => { this._saveT = null; this.state.storage.put('claims', Object.fromEntries(this.claims)); }, 1000);
  }

  health() {
    let peers = 0;
    for (const r of this.rooms.values()) peers += r.peers.size;
    return { ok: true, name: 'demon-castle-relay', v: 1, host: 'cloudflare', uptime_s: Math.round((Date.now() - this.started) / 1000),
      conns: this.conns.size, rooms: this.rooms.size, room_peers: peers, users_online: [...this.users.values()].filter((u) => u.conn).length,
      relayed_frames: this.stats.relayedFrames, relayed_bytes: this.stats.relayedBytes, dropped: this.stats.dropped, stun_port: null };
  }

  async fetch(request) {
    const url = new URL(request.url);
    if (url.pathname === '/health' || url.pathname === '/healthz') {
      return new Response(JSON.stringify(this.health()), { headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store', 'Access-Control-Allow-Origin': '*' } });
    }
    if ((request.headers.get('Upgrade') || '').toLowerCase() !== 'websocket') {
      return new Response('Demon Castle relay is running (Cloudflare). Point room.relay_url at wss://<this host>/\n', { headers: { 'Content-Type': 'text/plain; charset=utf-8' } });
    }
    const ip = request.headers.get('CF-Connecting-IP') || '?';
    const n = this.byIp.get(ip) || 0;
    if (n >= CFG.maxConnsPerIp || this.conns.size >= CFG.maxConns) return new Response('Too Many Requests', { status: 429 });
    const pair = new WebSocketPair();
    const [client, server] = Object.values(pair);
    server.accept();
    const c = new Conn(server, ip, () => this._closed(c));
    c.cid = this.nextCid++;
    c.msgs = new Bucket(CFG.msgsPerSec, CFG.msgsPerSec * 2);
    c.bytes = new Bucket(CFG.clientBytesPerSec, CFG.clientBytesPerSec * 2);
    c.room = null; c.pid = 0; c.isHost = false; c.fc = null; c.abuse = 0;
    this.conns.add(c);
    this.byIp.set(ip, n + 1);
    server.addEventListener('message', (ev) => {
      c.lastRecv = Date.now();
      try {
        if (typeof ev.data === 'string') this._text(c, ev.data);
        else this._binary(c, new Uint8Array(ev.data));
      } catch (e) { console.log('handler error', e && e.stack || e); }
    });
    server.addEventListener('close', () => c.close());
    server.addEventListener('error', () => c.close());
    c.sendJson({ t: 'welcome', v: 1, cid: c.cid, max_peers: CFG.maxPeers });
    if (!this._timer) this._timer = setInterval(() => this._sweep(), 5000);
    return new Response(null, { status: 101, webSocket: client });
  }

  _closed(c) {
    this.conns.delete(c);
    const n = (this.byIp.get(c.ip) || 1) - 1;
    if (n <= 0) this.byIp.delete(c.ip); else this.byIp.set(c.ip, n);
    this._leaveRoom(c, true);
    if (c.fc) {
      const u = this.users.get(c.fc);
      if (u && u.conn === c) { u.conn = null; u.st = 'off'; this._pushStatus(c.fc); }
    }
  }

  _abuse(c, why) {
    c.abuse++; this.stats.dropped++;
    if (c.abuse > 200) c.close(1008);
  }

  _text(c, txt) {
    if (!c.msgs.take(1)) { this._abuse(c, 'msg rate'); return; }
    if (txt.length > 8192) { this._abuse(c, 'big json'); return; }
    let m; try { m = JSON.parse(txt); } catch (e) { return; }
    if (!m || typeof m.t !== 'string') return;
    const err = (e, extra) => c.sendJson(Object.assign({ t: 'err', op: m.t, e }, extra || {}));
    switch (m.t) {
      case 'ping': c.sendJson({ t: 'pong', ts: m.ts }); return;
      case 'host': {
        const code = m.code ? String(m.code).toUpperCase() : '';
        if (code && !CODE_RE.test(code)) return err('bad_code');
        const hk = clampStr(m.hk, 64);
        let r = code ? this.rooms.get(code) : null;
        if (r && r.host && r.host !== c) return err('code_taken');
        if (r && !r.host) {
          if (!hk || r.hk !== hk) return err('code_taken');
          this._leaveRoom(c, false);
          r.host = c; r.graceUntil = 0; c.room = r; c.isHost = true; c.pid = 1;
          c.bytes = new Bucket(CFG.hostBytesPerSec, CFG.hostBytesPerSec * 2);
          c.sendJson({ t: 'hosted', code: r.code, peers: [...r.peers.keys()], reclaimed: true });
          for (const p of r.peers.values()) p.sendJson({ t: 'host_back' });
          return;
        }
        if (this.rooms.size >= CFG.maxRooms) return err('too_many_rooms');
        this._leaveRoom(c, false);
        let cc = code;
        if (!cc) { do { cc = randCode(5); } while (this.rooms.has(cc)); }
        r = { code: cc, host: c, hk, pass: m.pass ? sha(clampStr(m.pass, 64)) : '', peers: new Map(), max: Math.max(2, Math.min(CFG.maxPeers, m.max | 0 || CFG.maxPeers)), created: Date.now(), graceUntil: 0 };
        this.rooms.set(cc, r);
        c.room = r; c.isHost = true; c.pid = 1;
        c.bytes = new Bucket(CFG.hostBytesPerSec, CFG.hostBytesPerSec * 2);
        c.sendJson({ t: 'hosted', code: cc, peers: [] });
        return;
      }
      case 'join': {
        const r = this.rooms.get(String(m.code || '').toUpperCase());
        if (!r) return err('no_room');
        if (r.pass && sha(clampStr(m.pass, 64)) !== r.pass) return err('bad_pass');
        if (r.peers.size + 1 >= r.max) return err('full');
        if (!r.host) return err('host_away');
        this._leaveRoom(c, false);
        let pid;
        do { pid = 2 + (randU32() % 0x7ffffffd); } while (r.peers.has(pid));
        r.peers.set(pid, c); c.room = r; c.pid = pid; c.isHost = false;
        c.sendJson({ t: 'joined', code: r.code, id: pid });
        r.host.sendJson({ t: 'peer', id: pid, on: true });
        return;
      }
      case 'leave': this._leaveRoom(c, false); return;
      case 'kick': {
        if (!c.isHost || !c.room) return;
        const p = c.room.peers.get(m.id | 0);
        if (p) { p.sendJson({ t: 'kicked' }); this._leaveRoom(p, false); }
        return;
      }
      case 'sig': {
        this.stats.sig++;
        const d = m.d && typeof m.d === 'object' ? m.d : null;
        if (!d || JSON.stringify(d).length > 4096) return;
        if (m.to !== undefined && c.isHost && c.room) {
          for (const x of this.conns) if (x.cid === (m.to | 0)) { x.sendJson({ t: 'sig', from: 'host', code: c.room.code, d }); return; }
          return;
        }
        const r = this.rooms.get(String(m.code || '').toUpperCase());
        if (!r || !r.host) return err('no_room', { code: String(m.code || '') });
        r.host.sendJson({ t: 'sig', from: c.cid, d, ip: c.ip });
        return;
      }
      case 'p_hello': return this._pHello(c, m, err);
      case 'p_set': {
        const u = c.fc && this.users.get(c.fc);
        if (!u || u.conn !== c) return;
        u.st = ['menu', 'party', 'game'].includes(m.st) ? m.st : 'menu';
        u.room = m.room && CODE_RE.test(String(m.room)) ? String(m.room) : '';
        if (m.name) u.name = clampStr(m.name, 16);
        this._pushStatus(c.fc);
        return;
      }
      case 'p_friends': {
        const u = c.fc && this.users.get(c.fc);
        if (!u || u.conn !== c || !Array.isArray(m.friends)) return;
        const before = new Set(u.friends);
        u.friends = new Set(m.friends.slice(0, 200).map(String).filter((x) => FC_RE.test(x)));
        for (const f of new Set([...before, ...u.friends])) this._sendStatusTo(f, c.fc);
        this._sendAllStatus(c);
        return;
      }
      case 'p_req': case 'p_acc': case 'p_dec': case 'p_rm': case 'p_inv': case 'p_inv_r': {
        const u = c.fc && this.users.get(c.fc);
        if (!u || u.conn !== c) return err('no_hello');
        const to = String(m.to || '').toUpperCase();
        if (!FC_RE.test(to) || to === c.fc) return err('bad_fc');
        const out = { t: m.t, from: c.fc, name: u.name };
        if (m.t === 'p_inv') {
          const tu = this.users.get(to);
          if (!this._mutual(c.fc, to)) return err('not_friends', { to });
          if (!tu || !tu.conn) return err('offline', { to });
          out.code = CODE_RE.test(String(m.code || '').toUpperCase()) ? String(m.code).toUpperCase() : '';
          out.pass = clampStr(m.pass, 64);
          if (!out.code) return err('bad_code');
          tu.conn.sendJson(out);
          return c.sendJson({ t: 'p_sent', op: m.t, to });
        }
        if (m.t === 'p_inv_r') out.ok = !!m.ok;
        const tu = this.users.get(to);
        if (tu && tu.conn) { tu.conn.sendJson(out); return c.sendJson({ t: 'p_sent', op: m.t, to, queued: false }); }
        if (m.t === 'p_req' || m.t === 'p_acc' || m.t === 'p_rm') {
          const q = (this.queued.get(to) || []).filter((x) => !(x.msg.from === c.fc && x.msg.t === m.t));
          q.push({ t: Date.now(), msg: out });
          while (q.length > 30) q.shift();
          this.queued.set(to, q);
          return c.sendJson({ t: 'p_sent', op: m.t, to, queued: true });
        }
        return err('offline', { to });
      }
    }
  }

  _pHello(c, m, err) {
    const fc = String(m.fc || '').toUpperCase();
    const tok = String(m.tok || '');
    if (!FC_RE.test(fc) || tok.length < 16 || tok.length > 128) return err('bad_fc');
    const h = sha(tok);
    const claimed = this.claims.get(fc);
    if (claimed && claimed !== h) return err('fc_taken');
    if (!claimed) { this.claims.set(fc, h); this._save(); }
    if (c.fc && c.fc !== fc) { const old = this.users.get(c.fc); if (old && old.conn === c) { old.conn = null; this._pushStatus(c.fc); } }
    let u = this.users.get(fc);
    if (u && u.conn && u.conn !== c) { u.conn.sendJson({ t: 'p_replaced' }); u.conn.fc = null; }
    if (!u) { u = { conn: null, name: '', st: 'menu', room: '', friends: new Set() }; this.users.set(fc, u); }
    u.conn = c; c.fc = fc;
    u.name = clampStr(m.name, 16) || '玩家';
    u.st = ['menu', 'party', 'game'].includes(m.st) ? m.st : 'menu';
    u.room = m.room && CODE_RE.test(String(m.room)) ? String(m.room) : '';
    u.friends = new Set((Array.isArray(m.friends) ? m.friends : []).slice(0, 200).map(String).filter((x) => FC_RE.test(x)));
    c.sendJson({ t: 'p_ok', fc });
    this._sendAllStatus(c);
    this._pushStatus(fc);
    const q = this.queued.get(fc);
    if (q) { this.queued.delete(fc); for (const x of q) c.sendJson(x.msg); }
  }

  _mutual(a, b) {
    const ua = this.users.get(a), ub = this.users.get(b);
    return !!(ua && ub && ua.friends.has(b) && ub.friends.has(a));
  }
  _statusOf(fc, viewer) {
    const u = this.users.get(fc);
    const on = !!(u && u.conn) && this._mutual(fc, viewer);
    return { t: 'p_st', fc, on, st: on ? u.st : 'off', name: on ? u.name : undefined, room: on && u.st === 'party' ? u.room : '' };
  }
  _sendStatusTo(viewerFc, aboutFc) {
    const v = this.users.get(viewerFc);
    if (v && v.conn) v.conn.sendJson(this._statusOf(aboutFc, viewerFc));
  }
  _pushStatus(fc) {
    const u = this.users.get(fc);
    if (!u) return;
    for (const f of u.friends) this._sendStatusTo(f, fc);
  }
  _sendAllStatus(c) {
    const u = this.users.get(c.fc);
    if (!u) return;
    for (const f of u.friends) c.sendJson(this._statusOf(f, c.fc));
  }

  // [0]=0x01, [1..4]=peer id (BE), [5]=channel, [6]=transfer mode, [7..]=payload
  _binary(c, b) {
    const r = c.room;
    if (!r || b.length < 7 || b[0] !== 0x01) return;
    if (!c.bytes.take(b.length)) { this._abuse(c, 'bandwidth'); return; }
    const dv = new DataView(b.buffer, b.byteOffset, b.byteLength);
    if (c.isHost) {
      const to = dv.getUint32(1);
      dv.setUint32(1, 1);
      if (to === 0) { for (const p of r.peers.values()) this._fwd(p, b); }
      else { const p = r.peers.get(to); if (p) this._fwd(p, b); }
    } else if (r.host) {
      dv.setUint32(1, c.pid);
      this._fwd(r.host, b);
    }
  }
  _fwd(dst, b) {
    dst.sendBin(b);
    this.stats.relayedFrames++;
    this.stats.relayedBytes += b.length;
  }

  _leaveRoom(c, sockGone) {
    const r = c.room;
    if (!r) return;
    c.room = null;
    if (c.isHost) {
      c.isHost = false;
      if (sockGone && r.hk && CFG.hostGraceMs > 0) {
        r.host = null; r.graceUntil = Date.now() + CFG.hostGraceMs;
        for (const p of r.peers.values()) p.sendJson({ t: 'host_lost' });
        return;
      }
      this._closeRoom(r);
    } else {
      r.peers.delete(c.pid);
      if (r.host) r.host.sendJson({ t: 'peer', id: c.pid, on: false });
    }
  }
  _closeRoom(r) {
    this.rooms.delete(r.code);
    for (const p of r.peers.values()) { p.room = null; p.sendJson({ t: 'closed' }); }
    r.peers.clear();
  }

  _sweep() {
    const now = Date.now();
    for (const c of [...this.conns]) if (now - c.lastRecv > CFG.idleMs) c.close(1001);
    for (const r of [...this.rooms.values()]) if (!r.host && r.graceUntil && now > r.graceUntil) this._closeRoom(r);
    for (const [fc, q] of [...this.queued]) {
      const keep = q.filter((x) => now - x.t < 7 * 86400000);
      if (keep.length) this.queued.set(fc, keep); else this.queued.delete(fc);
    }
    for (const [fc, u] of [...this.users]) if (!u.conn && !this.queued.has(fc)) this.users.delete(fc);
    if (this.conns.size === 0 && this.rooms.size === 0) { clearInterval(this._timer); this._timer = null; }
  }
}

export default {
  async fetch(request, env) {
    // One object for everything; locationHint keeps it in Asia-Pacific (near Malaysia).
    const id = env.RELAY.idFromName('main');
    return env.RELAY.get(id, { locationHint: 'apac' }).fetch(request);
  },
};
