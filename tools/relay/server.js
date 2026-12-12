#!/usr/bin/env node
// 魔王城 Demon Castle — relay + signaling + presence server.
// Dependency-free (Node.js >= 18). One WebSocket endpoint does three jobs:
//   1. RELAY      rooms by code; binary frames are forwarded host <-> clients with a 7-byte header (the guaranteed
//                 last resort when hole punching fails: symmetric NAT, CGNAT, mobile data, UDP blocked).
//   2. SIGNALING  `sig` messages carry the hole-punching address exchange (replaces the public PeerJS server).
//   3. PRESENCE   friend codes, mutual-friend online status, friend requests and room invites.
// Protocol: docs/netplay.md ("Relay protocol"). Run: `node server.js` (env: PORT, HOST, see README.md).
// Can also be mounted into another Node HTTP server: require('./server.js').attach(httpServer, { path: '/dcm' }).
'use strict';
const http = require('http');
const crypto = require('crypto');
const dgram = require('dgram');
const fs = require('fs');

const ENV = process.env;
const num = (v, d) => (v !== undefined && v !== '' && !Number.isNaN(Number(v)) ? Number(v) : d);
const DEFAULTS = {
  port: num(ENV.PORT, 8787),
  host: ENV.HOST || '0.0.0.0',
  path: ENV.RELAY_PATH || '',               // '' = accept any path except /health
  trustProxy: ENV.TRUST_PROXY === '1',      // use X-Forwarded-For for per-IP limits (Fly / Render / Railway set it)
  maxConnsPerIp: num(ENV.MAX_CONNS_PER_IP, 40),
  maxConns: num(ENV.MAX_CONNS, 4000),
  maxRooms: num(ENV.MAX_ROOMS, 2000),
  maxPeers: num(ENV.MAX_PEERS, 10),         // per room, host included
  maxFrame: num(ENV.MAX_FRAME, 256 * 1024),
  hostBytesPerSec: num(ENV.HOST_BPS, 4 * 1024 * 1024),
  clientBytesPerSec: num(ENV.CLIENT_BPS, 512 * 1024),
  msgsPerSec: num(ENV.MSGS_PER_SEC, 40),
  hostGraceMs: num(ENV.HOST_GRACE_MS, 20000), // a host whose socket dropped may reclaim its room with its key
  idleMs: num(ENV.IDLE_MS, 45000),
  stunPort: num(ENV.STUN_PORT, 0),          // >0: also answer STUN binding requests on this UDP port (VPS only)
  dataFile: ENV.DATA_FILE || '',            // optional: persist friend-code claims (token hashes) across restarts
  quiet: ENV.QUIET === '1',
};

const CODE_RE = /^[A-HJ-NP-Z2-9]{4,8}$/;      // room codes: no I, O, 0, 1
const FC_RE = /^[A-HJ-NP-Z2-9]{6}$/;          // friend codes
const ALPHA = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
const randCode = (n) => Array.from(crypto.randomBytes(n), (b) => ALPHA[b % 32]).join('');
const sha = (s) => crypto.createHash('sha256').update(String(s)).digest('hex');
const clampStr = (s, n) => String(s == null ? '' : s).replace(/[\u0000-\u001f\u007f]/g, '').slice(0, n);

