# 房间码联机失败：原因诊断与修复情况

Symptom reported: room-code joins fail often, players fall back to IP direct. GraffiBots (the other project) "never has
this problem". This document ranks the causes found in the original room-code code (`src/net/room_link.gd`,
`stun_client.gd`, `signaling_peerjs.gd` before commit 6051df5) and says what is fixed, what is only mitigated and what
cannot be fixed without a server.

## Why GraffiBots does not see this

GraffiBots does no peer-to-peer at all: every player opens a WebSocket (TCP, port 80/443) to its own Node server
(`server.js`, `Relay` class: `rlyHost` / `rlyJoin` / `rlyPkt`) and the server forwards all game traffic. An outgoing TCP
connection to a server works through every NAT, CGNAT, mobile network and most firewalls, so it "always connects".
The price is a server that carries all the traffic and adds latency. The demon-castle room code was pure UDP P2P with no
server of its own, which fails by design for a sizeable share of real networks.

**Honest statement:** no peer-to-peer technique reaches 100%. Without a relay, two players who are both behind
symmetric NAT / carrier-grade NAT (common on mobile data and on many ISPs) or behind a UDP-blocking firewall cannot
connect at all, whatever the code does. With the relay from `tools/relay` deployed, connectivity is as good as
GraffiBots' (anything that can open a `wss://` connection connects), and direct P2P is still used whenever it works.

## Root causes, ranked (most frequent first)

| # | Cause | Effect in the old code | Status |
|---|-------|------------------------|--------|
| 1 | **Symmetric NAT / CGNAT / UDP blocked on at least one side** (mobile data, many ISPs, campus / office networks) | Hole punching cannot work for symmetric<->symmetric, symmetric<->port-restricted, or UDP-blocked; no relay existed, so the join simply timed out | **Fixed only when a relay is configured**: the ladder falls back to the relay (WebSocket, TCP/TLS) within ~8 s (lab: 7.0-7.9 s). Without a relay: still fails, now with an exact reason in 连接诊断. Port prediction for sequential symmetric NATs added (helps some routers, not random-port CGNAT) |
| 2 | **Host's NAT mapping expired while waiting in the lobby** | The host measured its public port with STUN, then sent nothing until a player joined. Home routers drop idle UDP mappings after 30-120 s, so any join after the first minute or two dialed a dead port | **Fixed**: host sends a STUN keepalive from the ENet socket every 15 s (`keepalive_secs`) |
| 3 | **One-sided, single-target punching** | Client dialed exactly one address (the host's STUN endpoint, or a guessed LAN address by comparing the first 3 octets); the host's punch started only after the offer arrived over PeerJS; a re-mapped host port was never discovered | **Fixed**: ICE-style check. Both sides spray every candidate (LAN, IPv6, UPnP/NAT-PMP mapping, STUN public, predicted ports); the first host punch that *arrives* picks the path and reveals peer-reflexive ports; blind ENet attempt after 3 s |
| 4 | **Single point of failure: STUN** | `STUN 无响应` was a hard failure on both host and client (Google STUN is blocked or slow on some networks) | **Fixed**: 4 STUN servers (Google x2, Cloudflare, Twilio), relay can answer STUN too, STUN failure no longer aborts (LAN / IPv6 / UPnP / relay still tried) |
| 5 | **Public PeerJS signaling (`0.peerjs.com`)** availability, latency and id handling | Any socket close on the client = immediate failure; an `EXPIRE` (host not registered *at that instant*, e.g. reconnecting) = immediate "房间不存在"; host id collisions re-rolled the code silently | **Mitigated / fixed with relay**: signaling goes over the relay socket *and* PeerJS in parallel (either suffices); "房间不存在" only after a 3 s grace with repeated offers (the NAT lab reproduced the false failure under packet loss before this change); PeerJS-only setups still depend on that free public server |
| 6 | **No UPnP / NAT-PMP, no IPv6** | Hosts with a UPnP router or global IPv6 were treated like any NAT | **Fixed**: `PortMapper` (UPnP-IGD + NAT-PMP, detects double NAT / CGNAT WAN addresses) and global IPv6 candidates |
| 7 | **Timeouts too short / not phase-aware** | 8 s signaling + one ENet try; slow STUN or a slow PeerJS answer killed the attempt | **Fixed**: per-phase timeouts in `net_config.json` (`stun_timeout`, `signal_timeout`, `probe_timeout`, `enet_handshake_secs`, `relay_fallback_secs`) |
| 8 | **Error messages hid the phase** | Players saw "超时" without knowing whether signaling, STUN, punching or the ENet handshake failed, so the only advice was "use IP direct" | **Fixed**: `NetDiag` records every phase with timestamps plus NAT type, public / local address, port mapping, signaling channels, relay, chosen method and failure reason; 连接诊断 panel (net menu + lobby) with 复制诊断信息 |

## Reproduction: real Linux NAT routers in network namespaces

`tools/netlab/nat_lab.sh` (root, iproute2, iptables, node, Godot) builds two home networks behind real NAT routers and a
fake internet with the relay, two STUN responders and the PeerJS stub, then runs host + client from
`tests/integration/net_relay_test.gd` (`--scenario=lab` with relay, `lab_norelay` without). Router kinds: `cone`
(MASQUERADE: port-preserving, port-restricted filtering), `sym` (`--random-fully`: new random port per destination),
`udpblk` (all forwarded UDP dropped), `lossy` (5% UDP loss). `tc netem` is not available in this sandbox, so loss uses
iptables `statistic`; latency is tested with `tools/relay/latency_proxy.js` (+100 ms each way) in net_relay_test.

Result (2026-12-12, `LAB_TIMEOUT=25 tools/netlab/nat_lab.sh`):

| host NAT | client NAT | without relay | with relay |
|----------|-----------|---------------|------------|
| cone | cone | direct (hole punch), 0.2 s | direct (hole punch), 0.1 s |
| cone | sym | **fails** (punch handshake timeout) | relay, 7.0 s |
| sym | cone | **fails** | relay, 7.1 s |
| sym | sym | **fails** | relay, 7.1 s |
| cone | UDP blocked | **fails** | relay, 7.9 s |
| lossy cone | lossy cone | direct, 0.3 s (first run: false "房间不存在", fixed by the 3 s grace) | direct, 0.1 s |

Two lab artifacts had to be fixed to make the lab realistic: routers must drop unsolicited WAN packets in `INPUT`
(otherwise Linux confirms a conntrack entry for an early punch and MASQUERADE re-maps the later outgoing port), and
the multi-homed "internet" host answers from one loopback service address.

**Not reproduced / untested:** the real public PeerJS server and real STUN servers (blocked from this sandbox),
real CGNAT (100.64/10) hardware, full-cone and address-restricted NATs (Linux has no such mode without extra modules),
UPnP/NAT-PMP against a real router, IPv6 paths, mobile networks, and a relay deployed on the internet (TLS `wss://`).

## Remaining risks

* Without `relay_url` the room code still fails for cause #1; the UI says so and explains how to deploy the relay.
* The relay is one more server to run; if it is down, the ladder behaves like the no-relay case (direct still works).
* The relay adds the round trip to the server (choose a region near the players).
* PeerJS cloud may rate-limit or disappear; with a relay configured it is no longer needed for signaling.
