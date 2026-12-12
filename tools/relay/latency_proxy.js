// Test helper: TCP proxy that adds a fixed one-way delay (and optional jitter) in both directions.
// Stands in for `tc netem` where the kernel has no sch_netem (TCP has no loss to simulate; loss for UDP paths is
// done with iptables -m statistic in tools/netlab/nat_lab.sh).
// node tools/relay/latency_proxy.js --listen=9001 --target=127.0.0.1:8787 --delay=100 [--jitter=10]
'use strict';
const net = require('net');
const args = Object.fromEntries(process.argv.slice(2).map((a) => a.replace(/^--/, '').split('=')));
const [th, tp] = String(args.target || '127.0.0.1:8787').split(':');
const delay = Number(args.delay || 100), jitter = Number(args.jitter || 0);
const lag = () => delay + (jitter ? Math.random() * jitter : 0);

function pipe(src, dst) {
  let last = 0;   // keep order: never schedule earlier than the previous chunk
  src.on('data', (d) => {
    const at = Math.max(Date.now() + lag(), last);
    last = at;
    setTimeout(() => { if (!dst.destroyed) dst.write(d); }, at - Date.now());
  });
  src.on('close', () => setTimeout(() => dst.destroy(), delay + jitter + 5));
  src.on('error', () => dst.destroy());
}

net.createServer((c) => {
  const s = net.connect(Number(tp), th);
  c.setNoDelay(true); s.setNoDelay(true);
  pipe(c, s); pipe(s, c);
}).listen(Number(args.listen || 9001), '127.0.0.1', () => console.log(`latency proxy :${args.listen} -> ${args.target} +${delay}ms`));