// ------------------------------------------------------------------------------------------------ WebSocket (RFC 6455)
class WSConn {
  constructor(socket, ip, srv) {
    this.socket = socket; this.ip = ip; this.srv = srv;
    this.buf = Buffer.alloc(0); this.frag = null; this.fragOp = 0; this.open = true;
    this.lastRecv = Date.now();
    this.onText = null; this.onBinary = null; this.onClose = null;
    socket.setNoDelay(true);
    socket.on('data', (d) => this._data(d));
    socket.on('close', () => this.close());
    socket.on('error', () => this.close());
  }
  _data(d) {
    this.lastRecv = Date.now();
    this.buf = this.buf.length ? Buffer.concat([this.buf, d]) : d;
    while (this.open && this.buf.length >= 2) {
      const b0 = this.buf[0], b1 = this.buf[1];
      const fin = (b0 & 0x80) !== 0, op = b0 & 0x0f, masked = (b1 & 0x80) !== 0;
      let len = b1 & 0x7f, off = 2;
      if (len === 126) { if (this.buf.length < 4) return; len = this.buf.readUInt16BE(2); off = 4; }
      else if (len === 127) {
        if (this.buf.length < 10) return;
        const big = this.buf.readBigUInt64BE(2);
        if (big > BigInt(this.srv.cfg.maxFrame)) { this.close(1009); return; }
        len = Number(big); off = 10;
      }
      if (len > this.srv.cfg.maxFrame) { this.close(1009); return; }
      if (!masked) { this.close(1002); return; }          // clients must mask
      if (this.buf.length < off + 4 + len) return;
      const mask = this.buf.subarray(off, off + 4);
      const payload = Buffer.from(this.buf.subarray(off + 4, off + 4 + len));
      for (let i = 0; i < payload.length; i++) payload[i] ^= mask[i & 3];
      this.buf = this.buf.subarray(off + 4 + len);
      if (op === 0x8) { this.close(1000); return; }
      if (op === 0x9) { this._frame(0xA, payload); continue; }
      if (op === 0xA) continue;
      if (op === 0x1 || op === 0x2) {
        if (fin) this._deliver(op, payload); else { this.frag = [payload]; this.fragOp = op; }
      } else if (op === 0x0 && this.frag) {
        this.frag.push(payload);
        if (this.frag.reduce((a, b) => a + b.length, 0) > this.srv.cfg.maxFrame) { this.close(1009); return; }
        if (fin) { const all = Buffer.concat(this.frag); this.frag = null; this._deliver(this.fragOp, all); }
      }
    }
  }
  _deliver(op, payload) {
    try {
      if (op === 0x1) { if (this.onText) this.onText(payload.toString('utf8')); }
      else if (this.onBinary) this.onBinary(payload);
    } catch (e) { this.srv.log('handler error:', e && e.stack || e); }
  }
  _frame(op, payload) {
    if (!this.open) return false;
    const len = payload.length;
    let h;
    if (len < 126) { h = Buffer.alloc(2); h[1] = len; }
    else if (len < 65536) { h = Buffer.alloc(4); h[1] = 126; h.writeUInt16BE(len, 2); }
    else { h = Buffer.alloc(10); h[1] = 127; h.writeBigUInt64BE(BigInt(len), 2); }
    h[0] = 0x80 | op;
    this.socket.write(Buffer.concat([h, payload]));
    return true;
  }
  sendJson(o) { return this._frame(0x1, Buffer.from(JSON.stringify(o), 'utf8')); }
  sendBin(b) { return this._frame(0x2, b); }
  ping() { this._frame(0x9, Buffer.alloc(0)); }
  get backlog() { return this.socket.writableLength; }
  close(code) {
    if (!this.open) return;
    if (code) { try { const p = Buffer.alloc(2); p.writeUInt16BE(code, 0); this._frame(0x8, p); } catch (e) { /* ignore */ } }
    this.open = false;
    try { this.socket.end(); setTimeout(() => this.socket.destroy(), 500).unref(); } catch (e) { /* ignore */ }
    if (this.onClose) { const f = this.onClose; this.onClose = null; f(); }
  }
}

// ------------------------------------------------------------------------------------------------ token buckets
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

// ------------------------------------------------------------------------------------------------ the relay
class RelayServer {
  constructor(cfg) {
    this.cfg = Object.assign({}, DEFAULTS, cfg || {});
    this.rooms = new Map();        // code -> room
    this.conns = new Set();
    this.byIp = new Map();
    this.users = new Map();        // friend code -> { tok, conn, name, st, room, friends:Set }
    this.claims = new Map();       // friend code -> token hash (persisted when dataFile is set)
    this.queued = new Map();       // friend code -> [{t, msg}]  (requests / accepts for offline users)
    this.nextCid = 1;
    this.started = Date.now();
    this.stats = { relayedFrames: 0, relayedBytes: 0, dropped: 0, sig: 0 };
    this._load();
    this._timer = setInterval(() => this._sweep(), 5000);
    this._timer.unref();
  }
  log(...a) { if (!this.cfg.quiet) console.log(new Date().toISOString(), ...a); }

  _load() {
    if (!this.cfg.dataFile) return;
    try {
      const d = JSON.parse(fs.readFileSync(this.cfg.dataFile, 'utf8'));
      for (const [k, v] of Object.entries(d.claims || {})) this.claims.set(k, v);
    } catch (e) { /* first run */ }
  }
  _save() {
    if (!this.cfg.dataFile || this._saveT) return;
    this._saveT = setTimeout(() => {
      this._saveT = null;
      try {
        const tmp = this.cfg.dataFile + '.tmp';
        fs.writeFileSync(tmp, JSON.stringify({ claims: Object.fromEntries(this.claims) }));
        fs.renameSync(tmp, this.cfg.dataFile);
      } catch (e) { this.log('save failed', e.message); }
    }, 1000);
  }

  health() {
    let peers = 0;
    for (const r of this.rooms.values()) peers += r.peers.size;
    return { ok: true, name: 'demon-castle-relay', v: 1, uptime_s: Math.round((Date.now() - this.started) / 1000),
      conns: this.conns.size, rooms: this.rooms.size, room_peers: peers, users_online: [...this.users.values()].filter((u) => u.conn).length,
      relayed_frames: this.stats.relayedFrames, relayed_bytes: this.stats.relayedBytes, dropped: this.stats.dropped, stun_port: this.cfg.stunPort || null };
  }

  // HTTP upgrade -> WebSocket. Returns true when handled.
  handleUpgrade(req, socket) {
    const url = (req.url || '/').split('?')[0];
    if (this.cfg.path && url !== this.cfg.path) return false;
    const key = req.headers['sec-websocket-key'];
    if (!key || String(req.headers.upgrade || '').toLowerCase() !== 'websocket') { socket.destroy(); return true; }
    let ip = socket.remoteAddress || '?';
    if (this.cfg.trustProxy && req.headers['x-forwarded-for']) ip = String(req.headers['x-forwarded-for']).split(',')[0].trim();
    const n = this.byIp.get(ip) || 0;
    if (n >= this.cfg.maxConnsPerIp || this.conns.size >= this.cfg.maxConns) {
      socket.write('HTTP/1.1 429 Too Many Requests\r\nConnection: close\r\n\r\n'); socket.destroy(); return true;
    }
    const accept = crypto.createHash('sha1').update(key + '258EAFA5-E914-47DA-95CA-C5AB0DC85B11').digest('base64');
    socket.write('HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: ' + accept + '\r\n\r\n');
    const c = new WSConn(socket, ip, this);
    c.cid = this.nextCid++;
    c.msgs = new Bucket(this.cfg.msgsPerSec, this.cfg.msgsPerSec * 2);
    c.bytes = new Bucket(this.cfg.clientBytesPerSec, this.cfg.clientBytesPerSec * 2);
    c.room = null; c.pid = 0; c.isHost = false; c.fc = null; c.abuse = 0;
    this.conns.add(c);
    this.byIp.set(ip, n + 1);
    c.onText = (t) => this._text(c, t);
    c.onBinary = (b) => this._binary(c, b);
    c.onClose = () => this._closed(c);
    c.sendJson({ t: 'welcome', v: 1, cid: c.cid, max_peers: this.cfg.maxPeers });
    return true;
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
    c.abuse++;
    this.stats.dropped++;
    if (c.abuse > 200) { this.log('closing abusive conn', c.ip, why); c.close(1008); }
  }

  _text(c, txt) {
    if (!c.msgs.take(1)) { this._abuse(c, 'msg rate'); return; }
    if (txt.length > 8192) { this._abuse(c, 'big json'); return; }
    let m; try { m = JSON.parse(txt); } catch (e) { return; }
    if (!m || typeof m.t !== 'string') return;
    const err = (e, extra) => c.sendJson(Object.assign({ t: 'err', op: m.t, e }, extra || {}));
    switch (m.t) {
      case 'ping': c.sendJson({ t: 'pong', ts: m.ts }); return;
      // ---------------- rooms ----------------
      case 'host': {
        const code = m.code ? String(m.code).toUpperCase() : '';
        if (code && !CODE_RE.test(code)) return err('bad_code');
        const hk = clampStr(m.hk, 64);
        let r = code ? this.rooms.get(code) : null;
        if (r && r.host && r.host !== c) return err('code_taken');
        if (r && !r.host) {   // host reclaiming its room within the grace period
          if (!hk || r.hk !== hk) return err('code_taken');
          this._leaveRoom(c, false);
          r.host = c; r.graceUntil = 0; c.room = r; c.isHost = true; c.pid = 1;
          c.bytes = new Bucket(this.cfg.hostBytesPerSec, this.cfg.hostBytesPerSec * 2);
          c.sendJson({ t: 'hosted', code: r.code, peers: [...r.peers.keys()], reclaimed: true });
          for (const p of r.peers.values()) p.sendJson({ t: 'host_back' });
          return;
        }
        if (this.rooms.size >= this.cfg.maxRooms) return err('too_many_rooms');
        this._leaveRoom(c, false);
        let cc = code;
        if (!cc) { do { cc = randCode(5); } while (this.rooms.has(cc)); }
        r = { code: cc, host: c, hk, pass: m.pass ? sha(clampStr(m.pass, 64)) : '', peers: new Map(), max: Math.max(2, Math.min(this.cfg.maxPeers, m.max | 0 || this.cfg.maxPeers)), created: Date.now(), graceUntil: 0 };
        this.rooms.set(cc, r);
        c.room = r; c.isHost = true; c.pid = 1;
        c.bytes = new Bucket(this.cfg.hostBytesPerSec, this.cfg.hostBytesPerSec * 2);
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
        do { pid = 2 + (crypto.randomBytes(4).readUInt32BE(0) % 0x7ffffffd); } while (r.peers.has(pid));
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
      case 'sig': {   // hole-punch address exchange: anyone -> host of room `code`; host -> a connection id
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
      // ---------------- presence / friends ----------------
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
        if (m.t === 'p_req' || m.t === 'p_acc' || m.t === 'p_rm') {   // keep for when they come online (bounded)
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

  // Binary data frame: [0]=0x01, [1..4]=peer id (BE; host->server: destination, 0 = all clients),
  // [5]=channel, [6]=transfer mode, [7..]=payload. Server rewrites the id to the sender (to host) or 1 (to clients).
  _binary(c, b) {
    const r = c.room;
    if (!r || b.length < 7 || b[0] !== 0x01) return;
    if (!c.bytes.take(b.length)) { this._abuse(c, 'bandwidth'); return; }
    if (c.isHost) {
      const to = b.readUInt32BE(1);
      b.writeUInt32BE(1, 1);
      if (to === 0) { for (const p of r.peers.values()) this._fwd(p, b); }
      else { const p = r.peers.get(to); if (p) this._fwd(p, b); }
    } else if (r.host) {
      b.writeUInt32BE(c.pid, 1);
      this._fwd(r.host, b);
    }
  }
  _fwd(dst, b) {
    // Drop unreliable frames (mode 0 / 1) to a congested receiver instead of growing its socket backlog.
    if (dst.backlog > 1024 * 1024 && b[6] !== 2) { this.stats.dropped++; return; }
    if (dst.backlog > 8 * 1024 * 1024) { dst.close(1013); return; }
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
      if (sockGone && r.hk && this.cfg.hostGraceMs > 0) {
        r.host = null; r.graceUntil = Date.now() + this.cfg.hostGraceMs;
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
    for (const c of [...this.conns]) {
      if (now - c.lastRecv > this.cfg.idleMs) c.close(1001);
      else if (now - c.lastRecv > this.cfg.idleMs / 3) c.ping();
    }
    for (const r of [...this.rooms.values()]) if (!r.host && r.graceUntil && now > r.graceUntil) this._closeRoom(r);
    for (const [fc, q] of [...this.queued]) {
      const keep = q.filter((x) => now - x.t < 7 * 86400000);
      if (keep.length) this.queued.set(fc, keep); else this.queued.delete(fc);
    }
    for (const [fc, u] of [...this.users]) if (!u.conn && !this.queued.has(fc)) this.users.delete(fc);
  }

  // Optional STUN (RFC 5389 binding) responder on UDP, for VPS deployments (PaaS free tiers have no UDP).
  startStun(port) {
    const s = dgram.createSocket('udp4');   // IPv4 only (replies carry IPv4 XOR-MAPPED-ADDRESS); udp6 dual-stack fails where IPv6 is disabled
    s.on('error', (e) => this.log('stun error', e.message));
    s.on('message', (msg, rinfo) => {
      if (msg.length < 20 || msg[0] !== 0x00 || msg[1] !== 0x01) return;
      let ip = rinfo.address;
      if (ip.startsWith('::ffff:')) ip = ip.slice(7);
      const parts = ip.split('.').map(Number);
      if (parts.length !== 4) return;   // IPv4 only
      const r = Buffer.alloc(32);
      r.writeUInt16BE(0x0101, 0); r.writeUInt16BE(12, 2); r.writeUInt32BE(0x2112A442, 4);
      msg.copy(r, 8, 8, 20);
      r.writeUInt16BE(0x0020, 20); r.writeUInt16BE(8, 22); r[24] = 0; r[25] = 1;
      r.writeUInt16BE(rinfo.port ^ 0x2112, 26);
      const x = [0x21, 0x12, 0xA4, 0x42];
      for (let i = 0; i < 4; i++) r[28 + i] = parts[i] ^ x[i];
      s.send(r, rinfo.port, rinfo.address);
    });
    s.bind(port);
    this.stun = s;
    return s;
  }

  close() {
    clearInterval(this._timer);
    for (const c of [...this.conns]) c.close(1001);
    if (this.stun) this.stun.close();
  }
}

function httpHandler(relay) {
  return (req, res) => {
    const url = (req.url || '/').split('?')[0];
    if (url === '/health' || url === '/healthz') {
      res.writeHead(200, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store', 'Access-Control-Allow-Origin': '*' });
      return res.end(JSON.stringify(relay.health()));
    }
    res.writeHead(200, { 'Content-Type': 'text/plain; charset=utf-8' });
    res.end('Demon Castle relay is running. Point assets/data/net_config.json room.relay_url at ws(s)://<this host>/\n');
  };
}

// Mount on an existing http.Server (e.g. the GraffiBots server): call BEFORE its own 'upgrade' handler runs,
// or route to relay.handleUpgrade(req, socket) from that handler for your chosen path.
function attach(server, opts) {
  const relay = new RelayServer(Object.assign({ quiet: true }, opts || {}));
  server.on('upgrade', (req, socket) => { relay.handleUpgrade(req, socket); });
  return relay;
}

function start(opts) {
  const relay = new RelayServer(opts);
  const server = http.createServer(httpHandler(relay));
  server.on('upgrade', (req, socket) => { if (!relay.handleUpgrade(req, socket)) socket.destroy(); });
  server.listen(relay.cfg.port, relay.cfg.host, () => {
    relay.log(`demon-castle relay listening on ${relay.cfg.host}:${server.address().port}${relay.cfg.path || '/'} (health: /health)`);
  });
  if (relay.cfg.stunPort > 0) relay.startStun(relay.cfg.stunPort);
  relay.http = server;
  return relay;
}

if (require.main === module) {
  const args = Object.fromEntries(process.argv.slice(2).map((a) => a.replace(/^--/, '').split('=')).map(([k, v]) => [k, v === undefined ? '1' : v]));
  const o = {};
  if (args.port) o.port = Number(args.port);
  if (args.host) o.host = args.host;
  if (args.stun) o.stunPort = Number(args.stun);
  if (args.quiet) o.quiet = true;
  if (args.grace !== undefined) o.hostGraceMs = Number(args.grace);
  const relay = start(o);
  const stop = () => { relay.close(); relay.http.close(); process.exit(0); };
  process.on('SIGINT', stop);
  process.on('SIGTERM', stop);
}

module.exports = { RelayServer, start, attach, httpHandler, DEFAULTS };
